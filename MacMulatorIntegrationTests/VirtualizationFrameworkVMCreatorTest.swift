//
//  VirtualizationFrameworkVMCreatorTest.swift
//  MacMulatorIntegrationTests
//

@testable import MacMulator
import Virtualization
import XCTest

final class VirtualizationFrameworkVMCreatorTest: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        guard #available(macOS 13.0, *), VZVirtualMachine.isSupported else {
            throw XCTSkip("The Virtualization framework is not supported on this Mac")
        }
        root = FileManager.default.temporaryDirectory.appendingPathComponent("VZVMCreatorTest " + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let root {
            try? FileManager.default.removeItem(at: root)
        }
    }

    func testLinuxVMGetsItsDiskInstallMediaAndPlatformFiles() throws {
        let vm = makeVM(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN)

        let creator = try create(vm, installMedia: "/ISOs/debian-arm64.iso")

        XCTAssertNil(creator.getError())
        let disk = try XCTUnwrap(vm.drives.first)
        XCTAssertEqual(vm.path + "/disk-0.qvd", disk.path)
        XCTAssertEqual(QemuConstants.MEDIATYPE_DISK, disk.mediaType)
        XCTAssertEqual(Utils.isAsifSupported(vm) ? QemuConstants.FORMAT_ASIF : QemuConstants.FORMAT_RAW, disk.format)
        XCTAssertEqual(Int32(Utils.getDefaultDiskSizeForSubType(vm.os, vm.subtype)), disk.size)
        XCTAssertTrue(FileManager.default.fileExists(atPath: disk.path))
        XCTAssertEqual([QemuConstants.MEDIATYPE_USB], vm.drives.dropFirst().map(\.mediaType))
        XCTAssertEqual("/ISOs/debian-arm64.iso", vm.drives.last?.path)
        XCTAssertTrue(FileManager.default.fileExists(atPath: vm.path + "/" + VirtualizationFrameworkSupport.MACHINE_IDENTIFIER_NAME + "-0"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: vm.path + "/" + VirtualizationFrameworkSupport.EFI_VARIABLE_STORE_NAME + "-0"))
        XCTAssertEqual(["disk-0", QemuConstants.MEDIATYPE_USB + "-0"], VirtualMachine.readFromPlist(vm.path, MacMulatorConstants.INFO_PLIST)?.drives.map(\.name))
    }

    func testLinuxVMWithoutInstallMedia() throws {
        let vm = makeVM(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN)

        let creator = try create(vm, installMedia: "")

        XCTAssertNil(creator.getError())
        XCTAssertEqual(["disk-0"], vm.drives.map(\.name))
    }

    func testCreatedLinuxVMCanBeDecoded() throws {
        guard #available(macOS 13.0, *) else { return }
        let vm = makeVM(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN)
        vm.memory = 1024
        vm.cpus = 1
        vm.displayResolution = QemuConstants.RES_1280_768
        vm.rosettaEnabled = false
        _ = try create(vm, installMedia: "")

        XCTAssertNoThrow(try VirtualizationFrameworkLinuxSupport.decodeLinuxVirtualMachine(vm: vm, installMedia: ""))
    }

    func testFolderThatCannotBeCreatedIsAnError() throws {
        let blocker = root.appendingPathComponent("file")
        try Data().write(to: blocker)
        let vm = makeVM(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN)
        vm.path = blocker.appendingPathComponent("Linux." + MacMulatorConstants.VM_EXTENSION).path

        let creator = try create(vm, installMedia: "")

        XCTAssertNotNil(creator.getError())
        XCTAssertTrue(vm.drives.isEmpty)
    }

    func testInvalidRestoreImageRemovesTheVM() throws {
        #if arch(arm64)
            let ipsw = root.appendingPathComponent("UniversalMac_Restore.ipsw")
            try Data("not a restore image".utf8).write(to: ipsw)
            let vm = makeVM(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_SONOMA)

            let creator = try create(vm, installMedia: ipsw.path)

            XCTAssertNotNil(creator.getError())
            XCTAssertFalse(FileManager.default.fileExists(atPath: vm.path))
            XCTAssertEqual([QemuConstants.MEDIATYPE_DISK, QemuConstants.MEDIATYPE_IPSW], vm.drives.map(\.mediaType))
        #else
            throw XCTSkip("macOS guests need Apple silicon")
        #endif
    }

    func testExistingVMIsKeptWhenCreationFails() throws {
        #if arch(arm64)
            let ipsw = root.appendingPathComponent("UniversalMac_Restore.ipsw")
            try Data("not a restore image".utf8).write(to: ipsw)
            let vm = makeVM(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_SONOMA)
            try FileManager.default.createDirectory(atPath: vm.path, withIntermediateDirectories: true)
            let plist = vm.path + "/" + MacMulatorConstants.INFO_PLIST
            try Data("existing VM".utf8).write(to: URL(fileURLWithPath: plist))

            let creator = try create(vm, installMedia: ipsw.path)

            XCTAssertNotNil(creator.getError())
            XCTAssertEqual(Data("existing VM".utf8), FileManager.default.contents(atPath: plist))
            XCTAssertEqual([MacMulatorConstants.INFO_PLIST], try FileManager.default.contentsOfDirectory(atPath: vm.path))
        #else
            throw XCTSkip("macOS guests need Apple silicon")
        #endif
    }

    func testProgress() {
        let creator = VirtualizationFrameworkVMCreator()

        creator.setProgress(12.5)

        XCTAssertEqual(12.5, creator.getProgress())
        XCTAssertFalse(creator.isComplete())
        XCTAssertNil(creator.getError())
    }

    private func makeVM(os: String, subtype: String) -> VirtualMachine {
        let vm = VirtualMachineFactory.makeVirtualMachine(os: os, subtype: subtype, architecture: QemuConstants.ARCH_ARM64, type: MacMulatorConstants.APPLE_VM)
        vm.path = root.appendingPathComponent("New VM." + MacMulatorConstants.VM_EXTENSION).path
        return vm
    }

    private func create(_ vm: VirtualMachine, installMedia: String) throws -> VirtualizationFrameworkVMCreator {
        let creator = VirtualizationFrameworkVMCreator()
        try creator.createVM(vm: vm, installMedia: installMedia)
        let complete = expectation(for: NSPredicate { _, _ in creator.isComplete() }, evaluatedWith: nil)
        wait(for: [complete], timeout: 60)
        return creator
    }
}
