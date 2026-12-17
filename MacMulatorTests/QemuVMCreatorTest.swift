//
//  QemuVMCreatorTest.swift
//  MacMulatorTests
//

@testable import MacMulator
import XCTest

final class QemuVMCreatorTest: XCTestCase {
    private var root: URL!
    private var qemu: FakeQemuImg!
    private var globalQemuPath: String!
    private var globalUseBundledQemu = true

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("QemuVMCreatorTest " + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        qemu = try FakeQemuImg(in: root)
        globalQemuPath = WorkspaceState.shared.qemuPath
        globalUseBundledQemu = WorkspaceState.shared.useBundledQemu
        WorkspaceState.shared.useBundledQemu = false
        WorkspaceState.shared.qemuPath = qemu.path
    }

    override func tearDownWithError() throws {
        WorkspaceState.shared.qemuPath = globalQemuPath
        WorkspaceState.shared.useBundledQemu = globalUseBundledQemu
        try? FileManager.default.removeItem(at: root)
    }

    func testLinuxPCBootsFromCD() throws {
        let vm = makeVM(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)

        try create(vm, installMedia: "/ISOs/debian.iso")

        let mediaType = Utils.getMediaTypeForSubType(vm.os, vm.subtype)
        XCTAssertEqual([QemuConstants.MEDIATYPE_CDROM, mediaType], vm.drives.map(\.mediaType))
        let cd = vm.drives[0]
        XCTAssertEqual("/ISOs/debian.iso", cd.path)
        XCTAssertEqual(QemuConstants.MEDIATYPE_CDROM + "-0", cd.name)
        XCTAssertTrue(cd.isBootDrive)
        let disk = vm.drives[1]
        XCTAssertEqual(vm.path + "/" + mediaType + "-0.qvd", disk.path)
        XCTAssertEqual(QemuConstants.FORMAT_QCOW2, disk.format)
        XCTAssertEqual(Int32(Utils.getDefaultDiskSizeForSubType(vm.os, vm.subtype)), disk.size)
        XCTAssertFalse(disk.isBootDrive)
        XCTAssertTrue(FileManager.default.fileExists(atPath: disk.path))
        XCTAssertEqual([["create", "-f", "qcow2", "-o", "size=\(disk.size)G", mediaType + "-0.qvd"]], qemu.invocations)
    }

    func testVMIsSaved() throws {
        let vm = makeVM(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)

        try create(vm, installMedia: "/ISOs/debian.iso")

        let saved = try XCTUnwrap(VirtualMachine.readFromPlist(vm.path, MacMulatorConstants.INFO_PLIST))
        XCTAssertEqual(vm.drives.map(\.name), saved.drives.map(\.name))
    }

    func testArmVMBootsFromUSBCD() throws {
        let vm = makeVM(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_ARM64)

        try create(vm, installMedia: "/ISOs/debian-arm64.iso")

        XCTAssertEqual(QemuConstants.MEDIATYPE_USB_CDROM, vm.drives.first?.mediaType)
        XCTAssertEqual(QemuConstants.MEDIATYPE_USB_CDROM + "-0", vm.drives.first?.name)
        XCTAssertEqual(true, vm.drives.first?.isBootDrive)
    }

    func testIntelMacBootsFromUSB() throws {
        let vm = makeVM(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_CATALINA, architecture: QemuConstants.ARCH_X64)

        try create(vm, installMedia: "/Installers/Catalina.img")

        XCTAssertEqual(QemuConstants.MEDIATYPE_USB, vm.drives.first?.mediaType)
        XCTAssertEqual("/Installers/Catalina.img", vm.drives.first?.path)
        XCTAssertEqual(true, vm.drives.first?.isBootDrive)
    }

    func testWithoutInstallMediaOnlyTheDiskIsCreated() throws {
        let vm = makeVM(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)

        try create(vm, installMedia: "")

        XCTAssertEqual([Utils.getMediaTypeForSubType(vm.os, vm.subtype)], vm.drives.map(\.mediaType))
        XCTAssertFalse(vm.drives.contains(where: \.isBootDrive))
    }

    func testVHDXImageBecomesTheBootDisk() throws {
        let vhdx = root.appendingPathComponent("Windows.VHDX")
        try Data("vhdxfile".utf8).write(to: vhdx)
        try qemu.setInfo("image: disk-0.qvd\nfile format: raw\nvirtual size: 64 GiB (68719476736 bytes)\n")
        let vm = makeVM(os: QemuConstants.OS_WIN, subtype: QemuConstants.SUB_WINDOWS_11, architecture: QemuConstants.ARCH_ARM64)

        try create(vm, installMedia: vhdx.path)

        let disk = try XCTUnwrap(vm.drives.first)
        XCTAssertEqual(QemuConstants.MEDIATYPE_NVME, disk.mediaType)
        XCTAssertEqual(QemuConstants.FORMAT_RAW, disk.format)
        XCTAssertTrue(disk.isBootDrive)
        XCTAssertEqual(64, disk.size)
        // The only other drive is the one of the Windows drivers
        XCTAssertEqual([QemuConstants.MEDIATYPE_USB_CDROM + "-windows-drivers-0"], vm.drives.dropFirst().map(\.name))
        XCTAssertEqual(["convert", "-p", "-f", "vhdx", "-O", "raw", vhdx.path, disk.path], qemu.invocations.first)
        XCTAssertEqual("vhdxfile", try String(contentsOfFile: disk.path, encoding: .utf8))
    }

    func testCreatorDoesNotWriteIntoAnExistingVM() throws {
        let vm = makeVM(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        try FileManager.default.createDirectory(atPath: vm.path, withIntermediateDirectories: true)
        let plist = vm.path + "/" + MacMulatorConstants.INFO_PLIST
        try Data("existing VM".utf8).write(to: URL(fileURLWithPath: plist))
        let creator = QemuVMCreator()

        XCTAssertThrowsError(try creator.createVM(vm: vm, installMedia: "/ISOs/debian.iso"))

        XCTAssertTrue(creator.isComplete())
        XCTAssertEqual(Data("existing VM".utf8), FileManager.default.contents(atPath: plist))
        XCTAssertEqual([MacMulatorConstants.INFO_PLIST], try FileManager.default.contentsOfDirectory(atPath: vm.path))
        XCTAssertTrue(qemu.invocations.isEmpty)
    }

    func testCreatorReportsProgress() {
        let creator = QemuVMCreator()

        creator.setProgress(42)

        XCTAssertEqual(42, creator.getProgress())
        XCTAssertNil(creator.getError())
        XCTAssertFalse(creator.isComplete())
    }

    private func makeVM(os: String, subtype: String, architecture: String) -> VirtualMachine {
        let vm = VirtualMachineFactory.makeVirtualMachine(os: os, subtype: subtype, architecture: architecture)
        vm.path = root.appendingPathComponent("New VM." + MacMulatorConstants.VM_EXTENSION).path
        return vm
    }

    private func create(_ vm: VirtualMachine, installMedia: String) throws {
        let creator = QemuVMCreator()
        try creator.createVM(vm: vm, installMedia: installMedia)
        let complete = expectation(for: NSPredicate { _, _ in creator.isComplete() }, evaluatedWith: nil)
        wait(for: [complete], timeout: 30)
    }
}
