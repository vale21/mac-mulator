//
//  UtilsTest.swift
//  MacMulatorTests
//
//  Created by Vale on 10/08/21.
//

@testable import MacMulator
import Virtualization
import XCTest

class UtilsTest: XCTestCase {
    var vm: VirtualMachine?

    override func setUpWithError() throws {
        vm = VirtualMachineFactory.makeVirtualMachine()
    }

    override func tearDownWithError() throws {
        vm = nil
    }

    func testFirstElementWithNoEfi() throws {
        let drive = VirtualMachineFactory.makeDrive(name: "disk-0", mediaType: QemuConstants.MEDIATYPE_DISK)
        vm?.drives.append(drive)

        XCTAssertEqual(1, Utils.computeDrivesTableSize(vm))
        XCTAssertEqual(0, Utils.computeDrivesTableIndex(vm, 0))
    }

    func testIntermediateElementWithNoEfi() throws {
        let drive1 = VirtualMachineFactory.makeDrive(name: "disk-0", mediaType: QemuConstants.MEDIATYPE_DISK)
        vm?.drives.append(drive1)
        let drive2 = VirtualMachineFactory.makeDrive(name: "disk-1", mediaType: QemuConstants.MEDIATYPE_DISK)
        vm?.drives.append(drive2)
        let drive3 = VirtualMachineFactory.makeDrive(name: "disk-2", mediaType: QemuConstants.MEDIATYPE_DISK)
        vm?.drives.append(drive3)

        XCTAssertEqual(3, Utils.computeDrivesTableSize(vm))
        XCTAssertEqual(1, Utils.computeDrivesTableIndex(vm, 1))
    }

    func testLastElementWithNoEfi() throws {
        let drive1 = VirtualMachineFactory.makeDrive(name: "disk-0", mediaType: QemuConstants.MEDIATYPE_DISK)
        vm?.drives.append(drive1)
        let drive2 = VirtualMachineFactory.makeDrive(name: "disk-1", mediaType: QemuConstants.MEDIATYPE_DISK)
        vm?.drives.append(drive2)
        let drive3 = VirtualMachineFactory.makeDrive(name: "disk-2", mediaType: QemuConstants.MEDIATYPE_DISK)
        vm?.drives.append(drive3)

        XCTAssertEqual(3, Utils.computeDrivesTableSize(vm))
        XCTAssertEqual(2, Utils.computeDrivesTableIndex(vm, 2))
    }

    func testFirstElementWithEfiAtTheBeginning() throws {
        let drive1 = VirtualMachineFactory.makeDrive(name: "efi-0", mediaType: QemuConstants.MEDIATYPE_EFI)
        vm?.drives.append(drive1)
        let drive2 = VirtualMachineFactory.makeDrive(name: "disk-1", mediaType: QemuConstants.MEDIATYPE_DISK)
        vm?.drives.append(drive2)

        XCTAssertEqual(1, Utils.computeDrivesTableSize(vm))
        XCTAssertEqual(1, Utils.computeDrivesTableIndex(vm, 0))
    }

    func testIntermediateElementWithEfiAtTheBeginning() throws {
        let drive1 = VirtualMachineFactory.makeDrive(name: "efi-0", mediaType: QemuConstants.MEDIATYPE_EFI)
        vm?.drives.append(drive1)
        let drive2 = VirtualMachineFactory.makeDrive(name: "disk-1", mediaType: QemuConstants.MEDIATYPE_DISK)
        vm?.drives.append(drive2)
        let drive3 = VirtualMachineFactory.makeDrive(name: "disk-2", mediaType: QemuConstants.MEDIATYPE_DISK)
        vm?.drives.append(drive3)
        let drive4 = VirtualMachineFactory.makeDrive(name: "disk-3", mediaType: QemuConstants.MEDIATYPE_DISK)
        vm?.drives.append(drive4)

        XCTAssertEqual(3, Utils.computeDrivesTableSize(vm))
        XCTAssertEqual(2, Utils.computeDrivesTableIndex(vm, 1))
    }

    func testLastElementWithEfiAtTheBeginning() throws {
        let drive1 = VirtualMachineFactory.makeDrive(name: "efi-0", mediaType: QemuConstants.MEDIATYPE_EFI)
        vm?.drives.append(drive1)
        let drive2 = VirtualMachineFactory.makeDrive(name: "disk-1", mediaType: QemuConstants.MEDIATYPE_DISK)
        vm?.drives.append(drive2)
        let drive3 = VirtualMachineFactory.makeDrive(name: "disk-2", mediaType: QemuConstants.MEDIATYPE_DISK)
        vm?.drives.append(drive3)

        XCTAssertEqual(2, Utils.computeDrivesTableSize(vm))
        XCTAssertEqual(2, Utils.computeDrivesTableIndex(vm, 1))
    }

    func testFirstElementWithEfiInTheMiddle() throws {
        let drive1 = VirtualMachineFactory.makeDrive(name: "disk-0", mediaType: QemuConstants.MEDIATYPE_DISK)
        vm?.drives.append(drive1)
        let drive2 = VirtualMachineFactory.makeDrive(name: "efi-1", mediaType: QemuConstants.MEDIATYPE_EFI)
        vm?.drives.append(drive2)
        let drive3 = VirtualMachineFactory.makeDrive(name: "disk-2", mediaType: QemuConstants.MEDIATYPE_DISK)
        vm?.drives.append(drive3)

        XCTAssertEqual(2, Utils.computeDrivesTableSize(vm))
        XCTAssertEqual(0, Utils.computeDrivesTableIndex(vm, 0))
    }

    func testIntermediateElementWithEfiInTheMiddle_Before() throws {
        let drive1 = VirtualMachineFactory.makeDrive(name: "disk-0", mediaType: QemuConstants.MEDIATYPE_DISK)
        vm?.drives.append(drive1)
        let drive2 = VirtualMachineFactory.makeDrive(name: "disk-1", mediaType: QemuConstants.MEDIATYPE_DISK)
        vm?.drives.append(drive2)
        let drive3 = VirtualMachineFactory.makeDrive(name: "efi-2", mediaType: QemuConstants.MEDIATYPE_EFI)
        vm?.drives.append(drive3)
        let drive4 = VirtualMachineFactory.makeDrive(name: "disk-3", mediaType: QemuConstants.MEDIATYPE_DISK)
        vm?.drives.append(drive4)

        XCTAssertEqual(3, Utils.computeDrivesTableSize(vm))
        XCTAssertEqual(1, Utils.computeDrivesTableIndex(vm, 1))
    }

    func testIntermediateElementWithEfiInTheMiddle_After() throws {
        let drive1 = VirtualMachineFactory.makeDrive(name: "disk-0", mediaType: QemuConstants.MEDIATYPE_DISK)
        vm?.drives.append(drive1)
        let drive2 = VirtualMachineFactory.makeDrive(name: "efi-1", mediaType: QemuConstants.MEDIATYPE_EFI)
        vm?.drives.append(drive2)
        let drive3 = VirtualMachineFactory.makeDrive(name: "disk-2", mediaType: QemuConstants.MEDIATYPE_DISK)
        vm?.drives.append(drive3)
        let drive4 = VirtualMachineFactory.makeDrive(name: "disk-3", mediaType: QemuConstants.MEDIATYPE_DISK)
        vm?.drives.append(drive4)

        XCTAssertEqual(3, Utils.computeDrivesTableSize(vm))
        XCTAssertEqual(2, Utils.computeDrivesTableIndex(vm, 1))
    }

    func testLastElementWithEfiInTheMiddle() throws {
        let drive1 = VirtualMachineFactory.makeDrive(name: "disk-0", mediaType: QemuConstants.MEDIATYPE_DISK)
        vm?.drives.append(drive1)
        let drive2 = VirtualMachineFactory.makeDrive(name: "efi-1", mediaType: QemuConstants.MEDIATYPE_EFI)
        vm?.drives.append(drive2)
        let drive3 = VirtualMachineFactory.makeDrive(name: "disk-2", mediaType: QemuConstants.MEDIATYPE_DISK)
        vm?.drives.append(drive3)
        XCTAssertEqual(2, Utils.computeDrivesTableIndex(vm, 1))
    }

    func testFirstElementWithEfiAtTheEnd() throws {
        let drive1 = VirtualMachineFactory.makeDrive(name: "disk-0", mediaType: QemuConstants.MEDIATYPE_DISK)
        vm?.drives.append(drive1)
        let drive2 = VirtualMachineFactory.makeDrive(name: "efi-1", mediaType: QemuConstants.MEDIATYPE_EFI)
        vm?.drives.append(drive2)

        XCTAssertEqual(1, Utils.computeDrivesTableSize(vm))
        XCTAssertEqual(0, Utils.computeDrivesTableIndex(vm, 0))
    }

    func testIntermediateElementWithEfiAtTheEnd() throws {
        let drive1 = VirtualMachineFactory.makeDrive(name: "disk-0", mediaType: QemuConstants.MEDIATYPE_DISK)
        vm?.drives.append(drive1)
        let drive2 = VirtualMachineFactory.makeDrive(name: "disk-1", mediaType: QemuConstants.MEDIATYPE_DISK)
        vm?.drives.append(drive2)
        let drive3 = VirtualMachineFactory.makeDrive(name: "disk-2", mediaType: QemuConstants.MEDIATYPE_DISK)
        vm?.drives.append(drive3)
        let drive4 = VirtualMachineFactory.makeDrive(name: "efi-3", mediaType: QemuConstants.MEDIATYPE_EFI)
        vm?.drives.append(drive4)

        XCTAssertEqual(3, Utils.computeDrivesTableSize(vm))
        XCTAssertEqual(1, Utils.computeDrivesTableIndex(vm, 1))
    }

    func testLastElementWithEfiAtTheEnd() throws {
        let drive1 = VirtualMachineFactory.makeDrive(name: "disk-0", mediaType: QemuConstants.MEDIATYPE_DISK)
        vm?.drives.append(drive1)
        let drive2 = VirtualMachineFactory.makeDrive(name: "disk-1", mediaType: QemuConstants.MEDIATYPE_DISK)
        vm?.drives.append(drive2)
        let drive3 = VirtualMachineFactory.makeDrive(name: "efi-2", mediaType: QemuConstants.MEDIATYPE_EFI)
        vm?.drives.append(drive3)

        XCTAssertEqual(2, Utils.computeDrivesTableSize(vm))
        XCTAssertEqual(1, Utils.computeDrivesTableIndex(vm, 1))
    }

    func testElementBeforeMultipleEfis() throws {
        let drive1 = VirtualMachineFactory.makeDrive(name: "disk-0", mediaType: QemuConstants.MEDIATYPE_DISK)
        vm?.drives.append(drive1)
        let drive2 = VirtualMachineFactory.makeDrive(name: "efi-1", mediaType: QemuConstants.MEDIATYPE_EFI)
        vm?.drives.append(drive2)
        let drive3 = VirtualMachineFactory.makeDrive(name: "efi-2", mediaType: QemuConstants.MEDIATYPE_EFI)
        vm?.drives.append(drive3)

        XCTAssertEqual(1, Utils.computeDrivesTableSize(vm))
        XCTAssertEqual(0, Utils.computeDrivesTableIndex(vm, 0))
    }

    func testElementBetweenMultipleEfis() throws {
        let drive1 = VirtualMachineFactory.makeDrive(name: "efi-0", mediaType: QemuConstants.MEDIATYPE_EFI)
        vm?.drives.append(drive1)
        let drive2 = VirtualMachineFactory.makeDrive(name: "disk-1", mediaType: QemuConstants.MEDIATYPE_DISK)
        vm?.drives.append(drive2)
        let drive3 = VirtualMachineFactory.makeDrive(name: "efi-2", mediaType: QemuConstants.MEDIATYPE_EFI)
        vm?.drives.append(drive3)

        XCTAssertEqual(1, Utils.computeDrivesTableSize(vm))
        XCTAssertEqual(1, Utils.computeDrivesTableIndex(vm, 0))
    }

    func testElementAfterMultipleEfis() throws {
        let drive1 = VirtualMachineFactory.makeDrive(name: "efi-0", mediaType: QemuConstants.MEDIATYPE_EFI)
        vm?.drives.append(drive1)
        let drive2 = VirtualMachineFactory.makeDrive(name: "efi-1", mediaType: QemuConstants.MEDIATYPE_EFI)
        vm?.drives.append(drive2)
        let drive3 = VirtualMachineFactory.makeDrive(name: "disk-2", mediaType: QemuConstants.MEDIATYPE_DISK)
        vm?.drives.append(drive3)

        XCTAssertEqual(1, Utils.computeDrivesTableSize(vm))
        XCTAssertEqual(2, Utils.computeDrivesTableIndex(vm, 0))
    }

    func testDriveIndexWithOneDrive() throws {
        let drive1 = VirtualMachineFactory.makeDrive(name: "disk-0", mediaType: QemuConstants.MEDIATYPE_DISK)
        vm?.drives.append(drive1)

        XCTAssertEqual(1, Utils.computeNextDriveIndex(vm, QemuConstants.MEDIATYPE_DISK))
    }

    func testDriveIndexWithManyDrives() throws {
        let drive1 = VirtualMachineFactory.makeDrive(name: "disk-0", mediaType: QemuConstants.MEDIATYPE_DISK)
        vm?.drives.append(drive1)
        let drive2 = VirtualMachineFactory.makeDrive(name: "disk-1", mediaType: QemuConstants.MEDIATYPE_DISK)
        vm?.drives.append(drive2)
        let drive3 = VirtualMachineFactory.makeDrive(name: "disk-2", mediaType: QemuConstants.MEDIATYPE_DISK)
        vm?.drives.append(drive3)

        XCTAssertEqual(3, Utils.computeNextDriveIndex(vm, QemuConstants.MEDIATYPE_DISK))
    }

    func testDriveIndexWithManyDrivesShuffled() throws {
        let drive1 = VirtualMachineFactory.makeDrive(name: "disk-2", mediaType: QemuConstants.MEDIATYPE_DISK)
        vm?.drives.append(drive1)
        let drive2 = VirtualMachineFactory.makeDrive(name: "disk-0", mediaType: QemuConstants.MEDIATYPE_DISK)
        vm?.drives.append(drive2)
        let drive3 = VirtualMachineFactory.makeDrive(name: "disk-1", mediaType: QemuConstants.MEDIATYPE_DISK)
        vm?.drives.append(drive3)

        XCTAssertEqual(3, Utils.computeNextDriveIndex(vm, QemuConstants.MEDIATYPE_DISK))
    }

    func testDriveIndexWithHolesInSequence() throws {
        let drive1 = VirtualMachineFactory.makeDrive(name: "disk-3", mediaType: QemuConstants.MEDIATYPE_DISK)
        vm?.drives.append(drive1)
        let drive2 = VirtualMachineFactory.makeDrive(name: "disk-0", mediaType: QemuConstants.MEDIATYPE_DISK)
        vm?.drives.append(drive2)
        let drive3 = VirtualMachineFactory.makeDrive(name: "disk-5", mediaType: QemuConstants.MEDIATYPE_DISK)
        vm?.drives.append(drive3)

        XCTAssertEqual(6, Utils.computeNextDriveIndex(vm, QemuConstants.MEDIATYPE_DISK))
    }

    func testDriveIndexWithMediaTypeContainingDash() throws {
        let drive1 = VirtualMachineFactory.makeDrive(name: "usb-cdrom-0", mediaType: QemuConstants.MEDIATYPE_USB_CDROM)
        vm?.drives.append(drive1)
        let drive2 = VirtualMachineFactory.makeDrive(name: "usb-cdrom-1", mediaType: QemuConstants.MEDIATYPE_USB_CDROM)
        vm?.drives.append(drive2)

        XCTAssertEqual(2, Utils.computeNextDriveIndex(vm, QemuConstants.MEDIATYPE_USB_CDROM))
    }

    func testDriveIndexWithNameWithoutIndex() throws {
        let drive1 = VirtualMachineFactory.makeDrive(name: QemuConstants.MEDIATYPE_IPSW, mediaType: QemuConstants.MEDIATYPE_IPSW)
        vm?.drives.append(drive1)

        XCTAssertEqual(0, Utils.computeNextDriveIndex(vm, QemuConstants.MEDIATYPE_IPSW))
    }

    func testReadFromMissingPlist() throws {
        XCTAssertNil(VirtualMachine.readFromPlist(NSTemporaryDirectory() + UUID().uuidString, MacMulatorConstants.INFO_PLIST))
    }

    func testDriveIndexWithOneDriveAndOneCD() throws {
        let drive1 = VirtualMachineFactory.makeDrive(name: "disk-0", mediaType: QemuConstants.MEDIATYPE_DISK)
        vm?.drives.append(drive1)
        let drive2 = VirtualMachineFactory.makeDrive(name: "cdrom-0", mediaType: QemuConstants.MEDIATYPE_CDROM)
        vm?.drives.append(drive2)

        XCTAssertEqual(1, Utils.computeNextDriveIndex(vm, QemuConstants.MEDIATYPE_DISK))
    }

    func testDriveIndexWithOneDriveOneCDAndOneEfi() throws {
        let drive1 = VirtualMachineFactory.makeDrive(name: "disk-0", mediaType: QemuConstants.MEDIATYPE_DISK)
        vm?.drives.append(drive1)
        let drive2 = VirtualMachineFactory.makeDrive(name: "cdrom-0", mediaType: QemuConstants.MEDIATYPE_CDROM)
        vm?.drives.append(drive2)
        let drive3 = VirtualMachineFactory.makeDrive(name: "efi-0", mediaType: QemuConstants.MEDIATYPE_EFI)
        vm?.drives.append(drive3)

        XCTAssertEqual(1, Utils.computeNextDriveIndex(vm, QemuConstants.MEDIATYPE_DISK))
    }

    func testDriveIndexWithOneDriveOneCDOneEfiAndOneOpencore() throws {
        let drive1 = VirtualMachineFactory.makeDrive(name: "disk-0", mediaType: QemuConstants.MEDIATYPE_DISK)
        vm?.drives.append(drive1)
        let drive2 = VirtualMachineFactory.makeDrive(name: "cdrom-0", mediaType: QemuConstants.MEDIATYPE_CDROM)
        vm?.drives.append(drive2)
        let drive3 = VirtualMachineFactory.makeDrive(name: "efi-0", mediaType: QemuConstants.MEDIATYPE_EFI)
        vm?.drives.append(drive3)
        let drive4 = VirtualMachineFactory.makeDrive(name: "opencore-0", mediaType: QemuConstants.MEDIATYPE_OPENCORE)
        vm?.drives.append(drive4)

        XCTAssertEqual(1, Utils.computeNextDriveIndex(vm, QemuConstants.MEDIATYPE_DISK))
    }

    func testMainDriveIsTheBootDriveAmongManyDrives() throws {
        let efi = VirtualMachineFactory.makeDrive(name: "efi-0", mediaType: QemuConstants.MEDIATYPE_EFI)
        let cdrom = VirtualMachineFactory.makeDrive(name: "cdrom-0", mediaType: QemuConstants.MEDIATYPE_CDROM)
        let disk = VirtualMachineFactory.makeDrive(name: "disk-0", mediaType: QemuConstants.MEDIATYPE_DISK)
        let bootDisk = VirtualMachineFactory.makeDrive(name: "nvme-0", mediaType: QemuConstants.MEDIATYPE_NVME)
        bootDisk.isBootDrive = true
        cdrom.isBootDrive = true

        XCTAssertTrue(Utils.findMainDrive([efi, cdrom, disk, bootDisk]) === bootDisk)
    }

    func testAppleVMsShareFoldersThroughVirtioFS() throws {
        guard #available(macOS 13.0, *) else { throw XCTSkip("VirtioFS sharing requires macOS 13 or later") }
        let linux = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, type: MacMulatorConstants.APPLE_VM)
        let ventura = VirtualMachineFactory.makeVirtualMachine(subtype: QemuConstants.SUB_MAC_VENTURA, type: MacMulatorConstants.APPLE_VM)
        let monterey = VirtualMachineFactory.makeVirtualMachine(subtype: QemuConstants.SUB_MAC_MONTEREY, type: MacMulatorConstants.APPLE_VM)

        XCTAssertEqual(.virtioFS, Utils.sharedFoldersBackend(linux))
        XCTAssertEqual(.virtioFS, Utils.sharedFoldersBackend(ventura))
        XCTAssertEqual(.none, Utils.sharedFoldersBackend(monterey))
        XCTAssertTrue(Utils.isSharedFoldersSupported(monterey))
        XCTAssertTrue(Utils.isSharedFoldersLiveEditSupported(ventura))
        XCTAssertFalse(Utils.isSharedFoldersLiveEditSupported(monterey))
    }

    func testVirtioFSDirectoryShare() throws {
        guard #available(macOS 13.0, *) else { throw XCTSkip("VirtioFS sharing requires macOS 13 or later") }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("UtilsTest-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let first = root.appendingPathComponent("a/Projects")
        let second = root.appendingPathComponent("b/projects")
        try FileManager.default.createDirectory(at: first, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: second, withIntermediateDirectories: true)
        let vm = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, type: MacMulatorConstants.APPLE_VM)
        vm.sharedFolders = [
            SharedFolder(path: first.path, readOnly: false),
            SharedFolder(path: second.path, readOnly: true),
            SharedFolder(path: root.appendingPathComponent("missing").path, readOnly: false),
            SharedFolder(path: "/", readOnly: true),
        ]

        let directories = VirtualizationFrameworkSupport.createDirectoryShare(vm: vm).directories

        XCTAssertEqual(3, directories.count)
        XCTAssertEqual(first.path, directories["Projects"]?.url.path)
        XCTAssertEqual(false, directories["Projects"]?.isReadOnly)
        XCTAssertEqual(second.path, directories["projects 2"]?.url.path)
        XCTAssertEqual(true, directories["projects 2"]?.isReadOnly)
        XCTAssertEqual("/", directories[FileManager.default.displayName(atPath: "/")]?.url.path)
    }

    func testVirtioFSDirectoryShareIsEmptyForQemuVMs() throws {
        let vm = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN)
        vm.sharedFolders = [SharedFolder(path: FileManager.default.temporaryDirectory.path, readOnly: false)]

        XCTAssertTrue(VirtualizationFrameworkSupport.createDirectoryShare(vm: vm).directories.isEmpty)
    }

    func testMacMulatorToolsInAppleVMs() throws {
        let linux = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, type: MacMulatorConstants.APPLE_VM)
        let mac = VirtualMachineFactory.makeVirtualMachine(subtype: QemuConstants.SUB_MAC_VENTURA, type: MacMulatorConstants.APPLE_VM)

        XCTAssertEqual(Utils.isUSBImageAttachSupported(linux), Utils.isMacMulatorToolsSupported(linux))
        XCTAssertFalse(Utils.isMacMulatorToolsSupported(mac))
        let sequoia = VirtualMachineFactory.makeVirtualMachine(subtype: QemuConstants.SUB_MAC_SEQUOIA, type: MacMulatorConstants.APPLE_VM)
        XCTAssertEqual(Utils.isUSBImageAttachSupported(sequoia), Utils.isMacMulatorToolsSupported(sequoia))
        XCTAssertEqual(MacMulatorConstants.MACMULATOR_TOOLS_MACOS_ARCHIVE, QemuUtils.macMulatorToolsArchive(for: sequoia))
    }

    func testMacMulatorToolsStatus() throws {
        let current = QemuUtils.macMulatorToolsVersion()
        let build = Int(current[current.index(after: current.lastIndex(of: "(")!) ..< current.lastIndex(of: ")")!])!

        XCTAssertEqual(.notInstalled, QemuUtils.macMulatorToolsStatus(installedVersion: nil))
        XCTAssertEqual(.upToDate, QemuUtils.macMulatorToolsStatus(installedVersion: current))
        XCTAssertEqual(.outdated, QemuUtils.macMulatorToolsStatus(installedVersion: "0.9.0 Beta 1 (\(build - 1))"))
        XCTAssertEqual(.upToDate, QemuUtils.macMulatorToolsStatus(installedVersion: "9.9.9 (\(build + 1))"))
        XCTAssertEqual(.outdated, QemuUtils.macMulatorToolsStatus(installedVersion: "unknown"))
    }

    func testPopulateOpenCoreConfig() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("UtilsTest-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let vm = VirtualMachineFactory.makeVirtualMachine(architecture: QemuConstants.ARCH_X64, bootMode: QemuConstants.BOOT_BIOS)
        vm.path = root.path
        vm.displayResolution = "1920x1080x32"

        let completed = expectation(description: "OpenCore image prepared")
        var failure: Error?
        QemuUtils.populateOpenCoreConfig(virtualMachine: vm, uponCompletion: { error in
            failure = error
            completed.fulfill()
        })
        wait(for: [completed], timeout: 60)

        XCTAssertNil(failure)
        XCTAssertTrue(vm.containsVirtualDrive(root.path + "/opencore-0.img"))
        let config = try String(decoding: FatImage(path: root.path + "/opencore-0.img").readFile("EFI/OC/config.plist"), as: UTF8.self)
        XCTAssertFalse(config.contains("{"))
        XCTAssertTrue(config.contains("<string>1920x1080</string>"))
        XCTAssertNotNil(try PropertyListSerialization.propertyList(from: Data(config.utf8), format: nil))
        let details = HostMachineDetails()
        XCTAssertNotNil(details.model)
        XCTAssertNotNil(details.serialNumber)
        XCTAssertNotNil(details.platformUUID)
        XCTAssertTrue(config.contains("<string>" + (details.serialNumber ?? "") + "</string>"))
    }

    func testPopulateOpenCoreConfigReportsFailure() throws {
        let notADirectory = FileManager.default.temporaryDirectory.appendingPathComponent("UtilsTest-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: notADirectory) }
        try Data().write(to: notADirectory)
        let vm = VirtualMachineFactory.makeVirtualMachine(architecture: QemuConstants.ARCH_X64, bootMode: QemuConstants.BOOT_BIOS)
        vm.path = notADirectory.path

        let completed = expectation(description: "OpenCore image failed")
        var failure: Error?
        QemuUtils.populateOpenCoreConfig(virtualMachine: vm, uponCompletion: { error in
            failure = error
            completed.fulfill()
        })
        wait(for: [completed], timeout: 60)

        XCTAssertNotNil(failure)
    }
}
