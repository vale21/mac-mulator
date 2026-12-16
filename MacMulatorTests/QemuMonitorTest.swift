//
//  QemuMonitorTest.swift
//  MacMulatorTests
//

@testable import MacMulator
import XCTest

class QemuMonitorTest: XCTestCase {
    private let greeting = #"{"QMP": {"version": {"qemu": {"micro": 0, "minor": 2, "major": 10}}, "capabilities": []}}"# + "\r\n"

    func testHandshakeAndExecuteSkipEvents() throws {
        let server = try FakeSocketServer { client in
            try client.send(self.greeting)
            XCTAssertEqual("qmp_capabilities", try client.readRequest()["execute"] as? String)
            try client.send(#"{"return": {}}"# + "\r\n")

            let request = try client.readRequest()
            XCTAssertEqual("query-status", request["execute"] as? String)
            XCTAssertNil(request["arguments"])
            try client.send(#"{"event": "RESUME", "timestamp": {"seconds": 1, "microseconds": 2}}"# + "\r\n")
            try client.send(#"{"return": {"status": "running", "running": true}}"# + "\r\n")
        }

        let monitor = try QemuMonitor(socketPath: server.path)
        let status = try monitor.execute("query-status") as? [String: Any]

        XCTAssertEqual("running", status?["status"] as? String)
        server.finish()
    }

    func testExecuteSendsArgumentsAndThrowsQmpErrors() throws {
        let server = try FakeSocketServer { client in
            try client.handshake(self.greeting)
            let request = try client.readRequest()
            XCTAssertEqual("blockdev-del", request["execute"] as? String)
            XCTAssertEqual(["node-name": "drive-1"], request["arguments"] as? [String: String])
            try client.send(#"{"error": {"class": "GenericError", "desc": "Node 'drive-1' is busy"}}"# + "\r\n")

            _ = try client.readRequest()
            try client.send(#"{"error": {"class": "GenericError"}}"# + "\r\n")
        }

        let monitor = try QemuMonitor(socketPath: server.path)

        XCTAssertThrowsError(try monitor.execute("blockdev-del", arguments: ["node-name": "drive-1"])) { error in
            XCTAssertEqual("Node 'drive-1' is busy", error.localizedDescription)
        }
        XCTAssertThrowsError(try monitor.execute("eject")) { error in
            XCTAssertEqual("eject", error.localizedDescription)
        }
        server.finish()
    }

    func testHumanMonitorCommandReportsTextualErrors() throws {
        let server = try FakeSocketServer { client in
            try client.handshake(self.greeting)
            for output in ["", "OK\r\n", "Error: device 'usb1' not found\r\n"] {
                let request = try client.readRequest()
                XCTAssertEqual("human-monitor-command", request["execute"] as? String)
                XCTAssertEqual("device_del usb1", (request["arguments"] as? [String: Any])?["command-line"] as? String)
                let reply = try JSONSerialization.data(withJSONObject: ["return": output])
                try client.send(String(decoding: reply, as: UTF8.self) + "\r\n")
            }
        }

        let monitor = try QemuMonitor(socketPath: server.path)

        XCTAssertNoThrow(try monitor.executeHumanMonitorCommand("device_del usb1"))
        XCTAssertNoThrow(try monitor.executeHumanMonitorCommand("device_del usb1"))
        XCTAssertThrowsError(try monitor.executeHumanMonitorCommand("device_del usb1")) { error in
            XCTAssertEqual("Error: device 'usb1' not found", error.localizedDescription)
        }
        server.finish()
    }

    func testAddFileDescriptorPassesTheDescriptor() throws {
        let server = try FakeSocketServer { client in
            try client.handshake(self.greeting)
            XCTAssertEqual("add-fd", try client.readRequest()["execute"] as? String)
            XCTAssertEqual(1, client.receivedDescriptors.count)
            if let descriptor = client.receivedDescriptors.first {
                XCTAssertEqual(4, Darwin.write(descriptor, "ping", 4))
                Darwin.close(descriptor)
            }
            try client.send(#"{"return": {"fdset-id": 3, "fd": 25}}"# + "\r\n")

            _ = try client.readRequest()
            try client.send(#"{"return": {}}"# + "\r\n")
        }
        var pipeDescriptors: [Int32] = [0, 0]
        XCTAssertEqual(0, pipe(&pipeDescriptors))
        defer { pipeDescriptors.forEach { Darwin.close($0) } }

        let monitor = try QemuMonitor(socketPath: server.path)

        XCTAssertEqual(3, try monitor.addFileDescriptor(pipeDescriptors[1]))
        var buffer = [UInt8](repeating: 0, count: 4)
        XCTAssertEqual(4, Darwin.read(pipeDescriptors[0], &buffer, 4))
        XCTAssertEqual("ping", String(decoding: buffer, as: UTF8.self))
        XCTAssertThrowsError(try monitor.addFileDescriptor(pipeDescriptors[1]))
        server.finish()
    }

    func testReadMessageReassemblesFragmentsAndSkipsDelimiters() throws {
        let server = try FakeSocketServer { client in
            try client.send(Data([0xFF, 0xFF]) + Data(#"{"a":"#.utf8))
            Thread.sleep(forTimeInterval: 0.05)
            try client.send("1}\r\n\r\n\n")
            Thread.sleep(forTimeInterval: 0.05)
            try client.send(#"{"b": 2}"# + "\n")
        }

        let connection = try QemuJSONConnection(socketPath: server.path, timeoutSeconds: 5)

        XCTAssertEqual(1, try connection.readMessage()["a"] as? Int)
        XCTAssertEqual(2, try connection.readMessage()["b"] as? Int)
        server.finish()
    }

    func testReadMessageInvalidLines() throws {
        let server = try FakeSocketServer { client in
            try client.send("garbage\n" + #"{"ok": true}"# + "\n" + "[1, 2]\n" + #"{"x": 1}"# + "\n")
        }

        let connection = try QemuJSONConnection(socketPath: server.path, timeoutSeconds: 5)

        XCTAssertThrowsError(try connection.readMessage()) { error in
            XCTAssertEqual("garbage", error.localizedDescription)
        }
        XCTAssertEqual(true, try connection.readMessage()["ok"] as? Bool)
        XCTAssertEqual(1, try connection.readMessage(skippingInvalidLines: true)["x"] as? Int)
        server.finish()
    }

    func testDiscardInputThroughDelimiter() throws {
        let server = try FakeSocketServer { client in
            try client.send("stale output")
            Thread.sleep(forTimeInterval: 0.05)
            try client.send("more stale|" + #"{"r": 1}"# + "\n")
        }

        let connection = try QemuJSONConnection(socketPath: server.path, timeoutSeconds: 5)
        try connection.discardInput(through: UInt8(ascii: "|"))

        XCTAssertEqual(1, try connection.readMessage()["r"] as? Int)
        server.finish()
    }

    func testSendTerminatesRequestsWithCRLF() throws {
        let server = try FakeSocketServer { client in
            let line = try client.readLine()
            XCTAssertTrue(line.hasSuffix("\r"))
            let request = try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any]
            XCTAssertEqual("guest-sync-delimited", request?["execute"] as? String)
            XCTAssertEqual(42, (request?["arguments"] as? [String: Any])?["id"] as? Int)
            XCTAssertEqual("raw\n", try client.readLine() + "\n")
        }

        let connection = try QemuJSONConnection(socketPath: server.path, timeoutSeconds: 5)
        try connection.send("guest-sync-delimited", arguments: ["id": 42])
        try connection.sendBytes(Array("raw\n".utf8))

        server.finish()
    }

    func testClosedConnectionThrows() throws {
        let server = try FakeSocketServer { client in
            try client.send(#"{"partial": "#)
        }

        let connection = try QemuJSONConnection(socketPath: server.path, timeoutSeconds: 5)
        server.finish()

        XCTAssertThrowsError(try connection.readMessage())
    }

    func testUnreachableSocketsThrow() {
        XCTAssertThrowsError(try QemuJSONConnection(socketPath: NSTemporaryDirectory() + "missing-" + UUID().uuidString, timeoutSeconds: 1))
        XCTAssertThrowsError(try QemuJSONConnection(socketPath: "/tmp/" + String(repeating: "x", count: 200), timeoutSeconds: 1))
    }
}

/// A unix socket server that runs a scripted conversation with the first client on a background thread
private final class FakeSocketServer {
    final class Client {
        private let descriptor: Int32
        private var pending = Data()
        private(set) var receivedDescriptors: [Int32] = []

        init(descriptor: Int32) {
            self.descriptor = descriptor
            var timeout = timeval(tv_sec: 5, tv_usec: 0)
            setsockopt(descriptor, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        }

        func send(_ text: String) throws {
            try send(Data(text.utf8))
        }

        func send(_ data: Data) throws {
            let written = data.withUnsafeBytes { Darwin.write(descriptor, $0.baseAddress!, $0.count) }
            guard written == data.count else { throw QemuMonitorError(message: "write failed") }
        }

        func handshake(_ greeting: String) throws {
            try send(greeting)
            _ = try readRequest()
            try send(#"{"return": {}}"# + "\r\n")
        }

        func readRequest() throws -> [String: Any] {
            let line = try readLine()
            guard let request = try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else {
                throw QemuMonitorError(message: line)
            }
            return request
        }

        func readLine() throws -> String {
            while true {
                if let newline = pending.firstIndex(of: UInt8(ascii: "\n")) {
                    let line = pending[pending.startIndex ..< newline]
                    pending.removeSubrange(pending.startIndex ... newline)
                    return String(decoding: line, as: UTF8.self)
                }
                try receive()
            }
        }

        func close() {
            Darwin.close(descriptor)
        }

        /// Reads with recvmsg, to collect the descriptors passed as SCM_RIGHTS ancillary data
        private func receive() throws {
            var buffer = [UInt8](repeating: 0, count: 4096)
            var control = [UInt8](repeating: 0, count: 64)
            var descriptors: [Int32] = []
            let count = buffer.withUnsafeMutableBytes { bufferPointer in
                control.withUnsafeMutableBytes { controlPointer in
                    var vector = iovec(iov_base: bufferPointer.baseAddress, iov_len: bufferPointer.count)
                    return withUnsafeMutablePointer(to: &vector) { vectorPointer in
                        var message = msghdr(msg_name: nil, msg_namelen: 0, msg_iov: vectorPointer, msg_iovlen: 1,
                                             msg_control: controlPointer.baseAddress, msg_controllen: socklen_t(controlPointer.count), msg_flags: 0)
                        let count = recvmsg(descriptor, &message, 0)
                        if count > 0, message.msg_controllen >= socklen_t(MemoryLayout<cmsghdr>.size + MemoryLayout<Int32>.size) {
                            let header = controlPointer.load(as: cmsghdr.self)
                            if header.cmsg_level == SOL_SOCKET, header.cmsg_type == SCM_RIGHTS {
                                descriptors.append(controlPointer.load(fromByteOffset: MemoryLayout<cmsghdr>.size, as: Int32.self))
                            }
                        }
                        return count
                    }
                }
            }
            guard count > 0 else { throw QemuMonitorError(message: "connection closed") }
            receivedDescriptors += descriptors
            pending.append(contentsOf: buffer[0 ..< count])
        }
    }

    let path: String
    private let listener: Int32
    private let done = DispatchSemaphore(value: 0)
    private var failure: Error?

    init(_ conversation: @escaping (Client) throws -> Void) throws {
        path = NSTemporaryDirectory() + "mm-" + UUID().uuidString.prefix(8) + ".sock"
        listener = socket(AF_UNIX, SOCK_STREAM, 0)
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = Array(path.utf8CString)
        guard pathBytes.count <= MemoryLayout.size(ofValue: address.sun_path) else { throw QemuMonitorError(message: "path too long: " + path) }
        withUnsafeMutableBytes(of: &address.sun_path) { buffer in
            for (index, byte) in pathBytes.enumerated() {
                buffer[index] = UInt8(bitPattern: byte)
            }
        }
        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(listener, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard bound == 0, listen(listener, 1) == 0 else { throw QemuMonitorError(message: String(cString: strerror(errno))) }

        let listener = listener
        Thread.detachNewThread { [self] in
            let descriptor = accept(listener, nil, nil)
            if descriptor >= 0 {
                let client = Client(descriptor: descriptor)
                do {
                    try conversation(client)
                } catch {
                    failure = error
                }
                client.close()
            }
            done.signal()
        }
    }

    deinit {
        Darwin.close(listener)
        unlink(path)
    }

    func finish(file: StaticString = #filePath, line: UInt = #line) {
        if done.wait(timeout: .now() + 10) == .timedOut {
            XCTFail("The fake server did not finish", file: file, line: line)
        } else if let failure {
            XCTFail("The fake server failed: \(failure)", file: file, line: line)
        }
    }
}
