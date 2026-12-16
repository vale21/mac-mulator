//
//  VmnetSocketsTest.swift
//  MacMulatorTests
//

@testable import MacMulator
import vmnet
import XCTest

class VmnetSocketsTest: XCTestCase {
    private var directory: String!
    private var descriptors: [Int32] = []

    override func setUpWithError() throws {
        // Socket paths are limited to 103 bytes: keep them short
        directory = "/tmp/mm-" + UUID().uuidString.prefix(8)
        try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        descriptors.forEach { close($0) }
        try? FileManager.default.removeItem(atPath: directory)
    }

    func testSocketAddress() throws {
        let address = try XCTUnwrap(UnixDatagramSocket.socketAddress("/tmp/qemu.sock"))

        XCTAssertEqual(sa_family_t(AF_UNIX), address.sun_family)
        XCTAssertEqual(UInt8(MemoryLayout<sockaddr_un>.size), address.sun_len)
        let path = withUnsafeBytes(of: address.sun_path) { String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self) }
        XCTAssertEqual("/tmp/qemu.sock", path)
    }

    func testSocketAddressNeedsRoomForTheTerminator() {
        XCTAssertNotNil(UnixDatagramSocket.socketAddress("/" + String(repeating: "a", count: 102)))
        XCTAssertNil(UnixDatagramSocket.socketAddress("/" + String(repeating: "a", count: 103)))
    }

    func testBindRemovesStaleSockets() throws {
        let path = directory + "/mm.sock"
        let otherPath = directory + "/qemu.sock"
        try Data("stale".utf8).write(to: URL(fileURLWithPath: path))
        try Data("stale".utf8).write(to: URL(fileURLWithPath: otherPath))

        try descriptors.append(UnixDatagramSocket.bind(path, removing: otherPath))

        XCTAssertEqual(FileAttributeType.typeSocket, try FileManager.default.attributesOfItem(atPath: path)[.type] as? FileAttributeType)
        XCTAssertFalse(FileManager.default.fileExists(atPath: otherPath))
    }

    func testBindRejectsPathsThatAreTooLong() {
        let tooLong = directory + "/" + String(repeating: "a", count: 120)

        XCTAssertThrowsError(try UnixDatagramSocket.bind(tooLong, removing: directory + "/qemu.sock")) { error in
            XCTAssertEqual(.ENAMETOOLONG, (error as? POSIXError)?.code)
        }
        XCTAssertThrowsError(try UnixDatagramSocket.bind(directory + "/mm.sock", removing: tooLong)) { error in
            XCTAssertEqual(.ENAMETOOLONG, (error as? POSIXError)?.code)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory + "/mm.sock"))
    }

    func testBindReportsSystemErrors() {
        XCTAssertThrowsError(try UnixDatagramSocket.bind(directory + "/missing/mm.sock", removing: directory + "/qemu.sock")) { error in
            XCTAssertEqual(.ENOENT, (error as? POSIXError)?.code)
        }
    }

    func testFramesTravelBetweenTheTwoSockets() throws {
        let macMulator = try UnixDatagramSocket.bind(directory + "/mm.sock", removing: directory + "/unused-1")
        let qemu = try UnixDatagramSocket.bind(directory + "/qemu.sock", removing: directory + "/unused-2")
        descriptors += [macMulator, qemu]
        var qemuAddress = try XCTUnwrap(UnixDatagramSocket.socketAddress(directory + "/qemu.sock"))
        let frame: [UInt8] = Array(repeating: 0xAB, count: 60) + [1, 2, 3]

        frame.withUnsafeBytes { UnixDatagramSocket.send(macMulator, $0.baseAddress!, $0.count, to: &qemuAddress) }

        var buffer = [UInt8](repeating: 0, count: 2048)
        let received = recv(qemu, &buffer, buffer.count, 0)
        XCTAssertEqual(frame, Array(buffer[0 ..< max(received, 0)]))
    }

    func testIsolationGroupMembership() {
        let group = VmnetIsolationGroup()
        let mac: UInt64 = 0x5254_0012_3456

        XCTAssertFalse(group.contains(mac))
        group.insert(mac)
        group.insert(mac)
        XCTAssertTrue(group.contains(mac))
        XCTAssertFalse(group.contains(mac + 1))
        group.remove(mac)
        XCTAssertFalse(group.contains(mac))
    }

    func testIsolationGroupIsThreadSafe() {
        let group = VmnetIsolationGroup()

        DispatchQueue.concurrentPerform(iterations: 1000) { index in
            group.insert(UInt64(index))
            _ = group.contains(UInt64(index))
            if index % 2 == 0 {
                group.remove(UInt64(index))
            }
        }

        XCTAssertEqual(500, (0 ..< 1000).count(where: { group.contains(UInt64($0)) }))
    }

    func testPacketBatchDescribesItsBuffers() {
        let batch = PacketBatch(count: 4, packetSize: 1514)

        for index in 0 ..< batch.count {
            XCTAssertEqual(1514, batch.packets[index].vm_pkt_size)
            XCTAssertEqual(1, batch.packets[index].vm_pkt_iovcnt)
            XCTAssertEqual(batch.buffers[index], batch.packets[index].vm_pkt_iov.pointee.iov_base)
        }

        batch.setPacket(2, size: 60)
        XCTAssertEqual(60, batch.packets[2].vm_pkt_size)
        XCTAssertEqual(60, batch.vectors[2].iov_len)
        batch.reset()
        XCTAssertEqual(1514, batch.packets[2].vm_pkt_size)
        XCTAssertEqual(1514, batch.vectors[2].iov_len)
    }
}
