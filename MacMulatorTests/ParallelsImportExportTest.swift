//
//  ParallelsImportExportTest.swift
//  MacMulatorTests
//

@testable import MacMulator
import XCTest

final class ParallelsImportExportTest: XCTestCase {
    private var root: URL!
    private var qemu: FakeQemuImg!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("ParallelsImportExportTest " + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        qemu = try FakeQemuImg(in: root)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    func testQemuLinuxExportWritesAParallelsVM() throws {
        let vm = try makeQemuVM("Debian", os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN)

        let pvmPath = try export(vm)

        let configuration = try readConfiguration(pvmPath)
        XCTAssertEqual("Debian", configuration.name)
        XCTAssertEqual("A <test> & description", configuration.description)
        XCTAssertEqual(9, configuration.osType)
        XCTAssertEqual(2310, configuration.osNumber)
        XCTAssertEqual(3, configuration.cpus)
        XCTAssertEqual(2048, configuration.memory)
        XCTAssertEqual(expectedEfiMode(vm), configuration.efiMode)
        XCTAssertEqual(ParallelsConfiguration.SECURE_BOOT_DISABLED, configuration.secureBoot)
        XCTAssertEqual(ParallelsConfiguration.TPM_NONE, configuration.tpmType)
        XCTAssertEqual(ParallelsConfiguration.VIDEO_VIRTIO, configuration.videoType)
        XCTAssertEqual(1, configuration.cdRomCount, "Parallels Tools are installed from a CD")
        XCTAssertEqual(1, configuration.networkAdapters.count)
        XCTAssertEqual(ParallelsConfiguration.NETWORK_SHARED, configuration.networkAdapters.first?.emulatedType)
        XCTAssertEqual(ParallelsConfiguration.ADAPTER_VIRTIO, configuration.networkAdapters.first?.adapterType)
        XCTAssertEqual("525400123456", configuration.networkAdapters.first?.macAddress)
        XCTAssertEqual(ParallelsConfiguration.DEFAULT_ADAPTER_NAME, configuration.networkAdapters.first?.adapterName)

        XCTAssertEqual(["harddisk.hdd"], configuration.hardDisks.map(\.systemName))
        XCTAssertEqual(ParallelsConfiguration.INTERFACE_SATA, configuration.hardDisks.first?.interfaceType)
        let imageName = "harddisk.hdd.0." + ParallelsConfiguration.BASE_IMAGE_GUID + ".hds"
        let hddPath = pvmPath + "/harddisk.hdd"
        XCTAssertEqual(Data("disk-0".utf8), FileManager.default.contents(atPath: hddPath + "/" + imageName))
        XCTAssertEqual(Data(), FileManager.default.contents(atPath: hddPath + "/harddisk.hdd"))
        let descriptor = try XCTUnwrap(FileManager.default.contents(atPath: hddPath + "/DiskDescriptor.xml"))
        let image = try XCTUnwrap(ParallelsConfiguration.diskImage(descriptor: descriptor))
        XCTAssertEqual(imageName, image.fileName)
        XCTAssertTrue(image.isCompressed)

        let conversion = try XCTUnwrap(qemu.invocations.first)
        XCTAssertTrue(conversion.contains("parallels"), "\(conversion)")
    }

    func testExportKeepsTheBootDiskFirstAndNVMeInterface() throws {
        let vm = try makeQemuVM("Disks", os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_LINUX_GENERIC)
        let data = try addDrive(to: vm, name: "nvme-1", mediaType: QemuConstants.MEDIATYPE_NVME)
        data.isBootDrive = true

        let configuration = try readConfiguration(export(vm))

        XCTAssertEqual(["harddisk.hdd", "harddisk1.hdd"], configuration.hardDisks.map(\.systemName))
        XCTAssertEqual([ParallelsConfiguration.INTERFACE_NVME, ParallelsConfiguration.INTERFACE_SATA], configuration.hardDisks.map(\.interfaceType))
        XCTAssertEqual(Data("nvme-1".utf8), FileManager.default.contents(atPath: root.appendingPathComponent("Exported/Disks.pvm/harddisk.hdd/harddisk.hdd.0." + ParallelsConfiguration.BASE_IMAGE_GUID + ".hds").path))
    }

    func testExportProgressWeighsEachDiskByItsSize() throws {
        let vm = try makeQemuVM("Progress", os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_LINUX_GENERIC)
        let second = try addDrive(to: vm, name: "disk-1", mediaType: QemuConstants.MEDIATYPE_DISK)
        try Data(count: 300).write(to: URL(fileURLWithPath: vm.drives[0].path))
        try Data(count: 100).write(to: URL(fileURLWithPath: second.path))
        let folder = root.appendingPathComponent("Exported")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let lock = NSLock()
        var progress: [Double] = []

        try VMImportExportHelper.exportVmToParallels(vm: vm, destinationPath: folder.path, progress: { value in lock.withLock { progress.append(value) } })

        let reported = lock.withLock { progress }
        XCTAssertTrue(reported.contains(37.5), "\(reported)")
        XCTAssertTrue(reported.contains(75), "\(reported)")
        XCTAssertTrue(reported.contains(87.5), "\(reported)")
        XCTAssertEqual(100, reported.last)
        XCTAssertEqual(reported, reported.sorted())
    }

    func testImportProgressReachesTheEnd() throws {
        let pvmPath = try makeParallelsVM("Progress", configuration: Self.windows11Configuration)
        let lock = NSLock()
        var progress: [Double] = []

        _ = try VMImportExportHelper.importVmFromParallels(sourcePath: pvmPath, into: root.appendingPathComponent("Imported").path, qemuPath: qemu.path, progress: { value in lock.withLock { progress.append(value) } })

        let reported = lock.withLock { progress }
        XCTAssertTrue(reported.contains(50), "\(reported)")
        XCTAssertEqual(100, reported.last)
    }

    func testWindows11ExportHasSecureBootAndTPM() throws {
        let vm = try makeQemuVM("Windows", os: QemuConstants.OS_WIN, subtype: QemuConstants.SUB_WINDOWS_11, architecture: QemuConstants.ARCH_X64, mediaType: QemuConstants.MEDIATYPE_NVME)
        vm.bootMode = QemuConstants.BOOT_UEFI_SECURE
        vm.networkDevice = QemuConstants.NETWORK_E1000

        let configuration = try readConfiguration(export(vm))

        XCTAssertEqual(8, configuration.osType)
        XCTAssertEqual(2067, configuration.osNumber)
        XCTAssertEqual(ParallelsConfiguration.SECURE_BOOT_ENABLED, configuration.secureBoot)
        XCTAssertEqual(ParallelsConfiguration.TPM_2, configuration.tpmType)
        XCTAssertEqual(ParallelsConfiguration.VIDEO_PARALLELS, configuration.videoType)
        XCTAssertEqual(ParallelsConfiguration.ADAPTER_E1000, configuration.networkAdapters.first?.adapterType)
        XCTAssertEqual(ParallelsConfiguration.INTERFACE_NVME, configuration.hardDisks.first?.interfaceType)
    }

    func testBiosExportDisablesEfiOnIntelOnly() throws {
        let vm = try makeQemuVM("BIOS", os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_LINUX_GENERIC)
        vm.bootMode = QemuConstants.BOOT_BIOS

        let configuration = try readConfiguration(export(vm))

        let expected = vm.architecture == QemuConstants.ARCH_X64 ? ParallelsConfiguration.EFI_DISABLED : ParallelsConfiguration.EFI_ARM64
        XCTAssertEqual(expected, configuration.efiMode, "ARM guests always boot with UEFI")
    }

    func testExportUsesTheDefaultsOfParallelsForUSBAndHypervisor() throws {
        let vm = try makeQemuVM("Defaults", os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN)

        let document = try XMLDocument(data: Data(contentsOf: URL(fileURLWithPath: export(vm) + "/config.pvs")))

        let expectedHypervisor = vm.architecture == QemuConstants.ARCH_X64 ? ParallelsConfiguration.HYPERVISOR_PARALLELS : ParallelsConfiguration.HYPERVISOR_APPLE
        XCTAssertEqual(["1"], try document.nodes(forXPath: "/ParallelsVirtualMachine/Settings/UsbController/XhcEnabled").map { $0.stringValue ?? "" })
        XCTAssertEqual([String(expectedHypervisor)], try document.nodes(forXPath: "/ParallelsVirtualMachine/Settings/Runtime/HypervisorType").map { $0.stringValue ?? "" })
        XCTAssertEqual([String(ParallelsConfiguration.NETWORK_BUS_PCI)], try document.nodes(forXPath: "/ParallelsVirtualMachine/Settings/Runtime/NetworkBusType").map { $0.stringValue ?? "" }, "Parallels puts the network card of new VMs on PCI")
    }

    func testExportMapsNetworkModes() throws {
        let vm = try makeQemuVM("Network", os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_LINUX_GENERIC)
        vm.networkMode = QemuConstants.NETWORK_MODE_BRIDGED
        XCTAssertEqual(ParallelsConfiguration.NETWORK_BRIDGED, try readConfiguration(export(vm, into: "Bridged")).networkAdapters.first?.emulatedType)

        vm.networkMode = QemuConstants.NETWORK_MODE_VMNET
        vm.vmnetNetworkId = VmnetNetwork.HOST_ONLY_ID
        XCTAssertEqual(ParallelsConfiguration.NETWORK_HOST_ONLY, try readConfiguration(export(vm, into: "Host")).networkAdapters.first?.emulatedType)

        vm.networkEnabled = false
        XCTAssertEqual(0, try readConfiguration(export(vm, into: "None")).networkAdapters.count)
    }

    func testAppleLinuxExportKeepsRosetta() throws {
        let vm = try makeQemuVM("Apple Linux", os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_LINUX_GENERIC)
        vm.type = MacMulatorConstants.APPLE_VM
        vm.networkDevice = QemuConstants.ATTACHMENT_BRIDGED
        vm.rosettaEnabled = true

        let configuration = try readConfiguration(export(vm))

        XCTAssertTrue(configuration.isRosettaEnabled)
        XCTAssertEqual(expectedEfiMode(vm), configuration.efiMode)
        XCTAssertEqual(ParallelsConfiguration.ADAPTER_VIRTIO, configuration.networkAdapters.first?.adapterType)
        XCTAssertEqual(ParallelsConfiguration.NETWORK_BRIDGED, configuration.networkAdapters.first?.emulatedType)
        XCTAssertEqual(1, configuration.hardDisks.count)
    }

    func testExportThenImportKeepsTheVM() throws {
        let original = try makeQemuVM("Round Trip", os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_UBUNTU)
        let pvmPath = try export(original)
        // The converted image is a fake one, without a size
        let descriptorPath = pvmPath + "/harddisk.hdd/DiskDescriptor.xml"
        try String(contentsOfFile: descriptorPath, encoding: .utf8)
            .replacingOccurrences(of: "<Disk_size>0</Disk_size>", with: "<Disk_size>2097152</Disk_size>")
            .write(toFile: descriptorPath, atomically: true, encoding: .utf8)

        let vm = try importVM(pvmPath)

        XCTAssertEqual(root.appendingPathComponent("Imported/Round Trip." + MacMulatorConstants.VM_EXTENSION).path, vm.path)
        XCTAssertEqual("Round Trip", vm.displayName)
        XCTAssertEqual("A <test> & description", vm.description)
        XCTAssertEqual(MacMulatorConstants.QEMU_VM, vm.type)
        XCTAssertEqual(QemuConstants.OS_LINUX, vm.os)
        XCTAssertEqual(QemuConstants.SUB_UBUNTU, vm.subtype)
        XCTAssertEqual(Utils.getPreferredArchitecture(), vm.architecture)
        XCTAssertEqual(3, vm.cpus)
        XCTAssertEqual(2048, vm.memory)
        XCTAssertEqual(QemuConstants.BOOT_UEFI, vm.bootMode)
        XCTAssertEqual("52:54:00:12:34:56", vm.macAddress)
        XCTAssertEqual(QemuConstants.NETWORK_MODE_USER, vm.networkMode)
        XCTAssertEqual(QemuConstants.NETWORK_VIRTIO_NET_PCI, vm.networkDevice)

        let disk = try XCTUnwrap(vm.drives.first)
        XCTAssertEqual(1, vm.drives.count)
        XCTAssertEqual("disk-0", disk.name)
        XCTAssertEqual(vm.path + "/disk-0." + MacMulatorConstants.DISK_EXTENSION, disk.path)
        XCTAssertEqual(QemuConstants.FORMAT_QCOW2, disk.format)
        XCTAssertEqual(QemuConstants.MEDIATYPE_DISK, disk.mediaType)
        XCTAssertFalse(disk.isBlank())
        XCTAssertTrue(disk.isBootDrive)
        XCTAssertEqual(1, disk.size)
        XCTAssertEqual(Data("disk-0".utf8), FileManager.default.contents(atPath: disk.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: vm.path + "/" + MacMulatorConstants.INFO_PLIST))

        let conversion = try XCTUnwrap(qemu.invocations.last)
        XCTAssertEqual(["convert", "-p", "-f", "parallels", "-O", "qcow2"], Array(conversion.prefix(6)))
    }

    func testIntelMacExportIsTheDiskAlone() throws {
        let vm = try makeQemuVM("Big Sur", os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_BIG_SUR, architecture: QemuConstants.ARCH_X64, mediaType: QemuConstants.MEDIATYPE_NVME)
        try addDrive(to: vm, name: QemuConstants.MEDIATYPE_OPENCORE + "-0", mediaType: QemuConstants.MEDIATYPE_OPENCORE)

        let configuration = try readConfiguration(export(vm))

        XCTAssertEqual(ParallelsConfiguration.OS_TYPE_MAC, configuration.osType)
        XCTAssertEqual(ParallelsConfiguration.OS_NUMBER_MAC_GENERIC, configuration.osNumber)
        XCTAssertEqual(ParallelsConfiguration.EFI_X64, configuration.efiMode)
        XCTAssertEqual(1, configuration.hardDisks.count, "Parallels boots macOS without OpenCore")
        XCTAssertEqual(ParallelsConfiguration.INTERFACE_SATA, configuration.hardDisks.first?.interfaceType, "macOS does not boot from the NVMe controller of Parallels")
        XCTAssertEqual(ParallelsConfiguration.VIDEO_APPLE, configuration.videoType)
    }

    func testExportPicksUHCIAndSoundCardByGuest() throws {
        let mac = try makeQemuVM("Sequoia", os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_SEQUOIA, architecture: QemuConstants.ARCH_X64)
        let intelWindows = try makeQemuVM("Windows x64", os: QemuConstants.OS_WIN, subtype: QemuConstants.SUB_WINDOWS_11, architecture: QemuConstants.ARCH_X64)
        let armLinux = try makeQemuVM("Debian ARM", os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_ARM64)

        for (vm, uhci, sound) in [(mac, "1", ParallelsConfiguration.SOUND_HD_AUDIO), (intelWindows, "0", ParallelsConfiguration.SOUND_AC97), (armLinux, "0", ParallelsConfiguration.SOUND_HD_AUDIO)] {
            let document = try XMLDocument(data: Data(contentsOf: URL(fileURLWithPath: export(vm, into: vm.displayName) + "/config.pvs")))
            XCTAssertEqual([uhci], try document.nodes(forXPath: "/ParallelsVirtualMachine/Settings/UsbController/UhcEnabled").map { $0.stringValue ?? "" }, vm.displayName)
            XCTAssertEqual([String(sound)], try document.nodes(forXPath: "/ParallelsVirtualMachine/Hardware/Sound/AdvancedType").map { $0.stringValue ?? "" }, vm.displayName)
        }
    }

    func testAppleGraphicsAreForBigSurAndLater() {
        let videoType = { ParallelsConfiguration.videoType(os: QemuConstants.OS_MAC, subtype: $0) }
        XCTAssertEqual(ParallelsConfiguration.VIDEO_PARALLELS, videoType(QemuConstants.SUB_MAC_CATALINA))
        XCTAssertEqual(ParallelsConfiguration.VIDEO_APPLE, videoType(QemuConstants.SUB_MAC_BIG_SUR))
        XCTAssertEqual(ParallelsConfiguration.VIDEO_APPLE, videoType(QemuConstants.SUB_MAC_LATEST))
        XCTAssertEqual(ParallelsConfiguration.VIDEO_PARALLELS, videoType(QemuConstants.SUB_MAC_GENERIC))
    }

    func testIntelMacImportGetsOpenCore() throws {
        let pvmPath = try makeParallelsVM("Big Sur", configuration: Self.windows11Configuration
            .replacingOccurrences(of: "<OsType>8</OsType>", with: "<OsType>7</OsType>")
            .replacingOccurrences(of: "<OsNumber>2067</OsNumber>", with: "<OsNumber>1795</OsNumber>")
            .replacingOccurrences(of: "<EfiEnabled>5</EfiEnabled>", with: "<EfiEnabled>1</EfiEnabled>"))

        guard Utils.QEMU_MAC_GUESTS_SUPPORTED else {
            XCTAssertThrowsError(try importVM(pvmPath)) { error in
                guard case let VMImportExportError.parallelsMacUnsupported(name) = error else {
                    return XCTFail("\(error)")
                }
                XCTAssertEqual("Big Sur." + VMImportExportHelper.PARALLELS_VM_EXTENSION, name)
            }
            return
        }
        let vm = try importVM(pvmPath)

        XCTAssertEqual(QemuConstants.OS_MAC, vm.os)
        XCTAssertEqual(QemuConstants.ARCH_X64, vm.architecture, "Parallels has macOS .pvm guests on Intel only")
        XCTAssertEqual(QemuConstants.ARCH_X64, Utils.getArchitectureForSubType(vm.os, vm.subtype))
        XCTAssertEqual(QemuConstants.BOOT_UEFI, vm.bootMode, "OpenCore does not boot with Secure Boot")
        XCTAssertEqual(Utils.getNetworkForSubType(vm.os, vm.subtype, MacMulatorConstants.QEMU_VM), vm.networkDevice)
        XCTAssertEqual([Utils.getMediaTypeForSubType(vm.os, vm.subtype), QemuConstants.MEDIATYPE_OPENCORE], vm.drives.map(\.mediaType))
    }

    func testImportParsesAParallelsDesktopConfiguration() throws {
        let pvmPath = try makeParallelsVM("Windows 11", configuration: Self.windows11Configuration)

        let vm = try importVM(pvmPath)

        XCTAssertEqual("Windows 11", vm.displayName)
        XCTAssertEqual("Automatically imported from Parallels VM", vm.description)
        XCTAssertEqual(QemuConstants.OS_WIN, vm.os)
        XCTAssertEqual(QemuConstants.SUB_WINDOWS_11, vm.subtype)
        XCTAssertEqual(4, vm.cpus)
        XCTAssertEqual(6144, vm.memory)
        XCTAssertEqual(QemuConstants.BOOT_UEFI_SECURE, vm.bootMode)
        XCTAssertEqual("00:1c:42:b3:3d:29", vm.macAddress)
        XCTAssertEqual(Utils.getNetworkForSubType(vm.os, vm.subtype, MacMulatorConstants.QEMU_VM), vm.networkDevice, "the virtio drivers of Parallels are not those of QEMU")
        XCTAssertFalse(vm.drives.contains { $0.name.contains("windows-drivers") }, "an installed Windows needs no drivers disc")

        let disk = try XCTUnwrap(vm.drives.first { $0.mediaType == QemuConstants.MEDIATYPE_NVME })
        XCTAssertEqual("nvme-0", disk.name)
        XCTAssertEqual(256, disk.size)
        XCTAssertEqual(Data("windows".utf8), FileManager.default.contents(atPath: disk.path))
        XCTAssertEqual(1, vm.drives.filter { $0.mediaType == QemuConstants.MEDIATYPE_NVME || $0.mediaType == QemuConstants.MEDIATYPE_DISK }.count, "CD-ROMs are not imported")
    }

    func testImportOfPlainDiskConvertsFromRaw() throws {
        let pvmPath = try makeParallelsVM("Plain", configuration: Self.windows11Configuration, imageType: "Plain")

        _ = try importVM(pvmPath)

        let conversion = try XCTUnwrap(qemu.invocations.last)
        XCTAssertEqual(["convert", "-p", "-f", "raw", "-O", "qcow2"], Array(conversion.prefix(6)))
    }

    func testImportMapsBridgedAndHostOnlyNetworks() throws {
        let bridged = Self.windows11Configuration.replacingOccurrences(of: "<EmulatedType>1</EmulatedType>\n         <AdapterNumber>", with: "<EmulatedType>2</EmulatedType>\n         <AdapterNumber>")
        let vm = try importVM(makeParallelsVM("Bridged", configuration: bridged))
        XCTAssertEqual(QemuConstants.NETWORK_MODE_BRIDGED, vm.networkMode)

        let hostOnly = Self.windows11Configuration.replacingOccurrences(of: "<EmulatedType>1</EmulatedType>\n         <AdapterNumber>", with: "<EmulatedType>0</EmulatedType>\n         <AdapterNumber>")
        let hostOnlyVM = try importVM(makeParallelsVM("Host", configuration: hostOnly))
        if Utils.isVmnetSupportedOnHost() {
            XCTAssertEqual(QemuConstants.NETWORK_MODE_VMNET, hostOnlyVM.networkMode)
            XCTAssertEqual(VmnetNetwork.HOST_ONLY_ID, hostOnlyVM.vmnetNetworkId)
        } else {
            XCTAssertEqual(QemuConstants.NETWORK_MODE_USER, hostOnlyVM.networkMode)
        }
    }

    func testDiskWithSnapshotsIsNotImported() throws {
        let pvmPath = try makeParallelsVM("Snapshots", configuration: Self.windows11Configuration, images: 2)

        XCTAssertThrowsError(try importVM(pvmPath)) { error in
            guard case let VMImportExportError.parallelsDiskUnsupported(name) = error else {
                return XCTFail("\(error)")
            }
            XCTAssertEqual("harddisk.hdd", name)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("Imported/Snapshots." + MacMulatorConstants.VM_EXTENSION).path), "a failed import leaves nothing")
    }

    func testFolderWithoutConfigurationIsNotImported() throws {
        let path = root.appendingPathComponent("Parallels/Broken." + VMImportExportHelper.PARALLELS_VM_EXTENSION).path
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        try Data("not xml".utf8).write(to: URL(fileURLWithPath: path + "/config.pvs"))

        XCTAssertThrowsError(try importVM(path)) { error in
            guard case VMImportExportError.notParallelsVM = error else {
                return XCTFail("\(error)")
            }
        }
    }

    func testFailedExportLeavesNothing() throws {
        let vm = try makeQemuVM("Failing", os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN)
        try qemu.fail(exitCode: 1, message: "qemu-img failed")

        XCTAssertThrowsError(try export(vm))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("Exported/Failing.pvm").path))
        XCTAssertEqual([], try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("Exported").path))
    }

    func testCancelledExportLeavesNothing() throws {
        let vm = try makeQemuVM("Cancelled", os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN)
        let folder = root.appendingPathComponent("Exported")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let operation = ImportExportOperation()

        XCTAssertThrowsError(try VMImportExportHelper.exportVmToParallels(vm: vm, destinationPath: folder.path, operation: operation, progress: { _ in operation.cancel() })) { error in
            XCTAssertEqual(.userCancelled, (error as? CocoaError)?.code)
        }
        XCTAssertEqual([], try FileManager.default.contentsOfDirectory(atPath: folder.path))
    }

    func testCancelledImportLeavesNothingAndCanBeRepeated() throws {
        let pvmPath = try makeParallelsVM("Cancelled", configuration: Self.windows11Configuration)
        let folder = root.appendingPathComponent("Imported")
        let operation = ImportExportOperation()

        XCTAssertThrowsError(try VMImportExportHelper.importVmFromParallels(sourcePath: pvmPath, into: folder.path, qemuPath: qemu.path, operation: operation, progress: { _ in operation.cancel() })) { error in
            XCTAssertEqual(.userCancelled, (error as? CocoaError)?.code)
        }
        XCTAssertEqual([], try FileManager.default.contentsOfDirectory(atPath: folder.path))

        // What a MacMulator that was killed leaves behind is not in the way
        try FileManager.default.createDirectory(at: folder.appendingPathComponent(".Cancelled." + MacMulatorConstants.VM_EXTENSION + ".partial/tpm"), withIntermediateDirectories: true)
        let vm = try importVM(pvmPath)
        XCTAssertEqual([(vm.path as NSString).lastPathComponent], try FileManager.default.contentsOfDirectory(atPath: folder.path))
        XCTAssertTrue(vm.drives.allSatisfy { $0.path.hasPrefix(vm.path + "/") })
    }

    func testExportDoesNotReplaceAnExistingVM() throws {
        let vm = try makeQemuVM("Existing", os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN)
        let path = try export(vm)
        try Data("mine".utf8).write(to: URL(fileURLWithPath: path + "/note.txt"))

        XCTAssertThrowsError(try export(vm))
        XCTAssertEqual(Data("mine".utf8), FileManager.default.contents(atPath: path + "/note.txt"))
    }

    func testExportDetectsTheUnknownFormatOfADrive() throws {
        let vm = try makeQemuVM("Unknown", os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN)
        vm.drives[0].format = QemuConstants.FORMAT_UNKNOWN
        try qemu.setJSONInfo(#"{"format": "qcow2", "virtual-size": 1073741824}"#)

        _ = try export(vm)

        let conversion = try XCTUnwrap(qemu.invocations.first { $0.first == "convert" })
        XCTAssertEqual(["convert", "-p", "-f", "qcow2", "-O", "parallels"], Array(conversion.prefix(6)))
    }

    func testExportWithoutABootModeUsesTheOneOfTheProfile() throws {
        let vm = try makeQemuVM("Windows 10", os: QemuConstants.OS_WIN, subtype: QemuConstants.SUB_WINDOWS_10, architecture: QemuConstants.ARCH_X64)
        vm.bootMode = nil
        XCTAssertEqual(ParallelsConfiguration.EFI_DISABLED, try readConfiguration(export(vm)).efiMode)

        let windows11 = try makeQemuVM("Windows 11", os: QemuConstants.OS_WIN, subtype: QemuConstants.SUB_WINDOWS_11, architecture: QemuConstants.ARCH_X64)
        windows11.bootMode = nil
        let configuration = try readConfiguration(export(windows11))
        XCTAssertEqual(ParallelsConfiguration.EFI_X64, configuration.efiMode)
        XCTAssertEqual(ParallelsConfiguration.SECURE_BOOT_ENABLED, configuration.secureBoot)
    }

    func testImageOutsideItsDiskIsNotImported() throws {
        let secret = root.appendingPathComponent("secret.txt")
        try Data("secret".utf8).write(to: secret)
        for (name, imageName) in [("Traversal", "../../../secret.txt"), ("Absolute", secret.path)] {
            let pvmPath = try makeParallelsVM(name, configuration: Self.windows11Configuration, imageType: "Plain", imageName: imageName)
            assertDiskOutside(pvmPath)
        }

        let linked = try makeParallelsVM("Linked", configuration: Self.windows11Configuration, imageType: "Plain")
        let image = linked + "/harddisk.hdd/harddisk.hdd.0." + ParallelsConfiguration.BASE_IMAGE_GUID + ".hds"
        try FileManager.default.removeItem(atPath: image)
        try FileManager.default.createSymbolicLink(atPath: image, withDestinationPath: secret.path)
        assertDiskOutside(linked)
    }

    func testExternalDiskNeedsToBeAllowed() throws {
        let other = try makeParallelsVM("Other", configuration: Self.windows11Configuration) + "/harddisk.hdd"
        let relative = try makeParallelsVM("Relative", configuration: Self.windows11Configuration.replacingOccurrences(of: "<SystemName>harddisk.hdd<", with: "<SystemName>../Other.pvm/harddisk.hdd<"))
        XCTAssertEqual([], VMImportExportHelper.checkParallelsImport(sourcePath: relative).externalDisks)
        assertDiskOutside(relative)

        let external = try makeParallelsVM("External", configuration: Self.windows11Configuration.replacingOccurrences(of: "<SystemName>harddisk.hdd<", with: "<SystemName>" + other + "<"))
        let externalDisks = VMImportExportHelper.checkParallelsImport(sourcePath: external).externalDisks
        XCTAssertEqual(1, externalDisks.count)
        assertDiskOutside(external)

        let vm = try VMImportExportHelper.importVmFromParallels(sourcePath: external, into: root.appendingPathComponent("Imported").path, qemuPath: qemu.path, allowedExternalDisks: externalDisks)
        XCTAssertEqual(Data("windows".utf8), try FileManager.default.contents(atPath: XCTUnwrap(vm.drives.first).path))
    }

    func testImportCheckWarnsAboutTheTPM() throws {
        XCTAssertTrue(try VMImportExportHelper.checkParallelsImport(sourcePath: makeParallelsVM("TPM", configuration: Self.windows11Configuration)).losesTPMState)
        let withoutTPM = Self.windows11Configuration.replacingOccurrences(of: "<Type>201</Type>", with: "<Type>0</Type>")
        XCTAssertFalse(try VMImportExportHelper.checkParallelsImport(sourcePath: makeParallelsVM("No TPM", configuration: withoutTPM)).losesTPMState)
        let linux = Self.windows11Configuration.replacingOccurrences(of: "<OsType>8</OsType>", with: "<OsType>9</OsType>")
        XCTAssertTrue(try VMImportExportHelper.checkParallelsImport(sourcePath: makeParallelsVM("Linux TPM", configuration: linux)).losesTPMState, "any guest can keep keys in the TPM")
    }

    func testUnknownFirmwareIsNotImportedWhileAMissingOneIsOfThisMac() throws {
        for (name, value) in [("Future", "9"), ("Damaged", "arm")] {
            let configuration = Self.windows11Configuration.replacingOccurrences(of: "<EfiEnabled>5<", with: "<EfiEnabled>" + value + "<")
            XCTAssertThrowsError(try importVM(makeParallelsVM(name, configuration: configuration)), name) { error in
                guard case VMImportExportError.parallelsFirmwareUnknown = error else {
                    return XCTFail("\(error)")
                }
            }
        }
        for (name, element) in [("Missing", ""), ("Empty", "<EfiEnabled></EfiEnabled>")] {
            let configuration = Self.windows11Configuration.replacingOccurrences(of: "<EfiEnabled>5</EfiEnabled>", with: element)
            XCTAssertEqual(Utils.getPreferredArchitecture(), try importVM(makeParallelsVM(name, configuration: configuration)).architecture, name)
        }
    }

    func testUnknownImageTypeOrInvalidSizeIsNotImported() throws {
        let noSize = Self.windows11Configuration.replacingOccurrences(of: "<Size>262144</Size>", with: "<Size>0</Size>")
        for pvmPath in try [
            makeParallelsVM("Unknown Type", configuration: Self.windows11Configuration, imageType: "Expanding"),
            makeParallelsVM("Missing Type", configuration: Self.windows11Configuration, imageType: ""),
            makeParallelsVM("No Size", configuration: noSize, sectors: "0"),
            makeParallelsVM("Negative Size", configuration: Self.windows11Configuration, sectors: "-8"),
            makeParallelsVM("Huge Size", configuration: Self.windows11Configuration, sectors: "9000000000000000"),
        ] {
            assertDiskInvalid(pvmPath)
        }
    }

    func testImageSmallerThanItsDescriptionIsNotImported() throws {
        // The fake qemu-img copies the image: a qcow2 header gives the size of the converted disk
        let header: (Int64) -> Data = { size in
            var data = Data([0x51, 0x46, 0x49, 0xFB]) + Data(count: 20)
            withUnsafeBytes(of: size.bigEndian) { data.append(contentsOf: $0) }
            return data
        }
        let imageName = "/harddisk.hdd/harddisk.hdd.0." + ParallelsConfiguration.BASE_IMAGE_GUID + ".hds"

        let truncated = try makeParallelsVM("Truncated", configuration: Self.windows11Configuration)
        try header(1 << 30).write(to: URL(fileURLWithPath: truncated + imageName))
        assertDiskInvalid(truncated)

        // The configuration still has the size from before the disk was resized
        let resized = try makeParallelsVM("Resized", configuration: Self.windows11Configuration)
        try header(300 << 30).write(to: URL(fileURLWithPath: resized + imageName))
        XCTAssertEqual(300, try importVM(resized).drives.first?.size)
    }

    func testImportKeepsTheBootOrder() throws {
        let secondDisk = """
        <Hdd id="1" dyn_lists="Partition 0"><Index>1</Index><Enabled>1</Enabled><EmulatedType>1</EmulatedType><SystemName>boot.hdd</SystemName><InterfaceType>2</InterfaceType><Size>262144</Size></Hdd>
        <NetworkAdapter
        """
        let bootingOrder = """
        <BootingOrder>
        <BootDevice><Index>0</Index><Type>6</Type><BootingNumber>2</BootingNumber><InUse>1</InUse></BootDevice>
        <BootDevice><Index>0</Index><Type>5</Type><BootingNumber>0</BootingNumber><InUse>1</InUse></BootDevice>
        <BootDevice><Index>1</Index><Type>6</Type><BootingNumber>1</BootingNumber><InUse>1</InUse></BootDevice>
        </BootingOrder>
        <Bios
        """
        let pvmPath = try makeParallelsVM("Boot Order", configuration: Self.windows11Configuration
            .replacingOccurrences(of: "<NetworkAdapter", with: secondDisk)
            .replacingOccurrences(of: "<Bios", with: bootingOrder))
        try FileManager.default.copyItem(atPath: pvmPath + "/harddisk.hdd", toPath: pvmPath + "/boot.hdd")
        try Data("boot".utf8).write(to: URL(fileURLWithPath: pvmPath + "/boot.hdd/harddisk.hdd.0." + ParallelsConfiguration.BASE_IMAGE_GUID + ".hds"))

        let vm = try importVM(pvmPath)

        XCTAssertEqual([Data("boot".utf8), Data("windows".utf8)], vm.drives.map { FileManager.default.contents(atPath: $0.path) })
        XCTAssertEqual([true, false], vm.drives.map(\.isBootDrive))
    }

    func testIntelGuestStaysAnIntelOne() throws {
        let efi = Self.windows11Configuration.replacingOccurrences(of: "<EfiEnabled>5<", with: "<EfiEnabled>1<")
        let windows11 = try importVM(makeParallelsVM("Windows 11 x64", configuration: efi))
        XCTAssertEqual(QemuConstants.ARCH_X64, windows11.architecture)
        XCTAssertEqual(QemuConstants.SUB_WINDOWS_11, windows11.subtype)
        XCTAssertEqual(QemuConstants.BOOT_UEFI_SECURE, windows11.bootMode)
        XCTAssertEqual(QemuConstants.NETWORK_E1000, windows11.networkDevice)
        XCTAssertNotEqual(QemuConstants.VGA_RAMFB, windows11.videoDevice)

        let bios = Self.windows11Configuration.replacingOccurrences(of: "<EfiEnabled>5<", with: "<EfiEnabled>0<")
        let windows7 = try importVM(makeParallelsVM("Windows 7", configuration: bios.replacingOccurrences(of: "<OsNumber>2067<", with: "<OsNumber>2059<")))
        XCTAssertEqual(QemuConstants.ARCH_X64, windows7.architecture)
        XCTAssertEqual(QemuConstants.SUB_WINDOWS_7, windows7.subtype)
        XCTAssertEqual(QemuConstants.BOOT_BIOS, windows7.bootMode)
        XCTAssertEqual(QemuConstants.MEDIATYPE_DISK, windows7.drives.first?.mediaType)

        let windowsXP = try importVM(makeParallelsVM("Windows XP", configuration: bios.replacingOccurrences(of: "<OsNumber>2067<", with: "<OsNumber>2055<")))
        XCTAssertEqual(QemuConstants.ARCH_X86, windowsXP.architecture)
        XCTAssertEqual(QemuConstants.SUB_WINDOWS_XP, windowsXP.subtype)
        XCTAssertEqual(QemuConstants.BOOT_BIOS, windowsXP.bootMode)
        XCTAssertEqual(QemuConstants.MEDIATYPE_DISK, windowsXP.drives.first?.mediaType)
    }

    func testARMGuestStaysAnARMOne() throws {
        let vm = try importVM(makeParallelsVM("Windows ARM", configuration: Self.windows11Configuration))
        XCTAssertEqual(QemuConstants.ARCH_ARM64, vm.architecture)
        XCTAssertEqual(QemuConstants.VGA_RAMFB, vm.videoDevice)
        XCTAssertEqual(QemuConstants.SUB_WINDOWS_11, ParallelsConfiguration.guestOS(osType: 8, osNumber: 2063, architecture: QemuConstants.ARCH_ARM64).subtype)
        XCTAssertEqual(QemuConstants.SUB_LINUX_GENERIC, ParallelsConfiguration.guestOS(osType: 9, osNumber: 2321, architecture: QemuConstants.ARCH_ARM64).subtype)
        XCTAssertEqual(QemuConstants.SUB_DEBIAN, ParallelsConfiguration.guestOS(osType: 9, osNumber: 2310, architecture: QemuConstants.ARCH_X64).subtype)
    }

    func testOnlyWindowsVersionsWithADriverGetNVMe() {
        let mediaType = { ParallelsConfiguration.importedMediaType(os: QemuConstants.OS_WIN, subtype: $0, interfaceType: ParallelsConfiguration.INTERFACE_SATA) }
        for subtype in [QemuConstants.SUB_WINDOWS_8_1, QemuConstants.SUB_WINDOWS_10, QemuConstants.SUB_WINDOWS_11] {
            XCTAssertEqual(QemuConstants.MEDIATYPE_NVME, mediaType(subtype), subtype)
        }
        for subtype in [QemuConstants.SUB_WINDOWS_8, QemuConstants.SUB_WINDOWS_7, QemuConstants.SUB_WINDOWS_VISTA, QemuConstants.SUB_WINDOWS_XP, QemuConstants.SUB_WIN_GENERIC] {
            XCTAssertEqual(QemuConstants.MEDIATYPE_DISK, mediaType(subtype), subtype)
        }
        XCTAssertEqual(QemuConstants.MEDIATYPE_NVME, ParallelsConfiguration.importedMediaType(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, interfaceType: ParallelsConfiguration.INTERFACE_NVME))
    }

    func testGuestOSFallsBackToAProfileOfTheHostArchitecture() {
        XCTAssertEqual(QemuConstants.SUB_WINDOWS_11, ParallelsConfiguration.guestOS(osType: 8, osNumber: 2067, architecture: Utils.getPreferredArchitecture()).subtype)
        XCTAssertEqual(QemuConstants.SUB_DEBIAN, ParallelsConfiguration.guestOS(osType: 9, osNumber: 2310, architecture: Utils.getPreferredArchitecture()).subtype)
        XCTAssertEqual(QemuConstants.SUB_LINUX_GENERIC, ParallelsConfiguration.guestOS(osType: 9, osNumber: 2559, architecture: Utils.getPreferredArchitecture()).subtype)
        XCTAssertEqual(QemuConstants.OS_OTHER, ParallelsConfiguration.guestOS(osType: 10, osNumber: 2566, architecture: Utils.getPreferredArchitecture()).os)

        let isArm = Utils.getPreferredArchitecture() == QemuConstants.ARCH_ARM64
        let windows7 = ParallelsConfiguration.guestOS(osType: 8, osNumber: 2059, architecture: Utils.getPreferredArchitecture())
        XCTAssertEqual(isArm ? QemuConstants.SUB_WINDOWS_11 : QemuConstants.SUB_WINDOWS_7, windows7.subtype, "there is no Windows 7 for ARM")
    }

    func testOSIdentifiersAreTheOnesOfParallelsDesktop() {
        XCTAssertEqual(8, ParallelsConfiguration.osIdentifiers(os: QemuConstants.OS_WIN, subtype: QemuConstants.SUB_WINDOWS_10).type)
        XCTAssertEqual(2063, ParallelsConfiguration.osIdentifiers(os: QemuConstants.OS_WIN, subtype: QemuConstants.SUB_WINDOWS_10).number)
        XCTAssertEqual(2303, ParallelsConfiguration.osIdentifiers(os: QemuConstants.OS_WIN, subtype: QemuConstants.SUB_REACT_OS).number)
        XCTAssertEqual(2559, ParallelsConfiguration.osIdentifiers(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_ARCH_LINUX).number)
        XCTAssertEqual(255, ParallelsConfiguration.osIdentifiers(os: QemuConstants.OS_OTHER, subtype: QemuConstants.SUB_OTHER_ARM_64).type)
        XCTAssertEqual(7, ParallelsConfiguration.osIdentifiers(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_BIG_SUR).type)
        XCTAssertEqual(1795, ParallelsConfiguration.osIdentifiers(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_CATALINA).number)
    }

    func testMACAddressConversion() {
        XCTAssertEqual("525400ABCDEF", ParallelsConfiguration.parallelsMACAddress("52:54:00:ab:cd:ef"))
        XCTAssertTrue(ParallelsConfiguration.parallelsMACAddress(nil).hasPrefix("001C42"))
        XCTAssertEqual(12, ParallelsConfiguration.parallelsMACAddress("garbage").count)
        XCTAssertEqual("00:1c:42:f9:d5:12", ParallelsConfiguration.macMulatorMACAddress("001C42F9D512"))
        XCTAssertNil(ParallelsConfiguration.macMulatorMACAddress("00:1C"))
    }

    func testImageGeometryReadsTheParallelsHeader() throws {
        var header = Data("WithouFreSpacExt".utf8)
        let fields: [UInt32] = [2, 16, 40960, 2048, 10240]
        for field in fields {
            withUnsafeBytes(of: field.littleEndian) { header.append(contentsOf: $0) }
        }
        withUnsafeBytes(of: UInt64(20_971_520).littleEndian) { header.append(contentsOf: $0) }
        let path = root.appendingPathComponent("image.hds").path
        try header.write(to: URL(fileURLWithPath: path))

        let geometry = try XCTUnwrap(ParallelsConfiguration.imageGeometry(path))
        XCTAssertEqual(20_971_520, geometry.sectors)
        XCTAssertEqual(2048, geometry.blockSize)

        try Data("not an image at all, just some text".utf8).write(to: URL(fileURLWithPath: path))
        XCTAssertNil(ParallelsConfiguration.imageGeometry(path))
    }

    func testExportSupport() throws {
        let vm = try makeQemuVM("Support", os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN)
        XCTAssertTrue(Utils.isParallelsExportSupported(vm))

        vm.architecture = vm.architecture == QemuConstants.ARCH_ARM64 ? QemuConstants.ARCH_X64 : QemuConstants.ARCH_ARM64
        XCTAssertFalse(Utils.isParallelsExportSupported(vm), "Parallels runs guests of the architecture of the Mac")

        vm.architecture = QemuConstants.ARCH_PPC
        XCTAssertFalse(Utils.isParallelsExportSupported(vm))

        vm.os = QemuConstants.OS_WIN
        vm.subtype = QemuConstants.SUB_WINDOWS_11
        vm.architecture = QemuConstants.ARCH_ARM64
        XCTAssertFalse(Utils.isParallelsExportSupported(vm), "Windows on ARM hangs at boot on the Parallels video adapter")

        vm.architecture = QemuConstants.ARCH_X64
        XCTAssertEqual(Utils.getPreferredArchitecture() == QemuConstants.ARCH_X64, Utils.isParallelsExportSupported(vm))

        vm.os = QemuConstants.OS_MAC
        vm.architecture = QemuConstants.ARCH_X64
        XCTAssertEqual(Utils.getPreferredArchitecture() == QemuConstants.ARCH_X64, Utils.isParallelsExportSupported(vm), "Parallels runs Intel macOS guests on Intel Macs only")

        vm.architecture = QemuConstants.ARCH_ARM64
        XCTAssertFalse(Utils.isParallelsExportSupported(vm))

        vm.architecture = Utils.getPreferredArchitecture()

        vm.os = QemuConstants.OS_LINUX
        vm.type = MacMulatorConstants.APPLE_VM
        XCTAssertTrue(Utils.isParallelsExportSupported(vm))

        vm.type = MacMulatorConstants.QEMU_TEMPLATE_VM
        XCTAssertFalse(Utils.isParallelsExportSupported(vm))

        vm.os = QemuConstants.OS_MAC
        vm.subtype = QemuConstants.SUB_MAC_VENTURA
        vm.architecture = QemuConstants.ARCH_ARM64
        vm.type = MacMulatorConstants.APPLE_VM
        XCTAssertEqual(Utils.hostArchitecture() == QemuConstants.HOST_ARM64, Utils.isParallelsExportSupported(vm), "macOS Apple VMs need an Apple silicon Mac")

        vm.type = MacMulatorConstants.APPLE_TEMPLATE_VM
        XCTAssertFalse(Utils.isParallelsExportSupported(vm), "macOS templates are not exported")

        vm.type = MacMulatorConstants.QEMU_VM
        vm.architecture = QemuConstants.ARCH_X64
        XCTAssertEqual(Utils.getPreferredArchitecture() == QemuConstants.ARCH_X64, Utils.isParallelsExportSupported(vm), "Parallels runs Intel macOS guests on Intel Macs only")

        vm.os = QemuConstants.OS_LINUX
        vm.subtype = QemuConstants.SUB_DEBIAN
        vm.architecture = Utils.getPreferredArchitecture()
        vm.qemuPath = root.appendingPathComponent("Missing").path
        XCTAssertFalse(Utils.isParallelsExportSupported(vm), "the disks are converted by qemu-img")
    }

    private func expectedEfiMode(_ vm: VirtualMachine) -> Int {
        vm.architecture == QemuConstants.ARCH_ARM64 ? ParallelsConfiguration.EFI_ARM64 : ParallelsConfiguration.EFI_X64
    }

    private func makeQemuVM(_ name: String, os: String, subtype: String, architecture: String = Utils.getPreferredArchitecture(), mediaType: String = QemuConstants.MEDIATYPE_DISK) throws -> VirtualMachine {
        let vm = VirtualMachineFactory.makeVirtualMachine(os: os, subtype: subtype, architecture: architecture, type: MacMulatorConstants.QEMU_VM)
        vm.qemuPath = qemu.path
        vm.useBundledQemu = false
        vm.displayName = name
        vm.description = "A <test> & description"
        vm.cpus = 3
        vm.memory = 2048
        vm.macAddress = "52:54:00:12:34:56"
        vm.networkDevice = QemuConstants.NETWORK_VIRTIO_NET_PCI
        vm.path = root.appendingPathComponent("VMs/" + name + "." + MacMulatorConstants.VM_EXTENSION).path
        try FileManager.default.createDirectory(atPath: vm.path, withIntermediateDirectories: true)
        try Data().write(to: URL(fileURLWithPath: vm.path + "/" + MacMulatorConstants.INFO_PLIST))
        try addDrive(to: vm, name: mediaType + "-0", mediaType: mediaType)
        let installMedia = VirtualDrive(path: root.appendingPathComponent("install.iso").path, name: "cdrom-0", format: QemuConstants.FORMAT_RAW, mediaType: QemuConstants.MEDIATYPE_CDROM, size: 0)
        vm.addVirtualDrive(installMedia)
        return vm
    }

    @discardableResult
    private func addDrive(to vm: VirtualMachine, name: String, mediaType: String) throws -> VirtualDrive {
        let drive = VirtualDrive(path: vm.path + "/" + name + "." + MacMulatorConstants.DISK_EXTENSION, name: name, format: QemuConstants.FORMAT_QCOW2, mediaType: mediaType, size: 1)
        try Data(name.utf8).write(to: URL(fileURLWithPath: drive.path))
        drive.setBlank(blank: false)
        vm.addVirtualDrive(drive)
        return drive
    }

    private func export(_ vm: VirtualMachine, into folderName: String = "Exported") throws -> String {
        let folder = root.appendingPathComponent(folderName)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try VMImportExportHelper.exportVmToParallels(vm: vm, destinationPath: folder.path)
        return folder.path + "/" + vm.displayName + "." + VMImportExportHelper.PARALLELS_VM_EXTENSION
    }

    private func importVM(_ pvmPath: String) throws -> VirtualMachine {
        try VMImportExportHelper.importVmFromParallels(sourcePath: pvmPath, into: root.appendingPathComponent("Imported").path, qemuPath: qemu.path)
    }

    private func assertDiskOutside(_ pvmPath: String, line: UInt = #line) {
        XCTAssertThrowsError(try importVM(pvmPath), pvmPath, line: line) { error in
            guard case VMImportExportError.parallelsDiskOutside = error else {
                return XCTFail("\(error)", line: line)
            }
        }
        XCTAssertEqual([], qemu.invocations.filter { $0.first == "convert" }, "nothing is read", line: line)
    }

    private func assertDiskInvalid(_ pvmPath: String, line: UInt = #line) {
        XCTAssertThrowsError(try importVM(pvmPath), pvmPath, line: line) { error in
            guard case VMImportExportError.parallelsDiskInvalid = error else {
                return XCTFail("\(error)", line: line)
            }
        }
    }

    private func readConfiguration(_ pvmPath: String) throws -> ParallelsConfiguration {
        try ParallelsConfiguration(data: Data(contentsOf: URL(fileURLWithPath: pvmPath + "/config.pvs")))
    }

    private func makeParallelsVM(_ name: String, configuration: String, imageType: String = "Compressed", imageName customImageName: String? = nil, sectors: String = "536870912", images: Int = 1) throws -> String {
        let path = root.appendingPathComponent("Parallels/" + name + "." + VMImportExportHelper.PARALLELS_VM_EXTENSION).path
        let hddPath = path + "/harddisk.hdd"
        try FileManager.default.createDirectory(atPath: hddPath, withIntermediateDirectories: true)
        try configuration.write(toFile: path + "/config.pvs", atomically: true, encoding: .utf8)
        let imageName = "harddisk.hdd.0." + ParallelsConfiguration.BASE_IMAGE_GUID + ".hds"
        try Data("windows".utf8).write(to: URL(fileURLWithPath: hddPath + "/" + imageName))
        let image = "<Image><GUID>\(ParallelsConfiguration.BASE_IMAGE_GUID)</GUID><Type>\(imageType)</Type><File>\(customImageName ?? imageName)</File></Image>"
        try """
        <?xml version='1.0' encoding='UTF-8'?>
        <Parallels_disk_image Version="1.0">
            <Disk_Parameters><Disk_size>\(sectors)</Disk_size></Disk_Parameters>
            <StorageData><Storage><Start>0</Start><End>536870912</End><Blocksize>2048</Blocksize>\(String(repeating: image, count: images))</Storage></StorageData>
        </Parallels_disk_image>
        """.write(toFile: hddPath + "/DiskDescriptor.xml", atomically: true, encoding: .utf8)
        return path
    }

    private static let windows11Configuration = """
    <?xml version="1.0" encoding="UTF-8"?>
    <ParallelsVirtualMachine schemaVersion="1.0" dyn_lists="VirtualAppliance 0">
       <AppVersion>27.1.0-58756</AppVersion>
       <Identification dyn_lists="">
          <VmUuid>{12f5b0da-4bc7-4368-9017-54e1e0cc639b}</VmUuid>
          <VmName>Windows 11</VmName>
       </Identification>
       <Settings dyn_lists="">
          <General dyn_lists="PrevOsNumber">
             <OsType>8</OsType>
             <OsNumber>2067</OsNumber>
             <VmDescription></VmDescription>
          </General>
          <Startup dyn_lists="">
             <Bios EfiEnabled_patch="" dyn_lists="">
                <EfiEnabled>5</EfiEnabled>
                <EfiSecureBoot>2</EfiSecureBoot>
             </Bios>
          </Startup>
       </Settings>
       <Hardware dyn_lists="Fdd 0 CdRom 1 Hdd 1 Serial 0 Parallel 0 Printer 0 NetworkAdapter 1 Sound 1 USB 1">
          <Cpu dyn_lists="">
             <Number>4</Number>
          </Cpu>
          <Memory dyn_lists="">
             <RAM>6144</RAM>
          </Memory>
          <CdRom id="0" dyn_lists="">
             <Index>0</Index>
             <Enabled>1</Enabled>
             <EmulatedType>1</EmulatedType>
             <SystemName>/Users/test/Windows.iso</SystemName>
             <InterfaceType>2</InterfaceType>
          </CdRom>
          <Hdd id="0" dyn_lists="Partition 0">
             <Index>0</Index>
             <Enabled>1</Enabled>
             <Connected>1</Connected>
             <EmulatedType>1</EmulatedType>
             <SystemName>harddisk.hdd</SystemName>
             <InterfaceType>2</InterfaceType>
             <Size>262144</Size>
          </Hdd>
          <NetworkAdapter AdapterType_patch="1" id="0" dyn_lists="NetAddress DnsIPAddress SearchDomain">
             <Index>0</Index>
             <Enabled>1</Enabled>
             <EmulatedType>1</EmulatedType>
             <AdapterNumber>-1</AdapterNumber>
             <AdapterName>Default Adapter</AdapterName>
             <MAC>001C42B33D29</MAC>
             <AdapterType>3</AdapterType>
          </NetworkAdapter>
          <TpmChip Type_patch="1" dyn_lists="">
             <Type>201</Type>
          </TpmChip>
       </Hardware>
    </ParallelsVirtualMachine>
    """
}
