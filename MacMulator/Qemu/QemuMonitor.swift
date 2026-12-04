//
//  QemuMonitor.swift
//  MacMulator
//
//  Created by Vale on 08/06/21.
//

import Foundation

struct QemuMonitorError: LocalizedError {
    let message: String

    var errorDescription: String? {
        message
    }
}

// QMP and the QEMU guest agent both exchange one JSON object per line over a unix socket
class QemuJSONConnection {
    private let descriptor: Int32
    private var pending = Data()

    init(socketPath: String, timeoutSeconds: Int) throws {
        descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw QemuMonitorError(message: String(cString: strerror(errno))) }

        var noSigPipe: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
        // A Qemu, or a guest, that stops answering must not block the caller forever
        var timeout = timeval(tv_sec: timeoutSeconds, tv_usec: 0)
        setsockopt(descriptor, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))

        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = Array(socketPath.utf8CString)
        guard pathBytes.count <= MemoryLayout.size(ofValue: address.sun_path) else {
            throw QemuMonitorError(message: socketPath)
        }
        withUnsafeMutableBytes(of: &address.sun_path) { buffer in
            for (index, byte) in pathBytes.enumerated() {
                buffer[index] = UInt8(bitPattern: byte)
            }
        }
        let connected = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard connected == 0 else {
            throw QemuMonitorError(message: String(cString: strerror(errno)))
        }
    }

    deinit {
        Darwin.close(descriptor)
    }

    func send(_ command: String, arguments: [String: Any]? = nil, passing fileDescriptor: Int32? = nil) throws {
        var request: [String: Any] = ["execute": command]
        if let arguments {
            request["arguments"] = arguments
        }
        var data = try JSONSerialization.data(withJSONObject: request)
        data.append(contentsOf: Array("\r\n".utf8))
        if let fileDescriptor {
            try write(data, passing: fileDescriptor)
        } else {
            try write(data)
        }
    }

    func sendBytes(_ bytes: [UInt8]) throws {
        try write(Data(bytes))
    }

    func readMessage(skippingInvalidLines: Bool = false) throws -> [String: Any] {
        while true {
            if let newline = pending.firstIndex(of: UInt8(ascii: "\n")) {
                // The guest agent puts 0xFF before the reply to guest-sync-delimited: a stale one can precede a line
                let line = pending[pending.startIndex ..< newline].drop(while: { $0 == 0xFF })
                pending.removeSubrange(pending.startIndex ... newline)
                if line.allSatisfy({ $0 == UInt8(ascii: "\r") }) {
                    continue
                }
                guard let message = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else {
                    if skippingInvalidLines {
                        continue
                    }
                    throw QemuMonitorError(message: String(decoding: line, as: UTF8.self))
                }
                return message
            }
            try readMore()
        }
    }

    func discardInput(through byte: UInt8) throws {
        while true {
            if let index = pending.firstIndex(of: byte) {
                pending.removeSubrange(pending.startIndex ... index)
                return
            }
            pending.removeAll()
            try readMore()
        }
    }

    private func readMore() throws {
        var buffer = [UInt8](repeating: 0, count: 4096)
        let count = read(descriptor, &buffer, buffer.count)
        guard count > 0 else {
            throw QemuMonitorError(message: count == 0 ? NSLocalizedString("QemuMonitor.connectionClosed", comment: "") : String(cString: strerror(errno)))
        }
        pending.append(contentsOf: buffer[0 ..< count])
    }

    private func write(_ data: Data, passing fileDescriptor: Int32) throws {
        // The descriptor travels as SCM_RIGHTS ancillary data of the first byte of the command. CMSG_SPACE and
        // CMSG_LEN are C macros: on Darwin a 12 byte header aligned to 4 bytes, followed by one Int32
        let headerSize = MemoryLayout<cmsghdr>.size
        let controlSize = headerSize + MemoryLayout<Int32>.size
        var control = [UInt8](repeating: 0, count: controlSize)
        let sent = data.withUnsafeBytes { buffer in
            control.withUnsafeMutableBytes { controlBuffer in
                controlBuffer.baseAddress!.storeBytes(of: cmsghdr(cmsg_len: socklen_t(controlSize), cmsg_level: SOL_SOCKET, cmsg_type: SCM_RIGHTS), as: cmsghdr.self)
                controlBuffer.baseAddress!.storeBytes(of: fileDescriptor, toByteOffset: headerSize, as: Int32.self)
                var vector = iovec(iov_base: UnsafeMutableRawPointer(mutating: buffer.baseAddress!), iov_len: 1)
                return withUnsafeMutablePointer(to: &vector) { vectorPointer in
                    var message = msghdr(msg_name: nil, msg_namelen: 0, msg_iov: vectorPointer, msg_iovlen: 1, msg_control: controlBuffer.baseAddress, msg_controllen: socklen_t(controlSize), msg_flags: 0)
                    return sendmsg(descriptor, &message, 0)
                }
            }
        }
        guard sent == 1 else { throw QemuMonitorError(message: String(cString: strerror(errno))) }
        try write(data.dropFirst())
    }

    private func write(_ data: Data) throws {
        try data.withUnsafeBytes { buffer in
            var offset = 0
            while offset < buffer.count {
                let written = Darwin.write(descriptor, buffer.baseAddress! + offset, buffer.count - offset)
                guard written > 0 else { throw QemuMonitorError(message: String(cString: strerror(errno))) }
                offset += written
            }
        }
    }
}

final class QemuMonitor: QemuJSONConnection {
    init(socketPath: String) throws {
        try super.init(socketPath: socketPath, timeoutSeconds: 10)
        // Qemu greets every new client, which then has to leave the capabilities negotiation mode
        _ = try readMessage()
        _ = try execute("qmp_capabilities")
    }

    @discardableResult
    func execute(_ command: String, arguments: [String: Any]? = nil, passing fileDescriptor: Int32? = nil) throws -> Any? {
        try send(command, arguments: arguments, passing: fileDescriptor)

        while true {
            let message = try readMessage()
            // Asynchronous events can arrive before the reply to the command
            if message["event"] != nil {
                continue
            }
            if let error = message["error"] as? [String: Any] {
                throw QemuMonitorError(message: error["desc"] as? String ?? command)
            }
            return message["return"]
        }
    }

    func executeHumanMonitorCommand(_ commandLine: String) throws {
        // Human monitor commands report their errors as text instead of a QMP error, and some print OK on success
        let output = try (execute("human-monitor-command", arguments: ["command-line": commandLine]) as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !output.isEmpty, output != "OK" {
            throw QemuMonitorError(message: output)
        }
    }

    func addFileDescriptor(_ fileDescriptor: Int32) throws -> Int {
        guard let result = try execute("add-fd", passing: fileDescriptor) as? [String: Any], let fdsetId = result["fdset-id"] as? Int else {
            throw QemuMonitorError(message: "add-fd")
        }
        return fdsetId
    }

    func takeScreenshot(path: String) throws {
        try execute("screendump", arguments: ["filename": path])
    }
}
