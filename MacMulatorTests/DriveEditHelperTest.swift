//
//  DriveEditHelperTest.swift
//  MacMulatorTests
//

@testable import MacMulator
import XCTest

final class DriveEditHelperTest: XCTestCase {
    private var savedUseBundledQemu = false
    private var savedQemuPath = ""
    private var qemuFolder: URL!

    override func setUpWithError() throws {
        savedUseBundledQemu = WorkspaceState.shared.useBundledQemu
        savedQemuPath = WorkspaceState.shared.qemuPath
        qemuFolder = FileManager.default.temporaryDirectory.appendingPathComponent("DriveEditHelperTest-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: qemuFolder, withIntermediateDirectories: true)
        WorkspaceState.shared.useBundledQemu = false
        WorkspaceState.shared.qemuPath = qemuFolder.path
    }

    override func tearDownWithError() throws {
        WorkspaceState.shared.useBundledQemu = savedUseBundledQemu
        WorkspaceState.shared.qemuPath = savedQemuPath
        try? FileManager.default.removeItem(at: qemuFolder)
    }

    func testImageAlreadyLoadedIsNotAddedAgain() {
        let vm = qemuVM(architecture: QemuConstants.ARCH_X64)
        vm.addVirtualDrive(VirtualDrive(path: "/images/install.iso", name: "cdrom-0", format: QemuConstants.FORMAT_RAW, mediaType: QemuConstants.MEDIATYPE_CDROM, size: 0))

        XCTAssertNil(DriveEditHelper.drive(forImageAt: "/images/install.iso", in: vm))
    }

    func testOpenedImageMediaTypeDependsOnExtensionAndVM() {
        let x64Linux = qemuVM(architecture: QemuConstants.ARCH_X64)
        let arm64Linux = qemuVM(architecture: QemuConstants.ARCH_ARM64)
        let x64Mac = qemuVM(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_BIG_SUR, architecture: QemuConstants.ARCH_X64)
        let apple = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, type: MacMulatorConstants.APPLE_VM)

        assertDrive("/d/disk.qcow2", x64Linux, QemuConstants.MEDIATYPE_DISK, QemuConstants.FORMAT_UNKNOWN)
        assertDrive("/d/disk." + MacMulatorConstants.DISK_EXTENSION, x64Linux, QemuConstants.MEDIATYPE_DISK, QemuConstants.FORMAT_UNKNOWN)
        assertDrive("/d/vars." + MacMulatorConstants.EFI_EXTENSION, x64Linux, QemuConstants.MEDIATYPE_EFI, QemuConstants.FORMAT_RAW)
        assertDrive("/d/restore." + MacMulatorConstants.IPSW_EXTENSION, apple, QemuConstants.MEDIATYPE_IPSW, QemuConstants.FORMAT_RAW)
        assertDrive("/d/install.iso", apple, QemuConstants.MEDIATYPE_USB, QemuConstants.FORMAT_RAW)
        assertDrive("/d/install.iso", arm64Linux, QemuConstants.MEDIATYPE_USB_CDROM, QemuConstants.FORMAT_RAW)
        assertDrive("/d/install.iso", x64Mac, QemuConstants.MEDIATYPE_USB, QemuConstants.FORMAT_RAW)
        assertDrive("/d/install.iso", x64Linux, QemuConstants.MEDIATYPE_CDROM, QemuConstants.FORMAT_RAW)
    }

    func testLiveAttachedImageIsAlwaysAUSBDrive() throws {
        let qemu = qemuVM(architecture: QemuConstants.ARCH_X64)
        let iso = try XCTUnwrap(DriveEditHelper.usbDrive(forImageAt: "/i/setup.ISO", in: qemu))
        XCTAssertEqual(QemuConstants.MEDIATYPE_USB_CDROM, iso.mediaType)
        XCTAssertEqual(QemuConstants.FORMAT_RAW, iso.format)
        XCTAssertEqual(QemuConstants.MEDIATYPE_USB, DriveEditHelper.usbDrive(forImageAt: "/i/stick.img", in: qemu)?.mediaType)
        XCTAssertEqual(QemuConstants.MEDIATYPE_USB, DriveEditHelper.usbDrive(forImageAt: "/i/setup.iso", in: appleVM())?.mediaType)

        qemu.drives.append(iso)
        XCTAssertNil(DriveEditHelper.usbDrive(forImageAt: "/i/setup.ISO", in: qemu))
    }

    func testOpenedImageGetsTheNextFreeName() throws {
        let vm = qemuVM(architecture: QemuConstants.ARCH_X64)
        vm.addVirtualDrive(VirtualDrive(path: "/images/first.iso", name: "cdrom-0", format: QemuConstants.FORMAT_RAW, mediaType: QemuConstants.MEDIATYPE_CDROM, size: 0))

        let drive = try XCTUnwrap(DriveEditHelper.drive(forImageAt: "/images/second.iso", in: vm))

        XCTAssertEqual("cdrom-1", drive.name)
        XCTAssertEqual("/images/second.iso", drive.path)
    }

    func testImportPlanForQemuVM() throws {
        let vm = qemuVM(architecture: QemuConstants.ARCH_ARM64)

        XCTAssertEqual(.importAs(QemuConstants.FORMAT_RAW), DriveEditHelper.importPlan(for: details(QemuConstants.FORMAT_RAW), into: vm))
        XCTAssertEqual(.importAs(QemuConstants.FORMAT_QCOW2), DriveEditHelper.importPlan(for: details(QemuConstants.FORMAT_QCOW2), into: vm))
        XCTAssertEqual(.unsupported, DriveEditHelper.importPlan(for: details("vmdk"), into: vm))
        XCTAssertEqual(.unsupported, DriveEditHelper.importPlan(for: details(QemuConstants.FORMAT_QCOW2, backingFile: true), into: vm))

        try installQemuImg()

        XCTAssertEqual(.askToConvertToQcow2, DriveEditHelper.importPlan(for: details(QemuConstants.FORMAT_RAW), into: vm))
        XCTAssertEqual(.importAs(QemuConstants.FORMAT_QCOW2), DriveEditHelper.importPlan(for: details("vmdk"), into: vm))
        XCTAssertEqual(.importAs(QemuConstants.FORMAT_QCOW2), DriveEditHelper.importPlan(for: details(QemuConstants.FORMAT_QCOW2, backingFile: true), into: vm))
        XCTAssertEqual(.unsupported, DriveEditHelper.importPlan(for: details(QemuConstants.FORMAT_ASIF), into: vm))
        // A drive saved by MacMulator is imported as it is
        XCTAssertEqual(.importAs(QemuConstants.FORMAT_RAW), DriveEditHelper.importPlan(for: details(QemuConstants.FORMAT_RAW, metadata: true), into: vm))
    }

    func testImportPlanForAppleVM() throws {
        let vm = appleVM()

        XCTAssertEqual(.unsupported, DriveEditHelper.importPlan(for: details(QemuConstants.FORMAT_QCOW2), into: vm))
        if Utils.isAsifSupported(vm) {
            XCTAssertEqual(.askToConvertToAsif, DriveEditHelper.importPlan(for: details(QemuConstants.FORMAT_RAW), into: vm))
            XCTAssertEqual(.importAs(QemuConstants.FORMAT_ASIF), DriveEditHelper.importPlan(for: details(QemuConstants.FORMAT_ASIF), into: vm))
            XCTAssertEqual(.importAs(QemuConstants.FORMAT_ASIF), DriveEditHelper.importPlan(for: details(QemuConstants.FORMAT_ASIF, metadata: true), into: vm))
        } else {
            XCTAssertEqual(.importAs(QemuConstants.FORMAT_RAW), DriveEditHelper.importPlan(for: details(QemuConstants.FORMAT_RAW), into: vm))
        }

        try installQemuImg()

        let qcow2Plan = DriveEditHelper.importPlan(for: details(QemuConstants.FORMAT_QCOW2), into: vm)
        XCTAssertEqual(Utils.isAsifSupported(vm) ? .askToConvertToAsif : .importAs(QemuConstants.FORMAT_RAW), qcow2Plan)
        XCTAssertEqual(.importAs(QemuConstants.FORMAT_RAW), DriveEditHelper.importPlan(for: details(QemuConstants.FORMAT_RAW, metadata: true), into: vm))
    }

    func testImportNotSupportedMessages() {
        let vm = qemuVM(architecture: QemuConstants.ARCH_ARM64)

        XCTAssertEqual(String(format: NSLocalizedString("EditVMViewControllerHardware.importDriveLinkedClone", comment: ""), "a.img"),
                       DriveEditHelper.importNotSupportedMessage("a.img", details(QemuConstants.FORMAT_ASIF, backingFile: true), vm))
        XCTAssertEqual(String(format: NSLocalizedString("EditVMViewControllerHardware.importDriveAsifNotSupported", comment: ""), "a.img"),
                       DriveEditHelper.importNotSupportedMessage("a.img", details(QemuConstants.FORMAT_ASIF), vm))
        XCTAssertEqual(String(format: NSLocalizedString("EditVMViewControllerHardware.importDriveBackingRequiresQemuImg", comment: ""), "a.img"),
                       DriveEditHelper.importNotSupportedMessage("a.img", details(QemuConstants.FORMAT_QCOW2, backingFile: true), vm))
        XCTAssertEqual(String(format: NSLocalizedString("EditVMViewControllerHardware.importDriveRequiresQemuImg", comment: ""), "a.img", "VMDK", "RAW, QCOW2"),
                       DriveEditHelper.importNotSupportedMessage("a.img", details("vmdk"), vm))
    }

    func testImportedDriveTakesSizeNameAndBootFlag() {
        let vm = qemuVM(architecture: QemuConstants.ARCH_ARM64)
        vm.path = "/vms/Test.qvm"
        let mediaType = Utils.getMediaTypeForSubType(vm.os, vm.subtype)

        let drive = DriveEditHelper.importedDrive(DiskImageDetails(format: QemuConstants.FORMAT_RAW, virtualSize: 3 * (1 << 30) + 1, hasBackingFile: false), targetFormat: QemuConstants.FORMAT_QCOW2, into: vm)

        XCTAssertEqual(mediaType + "-0", drive.name)
        XCTAssertEqual("/vms/Test.qvm/" + mediaType + "-0." + MacMulatorConstants.DISK_EXTENSION, drive.path)
        XCTAssertEqual(QemuConstants.FORMAT_QCOW2, drive.format)
        XCTAssertEqual(4, drive.size)
        XCTAssertFalse(drive.isBlank())
        XCTAssertTrue(drive.isBootDrive)
    }

    func testImportedDriveKeepsSavedMediaTypeAndExistingBootDrive() {
        let boot = VirtualDrive(path: "/vms/disk-0.qvd", name: "disk-0", format: QemuConstants.FORMAT_QCOW2, mediaType: QemuConstants.MEDIATYPE_DISK, size: 1)
        boot.isBootDrive = true
        let vm = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, drives: [boot])
        let saved = VirtualDrive(path: "", name: "nvme-3", format: QemuConstants.FORMAT_RAW, mediaType: QemuConstants.MEDIATYPE_NVME, size: 1)

        let drive = DriveEditHelper.importedDrive(DiskImageDetails(format: QemuConstants.FORMAT_RAW, virtualSize: 1 << 30, hasBackingFile: false, metadata: saved), targetFormat: QemuConstants.FORMAT_RAW, into: vm)

        XCTAssertEqual(QemuConstants.MEDIATYPE_NVME, drive.mediaType)
        XCTAssertEqual("nvme-0", drive.name)
        XCTAssertEqual(1, drive.size)
        XCTAssertFalse(drive.isBootDrive)
    }

    func testOnlyDisksDeleteTheirImageFile() {
        for mediaType in [QemuConstants.MEDIATYPE_DISK, QemuConstants.MEDIATYPE_NVME, QemuConstants.MEDIATYPE_EFI] {
            XCTAssertTrue(DriveEditHelper.deletesImageFile(VirtualMachineFactory.makeDrive(name: "x", mediaType: mediaType)), mediaType)
        }
        for mediaType in [QemuConstants.MEDIATYPE_CDROM, QemuConstants.MEDIATYPE_USB, QemuConstants.MEDIATYPE_USB_CDROM, QemuConstants.MEDIATYPE_IPSW] {
            XCTAssertFalse(DriveEditHelper.deletesImageFile(VirtualMachineFactory.makeDrive(name: "x", mediaType: mediaType)), mediaType)
        }
    }

    func testDriveButtonsOfStoppedQemuVM() {
        let states = DriveEditHelper.driveButtonStates(qemuVM(architecture: QemuConstants.ARCH_ARM64), vmLocked: false, usbHotPlugAvailable: false)

        assertState(states.openImage, true, "openImageTooltip")
        assertState(states.createNewDisk, true, "createNewDiskTooltip")
        assertState(states.importDrive, true, "importDriveTooltip")
    }

    func testDriveButtonsOfTemplate() {
        let vm = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, type: MacMulatorConstants.QEMU_TEMPLATE_VM)

        let states = DriveEditHelper.driveButtonStates(vm, vmLocked: true, usbHotPlugAvailable: true)

        assertState(states.openImage, false, "drivesTemplateTooltip")
        assertState(states.createNewDisk, false, "drivesTemplateTooltip")
        assertState(states.importDrive, false, "drivesTemplateTooltip")
    }

    func testDriveButtonsOfRunningVM() {
        let vm = qemuVM(architecture: QemuConstants.ARCH_ARM64)

        let withHotPlug = DriveEditHelper.driveButtonStates(vm, vmLocked: true, usbHotPlugAvailable: true)
        assertState(withHotPlug.openImage, true, "openImageVMRunningTooltip")
        assertState(withHotPlug.createNewDisk, false, "drivesVMRunningTooltip")
        assertState(withHotPlug.importDrive, false, "drivesVMRunningTooltip")

        let withoutHotPlug = DriveEditHelper.driveButtonStates(vm, vmLocked: true, usbHotPlugAvailable: false)
        assertState(withoutHotPlug.openImage, false, "drivesVMRunningTooltip")
    }

    func testDriveButtonsOfAppleVMs() {
        let emptyLinux = appleVM()
        let states = DriveEditHelper.driveButtonStates(emptyLinux, vmLocked: false, usbHotPlugAvailable: false)
        assertState(states.createNewDisk, true, "createNewDiskTooltip")
        assertState(states.importDrive, true, "importDriveTooltip")

        let linux = appleVM(drives: [disk()])
        let linuxStates = DriveEditHelper.driveButtonStates(linux, vmLocked: false, usbHotPlugAvailable: false)
        assertState(linuxStates.createNewDisk, false, "drivesOneDriveTooltip")
        assertState(linuxStates.importDrive, false, "drivesOneDriveTooltip")

        let macOS = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_SONOMA, type: MacMulatorConstants.APPLE_VM, drives: [
            VirtualDrive(path: "/d/restore.ipsw", name: "ipsw-0", format: QemuConstants.FORMAT_RAW, mediaType: QemuConstants.MEDIATYPE_IPSW, size: 0),
        ])
        let macStates = DriveEditHelper.driveButtonStates(macOS, vmLocked: false, usbHotPlugAvailable: false)
        assertState(macStates.openImage, false, "openImageIPSWTooltip")
        assertState(macStates.importDrive, false, "importDriveMacOSTooltip")
    }

    private func assertDrive(_ path: String, _ vm: VirtualMachine, _ mediaType: String, _ format: String, line: UInt = #line) {
        let drive = DriveEditHelper.drive(forImageAt: path, in: vm)
        XCTAssertEqual(mediaType, drive?.mediaType, line: line)
        XCTAssertEqual(format, drive?.format, line: line)
        XCTAssertEqual(mediaType + "-0", drive?.name, line: line)
    }

    private func assertState(_ state: (enabled: Bool, tooltip: String), _ enabled: Bool, _ tooltip: String, line: UInt = #line) {
        XCTAssertEqual(enabled, state.enabled, line: line)
        XCTAssertEqual(tooltip, state.tooltip, line: line)
    }

    private func installQemuImg() throws {
        let path = qemuFolder.appendingPathComponent(QemuConstants.QEMU_IMG).path
        XCTAssertTrue(FileManager.default.createFile(atPath: path, contents: Data("#!/bin/sh\n".utf8), attributes: [.posixPermissions: 0o755]))
    }

    private func details(_ format: String, backingFile: Bool = false, metadata: Bool = false) -> DiskImageDetails {
        DiskImageDetails(format: format, virtualSize: 1 << 30, hasBackingFile: backingFile,
                         metadata: metadata ? VirtualDrive(path: "", name: "disk-0", format: format, mediaType: QemuConstants.MEDIATYPE_DISK, size: 1) : nil)
    }

    private func disk() -> VirtualDrive {
        VirtualDrive(path: "/d/disk-0.qvd", name: "disk-0", format: QemuConstants.FORMAT_RAW, mediaType: QemuConstants.MEDIATYPE_DISK, size: 1)
    }

    private func qemuVM(os: String = QemuConstants.OS_LINUX, subtype: String = QemuConstants.SUB_DEBIAN, architecture: String) -> VirtualMachine {
        VirtualMachineFactory.makeVirtualMachine(os: os, subtype: subtype, architecture: architecture)
    }

    private func appleVM(drives: [VirtualDrive] = []) -> VirtualMachine {
        VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, type: MacMulatorConstants.APPLE_VM, drives: drives)
    }
}
