//
//  VMFilesTest.swift
//  MacMulatorTests
//

@testable import MacMulator
import XCTest

class VMFilesTest: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("VMFilesTest-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    func testUEFIOfArmVMsHasFirmwareAndVariables() throws {
        let vm = makeVM(architecture: QemuConstants.ARCH_ARM64)

        QemuUtils.populateUEFIConfig(virtualMachine: vm)
        QemuUtils.populateUEFIConfig(virtualMachine: vm)

        XCTAssertEqual([QemuConstants.MEDIATYPE_EFI, QemuConstants.MEDIATYPE_EFI_VARS], vm.drives.map(\.mediaType))
        XCTAssertEqual(try resource("EFI_ARM.fd"), FileManager.default.contents(atPath: vm.path + "/efi-0.fd"))
        XCTAssertEqual(try resource("EFI_VARS_ARM.fd"), FileManager.default.contents(atPath: vm.path + "/efi-vars-0.fd"))
        XCTAssertEqual(2, VirtualMachine.readFromPlist(vm.path, MacMulatorConstants.INFO_PLIST)?.drives.count)
    }

    func testUEFIOfIntelVMsHasNoSeparateVariables() throws {
        let vm = makeVM(architecture: QemuConstants.ARCH_X64)

        QemuUtils.populateUEFIConfig(virtualMachine: vm)

        XCTAssertEqual([QemuConstants.MEDIATYPE_EFI], vm.drives.map(\.mediaType))
        XCTAssertEqual(try resource("EFI_x64.fd"), FileManager.default.contents(atPath: vm.path + "/efi-0.fd"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: vm.path + "/efi-vars-0.fd"))
    }

    func testUEFIKeepsTheSavedVariables() throws {
        let vm = makeVM(architecture: QemuConstants.ARCH_ARM64)
        let savedVariables = Data("boot order".utf8)
        try savedVariables.write(to: URL(fileURLWithPath: vm.path + "/efi-vars-0.fd"))

        QemuUtils.populateUEFIConfig(virtualMachine: vm)

        XCTAssertEqual(savedVariables, FileManager.default.contents(atPath: vm.path + "/efi-vars-0.fd"))
    }

    func testRemoveUEFI() throws {
        let vm = makeVM(architecture: QemuConstants.ARCH_ARM64)
        vm.addVirtualDrive(VirtualDrive(path: vm.path + "/disk-0.qvd", name: "disk-0", format: QemuConstants.FORMAT_QCOW2, mediaType: QemuConstants.MEDIATYPE_DISK, size: 10))
        QemuUtils.populateUEFIConfig(virtualMachine: vm)

        QemuUtils.removeUEFIConfig(virtualMachine: vm)

        XCTAssertEqual(["disk-0"], vm.drives.map(\.name))
        XCTAssertFalse(FileManager.default.fileExists(atPath: vm.path + "/efi-0.fd"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: vm.path + "/efi-vars-0.fd"))
        XCTAssertEqual(["disk-0"], VirtualMachine.readFromPlist(vm.path, MacMulatorConstants.INFO_PLIST)?.drives.map(\.name))
    }

    func testSecureBootUEFI() throws {
        let vm = makeVM(architecture: QemuConstants.ARCH_ARM64)

        QemuUtils.populateUEFISecureConfig(virtualMachine: vm)
        QemuUtils.populateUEFISecureConfig(virtualMachine: vm)

        XCTAssertEqual([QemuConstants.MEDIATYPE_EFI_SECURE, QemuConstants.MEDIATYPE_EFI_SECURE_VARS], vm.drives.map(\.mediaType))
        XCTAssertEqual(try resource("SECURE_EFI_ARM.fd"), FileManager.default.contents(atPath: vm.path + "/efi-secure-0.fd"))
        XCTAssertEqual(try resource("SECURE_EFI_VARS_ARM.fd"), FileManager.default.contents(atPath: vm.path + "/efi-secure-vars-0.fd"))

        QemuUtils.removeUEFISecureConfig(virtualMachine: vm)

        XCTAssertEqual([], vm.drives.map(\.mediaType))
        XCTAssertFalse(FileManager.default.fileExists(atPath: vm.path + "/efi-secure-0.fd"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: vm.path + "/efi-secure-vars-0.fd"))
    }

    func testSecureBootUEFIOfIntelVMs() throws {
        let vm = makeVM(architecture: QemuConstants.ARCH_X64)

        QemuUtils.populateUEFISecureConfig(virtualMachine: vm)

        XCTAssertEqual([QemuConstants.MEDIATYPE_EFI_SECURE], vm.drives.map(\.mediaType))
        XCTAssertEqual(try resource("SECURE_EFI_x64.fd"), FileManager.default.contents(atPath: vm.path + "/efi-secure-0.fd"))
    }

    func testWindows11GetsATPMAndTheDriversDisc() throws {
        let vm = makeVM(os: QemuConstants.OS_WIN, subtype: QemuConstants.SUB_WINDOWS_11, architecture: QemuConstants.ARCH_X64)

        QemuUtils.createAuxiliaryDriveFilesOnDisk(vm)

        var isDirectory: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: vm.path + "/tpm", isDirectory: &isDirectory) && isDirectory.boolValue)
        XCTAssertEqual([QemuConstants.MEDIATYPE_USB_CDROM], vm.drives.map(\.mediaType))
        let drivers = try XCTUnwrap(vm.drives.first)
        XCTAssertEqual(vm.path + "/usb-cdrom-windows-drivers-0.iso", drivers.path)
        XCTAssertGreaterThan(try XCTUnwrap(FileManager.default.attributesOfItem(atPath: drivers.path)[.size] as? Int), 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: vm.path + "/__MACOSX"))
    }

    func testLinuxGetsNoAuxiliaryDrives() throws {
        let vm = makeVM(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_ARM64)

        QemuUtils.createAuxiliaryDriveFilesOnDisk(vm)

        XCTAssertEqual([], vm.drives.map(\.mediaType))
        XCTAssertEqual([], try FileManager.default.contentsOfDirectory(atPath: vm.path))
    }

    func testIntelMacGuestsGetOpenCore() throws {
        let vm = makeVM(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_MONTEREY, architecture: QemuConstants.ARCH_X64)

        QemuUtils.createAuxiliaryDriveFilesOnDisk(vm)

        XCTAssertEqual(QemuUtils.requiresOpenCore(vm) ? [QemuConstants.MEDIATYPE_OPENCORE] : [], vm.drives.map(\.mediaType))
        XCTAssertFalse(QemuUtils.requiresOpenCore(makeVM(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_MONTEREY, architecture: QemuConstants.ARCH_ARM64)))
        XCTAssertFalse(QemuUtils.requiresOpenCore(makeVM(os: QemuConstants.OS_WIN, subtype: QemuConstants.SUB_WINDOWS_11, architecture: QemuConstants.ARCH_X64)))
    }

    func testDeleteAuxiliaryFilesOfArmVMs() throws {
        let vm = makeVM(architecture: QemuConstants.ARCH_ARM64)
        QemuUtils.populateUEFIConfig(virtualMachine: vm)
        vm.addVirtualDrive(VirtualDrive(path: vm.path + "/nvram-0", name: "nvram-0", format: QemuConstants.FORMAT_RAW, mediaType: QemuConstants.MEDIATYPE_NVRAM, size: 0))
        try Data().write(to: URL(fileURLWithPath: vm.path + "/nvram-0"))

        QemuUtils.deleteAuxiliaryDriveFilesOnDisk(vm)

        XCTAssertEqual([QemuConstants.MEDIATYPE_EFI_VARS], vm.drives.map(\.mediaType))
        XCTAssertFalse(FileManager.default.fileExists(atPath: vm.path + "/efi-0.fd"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: vm.path + "/nvram-0"))
    }

    func testRemoveOpenCore() throws {
        let vm = makeVM(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_MONTEREY, architecture: QemuConstants.ARCH_X64)
        try Data().write(to: URL(fileURLWithPath: vm.path + "/opencore-0.img"))

        QemuUtils.removeOpenCoreConfig(virtualMachine: vm)

        XCTAssertFalse(FileManager.default.fileExists(atPath: vm.path + "/opencore-0.img"))
    }

    func testExportToParallels() throws {
        try XCTSkipUnless(Utils.hostArchitecture() == QemuConstants.HOST_ARM64, "macOS Apple VMs need an Apple silicon Mac")
        let vm = makeVM(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_VENTURA, architecture: QemuConstants.ARCH_ARM64)
        vm.type = MacMulatorConstants.APPLE_VM
        vm.displayName = "My Ventura"
        let files = [
            VirtualizationFrameworkSupport.AUXILIARY_STORAGE_NAME + "-0": VMImportExportHelper.PARALLELS_AUXILIARY_STORAGE_NAME,
            "disk-0.qvd": VMImportExportHelper.PARALLELS_DISK_NAME,
            VirtualizationFrameworkSupport.HARDWARE_MODEL_NAME + "-0": VMImportExportHelper.PARALLELS_HARDWARE_MODEL_NAME,
            VirtualizationFrameworkSupport.MACHINE_IDENTIFIER_NAME + "-0": VMImportExportHelper.PARALLELS_MACHINE_IDENTIFIER_NAME,
        ]
        for name in files.keys {
            try Data(name.utf8).write(to: URL(fileURLWithPath: vm.path + "/" + name))
        }
        let destination = root.appendingPathComponent("Export")
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)

        try VMImportExportHelper.exportVmToParallels(vm: vm, destinationPath: destination.path)

        let package = destination.path + "/My Ventura." + VMImportExportHelper.PARALLELS_EXTENSION
        for (source, target) in files {
            XCTAssertEqual(Data(source.utf8), FileManager.default.contents(atPath: package + "/" + target), target)
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: package + "/id.txt"))
        XCTAssertThrowsError(try VMImportExportHelper.exportVmToParallels(vm: vm, destinationPath: destination.path))
    }

    func testExportToParallelsFailsWithoutTheVMFiles() throws {
        try XCTSkipUnless(Utils.hostArchitecture() == QemuConstants.HOST_ARM64, "macOS Apple VMs need an Apple silicon Mac")
        let vm = makeVM(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_VENTURA, architecture: QemuConstants.ARCH_ARM64)
        vm.type = MacMulatorConstants.APPLE_VM

        XCTAssertThrowsError(try VMImportExportHelper.exportVmToParallels(vm: vm, destinationPath: root.path))
    }

    private func makeVM(os: String = QemuConstants.OS_LINUX, subtype: String = QemuConstants.SUB_DEBIAN, architecture: String) -> VirtualMachine {
        let vm = VirtualMachineFactory.makeVirtualMachine(os: os, subtype: subtype, architecture: architecture)
        vm.path = root.appendingPathComponent(UUID().uuidString).path
        try? FileManager.default.createDirectory(atPath: vm.path, withIntermediateDirectories: true)
        return vm
    }

    private func resource(_ name: String) throws -> Data {
        try Data(contentsOf: URL(fileURLWithPath: XCTUnwrap(Bundle.main.path(forResource: name, ofType: nil))))
    }
}
