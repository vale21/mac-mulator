//
//  VirtualizationFrameworkConfigurationTest.swift
//  MacMulatorIntegrationTests
//

@testable import MacMulator
import Virtualization
import XCTest

final class VirtualizationFrameworkConfigurationTest: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        guard #available(macOS 13.0, *), VZVirtualMachine.isSupported else {
            throw XCTSkip("The Virtualization framework is not supported on this Mac")
        }
        root = FileManager.default.temporaryDirectory.appendingPathComponent("VZConfigurationTest " + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let root {
            try? FileManager.default.removeItem(at: root)
        }
    }

    func testLinuxVMDataIsCreatedAndDeleted() throws {
        guard #available(macOS 13.0, *) else { return }
        let vm = try makeLinuxVM()

        try VirtualizationFrameworkLinuxSupport.createLinuxVirtualMachineData(vm: vm)

        let identifier = try Data(contentsOf: URL(fileURLWithPath: machineIdentifierPath(vm)))
        XCTAssertNotNil(VZGenericMachineIdentifier(dataRepresentation: identifier))
        XCTAssertTrue(FileManager.default.fileExists(atPath: efiVariableStorePath(vm)))

        VirtualizationFrameworkLinuxSupport.deleteLinuxVirtualMachineData(vm: vm)

        XCTAssertFalse(FileManager.default.fileExists(atPath: machineIdentifierPath(vm)))
        XCTAssertFalse(FileManager.default.fileExists(atPath: efiVariableStorePath(vm)))
    }

    func testLinuxVMIsDecodedFromItsData() throws {
        guard #available(macOS 13.0, *) else { return }
        let vm = try makeLinuxVM()
        try VirtualizationFrameworkLinuxSupport.createLinuxVirtualMachineData(vm: vm)
        vm.pauseSupported = nil

        let virtualMachine = try VirtualizationFrameworkLinuxSupport.decodeLinuxVirtualMachine(vm: vm, installMedia: "")

        XCTAssertEqual(.stopped, virtualMachine.state)
        XCTAssertNotNil(vm.pauseSupported)
    }

    func testLinuxVMWithSerialPortAndNoNetwork() throws {
        guard #available(macOS 13.0, *) else { return }
        let vm = try makeLinuxVM()
        vm.networkEnabled = false
        try VirtualizationFrameworkLinuxSupport.createLinuxVirtualMachineData(vm: vm)
        let console = VirtualizationFrameworkSerialConsole()

        XCTAssertNoThrow(try VirtualizationFrameworkLinuxSupport.decodeLinuxVirtualMachine(vm: vm, installMedia: "", serialPort: console.makePortConfiguration()))
    }

    func testLinuxVMNeedsAMainDrive() throws {
        guard #available(macOS 13.0, *) else { return }
        let vm = try makeLinuxVM(withDisk: false)
        try VirtualizationFrameworkLinuxSupport.createLinuxVirtualMachineData(vm: vm)

        XCTAssertThrowsError(try VirtualizationFrameworkLinuxSupport.decodeLinuxVirtualMachine(vm: vm, installMedia: "")) { error in
            guard case .mainDriveNotFound = error as? VirtualizationFrameworkError else {
                return XCTFail("Unexpected error \(error)")
            }
        }
    }

    func testLinuxVMNeedsItsMachineIdentifier() throws {
        guard #available(macOS 13.0, *) else { return }
        let vm = try makeLinuxVM()
        try VirtualizationFrameworkLinuxSupport.createLinuxVirtualMachineData(vm: vm)
        try FileManager.default.removeItem(atPath: machineIdentifierPath(vm))

        XCTAssertThrowsError(try VirtualizationFrameworkLinuxSupport.decodeLinuxVirtualMachine(vm: vm, installMedia: "")) { error in
            guard case let .vmFileUnreadable(fileName) = error as? VirtualizationFrameworkError else {
                return XCTFail("Unexpected error \(error)")
            }
            XCTAssertEqual(VirtualizationFrameworkSupport.MACHINE_IDENTIFIER_NAME + "-0", fileName)
        }
    }

    func testLinuxVMNeedsItsEFIVariables() throws {
        guard #available(macOS 13.0, *) else { return }
        let vm = try makeLinuxVM()
        try VirtualizationFrameworkLinuxSupport.createLinuxVirtualMachineData(vm: vm)
        try FileManager.default.removeItem(atPath: efiVariableStorePath(vm))

        XCTAssertThrowsError(try VirtualizationFrameworkLinuxSupport.decodeLinuxVirtualMachine(vm: vm, installMedia: "")) { error in
            guard case let .vmFileUnreadable(fileName) = error as? VirtualizationFrameworkError else {
                return XCTFail("Unexpected error \(error)")
            }
            XCTAssertEqual(VirtualizationFrameworkSupport.EFI_VARIABLE_STORE_NAME + "-0", fileName)
        }
    }

    func testMissingDiskIsReported() throws {
        guard #available(macOS 13.0, *) else { return }
        let vm = try makeLinuxVM()
        try VirtualizationFrameworkLinuxSupport.createLinuxVirtualMachineData(vm: vm)
        try FileManager.default.removeItem(atPath: vm.drives[0].path)

        XCTAssertThrowsError(try VirtualizationFrameworkLinuxSupport.decodeLinuxVirtualMachine(vm: vm, installMedia: "")) { error in
            guard case let .driveUnavailable(path, _) = error as? VirtualizationFrameworkError else {
                return XCTFail("Unexpected error \(error)")
            }
            XCTAssertEqual(vm.drives[0].path, path)
        }
    }

    func testErrorMessages() {
        XCTAssertEqual(NSLocalizedString("VirtualizationFrameworkError.mainDriveNotFound", comment: ""), VirtualizationFrameworkError.mainDriveNotFound.errorDescription)
        XCTAssertEqual(String(format: NSLocalizedString("VirtualizationFrameworkError.driveUnavailable", comment: ""), "/a.qvd", "gone"),
                       VirtualizationFrameworkError.driveUnavailable(path: "/a.qvd", reason: "gone").errorDescription)
        XCTAssertEqual(String(format: NSLocalizedString("VirtualizationFrameworkError.vmFileUnreadable", comment: ""), "x"), VirtualizationFrameworkError.vmFileUnreadable(fileName: "x").errorDescription)
        XCTAssertEqual(String(format: NSLocalizedString("VirtualizationFrameworkError.diskCreationFailed", comment: ""), "full"), VirtualizationFrameworkError.diskCreationFailed(reason: "full").errorDescription)
        for error in [VirtualizationFrameworkError.mainDriveNotFound, .restoreImageUnsupported, .vmFileUnreadable(fileName: "x")] {
            XCTAssertFalse(error.errorDescription?.isEmpty ?? true)
        }
    }

    func testNATNetworkKeepsTheMACAddress() {
        guard #available(macOS 13.0, *) else { return }
        let vm = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, type: MacMulatorConstants.APPLE_VM)

        let device = LinuxVirtualMachineDeviceFactory.createNetworkDeviceConfiguration(vm: vm, macAddress: "52:54:00:12:34:56", device: QemuConstants.ATTACHMENT_NAT, physicalDevice: nil)

        XCTAssertTrue(device.attachment is VZNATNetworkDeviceAttachment)
        XCTAssertEqual("52:54:00:12:34:56", device.macAddress.string)
    }

    func testInvalidMACAddressGetsARandomOne() {
        guard #available(macOS 13.0, *) else { return }
        let vm = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, type: MacMulatorConstants.APPLE_VM)

        let first = LinuxVirtualMachineDeviceFactory.createNetworkDeviceConfiguration(vm: vm, macAddress: "not a MAC", device: QemuConstants.ATTACHMENT_NAT, physicalDevice: nil)
        let second = LinuxVirtualMachineDeviceFactory.createNetworkDeviceConfiguration(vm: vm, macAddress: nil, device: QemuConstants.ATTACHMENT_NAT, physicalDevice: nil)

        XCTAssertTrue(first.macAddress.isLocallyAdministeredAddress)
        XCTAssertTrue(second.macAddress.isLocallyAdministeredAddress)
    }

    func testVmnetWithoutItsNetworkHasNoAttachment() {
        guard #available(macOS 13.0, *) else { return }
        let vm = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, type: MacMulatorConstants.APPLE_VM)

        let device = LinuxVirtualMachineDeviceFactory.createNetworkDeviceConfiguration(vm: vm, macAddress: nil, device: QemuConstants.ATTACHMENT_VMNET, physicalDevice: nil)

        // Not NAT, which would give the VM more access than configured
        XCTAssertNil(device.attachment)
    }

    func testBridgedNetworkUsesTheChosenInterface() throws {
        guard #available(macOS 13.0, *) else { return }
        let interfaces = VZBridgedNetworkInterface.networkInterfaces
        guard let last = interfaces.last else { throw XCTSkip("No interface can be bridged") }
        let vm = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, type: MacMulatorConstants.APPLE_VM)

        let chosen = LinuxVirtualMachineDeviceFactory.createNetworkDeviceConfiguration(vm: vm, macAddress: nil, device: QemuConstants.ATTACHMENT_BRIDGED, physicalDevice: last.identifier)
        let unknown = LinuxVirtualMachineDeviceFactory.createNetworkDeviceConfiguration(vm: vm, macAddress: nil, device: QemuConstants.ATTACHMENT_BRIDGED, physicalDevice: "missing0")

        XCTAssertEqual(last.identifier, (chosen.attachment as? VZBridgedNetworkDeviceAttachment)?.interface.identifier)
        XCTAssertEqual(interfaces.first?.identifier, (unknown.attachment as? VZBridgedNetworkDeviceAttachment)?.interface.identifier)
    }

    func testDevices() throws {
        guard #available(macOS 13.0, *) else { return }
        let graphics = LinuxVirtualMachineDeviceFactory.createGraphicsDeviceConfiguration(width: 1920, height: 1080)
        XCTAssertEqual(1920, graphics.scanouts.first?.widthInPixels)
        XCTAssertEqual(1080, graphics.scanouts.first?.heightInPixels)

        let console = LinuxVirtualMachineDeviceFactory.createSpiceAgentConsoleDeviceConfiguration()
        XCTAssertEqual(VZSpiceAgentPortAttachment.spiceAgentPortName, console.ports[0]?.name)
        XCTAssertEqual(true, (console.ports[0]?.attachment as? VZSpiceAgentPortAttachment)?.sharesClipboard)

        XCTAssertTrue(LinuxVirtualMachineDeviceFactory.createInputAudioDeviceConfiguration().streams.first is VZVirtioSoundDeviceInputStreamConfiguration)
        XCTAssertTrue(LinuxVirtualMachineDeviceFactory.createOutputAudioDeviceConfiguration().streams.first is VZVirtioSoundDeviceOutputStreamConfiguration)
    }

    func testCloudInitVolumeIsReadOnly() throws {
        guard #available(macOS 13.0, *) else { return }
        let path = root.appendingPathComponent("cloud-init.iso").path
        try Data(count: 4096).write(to: URL(fileURLWithPath: path))

        let device = try LinuxVirtualMachineDeviceFactory.createCloudInitDeviceConfiguration(path)

        XCTAssertEqual(true, (device.attachment as? VZDiskImageStorageDeviceAttachment)?.isReadOnly)
    }

    func testInstallMediaOnUSB() throws {
        guard #available(macOS 13.0, *) else { return }
        let path = root.appendingPathComponent("installer.iso").path
        try Data(count: 4096).write(to: URL(fileURLWithPath: path))

        let device = try LinuxVirtualMachineDeviceFactory.createUSBMassStorageDeviceConfiguration(path)

        XCTAssertEqual(true, (device.attachment as? VZDiskImageStorageDeviceAttachment)?.isReadOnly)
        XCTAssertThrowsError(try LinuxVirtualMachineDeviceFactory.createUSBMassStorageDeviceConfiguration(root.appendingPathComponent("missing.iso").path))
    }

    func testSharedFoldersOfLinuxVM() throws {
        guard #available(macOS 13.0, *) else { return }
        let vm = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, type: MacMulatorConstants.APPLE_VM)
        guard Utils.sharedFoldersBackend(vm) == .virtioFS else { throw XCTSkip("virtio-fs is not supported") }
        let documents = try makeFolder("One/Documents")
        let otherDocuments = try makeFolder("Two/documents")
        let photos = try makeFolder("Photos")
        let file = root.appendingPathComponent("file.txt").path
        try Data().write(to: URL(fileURLWithPath: file))
        vm.sharedFolders = [SharedFolder(path: documents, readOnly: false), SharedFolder(path: otherDocuments, readOnly: false), SharedFolder(path: photos, readOnly: true),
                            SharedFolder(path: file, readOnly: false), SharedFolder(path: root.appendingPathComponent("Missing").path, readOnly: false)]

        let devices = VirtualizationFrameworkSupport.createDirectorySharingDevices(vm: vm)

        let device = try XCTUnwrap(devices.first as? VZVirtioFileSystemDeviceConfiguration)
        XCTAssertEqual(1, devices.count)
        XCTAssertEqual(VirtualizationFrameworkSupport.SHARED_FOLDERS_TAG, device.tag)
        let directories = try XCTUnwrap((device.share as? VZMultipleDirectoryShare)?.directories)
        // Names that only differ by case get a number; files and missing folders are not shared
        XCTAssertEqual(["Documents", "documents 2", "Photos"].sorted(), directories.keys.sorted())
        XCTAssertEqual(false, directories["Documents"]?.isReadOnly)
        XCTAssertEqual(true, directories["Photos"]?.isReadOnly)
        XCTAssertEqual(otherDocuments, directories["documents 2"]?.url.path)
    }

    func testAllSharedFoldersReadOnly() throws {
        let vm = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, type: MacMulatorConstants.APPLE_VM)
        guard Utils.sharedFoldersBackend(vm) == .virtioFS else { throw XCTSkip("virtio-fs is not supported") }
        vm.sharedFolders = try [SharedFolder(path: makeFolder("Data"), readOnly: false)]
        vm.sharedFoldersReadOnly = true

        XCTAssertEqual(true, VirtualizationFrameworkSupport.createDirectoryShare(vm: vm).directories["Data"]?.isReadOnly)
    }

    func testMacGuestsUseTheAutomountTag() throws {
        guard #available(macOS 13.0, *) else { return }
        let vm = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_SONOMA, type: MacMulatorConstants.APPLE_VM)
        guard Utils.sharedFoldersBackend(vm) == .virtioFS else { throw XCTSkip("virtio-fs is not supported") }

        let device = VirtualizationFrameworkSupport.createDirectorySharingDevices(vm: vm).first as? VZVirtioFileSystemDeviceConfiguration

        XCTAssertEqual(VZVirtioFileSystemDeviceConfiguration.macOSGuestAutomountTag, device?.tag)
    }

    func testQemuVMsShareNoFoldersThroughVirtioFS() throws {
        guard #available(macOS 13.0, *) else { return }
        let vm = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, type: MacMulatorConstants.QEMU_VM)
        vm.sharedFolders = try [SharedFolder(path: makeFolder("Data"), readOnly: false)]

        XCTAssertTrue(VirtualizationFrameworkSupport.createDirectorySharingDevices(vm: vm).isEmpty)
        XCTAssertTrue(VirtualizationFrameworkSupport.createDirectoryShare(vm: vm).directories.isEmpty)
    }

    func testRosettaShareFollowsTheSetting() throws {
        guard #available(macOS 13.0, *) else { return }
        let vm = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, type: MacMulatorConstants.APPLE_VM)
        vm.rosettaEnabled = false
        XCTAssertTrue(VirtualizationFrameworkSupport.createRosettaDevices(vm: vm).isEmpty)
        XCTAssertFalse(VirtualizationFrameworkSupport.isRosettaInstallationNeeded(vm: vm))

        vm.rosettaEnabled = true
        #if arch(arm64)
            guard #available(macOS 14.0, *) else { return }
            let devices = VirtualizationFrameworkSupport.createRosettaDevices(vm: vm)
            switch VZLinuxRosettaDirectoryShare.availability {
            case .installed:
                XCTAssertEqual([VirtualizationFrameworkSupport.ROSETTA_TAG], devices.compactMap { ($0 as? VZVirtioFileSystemDeviceConfiguration)?.tag })
                XCTAssertFalse(VirtualizationFrameworkSupport.isRosettaInstallationNeeded(vm: vm))
            case .notInstalled:
                XCTAssertTrue(devices.isEmpty)
                XCTAssertTrue(VirtualizationFrameworkSupport.isRosettaInstallationNeeded(vm: vm))
            default:
                XCTAssertTrue(devices.isEmpty)
            }
        #else
            XCTAssertTrue(VirtualizationFrameworkSupport.createRosettaDevices(vm: vm).isEmpty)
        #endif
    }

    func testMacOSDevices() throws {
        #if arch(arm64)
            guard #available(macOS 14.0, *) else { throw XCTSkip("Needs macOS 14") }
            let graphics = MacOSVirtualMachineDeviceFactory.createGraphicsDeviceConfiguration(width: 2560, height: 1600, ppi: 220)
            XCTAssertEqual(220, graphics.displays.first?.pixelsPerInch)

            let sonoma = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_SONOMA, type: MacMulatorConstants.APPLE_VM)
            let bigSur = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_BIG_SUR, type: MacMulatorConstants.APPLE_VM)
            XCTAssertTrue(MacOSVirtualMachineDeviceFactory.createKeyboardConfiguration(vm: sonoma) is VZMacKeyboardConfiguration)
            XCTAssertTrue(MacOSVirtualMachineDeviceFactory.createKeyboardConfiguration(vm: bigSur) is VZUSBKeyboardConfiguration)
            XCTAssertEqual(Utils.isTrackpadSupported(sonoma), MacOSVirtualMachineDeviceFactory.createPointingDeviceConfigurations(vm: sonoma).first is VZMacTrackpadConfiguration)
            XCTAssertTrue(MacOSVirtualMachineDeviceFactory.createPointingDeviceConfigurations(vm: bigSur).first is VZUSBScreenCoordinatePointingDeviceConfiguration)
            XCTAssertEqual(2, MacOSVirtualMachineDeviceFactory.createAudioDeviceConfiguration().streams.count)

            let network = MacOSVirtualMachineDeviceFactory.createNetworkDeviceConfiguration(vm: sonoma, macAddress: "52:54:00:aa:bb:cc", device: QemuConstants.ATTACHMENT_NAT, physicalDevice: nil)
            XCTAssertTrue(network.attachment is VZNATNetworkDeviceAttachment)
            XCTAssertEqual("52:54:00:aa:bb:cc", network.macAddress.string)
        #else
            throw XCTSkip("macOS guests need Apple silicon")
        #endif
    }

    private func makeLinuxVM(withDisk: Bool = true) throws -> VirtualMachine {
        let vm = VirtualMachineFactory.makeVirtualMachine(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, type: MacMulatorConstants.APPLE_VM)
        vm.path = root.appendingPathComponent("Linux." + MacMulatorConstants.VM_EXTENSION).path
        vm.memory = 1024
        vm.cpus = 1
        vm.displayResolution = QemuConstants.RES_1280_768
        vm.macAddress = "52:54:00:12:34:56"
        vm.rosettaEnabled = false
        try FileManager.default.createDirectory(atPath: vm.path, withIntermediateDirectories: true)
        if withDisk {
            let disk = VirtualDrive(path: vm.path + "/disk-0.qvd", name: "disk-0", format: QemuConstants.FORMAT_RAW, mediaType: QemuConstants.MEDIATYPE_DISK, size: 1)
            FileManager.default.createFile(atPath: disk.path, contents: nil)
            try FileHandle(forWritingAtPath: disk.path).map { try $0.truncate(atOffset: 64 * 1024 * 1024); try $0.close() }
            vm.addVirtualDrive(disk)
        }
        return vm
    }

    private func makeFolder(_ relativePath: String) throws -> String {
        let url = root.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url.path
    }

    private func machineIdentifierPath(_ vm: VirtualMachine) -> String {
        vm.path + "/" + VirtualizationFrameworkSupport.MACHINE_IDENTIFIER_NAME + "-0"
    }

    private func efiVariableStorePath(_ vm: VirtualMachine) -> String {
        vm.path + "/" + VirtualizationFrameworkSupport.EFI_VARIABLE_STORE_NAME + "-0"
    }
}
