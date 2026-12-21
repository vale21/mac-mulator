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

    func testReadFromPlistMovesIntelMacGuestsToVirtioVga() throws {
        let folder = NSTemporaryDirectory() + UUID().uuidString
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: folder) }
        let plist = folder + "/" + MacMulatorConstants.INFO_PLIST

        let intel = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_MOJAVE, architecture: QemuConstants.ARCH_X64)
        intel.writeToPlist(plist)
        XCTAssertEqual(QemuConstants.VGA_VIRTIO, VirtualMachine.readFromPlist(folder, MacMulatorConstants.INFO_PLIST)?.videoDevice)
        // Saved, not only changed in memory
        let saved = try PropertyListDecoder().decode(VirtualMachine.self, from: Data(contentsOf: URL(fileURLWithPath: plist)))
        XCTAssertEqual(QemuConstants.VGA_VIRTIO, saved.videoDevice)

        let linux = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_LINUX_GENERIC, architecture: QemuConstants.ARCH_X64)
        linux.writeToPlist(plist)
        XCTAssertEqual(QemuConstants.VGA_VIRTIO_GPU, VirtualMachine.readFromPlist(folder, MacMulatorConstants.INFO_PLIST)?.videoDevice)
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
        // Ventura gets the battery and the sensors, without the clipboard
        XCTAssertEqual(Utils.isUSBImageAttachSupported(mac), Utils.isMacMulatorToolsSupported(mac))
        XCTAssertEqual(MacMulatorConstants.MACMULATOR_TOOLS_MACOS_ARCHIVE, QemuUtils.macMulatorToolsArchive(for: mac))
        let sequoia = VirtualMachineFactory.makeVirtualMachine(subtype: QemuConstants.SUB_MAC_SEQUOIA, type: MacMulatorConstants.APPLE_VM)
        XCTAssertEqual(Utils.isUSBImageAttachSupported(sequoia), Utils.isMacMulatorToolsSupported(sequoia))
        XCTAssertEqual(MacMulatorConstants.MACMULATOR_TOOLS_MACOS_ARCHIVE, QemuUtils.macMulatorToolsArchive(for: sequoia))
    }

    func testHostSensorsSnapshotSerialization() {
        var snapshot = HostSensorsSnapshot()
        snapshot.acOnline = false
        snapshot.battery = HostSensorsSnapshot.Battery(percent: 37, state: .discharging, minutesToEmpty: 95, cycleCount: 12, temperature: 30.25, health: .fair)
        XCTAssertEqual("macmulator-sensors 1\nac.online=0\nbattery.present=1\nbattery.percent=37\nbattery.state=discharging\nbattery.minutes_to_empty=95\nbattery.cycles=12\nbattery.temperature=30.2\nbattery.health=fair\n\n", snapshot.serialized())
        snapshot.battery = HostSensorsSnapshot.Battery(percent: 80, state: .charging, voltage: 12600, current: -15, fullCapacity: 7041, designCapacity: 8790)
        XCTAssertEqual("macmulator-sensors 1\nac.online=0\nbattery.present=1\nbattery.percent=80\nbattery.state=charging\nbattery.voltage=12600\nbattery.current=-15\nbattery.full_capacity=7041\nbattery.design_capacity=8790\n\n", snapshot.serialized())
        // A desktop Mac
        XCTAssertEqual("macmulator-sensors 1\nac.online=1\nbattery.present=0\n\n", HostSensorsSnapshot(acOnline: true).serialized())
        // The HID sensors of Apple silicon Macs, by name, after the SMC keys
        var named = HostSensorsSnapshot(acOnline: true)
        named.temperatures = [HostSensorsSnapshot.Temperature(key: "TB0T", celsius: 25)]
        named.namedTemperatures = [HostSensorsSnapshot.NamedTemperature(name: "pACC MTR Temp Sensor0", celsius: 61.04)]
        XCTAssertEqual("macmulator-sensors 1\nac.online=1\nbattery.present=0\ntemp.TB0T=25.0\nsensor.0.name=pACC_MTR_Temp_Sensor0\nsensor.0.celsius=61.0\n\n", named.serialized())
    }

    func testHostSensorsSnapshotSerializationOfStatesFansAndKeys() {
        var snapshot = HostSensorsSnapshot(acOnline: true)
        snapshot.battery = HostSensorsSnapshot.Battery(percent: 64, state: .charging, minutesToFull: 41)
        XCTAssertEqual("macmulator-sensors 1\nac.online=1\nbattery.present=1\nbattery.percent=64\nbattery.state=charging\nbattery.minutes_to_full=41\n\n", snapshot.serialized())
        snapshot.battery = HostSensorsSnapshot.Battery(percent: 80, state: .notCharging)
        XCTAssertTrue(snapshot.serialized().contains("\nbattery.state=not_charging\n"))
        snapshot.battery = HostSensorsSnapshot.Battery(percent: 100, state: .charged)
        XCTAssertTrue(snapshot.serialized().contains("\nbattery.state=charged\n"))

        var sensors = HostSensorsSnapshot(acOnline: true)
        // SMC keys keep only letters and digits, names get "_" for anything but letters, digits, "." and "-"
        sensors.temperatures = [HostSensorsSnapshot.Temperature(key: "Tp0 ", celsius: -1.26), HostSensorsSnapshot.Temperature(key: "T=C\n0", celsius: 99.95)]
        sensors.namedTemperatures = [
            HostSensorsSnapshot.NamedTemperature(name: "GPU MTR Temp Sensor1", celsius: 45),
            HostSensorsSnapshot.NamedTemperature(name: "NAND=CH0\ntemp°", celsius: 38.5),
        ]
        sensors.fans = [
            HostSensorsSnapshot.Fan(index: 0, rpm: 1203.44, minimumRpm: 1200, maximumRpm: 6550),
            HostSensorsSnapshot.Fan(index: 1, rpm: 0),
        ]
        XCTAssertEqual("macmulator-sensors 1\nac.online=1\nbattery.present=0\n"
            + "temp.Tp0=-1.3\ntemp.TC0=100.0\n"
            + "sensor.0.name=GPU_MTR_Temp_Sensor1\nsensor.0.celsius=45.0\nsensor.1.name=NAND_CH0_temp_\nsensor.1.celsius=38.5\n"
            + "fan.0.rpm=1203.4\nfan.0.min=1200.0\nfan.0.max=6550.0\nfan.1.rpm=0.0\n\n", sensors.serialized())
        // Every line but the header and the closing empty one is key=value, with no character that would break the protocol
        for line in sensors.serialized().split(separator: "\n").dropFirst() {
            let parts = line.split(separator: "=", omittingEmptySubsequences: false)
            XCTAssertEqual(2, parts.count, String(line))
            XCTAssertFalse(parts.joined().contains(where: { !$0.isASCII || $0 == " " }), String(line))
        }
    }

    func testMacMulatorToolsMediaType() throws {
        let mac = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_CATALINA)
        let appleMac = VirtualMachineFactory.makeVirtualMachine(subtype: QemuConstants.SUB_MAC_SEQUOIA, type: MacMulatorConstants.APPLE_VM)
        let linux = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN)
        let windows = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_WIN, subtype: QemuConstants.SUB_WINDOWS_11)

        // The image of macOS is a disk with 512 byte blocks, which macOS cannot read as a CD-ROM
        XCTAssertEqual(QemuConstants.MEDIATYPE_USB_READONLY, QemuUtils.macMulatorToolsMediaType(for: mac))
        // Apple VMs attach it read-only for a CD-ROM type
        XCTAssertEqual(QemuConstants.MEDIATYPE_USB_CDROM, QemuUtils.macMulatorToolsMediaType(for: appleMac))
        XCTAssertEqual(QemuConstants.MEDIATYPE_USB_CDROM, QemuUtils.macMulatorToolsMediaType(for: linux))
        XCTAssertEqual(QemuConstants.MEDIATYPE_USB_CDROM, QemuUtils.macMulatorToolsMediaType(for: windows))
    }

    func testMacMulatorToolsInWindowsVMs() throws {
        let supported = [
            (QemuConstants.SUB_WINDOWS_XP, QemuConstants.ARCH_X86),
            (QemuConstants.SUB_WINDOWS_7, QemuConstants.ARCH_X64),
            (QemuConstants.SUB_WINDOWS_8, QemuConstants.ARCH_X64),
            (QemuConstants.SUB_WINDOWS_8_1, QemuConstants.ARCH_X64),
            (QemuConstants.SUB_WINDOWS_10, QemuConstants.ARCH_X64),
            (QemuConstants.SUB_WINDOWS_11, QemuConstants.ARCH_X64),
            (QemuConstants.SUB_WINDOWS_11, QemuConstants.ARCH_ARM64),
            (QemuConstants.SUB_WIN_GENERIC, QemuConstants.ARCH_X64),
        ]
        for (subtype, architecture) in supported {
            let vm = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_WIN, subtype: subtype, architecture: architecture)
            XCTAssertTrue(Utils.isMacMulatorToolsSupported(vm), subtype + " " + architecture)
        }

        let unsupported = [
            (QemuConstants.SUB_WINDOWS_XP, QemuConstants.ARCH_X64),
            (QemuConstants.SUB_WINDOWS_VISTA, QemuConstants.ARCH_X64),
            (QemuConstants.SUB_WINDOWS_2000, QemuConstants.ARCH_X86),
            (QemuConstants.SUB_WINDOWS_NT, QemuConstants.ARCH_X86),
            (QemuConstants.SUB_WINDOWS_ME, QemuConstants.ARCH_X86),
            (QemuConstants.SUB_WINDOWS_98, QemuConstants.ARCH_X86),
            (QemuConstants.SUB_WINDOWS_95, QemuConstants.ARCH_X86),
            (QemuConstants.SUB_WINDOWS_3, QemuConstants.ARCH_X86),
        ]
        for (subtype, architecture) in unsupported {
            let vm = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_WIN, subtype: subtype, architecture: architecture)
            XCTAssertFalse(Utils.isMacMulatorToolsSupported(vm), subtype + " " + architecture)
        }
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
        vm.displayResolution = "1280x800x32"
        // Lower than 1280x800 when the main screen is smaller, as on CI runners
        let expectedResolution = Utils.getResolutionOnly(Utils.allowedResolution(for: vm))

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
        XCTAssertTrue(config.contains("<string>" + expectedResolution + "</string>"), expectedResolution)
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

    func testGuestOSProfilesAreUnique() throws {
        let keys = VmDefaults.guestOSProfiles.map { $0.os + "/" + $0.subtype }
        XCTAssertEqual(keys.count, Set(keys).count)
    }

    private func macSubtypes(qemuMacGuests: Bool, hostArchitecture: String) -> [String] {
        Utils.getOfferedProfiles(qemuMacGuests: qemuMacGuests, hostArchitecture: hostArchitecture).filter { $0.os == QemuConstants.OS_MAC }.map(\.subtype)
    }

    func testEnthusiastOffersEveryMacGuest() throws {
        XCTAssertTrue(Utils.QEMU_MAC_GUESTS_SUPPORTED)
        for host in [QemuConstants.HOST_ARM64, "x86_64"] {
            XCTAssertEqual(Utils.getOfferedProfiles(qemuMacGuests: true, hostArchitecture: host).count, VmDefaults.guestOSProfiles.count)
            XCTAssertEqual(Utils.getOfferedVMTypes(qemuMacGuests: true, hostArchitecture: host).first, QemuConstants.OS_MAC)
        }
    }

    func testAppStoreOffersOnlyTheMacGuestsOfAppleSilicon() throws {
        XCTAssertEqual(macSubtypes(qemuMacGuests: false, hostArchitecture: QemuConstants.HOST_ARM64), [
            QemuConstants.SUB_MAC_GOLDEN_GATE,
            QemuConstants.SUB_MAC_TAHOE,
            QemuConstants.SUB_MAC_SEQUOIA,
            QemuConstants.SUB_MAC_SONOMA,
            QemuConstants.SUB_MAC_VENTURA,
            QemuConstants.SUB_MAC_MONTEREY,
        ])
        XCTAssertEqual(Utils.getOfferedVMTypes(qemuMacGuests: false, hostArchitecture: QemuConstants.HOST_ARM64),
                       [QemuConstants.OS_MAC, QemuConstants.OS_WIN, QemuConstants.OS_LINUX, QemuConstants.OS_OTHER])
    }

    func testLatestMacVersionIsTheNewestMacProfile() throws {
        let macProfiles = VmDefaults.guestOSProfiles.filter { $0.os == QemuConstants.OS_MAC && $0.subtype != QemuConstants.SUB_MAC_GENERIC }.map(\.subtype)
        XCTAssertEqual(QemuConstants.SUB_MAC_LATEST, macProfiles.first)
        XCTAssertEqual([], macProfiles.filter { $0.hasPrefix("macOS ") && !QemuConstants.ALL_MAC_VERSIONS.contains($0) }, "every macOS profile is in ALL_MAC_VERSIONS")
    }

    func testAppStoreHasNoMacGuestsOnIntelHosts() throws {
        XCTAssertEqual(macSubtypes(qemuMacGuests: false, hostArchitecture: "x86_64"), [])
        XCTAssertEqual(Utils.getOfferedVMTypes(qemuMacGuests: false, hostArchitecture: "x86_64"),
                       [QemuConstants.OS_WIN, QemuConstants.OS_LINUX, QemuConstants.OS_OTHER])
        // The other systems are the same everywhere
        let others = VmDefaults.guestOSProfiles.filter { $0.os != QemuConstants.OS_MAC }.count
        XCTAssertEqual(Utils.getOfferedProfiles(qemuMacGuests: false, hostArchitecture: "x86_64").count, others)
    }

    func testAppStoreQemuVMsCannotBecomeMacGuests() throws {
        let linux = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN)
        XCTAssertFalse(Utils.getOfferedVMTypes(for: linux, qemuMacGuests: false, hostArchitecture: QemuConstants.HOST_ARM64).contains(QemuConstants.OS_MAC))
        XCTAssertTrue(Utils.getOfferedVMTypes(for: linux, qemuMacGuests: true, hostArchitecture: QemuConstants.HOST_ARM64).contains(QemuConstants.OS_MAC))
    }

    func testUnsupportedMacGuests() throws {
        let sequoia = VirtualMachineFactory.makeVirtualMachine(subtype: QemuConstants.SUB_MAC_SEQUOIA, architecture: QemuConstants.ARCH_X64)
        let tiger = VirtualMachineFactory.makeVirtualMachine(subtype: QemuConstants.SUB_MAC_TIGER, architecture: QemuConstants.ARCH_PPC)
        let apple = VirtualMachineFactory.makeVirtualMachine(subtype: QemuConstants.SUB_MAC_SEQUOIA, type: MacMulatorConstants.APPLE_VM)
        let linux = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN)

        XCTAssertTrue(Utils.isUnsupportedMacGuest(sequoia, qemuMacGuests: false))
        XCTAssertTrue(Utils.isUnsupportedMacGuest(tiger, qemuMacGuests: false))
        XCTAssertFalse(Utils.isUnsupportedMacGuest(apple, qemuMacGuests: false))
        XCTAssertFalse(Utils.isUnsupportedMacGuest(linux, qemuMacGuests: false))
        XCTAssertFalse(Utils.isUnsupportedMacGuest(sequoia))
        XCTAssertTrue(QemuUtils.requiresOpenCore(sequoia))
    }

    func testGuestOSProfileMinimumsDoNotExceedDefaults() throws {
        for profile in VmDefaults.guestOSProfiles {
            let name = profile.os + "/" + profile.subtype
            XCTAssertGreaterThanOrEqual(profile.minCpus, 1, name)
            XCTAssertLessThanOrEqual(profile.minCpus, profile.cpus, name)
            XCTAssertGreaterThanOrEqual(profile.minMemory, 1, name)
            XCTAssertLessThanOrEqual(profile.minMemory, profile.memory, name)
            XCTAssertGreaterThanOrEqual(profile.minDiskSize, 1, name)
            XCTAssertLessThanOrEqual(profile.minDiskSize, profile.diskSize, name)
        }
    }

    func testGuestOSProfileDefaultsFitPlatformCaps() throws {
        for profile in VmDefaults.guestOSProfiles {
            let name = profile.os + "/" + profile.subtype
            let memoryCaps = [
                VmDefaults.MAX_MEMORY_BY_ARCHITECTURE[profile.architecture],
                VmDefaults.MAX_MEMORY_BY_MACHINE_TYPE[profile.machineType ?? ""],
                VmDefaults.MAX_MEMORY_BY_SUBTYPE[profile.subtype],
            ].compactMap(\.self)
            XCTAssertLessThanOrEqual(profile.memory, memoryCaps.min() ?? Int.max, name)
            XCTAssertLessThanOrEqual(profile.cpus, VmDefaults.MAX_CPUS[profile.architecture] ?? Int.max, name)
            XCTAssertLessThanOrEqual(profile.diskSize, VmDefaults.MAX_DISK_SIZE_BY_SUBTYPE[profile.subtype] ?? Int.max, name)
        }
    }

    func testDefaultsAreClampedToTheHost() throws {
        for profile in VmDefaults.guestOSProfiles {
            let name = profile.os + "/" + profile.subtype
            XCTAssertLessThanOrEqual(Utils.getCpusForSubType(profile.os, profile.subtype), Utils.getHostCpus(), name)
            let memory = Utils.getDefaultMemoryForSubType(profile.os, profile.subtype)
            XCTAssertGreaterThanOrEqual(memory, profile.minMemory, name)
            XCTAssertLessThanOrEqual(memory, max(profile.minMemory, Utils.getSafeMemoryLimit(Utils.getHostMemory())), name)
        }
    }

    func testSafeMemoryLimitLeavesMemoryToTheHost() throws {
        XCTAssertEqual(Utils.getSafeMemoryLimit(8192), 4096)
        XCTAssertEqual(Utils.getSafeMemoryLimit(16384), 12288)
        XCTAssertEqual(Utils.getSafeMemoryLimit(65536), 61440)
    }

    func testMaxMemoryIsLimitedByHostAndPlatform() throws {
        let linux = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        XCTAssertEqual(Utils.getMaxMemory(linux), Utils.getHostMemory())

        let tiger = VirtualMachineFactory.makeVirtualMachine(subtype: QemuConstants.SUB_MAC_TIGER, architecture: QemuConstants.ARCH_PPC)
        XCTAssertEqual(Utils.getMaxMemory(tiger), min(2048, Utils.getHostMemory()))

        let windows98 = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_WIN, subtype: QemuConstants.SUB_WINDOWS_98, architecture: QemuConstants.ARCH_X86)
        XCTAssertEqual(Utils.getMaxMemory(windows98), min(512, Utils.getHostMemory()))

        let system7 = VirtualMachineFactory.makeVirtualMachine(subtype: QemuConstants.SUB_SYSTEM_7, architecture: QemuConstants.ARCH_68K)
        XCTAssertEqual(Utils.getMaxMemory(system7), min(1024, Utils.getHostMemory()))
    }

    func testMaxCpusIsLimitedByHostAndArchitecture() throws {
        let linux = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_ARM64)
        XCTAssertEqual(Utils.getMaxCpus(linux), Utils.getHostCpus())

        let tiger = VirtualMachineFactory.makeVirtualMachine(subtype: QemuConstants.SUB_MAC_TIGER, architecture: QemuConstants.ARCH_PPC)
        XCTAssertEqual(Utils.getMaxCpus(tiger), 1)

        let appleVM = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_ARM64, type: MacMulatorConstants.APPLE_VM)
        XCTAssertLessThanOrEqual(Utils.getMaxCpus(appleVM), VZVirtualMachineConfiguration.maximumAllowedCPUCount)
        XCTAssertGreaterThanOrEqual(Utils.getMinCpus(appleVM), VZVirtualMachineConfiguration.minimumAllowedCPUCount)
    }

    func testMaxDiskSizeIsLimitedByVolumeAndLegacyOS() throws {
        let linux = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64)
        linux.path = FileManager.default.temporaryDirectory.appendingPathComponent("not-created-yet.vm").path
        let capacity = Utils.getVolumeCapacity(linux.path)
        XCTAssertGreaterThan(capacity.total, 0)
        XCTAssertLessThanOrEqual(capacity.available, capacity.total)
        XCTAssertEqual(Utils.getMaxDiskSize(linux), capacity.total)

        let windows98 = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_WIN, subtype: QemuConstants.SUB_WINDOWS_98, architecture: QemuConstants.ARCH_X86)
        windows98.path = linux.path
        XCTAssertEqual(Utils.getMaxDiskSize(windows98), min(128, capacity.total))
    }

    func testResolutionsOfIntelMacGuests() throws {
        let mac = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_SEQUOIA, architecture: QemuConstants.ARCH_X64)
        guard QemuUtils.requiresOpenCore(mac) else { return }
        mac.enable3DAcceleration = true
        for resolution in [QemuConstants.RES_1440_900, QemuConstants.RES_1920_1200, QemuConstants.RES_2560_1440, QemuConstants.RES_800_600] {
            XCTAssertTrue(Utils.isResolutionSupported(resolution, by: mac), resolution)
        }
        for resolution in [QemuConstants.RES_2048_1152, QemuConstants.RES_3840_2160, "1792x1120x32", "1440x896x32"] {
            XCTAssertFalse(Utils.isResolutionSupported(resolution, by: mac), resolution)
        }
        mac.enable3DAcceleration = false
        for resolution in [QemuConstants.RES_1280_800, QemuConstants.RES_1920_1080, QemuConstants.RES_1600_1200, QemuConstants.RES_1280_768] {
            XCTAssertTrue(Utils.isResolutionSupported(resolution, by: mac), resolution)
        }
        for resolution in [QemuConstants.RES_1440_900, QemuConstants.RES_1680_1050, QemuConstants.RES_800_600, QemuConstants.RES_1920_1200] {
            XCTAssertFalse(Utils.isResolutionSupported(resolution, by: mac), resolution)
        }
        mac.displayResolution = QemuConstants.RES_1440_900
        // CI runners have a 1024x768 main screen, where 1280x800 does not fit
        if Utils.fitsMainScreen(QemuConstants.RES_1280_800) {
            // On a 1280x800 main screen the main screen entry ("1280x800", without depth) ties with RES_1280_800
            XCTAssertEqual(Utils.getResolutionElements(Utils.allowedResolution(for: mac)), Utils.getResolutionElements(QemuConstants.RES_1280_800))
        }
        for paravirtualized in [false, true] {
            mac.enable3DAcceleration = paravirtualized
            for resolution in QemuConstants.ALL_RESOLUTIONS + ["1440x896x32", "100000x100000x32"] {
                mac.displayResolution = resolution
                let allowed = Utils.allowedResolution(for: mac)
                XCTAssertTrue(Utils.isResolutionAllowed(allowed, by: mac), resolution)
                XCTAssertEqual(allowed == resolution, Utils.isResolutionAllowed(resolution, by: mac), resolution)
            }
            XCTAssertTrue(Utils.getAvailableResolutions(for: mac).allSatisfy { Utils.isResolutionAllowed($0, by: mac) && Utils.fitsMainScreen($0) })
        }

        let linux = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_UBUNTU, architecture: QemuConstants.ARCH_X64)
        linux.enable3DAcceleration = false
        XCTAssertTrue(Utils.isResolutionSupported(QemuConstants.RES_1440_900, by: linux))
    }

    func testNoVMIsLargerThanTheMainScreen() throws {
        XCTAssertTrue(Utils.fitsMainScreen(Utils.getMainScreenSize()))
        XCTAssertFalse(Utils.fitsMainScreen("100000x100000x32"))
        for vm in [VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_UBUNTU, architecture: QemuConstants.ARCH_X64),
                   VirtualMachineFactory.makeVirtualMachine(type: MacMulatorConstants.APPLE_VM)]
        {
            XCTAssertTrue(Utils.getAvailableResolutions(for: vm).allSatisfy(Utils.fitsMainScreen))
            vm.displayResolution = "100000x100000x32"
            XCTAssertTrue(Utils.fitsMainScreen(Utils.allowedResolution(for: vm)))
            vm.displayResolution = Utils.getMainScreenSize()
            XCTAssertEqual(Utils.allowedResolution(for: vm), Utils.getMainScreenSize())
        }
    }
}
