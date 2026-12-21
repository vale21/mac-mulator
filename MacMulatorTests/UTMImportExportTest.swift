//
//  UTMImportExportTest.swift
//  MacMulatorTests
//

@testable import MacMulator
import XCTest

final class UTMImportExportTest: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("UTMImportExportTest " + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    func testLinuxExportWritesAnAppleConfiguration() throws {
        let vm = try makeLinuxVM("Debian")

        let utmPath = try export(vm)

        let configuration = try readConfiguration(utmPath)
        XCTAssertEqual("Apple", configuration.backend)
        XCTAssertEqual(4, configuration.configurationVersion)
        XCTAssertEqual("Debian", configuration.information.name)
        XCTAssertEqual("Linux", configuration.system.boot.operatingSystem)
        XCTAssertEqual(true, configuration.system.boot.hasUefiBoot)
        XCTAssertEqual("efi_vars.fd", configuration.system.boot.efiVariableStoragePath)
        XCTAssertEqual(Data("machine".utf8), configuration.system.genericPlatform?.machineIdentifier)
        XCTAssertNil(configuration.system.macPlatform)
        XCTAssertEqual(3, configuration.system.cpuCount)
        XCTAssertEqual(2048, configuration.system.memorySize)
        XCTAssertEqual(1, configuration.displays?.count)
        XCTAssertEqual(1920, configuration.displays?.first?.widthInPixels)
        XCTAssertEqual(1080, configuration.displays?.first?.heightInPixels)
        XCTAssertEqual("Shared", configuration.networks?.first?.mode)
        XCTAssertEqual("52:54:00:12:34:56", configuration.networks?.first?.macAddress)
        XCTAssertEqual([], configuration.serials?.map(\.mode))

        let drives = try XCTUnwrap(configuration.drives)
        XCTAssertEqual(1, drives.count, "only disks are exported")
        let imageName = try XCTUnwrap(drives.first?.imageName)
        XCTAssertEqual(try XCTUnwrap(drives.first?.identifier) + ".img", imageName)
        XCTAssertEqual(Data("disk".utf8), FileManager.default.contents(atPath: utmPath + "/Data/" + imageName))
        XCTAssertEqual(Data("efi".utf8), FileManager.default.contents(atPath: utmPath + "/Data/efi_vars.fd"))
    }

    func testLinuxExportThenImportKeepsTheVM() throws {
        let original = try makeLinuxVM("Round Trip")
        original.rosettaEnabled = false
        let utmPath = try export(original)

        let vm = try importVM(utmPath)

        XCTAssertEqual(root.appendingPathComponent("Imported/Round Trip." + MacMulatorConstants.VM_EXTENSION).path, vm.path)
        XCTAssertEqual("Round Trip", vm.displayName)
        XCTAssertEqual(QemuConstants.OS_LINUX, vm.os)
        XCTAssertEqual(MacMulatorConstants.APPLE_VM, vm.type)
        XCTAssertEqual(original.architecture, vm.architecture)
        XCTAssertEqual(3, vm.cpus)
        XCTAssertEqual(2048, vm.memory)
        XCTAssertEqual("52:54:00:12:34:56", vm.macAddress)
        XCTAssertEqual(QemuConstants.ATTACHMENT_NAT, vm.networkDevice)
        XCTAssertEqual(false, vm.rosettaEnabled)
        XCTAssertEqual(Data("efi".utf8), FileManager.default.contents(atPath: vm.path + "/efi-var-store-0"))
        XCTAssertEqual(Data("machine".utf8), FileManager.default.contents(atPath: vm.path + "/machine-identifier-0"))

        let disk = try XCTUnwrap(vm.drives.first)
        XCTAssertEqual(1, vm.drives.count)
        XCTAssertEqual("disk-0", disk.name)
        XCTAssertEqual(vm.path + "/disk-0.qvd", disk.path)
        XCTAssertEqual(QemuConstants.FORMAT_RAW, disk.format)
        XCTAssertEqual(QemuConstants.MEDIATYPE_DISK, disk.mediaType)
        XCTAssertFalse(disk.isBlank())
        XCTAssertEqual(Data("disk".utf8), FileManager.default.contents(atPath: disk.path))

        let saved = try XCTUnwrap(VirtualMachine.readFromPlist(vm.path, MacMulatorConstants.INFO_PLIST))
        XCTAssertEqual(["disk-0"], saved.drives.map(\.name))
    }

    func testMacOSExportThenImportKeepsTheVM() throws {
        try XCTSkipUnless(Utils.hostArchitecture() == QemuConstants.HOST_ARM64, "macOS Apple VMs need an Apple silicon Mac")
        let original = try makeMacOSVM("Work Mac")
        let utmPath = try export(original)

        let configuration = try readConfiguration(utmPath)
        XCTAssertEqual("macOS", configuration.system.boot.operatingSystem)
        XCTAssertEqual(Data("hardware".utf8), configuration.system.macPlatform?.hardwareModel)
        XCTAssertEqual(Data("machine".utf8), configuration.system.macPlatform?.machineIdentifier)
        XCTAssertEqual("AuxiliaryStorage", configuration.system.macPlatform?.auxiliaryStoragePath)
        XCTAssertNil(configuration.system.genericPlatform)
        XCTAssertNil(configuration.system.boot.efiVariableStoragePath)
        XCTAssertEqual(Data("auxiliary".utf8), FileManager.default.contents(atPath: utmPath + "/Data/AuxiliaryStorage"))

        let vm = try importVM(utmPath)

        XCTAssertEqual(QemuConstants.OS_MAC, vm.os)
        XCTAssertEqual(QemuConstants.SUB_MAC_LATEST, vm.subtype)
        XCTAssertEqual(MacMulatorConstants.APPLE_VM, vm.type)
        XCTAssertEqual(Data("auxiliary".utf8), FileManager.default.contents(atPath: vm.path + "/auxiliary-storage-0"))
        XCTAssertEqual(Data("hardware".utf8), FileManager.default.contents(atPath: vm.path + "/hardware-model-0"))
        XCTAssertEqual(Data("machine".utf8), FileManager.default.contents(atPath: vm.path + "/machine-identifier-0"))
        XCTAssertEqual(Data("disk".utf8), FileManager.default.contents(atPath: vm.path + "/disk-0.qvd"))
    }

    func testImportMapsBridgedNetworkAndHostCPUs() throws {
        let utmPath = try export(makeLinuxVM("Bridged"))
        try editConfiguration(utmPath) { configuration in
            configuration.system.cpuCount = 0
            configuration.networks = [UTMConfiguration.Network(mode: "Bridged", macAddress: "52:54:00:aa:bb:cc", bridgeInterface: "en0")]
        }

        let vm = try importVM(utmPath)

        XCTAssertEqual(Utils.getCpusForSubType(vm.os, vm.subtype), vm.cpus)
        XCTAssertEqual(QemuConstants.ATTACHMENT_BRIDGED, vm.networkDevice)
        XCTAssertEqual("en0", vm.physicalBridgeNetworkDevice)
        XCTAssertEqual("52:54:00:aa:bb:cc", vm.macAddress)
    }

    func testImportMapsVmnetNetworks() throws {
        let utmPath = try export(makeLinuxVM("Vmnet"))
        for (mode, network) in [("NATNetwork", VmnetNetwork.SHARED_ID), ("Host", VmnetNetwork.HOST_ONLY_ID)] {
            try editConfiguration(utmPath) { $0.networks = [UTMConfiguration.Network(mode: mode, macAddress: "52:54:00:aa:bb:cc", bridgeInterface: nil)] }

            let vm = try importVM(utmPath)

            if Utils.isVmnetSupportedOnHost() {
                XCTAssertEqual(QemuConstants.ATTACHMENT_VMNET, vm.networkDevice)
                XCTAssertEqual(network, vm.vmnetNetworkId)
            } else {
                XCTAssertEqual(QemuConstants.ATTACHMENT_NAT, vm.networkDevice)
            }
            try FileManager.default.removeItem(atPath: vm.path)
        }
    }

    func testExportMapsVmnetNetworks() throws {
        let vm = try makeLinuxVM("Vmnet Export")
        vm.networkDevice = QemuConstants.ATTACHMENT_VMNET
        for (network, mode) in [(VmnetNetwork.SHARED_ID, "NATNetwork"), (VmnetNetwork.HOST_ONLY_ID, "Host"), (VmnetNetwork.ISOLATED_ID, "Host")] {
            vm.vmnetNetworkId = network
            let utmPath = try export(vm)

            XCTAssertEqual(mode, try readConfiguration(utmPath).networks?.first?.mode)
            try FileManager.default.removeItem(atPath: utmPath)
        }
    }

    func testImportWithoutNetworkDisablesTheNetwork() throws {
        let utmPath = try export(makeLinuxVM("Offline"))
        try editConfiguration(utmPath) { $0.networks = [] }

        XCTAssertFalse(try importVM(utmPath).isNetworkEnabled)
    }

    func testImportSkipsRemovableDrives() throws {
        let utmPath = try export(makeLinuxVM("Removable"))
        try editConfiguration(utmPath) { configuration in
            configuration.drives?.insert(UTMConfiguration.Drive(imageName: nil, isReadOnly: true, isNvme: false, identifier: UUID().uuidString), at: 0)
        }

        XCTAssertEqual(["disk-0"], try importVM(utmPath).drives.map(\.name))
    }

    func testAppleConfigurationWithQemuBackendIsNotImported() throws {
        let utmPath = try export(makeLinuxVM("Qemu"))
        try editConfiguration(utmPath) { $0.backend = "QEMU" }

        XCTAssertThrowsError(try importVM(utmPath)) { error in
            guard case VMImportExportError.unsupportedUTMVM = error else { return XCTFail("\(error)") }
        }
    }

    func testKernelBootVMIsNotImported() throws {
        let utmPath = try export(makeLinuxVM("Kernel"))
        try editConfiguration(utmPath) { configuration in
            configuration.system.boot.hasUefiBoot = false
            configuration.system.boot.linuxKernelPath = "vmlinuz"
        }

        XCTAssertThrowsError(try importVM(utmPath)) { error in
            guard case VMImportExportError.utmKernelBoot = error else { return XCTFail("\(error)") }
        }
    }

    func testNewerConfigurationVersionIsNotImported() throws {
        let utmPath = try export(makeLinuxVM("Future"))
        try editConfiguration(utmPath) { $0.configurationVersion = 5 }

        XCTAssertThrowsError(try importVM(utmPath)) { error in
            guard case VMImportExportError.unsupportedUTMVM = error else { return XCTFail("\(error)") }
        }
    }

    func testIncompleteUTMVMIsNotImported() throws {
        let utmPath = try export(makeLinuxVM("Broken"))
        let imageName = try XCTUnwrap(readConfiguration(utmPath).drives?.first?.imageName)
        try FileManager.default.removeItem(atPath: utmPath + "/Data/" + imageName)

        XCTAssertThrowsError(try importVM(utmPath))

        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("Imported/Broken." + MacMulatorConstants.VM_EXTENSION).path))
    }

    func testExportDoesNotOverwriteAnExistingUTMVM() throws {
        let vm = try makeLinuxVM("Twice")
        let utmPath = try export(vm)
        let configuration = try Data(contentsOf: URL(fileURLWithPath: utmPath + "/config.plist"))

        XCTAssertThrowsError(try export(vm))

        XCTAssertEqual(configuration, FileManager.default.contents(atPath: utmPath + "/config.plist"))
    }

    func testFailedExportLeavesNothing() throws {
        let vm = try makeLinuxVM("Missing EFI")
        try FileManager.default.removeItem(atPath: vm.path + "/efi-var-store-0")

        XCTAssertThrowsError(try export(vm))

        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("Exported/Missing EFI.utm").path))
    }

    func testVMWithLinkedDrivesIsNotExported() throws {
        let vm = try makeLinuxVM("Linked")
        vm.drives.first?.backingPath = root.appendingPathComponent("template.qvd").path

        XCTAssertFalse(Utils.isUTMExportSupported(vm))
        XCTAssertThrowsError(try export(vm)) { error in
            guard case VMImportExportError.linkedDrives = error else { return XCTFail("\(error)") }
        }
    }

    func testTemplatesCannotBeExported() throws {
        let vm = try makeLinuxVM("Template")
        vm.type = MacMulatorConstants.APPLE_TEMPLATE_VM

        XCTAssertFalse(Utils.isUTMExportSupported(vm))
    }

    private var hostArchitecture: String {
        Utils.hostArchitecture() == QemuConstants.HOST_ARM64 ? QemuConstants.ARCH_ARM64 : QemuConstants.ARCH_X64
    }

    private func makeLinuxVM(_ name: String) throws -> VirtualMachine {
        let vm = try makeAppleVM(name, os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_LINUX_GENERIC)
        try Data("efi".utf8).write(to: URL(fileURLWithPath: vm.path + "/efi-var-store-0"))
        return vm
    }

    private func makeMacOSVM(_ name: String) throws -> VirtualMachine {
        let vm = try makeAppleVM(name, os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_GOLDEN_GATE)
        try Data("auxiliary".utf8).write(to: URL(fileURLWithPath: vm.path + "/auxiliary-storage-0"))
        try Data("hardware".utf8).write(to: URL(fileURLWithPath: vm.path + "/hardware-model-0"))
        return vm
    }

    private func makeAppleVM(_ name: String, os: String, subtype: String) throws -> VirtualMachine {
        let disk = VirtualDrive(path: "", name: "disk-0", format: QemuConstants.FORMAT_RAW, mediaType: QemuConstants.MEDIATYPE_DISK, size: 1)
        let installMedia = VirtualDrive(path: root.appendingPathComponent("install.iso").path, name: "usb-0", format: QemuConstants.FORMAT_RAW, mediaType: QemuConstants.MEDIATYPE_USB, size: 0)
        let vm = VirtualMachineFactory.makeVirtualMachine(os: os, subtype: subtype, architecture: hostArchitecture, type: MacMulatorConstants.APPLE_VM, drives: [disk, installMedia])
        vm.displayName = name
        vm.cpus = 3
        vm.memory = 2048
        vm.displayResolution = QemuConstants.RES_1920_1080
        vm.macAddress = "52:54:00:12:34:56"
        vm.networkDevice = QemuConstants.ATTACHMENT_NAT
        vm.path = root.appendingPathComponent("VMs/" + name + "." + MacMulatorConstants.VM_EXTENSION).path
        try FileManager.default.createDirectory(atPath: vm.path, withIntermediateDirectories: true)
        disk.path = vm.path + "/disk-0.qvd"
        try Data("disk".utf8).write(to: URL(fileURLWithPath: disk.path))
        try Data("machine".utf8).write(to: URL(fileURLWithPath: vm.path + "/machine-identifier-0"))
        return vm
    }

    private func export(_ vm: VirtualMachine) throws -> String {
        let folder = root.appendingPathComponent("Exported")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try VMImportExportHelper.exportVmToUTM(vm: vm, destinationPath: folder.path)
        return folder.path + "/" + vm.displayName + "." + VMImportExportHelper.UTM_EXTENSION
    }

    private func importVM(_ utmPath: String) throws -> VirtualMachine {
        try VMImportExportHelper.importVmFromUTM(sourcePath: utmPath, into: root.appendingPathComponent("Imported").path)
    }

    private func readConfiguration(_ utmPath: String) throws -> UTMConfiguration {
        try PropertyListDecoder().decode(UTMConfiguration.self, from: Data(contentsOf: URL(fileURLWithPath: utmPath + "/config.plist")))
    }

    private func editConfiguration(_ utmPath: String, _ edit: (inout UTMConfiguration) -> Void) throws {
        var configuration = try readConfiguration(utmPath)
        edit(&configuration)
        try PropertyListEncoder().encode(configuration).write(to: URL(fileURLWithPath: utmPath + "/config.plist"))
    }
}
