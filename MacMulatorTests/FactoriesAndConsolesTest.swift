//
//  FactoriesAndConsolesTest.swift
//  MacMulatorTests
//

@testable import MacMulator
import Virtualization
import XCTest

final class FactoriesAndConsolesTest: XCTestCase {
    func testVMCreatorFollowsTheVMType() {
        XCTAssertTrue(VMCreatorFactory().create(vm: makeVM(type: MacMulatorConstants.APPLE_VM)) is VirtualizationFrameworkVMCreator)
        XCTAssertTrue(VMCreatorFactory().create(vm: makeVM(type: MacMulatorConstants.APPLE_TEMPLATE_VM)) is VirtualizationFrameworkVMCreator)
        XCTAssertTrue(VMCreatorFactory().create(vm: makeVM(type: MacMulatorConstants.QEMU_VM)) is QemuVMCreator)
        XCTAssertTrue(VMCreatorFactory().create(vm: makeVM(type: MacMulatorConstants.QEMU_TEMPLATE_VM)) is QemuVMCreator)
    }

    func testVMTypeOfNewVMs() {
        let factory = VMCreatorFactory()
        for (os, subtype, architecture) in [(QemuConstants.OS_LINUX, QemuConstants.SUB_DEBIAN, QemuConstants.ARCH_ARM64), (QemuConstants.OS_WIN, QemuConstants.SUB_WINDOWS_11, QemuConstants.ARCH_X64),
                                            (QemuConstants.OS_MAC, QemuConstants.SUB_MAC_SONOMA, QemuConstants.ARCH_ARM64)]
        {
            let expected = Utils.isVirtualizationFrameworkPreferred(os: os, subtype: subtype, architecture: architecture) ? MacMulatorConstants.APPLE_VM : MacMulatorConstants.QEMU_VM
            XCTAssertEqual(expected, factory.getVMType(os: os, subtype: subtype, architecture: architecture), subtype)
        }
        XCTAssertEqual(MacMulatorConstants.QEMU_VM, factory.getVMType(os: QemuConstants.OS_WIN, subtype: QemuConstants.SUB_WINDOWS_XP, architecture: QemuConstants.ARCH_X86))
    }

    func testRunnerFollowsTheVMType() {
        XCTAssertTrue(VirtualMachineRunnerFactory().create(vm: makeVM(type: MacMulatorConstants.APPLE_VM)) is VirtualizationFrameworkVirtualMachineRunner)
        XCTAssertTrue(VirtualMachineRunnerFactory().create(vm: makeVM(type: MacMulatorConstants.QEMU_VM)) is QemuRunner)
    }

    func testDiskImageManagerFollowsTheVMType() {
        let factory = DiskImageManagerFactory()

        XCTAssertTrue(factory.create(forVM: makeVM(type: MacMulatorConstants.APPLE_VM)) is VirtualizationFrameworkDiskImageManager)
        XCTAssertTrue(factory.create(forVM: makeVM(type: MacMulatorConstants.APPLE_TEMPLATE_VM)) is VirtualizationFrameworkDiskImageManager)
        XCTAssertTrue(factory.create(forVM: makeVM(type: MacMulatorConstants.QEMU_VM)) is QemuDiskImageManager)
        XCTAssertTrue(factory.create(forVM: makeVM(type: MacMulatorConstants.QEMU_TEMPLATE_VM)) is QemuDiskImageManager)
        XCTAssertTrue(factory.create(isVirtualizationFrameworkInUse: true) is VirtualizationFrameworkDiskImageManager)
        XCTAssertTrue(factory.create(isVirtualizationFrameworkInUse: false) is QemuDiskImageManager)
    }

    func testQemuConsoleWakesTheGuestAndExchangesData() throws {
        let received = expectation(description: "guest output")
        let server = try FakeSocketServer { client in
            var carriageReturn = [UInt8](repeating: 0, count: 1)
            XCTAssertEqual(1, client.readBytes(&carriageReturn))
            XCTAssertEqual([0x0D], carriageReturn)
            try client.send("login: ")
            XCTAssertEqual("root", try client.readLine())
        }
        let console = try XCTUnwrap(QemuSerialConsole(socketPath: server.path))
        var output = Data()

        console.attach { data in
            output.append(data)
            if output == Data("login: ".utf8) {
                received.fulfill()
            }
        }
        wait(for: [received], timeout: 5)
        console.send(Data("root\n".utf8))
        server.finish()
        console.detach()
    }

    func testQemuConsoleDetachesWhenTheGuestCloses() throws {
        let server = try FakeSocketServer { _ in }
        let console = try XCTUnwrap(QemuSerialConsole(socketPath: server.path))
        var output = Data()

        console.attach { output.append($0) }
        server.finish()
        // The closed connection is noticed on the main queue
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))

        XCTAssertTrue(output.isEmpty)
        // Sending after the guest closed is ignored
        console.send(Data("ignored".utf8))
    }

    func testQemuConsoleNeedsAReachableSocket() {
        XCTAssertNil(QemuSerialConsole(socketPath: NSTemporaryDirectory() + "missing-" + UUID().uuidString))
        XCTAssertNil(QemuSerialConsole(socketPath: "/tmp/" + String(repeating: "x", count: 200)))
    }

    func testAppleConsoleReplaysOutputToNewConsoles() throws {
        let console = VirtualizationFrameworkSerialConsole()
        let attachment = try XCTUnwrap(console.makePortConfiguration().attachment as? VZFileHandleSerialPortAttachment)
        let guestOutput = try XCTUnwrap(attachment.fileHandleForWriting)

        try guestOutput.write(contentsOf: Data("boot messages\n".utf8))
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))

        var first = Data()
        console.attach { first.append($0) }
        XCTAssertEqual("boot messages\n", String(decoding: first, as: UTF8.self))

        try guestOutput.write(contentsOf: Data("login: ".utf8))
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        XCTAssertEqual("boot messages\nlogin: ", String(decoding: first, as: UTF8.self))

        console.detach()
        var second = Data()
        console.attach { second.append($0) }
        XCTAssertEqual("boot messages\nlogin: ", String(decoding: second, as: UTF8.self))
    }

    func testAppleConsoleSendsInputToTheGuest() throws {
        let console = VirtualizationFrameworkSerialConsole()
        let attachment = try XCTUnwrap(console.makePortConfiguration().attachment as? VZFileHandleSerialPortAttachment)
        let guestInput = try XCTUnwrap(attachment.fileHandleForReading)

        console.send(Data("ls\n".utf8))

        var buffer = [UInt8](repeating: 0, count: 16)
        let count = read(guestInput.fileDescriptor, &buffer, buffer.count)
        XCTAssertEqual("ls\n", String(decoding: buffer.prefix(max(count, 0)), as: UTF8.self))
    }

    func testBookmarksAreNotNeededOutsideTheSandbox() throws {
        #if APPSTORE
            throw XCTSkip("Only the unsandboxed flavor runs the tests")
        #else
            let before = UserDefaults.standard.dictionary(forKey: "securityScopedBookmarks")
            let folder = URL(fileURLWithPath: "/Volumes/External/VMs")

            SandboxBookmarks.remember(folder)
            SandboxBookmarks.restoreAll()

            XCTAssertTrue(SandboxBookmarks.hasAccess(to: folder.path + "/Debian.qvm"))
            XCTAssertTrue(SandboxBookmarks.hasAccess(to: "/anywhere"))
            XCTAssertEqual(before?.count, UserDefaults.standard.dictionary(forKey: "securityScopedBookmarks")?.count)
        #endif
    }

    private func makeVM(type: String) -> VirtualMachine {
        VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, type: type)
    }
}

extension FakeSocketServer.Client {
    /// Raw bytes, for what is not a line
    func readBytes(_ buffer: inout [UInt8]) -> Int {
        var total = 0
        while total < buffer.count {
            let count = buffer.withUnsafeMutableBytes { read(descriptor, $0.baseAddress! + total, $0.count - total) }
            guard count > 0 else { break }
            total += count
        }
        return total
    }
}
