//
//  UTMQemuImportExportTest.swift
//  MacMulatorTests
//

@testable import MacMulator
import XCTest

final class UTMQemuImportExportTest: XCTestCase {
    private let gigabyte: Int64 = 1024 * 1024 * 1024
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("UTMQemuImportExportTest " + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    func testWindowsExportWritesAQemuConfiguration() throws {
        let vm = try makeVM("Windows", os: QemuConstants.OS_WIN, subtype: QemuConstants.SUB_WINDOWS_11, architecture: QemuConstants.ARCH_X64, bootMode: QemuConstants.BOOT_UEFI_SECURE)
        vm.networkDevice = QemuConstants.NETWORK_E1000
        vm.portMappings = [PortMapping(name: "RDP", vmPort: 3389, hostPort: 13389)]
        vm.addVirtualDrive(VirtualDrive(path: root.appendingPathComponent("install.iso").path, name: "cdrom-0", format: QemuConstants.FORMAT_RAW, mediaType: QemuConstants.MEDIATYPE_CDROM, size: 0))
        let firmware = try makeX64Firmware(vm, name: "efi-secure-0.fd", template: "SECURE_EFI_x64.fd")

        let utmPath = try export(vm)

        let configuration = try readConfiguration(utmPath)
        XCTAssertEqual("QEMU", configuration.backend)
        XCTAssertEqual(4, configuration.configurationVersion)
        XCTAssertEqual("Windows", configuration.information.name)
        XCTAssertEqual("windows-11", configuration.information.icon)
        XCTAssertEqual("x86_64", configuration.system.architecture)
        XCTAssertEqual("q35", configuration.system.target)
        XCTAssertEqual(3, configuration.system.cpuCount)
        XCTAssertEqual(4096, configuration.system.memorySize)
        XCTAssertTrue(configuration.qemu.hasUefiBoot)
        XCTAssertTrue(configuration.qemu.hasTPMDevice)
        XCTAssertTrue(configuration.isSecureBootUsed)
        XCTAssertEqual(true, configuration.qemu.hasRTCLocalTime)
        XCTAssertEqual([], configuration.qemu.additionalArguments)

        let network = try XCTUnwrap(configuration.networks?.first)
        XCTAssertEqual("Emulated", network.mode)
        XCTAssertEqual(QemuConstants.NETWORK_E1000, network.hardware)
        XCTAssertEqual("52:54:00:12:34:56", network.macAddress)
        XCTAssertEqual([13389], network.portForward?.map(\.hostPort))
        XCTAssertEqual([3389], network.portForward?.map(\.guestPort))

        let drives = try XCTUnwrap(configuration.drives)
        XCTAssertEqual(["Disk", "CD"], drives.map(\.imageType))
        XCTAssertEqual(["IDE", "IDE"], drives.map(\.interface))
        XCTAssertNil(drives[1].imageName, "install media are not copied")
        let imageName = try XCTUnwrap(drives[0].imageName)
        XCTAssertTrue(imageName.hasSuffix(".qcow2"))
        XCTAssertEqual(FileManager.default.contents(atPath: vm.path + "/disk-0.qvd"), FileManager.default.contents(atPath: utmPath + "/Data/" + imageName))
        XCTAssertEqual(firmware.prefix(0x84000), FileManager.default.contents(atPath: utmPath + "/Data/efi_vars.fd"))
    }

    func testClassicMacExportKeepsTheVideoCardOfTheBoard() throws {
        let tiger = try makeVM("Tiger", os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_TIGER, architecture: QemuConstants.ARCH_PPC, bootMode: QemuConstants.BOOT_BIOS)
        tiger.videoDevice = QemuConstants.VGA_VIRTIO_GPU
        let quadra = try makeVM("Quadra", os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_SYSTEM_7, architecture: QemuConstants.ARCH_68K, bootMode: QemuConstants.BOOT_BIOS)

        let tigerConfiguration = try readConfiguration(export(tiger))
        let quadraConfiguration = try readConfiguration(export(quadra))

        XCTAssertEqual(["VGA"], tigerConfiguration.displays?.map(\.hardware), "OpenBIOS and Mac OS X draw on the standard VGA card only")
        XCTAssertEqual(false, tigerConfiguration.qemu.hasRNGDevice)
        XCTAssertEqual(["nubus-macfb"], quadraConfiguration.displays?.map(\.hardware))
        XCTAssertEqual(false, quadraConfiguration.qemu.hasRNGDevice, "The Quadra has no PCI bus for the RNG")
    }

    func testLinuxExportThenImportKeepsTheVM() throws {
        let original = try makeVM("Round Trip", os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_ARM64, bootMode: QemuConstants.BOOT_UEFI)
        original.networkDevice = QemuConstants.NETWORK_VIRTIO_NET_PCI
        original.videoDevice = QemuConstants.VGA_VIRTIO_GPU
        original.hvf = false
        let variables = try makeARMVariables(original)
        let utmPath = try export(original)

        let configuration = try readConfiguration(utmPath)
        XCTAssertEqual("aarch64", configuration.system.architecture)
        XCTAssertEqual("virt", configuration.system.target)
        XCTAssertEqual("debian", configuration.information.icon)
        XCTAssertEqual(["VirtIO", "USB"], configuration.drives?.map(\.interface))
        XCTAssertEqual(["Disk", "CD"], configuration.drives?.map(\.imageType), "UTM needs an empty removable drive for its guest tools")
        XCTAssertNil(configuration.drives?.last?.imageName)
        XCTAssertEqual(variables, FileManager.default.contents(atPath: utmPath + "/Data/efi_vars.fd"))

        let vm = try importVM(utmPath)

        XCTAssertEqual(root.appendingPathComponent("Imported/Round Trip." + MacMulatorConstants.VM_EXTENSION).path, vm.path)
        XCTAssertEqual(MacMulatorConstants.QEMU_VM, vm.type)
        XCTAssertEqual(QemuConstants.OS_LINUX, vm.os)
        XCTAssertEqual(QemuConstants.SUB_DEBIAN, vm.subtype)
        XCTAssertEqual(QemuConstants.ARCH_ARM64, vm.architecture)
        XCTAssertEqual(QemuConstants.BOOT_UEFI, vm.bootMode)
        XCTAssertEqual(3, vm.cpus)
        XCTAssertEqual(4096, vm.memory)
        XCTAssertEqual(false, vm.hvf)
        XCTAssertEqual("52:54:00:12:34:56", vm.macAddress)
        XCTAssertEqual(QemuConstants.NETWORK_VIRTIO_NET_PCI, vm.networkDevice)
        XCTAssertEqual(QemuConstants.NETWORK_MODE_USER, vm.networkMode)
        XCTAssertEqual(QemuConstants.VGA_VIRTIO_GPU, vm.videoDevice)
        XCTAssertNil(vm.qemuCommand)
        XCTAssertEqual(variables, FileManager.default.contents(atPath: vm.path + "/efi-vars-0.fd"))

        let disk = try XCTUnwrap(vm.drives.first { $0.mediaType == QemuConstants.MEDIATYPE_DISK })
        XCTAssertEqual("disk-0", disk.name)
        XCTAssertEqual(vm.path + "/disk-0.qvd", disk.path)
        XCTAssertEqual(QemuConstants.FORMAT_QCOW2, disk.format)
        XCTAssertEqual(10, disk.size)
        XCTAssertFalse(disk.isBlank())

        let saved = try XCTUnwrap(VirtualMachine.readFromPlist(vm.path, MacMulatorConstants.INFO_PLIST))
        XCTAssertEqual(Set(["disk-0", "efi-0", "efi-vars-0"]), Set(saved.drives.map(\.name)))
    }

    func testImportPutsTheUTMVariablesInTheX64Firmware() throws {
        let original = try makeVM("Firmware", os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_UBUNTU, architecture: QemuConstants.ARCH_X64, bootMode: QemuConstants.BOOT_UEFI)
        let firmware = try makeX64Firmware(original, name: "efi-0.fd", template: "EFI_x64.fd")
        let utmPath = try export(original)

        let vm = try importVM(utmPath)

        let imported = try XCTUnwrap(FileManager.default.contents(atPath: vm.path + "/efi-0.fd"))
        XCTAssertEqual(firmware.prefix(0x84000), imported.prefix(0x84000))
        XCTAssertEqual(firmware.count, imported.count)
    }

    func testImportWithoutAnInstalledSystemEntryUsesTheDefaultVariables() throws {
        for (architecture, template, name) in [(QemuConstants.ARCH_ARM64, "EFI_VARS_ARM.fd", "efi-vars-0.fd"), (QemuConstants.ARCH_X64, "EFI_x64.fd", "efi-0.fd")] {
            let original = try makeVM("Cloud image " + architecture, os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: architecture, bootMode: QemuConstants.BOOT_UEFI)
            let defaults = try readFirmware(template)
            // The entries UTM leaves: its disk first, then the setup and the shell, which are files of the firmware
            let firmware = addingVariables([
                ("Boot0000", bootOption("UiApp", path: Self.firmwareFilePath)),
                ("Boot0002", bootOption("EFI Internal Shell", path: Self.firmwareFilePath)),
                ("Boot0004", bootOption("UEFI Misc Device 2", path: Self.pciDiskPath)),
                ("BootOrder", Data([4, 0, 0, 0, 2, 0])),
            ], to: defaults)
            try firmware.write(to: URL(fileURLWithPath: original.path + "/" + name))

            let vm = try importVM(export(original))

            XCTAssertEqual(defaults, FileManager.default.contents(atPath: vm.path + "/" + name), architecture)
        }
    }

    func testInstalledSystemBootEntry() throws {
        let store = try readFirmware("EFI_VARS_ARM.fd").prefix(0xC0000)
        let installed = bootOption("debian", path: Self.bootLoaderPath)
        let order = ("BootOrder", Data([3, 0]))
        let hasEntry: ([(String, Data)]) -> Bool = { UTMQemuConfiguration.hasInstalledSystemBootEntry(self.addingVariables($0, to: Data(store))) }

        XCTAssertTrue(hasEntry([("Boot0003", installed), order]))
        XCTAssertFalse(hasEntry([]))
        XCTAssertFalse(hasEntry([("Boot0003", installed)]), "the firmware ignores the entries out of the boot order")
        XCTAssertFalse(hasEntry([("Boot0003", bootOption("debian", path: Self.bootLoaderPath, isActive: false)), order]))
        XCTAssertFalse(hasEntry([("Boot0003", bootOption("UEFI Misc Device", path: Self.pciDiskPath)), order]))
        XCTAssertFalse(UTMQemuConfiguration.hasInstalledSystemBootEntry(addingVariables([("Boot0003", installed), order], to: Data(store), state: 0x3C)), "deleted variables")
        XCTAssertFalse(UTMQemuConfiguration.hasInstalledSystemBootEntry(Data()))
        XCTAssertFalse(UTMQemuConfiguration.hasInstalledSystemBootEntry(Data(count: 0x1000)))
        // A damaged store must not crash the import
        XCTAssertFalse(UTMQemuConfiguration.hasInstalledSystemBootEntry(addingVariables([("Boot0003", Data([1, 0, 0, 0, 0xFF, 0xFF])), order], to: Data(store))))
    }

    func testImportMapsDrivesNetworkAndDisplay() throws {
        let utmPath = try export(makeVM("Devices", os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_FEDORA, architecture: QemuConstants.ARCH_X64, bootMode: QemuConstants.BOOT_BIOS))
        try Data("iso".utf8).write(to: URL(fileURLWithPath: utmPath + "/Data/install.iso"))
        try Data("raw".utf8).write(to: URL(fileURLWithPath: utmPath + "/Data/data.img"))
        try editConfiguration(utmPath) { configuration in
            configuration.drives?.append(.init(imageName: "install.iso", imageType: "CD", interface: "IDE", interfaceVersion: 1, identifier: UUID().uuidString, isReadOnly: true))
            configuration.drives?.append(.init(imageName: "data.img", imageType: "Disk", interface: "NVMe", interfaceVersion: 1, identifier: UUID().uuidString, isReadOnly: false))
            configuration.drives?.append(.init(imageName: nil, imageType: "CD", interface: "IDE", interfaceVersion: 1, identifier: UUID().uuidString, isReadOnly: true))
            configuration.networks = [.init(mode: "Bridged", hardware: "rtl8139", macAddress: "52:54:00:AA:BB:CC", isIsolateFromHost: false, portForward: [], bridgeInterface: "en0")]
            configuration.displays = [.init(hardware: "virtio-vga-gl", isDynamicResolution: true, upscalingFilter: "Linear", downscalingFilter: "Linear", isNativeResolution: false)]
        }

        let vm = try importVM(utmPath)

        XCTAssertEqual(["disk-0", "cdrom-0", "nvme-1"], vm.drives.map(\.name))
        XCTAssertEqual(Data("iso".utf8), FileManager.default.contents(atPath: vm.path + "/cdrom-0.iso"))
        XCTAssertEqual(vm.path + "/cdrom-0.iso", vm.drives[1].path)
        XCTAssertEqual(QemuConstants.FORMAT_RAW, vm.drives[2].format)
        XCTAssertEqual(QemuConstants.MEDIATYPE_NVME, vm.drives[2].mediaType)
        XCTAssertEqual(QemuConstants.NETWORK_MODE_BRIDGED, vm.networkMode)
        XCTAssertEqual("en0", vm.physicalBridgeNetworkDevice)
        XCTAssertEqual(QemuConstants.NETWORK_RTL8139, vm.networkDevice)
        XCTAssertEqual(QemuConstants.VGA_VIRTIO, vm.videoDevice)
        XCTAssertEqual(QemuConstants.BOOT_BIOS, vm.bootMode)
    }

    func testImportWithoutDisplayAndNetwork() throws {
        let utmPath = try export(makeVM("Server", os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64, bootMode: QemuConstants.BOOT_BIOS))
        try editConfiguration(utmPath) { configuration in
            configuration.displays = []
            configuration.networks = []
        }

        let vm = try importVM(utmPath)

        XCTAssertTrue(Utils.isHeadless(vm))
        XCTAssertFalse(vm.isNetworkEnabled)
    }

    func testImportMapsPortForwardsOfTheEmulatedNetwork() throws {
        let original = try makeVM("Ports", os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64, bootMode: QemuConstants.BOOT_BIOS)
        original.portMappings = [PortMapping(name: "SSH", vmPort: 22, hostPort: 2222), PortMapping(name: "Web", vmPort: 80, hostPort: 8080)]

        let vm = try importVM(export(original))

        XCTAssertEqual([22, 80], vm.portMappings?.map(\.vmPort))
        XCTAssertEqual([2222, 8080], vm.portMappings?.map(\.hostPort))
    }

    func testAdditionalArgumentsSurviveImportAndExport() throws {
        let utmPath = try export(makeVM("Arguments", os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64, bootMode: QemuConstants.BOOT_BIOS))
        try editConfiguration(utmPath) { $0.qemu.additionalArguments = ["-device", "virtio-rng-pci", "-name", "My VM"] }

        let vm = try importVM(utmPath)

        let command = try XCTUnwrap(vm.qemuCommand)
        XCTAssertEqual(["-device", "virtio-rng-pci", "-name", "My VM"], try Array(XCTUnwrap(Shell.splitArguments(command)).suffix(4)))

        vm.displayName = "Arguments Again"
        let exported = try readConfiguration(export(vm))
        XCTAssertEqual(["-device", "virtio-rng-pci", "-name", "My VM"], exported.qemu.additionalArguments)
        XCTAssertEqual(command, vm.qemuCommand)
    }

    func testGuestOSComesFromTheIcon() {
        XCTAssertTrue(UTMQemuConfiguration.guestOS(icon: "windows", architecture: QemuConstants.ARCH_X64) == (QemuConstants.OS_WIN, QemuConstants.SUB_WINDOWS_10))
        XCTAssertTrue(UTMQemuConfiguration.guestOS(icon: "alpine", architecture: QemuConstants.ARCH_ARM64) == (QemuConstants.OS_LINUX, QemuConstants.SUB_LINUX_GENERIC))
        XCTAssertTrue(UTMQemuConfiguration.guestOS(icon: "freebsd", architecture: QemuConstants.ARCH_X64) == (QemuConstants.OS_OTHER, QemuConstants.SUB_OTHER_GENERIC))
        XCTAssertTrue(UTMQemuConfiguration.guestOS(icon: nil, architecture: QemuConstants.ARCH_X64) == (QemuConstants.OS_OTHER, QemuConstants.SUB_OTHER_GENERIC))
        XCTAssertTrue(UTMQemuConfiguration.guestOS(icon: "mac", architecture: QemuConstants.ARCH_ARM64) == (QemuConstants.OS_OTHER, QemuConstants.SUB_OTHER_GENERIC))
        if Utils.QEMU_MAC_GUESTS_SUPPORTED {
            XCTAssertTrue(UTMQemuConfiguration.guestOS(icon: "mac", architecture: QemuConstants.ARCH_X64) == (QemuConstants.OS_MAC, QemuConstants.SUB_MAC_SEQUOIA))
            XCTAssertTrue(UTMQemuConfiguration.guestOS(icon: "mac", architecture: QemuConstants.ARCH_PPC) == (QemuConstants.OS_MAC, QemuConstants.SUB_MAC_TIGER))
            XCTAssertTrue(UTMQemuConfiguration.guestOS(icon: "macos", architecture: QemuConstants.ARCH_68K) == (QemuConstants.OS_MAC, QemuConstants.SUB_SYSTEM_7))
        } else {
            XCTAssertTrue(UTMQemuConfiguration.guestOS(icon: "mac", architecture: QemuConstants.ARCH_X64) == (QemuConstants.OS_OTHER, QemuConstants.SUB_OTHER_GENERIC))
        }
    }

    func testUnsupportedArchitectureIsNotImported() throws {
        let utmPath = try export(makeVM("RISC-V", os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64, bootMode: QemuConstants.BOOT_BIOS))
        try editConfiguration(utmPath) { configuration in
            configuration.system.architecture = "riscv64"
            configuration.system.target = "virt"
        }

        XCTAssertThrowsError(try importVM(utmPath)) { error in
            guard case VMImportExportError.utmArchitectureUnsupported(_, "riscv64") = error else { return XCTFail("\(error)") }
        }
    }

    func testKernelBootVMIsNotImported() throws {
        let utmPath = try export(makeVM("Kernel", os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_ARM64, bootMode: QemuConstants.BOOT_BIOS))
        try editConfiguration(utmPath) { configuration in
            configuration.drives?.append(.init(imageName: "vmlinuz", imageType: "LinuxKernel", interface: "None", interfaceVersion: 1, identifier: UUID().uuidString, isReadOnly: true))
        }

        XCTAssertThrowsError(try importVM(utmPath)) { error in
            guard case VMImportExportError.utmKernelBoot = error else { return XCTFail("\(error)") }
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("Imported/Kernel." + MacMulatorConstants.VM_EXTENSION).path))
    }

    func testIncompleteUTMVMLeavesNothing() throws {
        let utmPath = try export(makeVM("Broken", os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64, bootMode: QemuConstants.BOOT_BIOS))
        let imageName = try XCTUnwrap(readConfiguration(utmPath).drives?.first?.imageName)
        try FileManager.default.removeItem(atPath: utmPath + "/Data/" + imageName)

        XCTAssertThrowsError(try importVM(utmPath))

        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("Imported/Broken." + MacMulatorConstants.VM_EXTENSION).path))
    }

    func testQemuVMsCanBeExported() throws {
        let vm = try makeVM("Exportable", os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64, bootMode: QemuConstants.BOOT_BIOS)
        XCTAssertTrue(Utils.isUTMExportSupported(vm))

        vm.architecture = QemuConstants.ARCH_RISCV64
        XCTAssertFalse(Utils.isUTMExportSupported(vm))

        vm.architecture = QemuConstants.ARCH_X64
        vm.drives.first?.backingPath = root.appendingPathComponent("template.qvd").path
        XCTAssertFalse(Utils.isUTMExportSupported(vm))
    }

    func testIntelMacExportBringsOpenCoreAndTheMacArguments() throws {
        try XCTSkipUnless(Utils.QEMU_MAC_GUESTS_SUPPORTED, "Qemu macOS guests are not supported in this flavor")
        let vm = try makeVM("Intel Mac", os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_HIGH_SIERRA, architecture: QemuConstants.ARCH_X64, bootMode: QemuConstants.BOOT_UEFI)
        vm.enable3DAcceleration = true
        vm.displayResolution = QemuConstants.RES_1440_900
        vm.drives.first?.mediaType = QemuConstants.MEDIATYPE_NVME
        XCTAssertTrue(Utils.isUTMExportSupported(vm))

        let utmPath = try export(vm)

        let configuration = try readConfiguration(utmPath)
        XCTAssertEqual("mac", configuration.information.icon)
        XCTAssertEqual(["IDE", "NVMe", "IDE"], configuration.drives?.map(\.interface))
        let openCoreName = try XCTUnwrap(configuration.drives?.first?.imageName)
        let openCore = try FatImage(path: utmPath + "/Data/" + openCoreName)
        let openCoreConfiguration = try String(decoding: openCore.readFile("EFI/OC/config.plist"), as: UTF8.self)
        XCTAssertFalse(openCoreConfiguration.contains("{screenResolution}"))
        XCTAssertFalse(openCoreConfiguration.contains("1440x900"), "virtio-vga does not support it")
        XCTAssertEqual([QemuConstants.VGA_VIRTIO], configuration.displays?.map(\.hardware), "UTM never shows the paravirtualized graphics")
        XCTAssertEqual(true, vm.enable3DAcceleration, "the export does not change the VM")
        XCTAssertEqual(false, configuration.qemu.hasInterruptRemapping, "Qemu aborts when macOS uses the IOMMU that UTM adds by default")
        let arguments = try XCTUnwrap(configuration.qemu.additionalArguments)
        XCTAssertEqual("-cpu", arguments.first)
        XCTAssertTrue(arguments.contains { $0.hasPrefix("isa-applesmc,osk=") && !$0.contains("\"") }, "High Sierra needs the SMC of Qemu")
    }

    func testIntelMacExportThenImportKeepsTheMacGuest() throws {
        try XCTSkipUnless(Utils.QEMU_MAC_GUESTS_SUPPORTED, "Qemu macOS guests are not supported in this flavor")
        for original in [QemuConstants.SUB_MAC_MOJAVE, QemuConstants.SUB_MAC_SONOMA] {
            let source = try makeVM("Intel " + original, os: QemuConstants.OS_MAC, subtype: original, architecture: QemuConstants.ARCH_X64, bootMode: QemuConstants.BOOT_UEFI)
            source.enable3DAcceleration = true
            source.drives.first?.mediaType = QemuConstants.MEDIATYPE_NVME

            let vm = try importVM(export(source))

            XCTAssertEqual(QemuConstants.OS_MAC, vm.os)
            XCTAssertEqual(Utils.isVirtualSMCUsed(os: QemuConstants.OS_MAC, subtype: original), Utils.isVirtualSMCUsed(os: QemuConstants.OS_MAC, subtype: vm.subtype))
            XCTAssertEqual(Utils.getCpuTypeForSubType(QemuConstants.OS_MAC, original, false), Utils.getCpuTypeForSubType(QemuConstants.OS_MAC, vm.subtype, false))
            XCTAssertNil(vm.qemuCommand, "the arguments of the export are the ones MacMulator generates")
            XCTAssertEqual(QemuConstants.VGA_VIRTIO, vm.videoDevice)
            XCTAssertEqual(false, vm.enable3DAcceleration, "UTM has no working paravirtualized graphics")
            XCTAssertEqual([QemuConstants.MEDIATYPE_NVME], vm.drives.filter { $0.mediaType == QemuConstants.MEDIATYPE_DISK || $0.mediaType == QemuConstants.MEDIATYPE_NVME }.map(\.mediaType), "the OpenCore disk of the export is not imported")
            XCTAssertTrue(vm.drives.contains { $0.mediaType == QemuConstants.MEDIATYPE_OPENCORE })
        }
    }

    func testIntelMacImportKeepsUnknownArguments() throws {
        try XCTSkipUnless(Utils.QEMU_MAC_GUESTS_SUPPORTED, "Qemu macOS guests are not supported in this flavor")
        let result = UTMQemuConfiguration.intelMacGuest(arguments: ["-device", "isa-applesmc,osk=key", "-cpu", "Haswell", "-smp", "2"], hvf: false)

        XCTAssertFalse(Utils.isVirtualSMCUsed(os: QemuConstants.OS_MAC, subtype: result.subtype))
        XCTAssertEqual(["-cpu", "Haswell", "-smp", "2"], result.remainingArguments)
        XCTAssertEqual(QemuConstants.SUB_MAC_SEQUOIA, UTMQemuConfiguration.intelMacGuest(arguments: [], hvf: false).subtype)
    }

    func testTPMStateGoesToUTMAndBack() throws {
        let original = try makeVM("BitLocker", os: QemuConstants.OS_WIN, subtype: QemuConstants.SUB_WINDOWS_11, architecture: QemuConstants.ARCH_ARM64, bootMode: QemuConstants.BOOT_UEFI_SECURE)
        _ = try makeARMVariables(original, name: "efi-secure-vars-0.fd", template: "SECURE_EFI_VARS_ARM.fd")
        let permanentState = Data((0 ..< 5271).map { UInt8($0 % 251) })
        try FileManager.default.createDirectory(atPath: original.path + "/tpm", withIntermediateDirectories: true)
        try permanentState.write(to: URL(fileURLWithPath: original.path + "/tpm/tpm2-00.permall"))

        let utmPath = try export(original)

        let linearState = try XCTUnwrap(FileManager.default.contents(atPath: utmPath + "/Data/tpmdata"))
        XCTAssertEqual(Data("nilmptws".utf8), linearState.prefix(8), "swtpm linear magic, little endian")
        XCTAssertEqual(192 + 8192, linearState.count)
        XCTAssertEqual(permanentState, UTMQemuConfiguration.permanentTPMState(linearState: linearState))

        let vm = try importVM(utmPath)

        XCTAssertEqual(QemuConstants.BOOT_UEFI_SECURE, vm.bootMode, "UTM boots aarch64 VMs with a TPM in secure boot")
        XCTAssertEqual(permanentState, FileManager.default.contents(atPath: vm.path + "/tpm/tpm2-00.permall"))
        XCTAssertEqual(QemuConstants.SUB_WINDOWS_11, vm.subtype)
        XCTAssertFalse(vm.drives.contains { $0.mediaType == QemuConstants.MEDIATYPE_USB_CDROM }, "A drivers disc with a boot index would make the firmware skip the Windows disk")
    }

    func testInvalidTPMStateIsIgnored() {
        XCTAssertNil(UTMQemuConfiguration.permanentTPMState(linearState: Data(count: 300)))
        var truncated = UTMQemuConfiguration.linearTPMState(permanentState: Data(count: 100))
        truncated.removeLast(200)
        XCTAssertNil(UTMQemuConfiguration.permanentTPMState(linearState: truncated))
    }

    func testImportMapsUTMNetworksToVmnet() throws {
        let utmPath = try export(makeVM("Vmnet", os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64, bootMode: QemuConstants.BOOT_BIOS))
        let expectations: [(mode: String, isolated: Bool, network: String)] = [
            ("Shared", false, VmnetNetwork.SHARED_ID),
            ("Host", false, VmnetNetwork.HOST_ONLY_ID),
            ("Host", true, VmnetNetwork.ISOLATED_ID),
        ]
        for expectation in expectations {
            try editConfiguration(utmPath) { configuration in
                configuration.networks = [.init(mode: expectation.mode, hardware: "virtio-net-pci", macAddress: "52:54:00:12:34:56", isIsolateFromHost: expectation.isolated, portForward: [], bridgeInterface: nil)]
            }
            let vm = try importVM(utmPath)
            if Utils.isVmnetSupportedOnHost() {
                XCTAssertEqual(QemuConstants.NETWORK_MODE_VMNET, vm.networkMode)
                XCTAssertEqual(expectation.network, vm.vmnetNetworkId)
            } else {
                XCTAssertEqual(QemuConstants.NETWORK_MODE_USER, vm.networkMode)
            }
            try FileManager.default.removeItem(atPath: vm.path)
        }
    }

    func testExportMapsVmnetNetworksToUTM() throws {
        let vm = try makeVM("Vmnet Export", os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_DEBIAN, architecture: QemuConstants.ARCH_X64, bootMode: QemuConstants.BOOT_BIOS)
        vm.networkMode = QemuConstants.NETWORK_MODE_VMNET
        let expectations: [(network: String, mode: String, isolated: Bool)] = [
            (VmnetNetwork.SHARED_ID, "Shared", false),
            (VmnetNetwork.HOST_ONLY_ID, "Host", false),
            (VmnetNetwork.ISOLATED_ID, "Host", true),
        ]
        for expectation in expectations {
            vm.vmnetNetworkId = expectation.network
            let utmPath = try export(vm)
            let network = try XCTUnwrap(readConfiguration(utmPath).networks?.first)
            XCTAssertEqual(expectation.mode, network.mode)
            XCTAssertEqual(expectation.isolated, network.isIsolateFromHost)
            XCTAssertEqual(0, network.portForward?.count)
            try FileManager.default.removeItem(atPath: utmPath)
        }
    }

    private func makeVM(_ name: String, os: String, subtype: String, architecture: String, bootMode: String) throws -> VirtualMachine {
        let disk = VirtualDrive(path: "", name: "disk-0", format: QemuConstants.FORMAT_QCOW2, mediaType: QemuConstants.MEDIATYPE_DISK, size: 10)
        let vm = VirtualMachineFactory.makeVirtualMachine(os: os, subtype: subtype, architecture: architecture, type: MacMulatorConstants.QEMU_VM, bootMode: bootMode, drives: [disk])
        vm.displayName = name
        vm.cpus = 3
        vm.memory = 4096
        vm.macAddress = "52:54:00:12:34:56"
        vm.networkMode = QemuConstants.NETWORK_MODE_USER
        vm.portMappings = []
        vm.path = root.appendingPathComponent("VMs/" + name + "." + MacMulatorConstants.VM_EXTENSION).path
        try FileManager.default.createDirectory(atPath: vm.path, withIntermediateDirectories: true)
        disk.path = vm.path + "/disk-0.qvd"
        try makeQcow2Image(disk.path, virtualSize: 10 * gigabyte)
        return vm
    }

    private func makeQcow2Image(_ path: String, virtualSize: Int64) throws {
        var header = Data([0x51, 0x46, 0x49, 0xFB, 0, 0, 0, 3])
        header.append(Data(count: 16))
        withUnsafeBytes(of: virtualSize.bigEndian) { header.append(contentsOf: $0) }
        header.append(Data("payload".utf8))
        try header.write(to: URL(fileURLWithPath: path))
    }

    private func makeX64Firmware(_ vm: VirtualMachine, name: String, template: String) throws -> Data {
        // The boot entry the installer of the guest would have written in the variable store
        let firmware = try addingVariables([("Boot0003", bootOption("debian", path: Self.bootLoaderPath)), ("BootOrder", Data([3, 0]))], to: readFirmware(template))
        try firmware.write(to: URL(fileURLWithPath: vm.path + "/" + name))
        return firmware
    }

    private func makeARMVariables(_ vm: VirtualMachine, name: String = "efi-vars-0.fd", template: String = "EFI_VARS_ARM.fd") throws -> Data {
        // The boot entry the installer of the guest would have written in the variable store
        let variables = try addingVariables([("Boot0003", bootOption("debian", path: Self.bootLoaderPath)), ("BootOrder", Data([3, 0]))], to: readFirmware(template))
        try variables.write(to: URL(fileURLWithPath: vm.path + "/" + name))
        return variables
    }

    private static let endOfPath = Data([0x7F, 0xFF, 4, 0])
    private static let firmwareFilePath = Data([4, 7, 20, 0]) + Data(count: 16) + Data([4, 6, 20, 0]) + Data(count: 16) + endOfPath
    private static let pciDiskPath = Data([2, 1, 12, 0, 0xD0, 0x41, 3, 10, 0, 0, 0, 0, 1, 1, 6, 0, 0, 6]) + endOfPath
    private static let bootLoaderPath = Data([4, 1, 42, 0]) + Data(count: 38) + Data([4, 4, 10, 0]) + Data("\\a\0".utf16.flatMap { [UInt8($0), 0] }) + endOfPath

    private func readFirmware(_ template: String) throws -> Data {
        try Data(contentsOf: URL(fileURLWithPath: XCTUnwrap(Bundle.main.path(forResource: template, ofType: nil))))
    }

    private func bootOption(_ description: String, path: Data, isActive: Bool = true) -> Data {
        Data([isActive ? 1 : 0, 0, 0, 0, UInt8(path.count), 0]) + utf16(description) + path
    }

    private func utf16(_ string: String) -> Data {
        Data((string + "\0").utf16.flatMap { [UInt8($0 & 0xFF), UInt8($0 >> 8)] })
    }

    /// Appends variables to the store of a firmware, as EDK II does
    private func addingVariables(_ variables: [(String, Data)], to firmware: Data, state: UInt8 = 0x3F) -> Data {
        var result = firmware
        let size: (Int) -> Int = { offset in (0 ..< 4).reduce(0) { $0 | Int(result[offset + $1]) << (8 * $1) } }
        var offset = 0x64
        while result[offset] == 0xAA, result[offset + 1] == 0x55 {
            offset = (offset + 60 + size(offset + 36) + size(offset + 40) + 3) & ~3
        }
        for (name, data) in variables {
            let encodedName = utf16(name)
            var variable = Data([0xAA, 0x55, state, 0, 7, 0, 0, 0]) + Data(count: 28)
            variable += Data([UInt8(encodedName.count), 0, 0, 0, UInt8(data.count), 0, 0, 0])
            variable += Data([0x61, 0xDF, 0xE4, 0x8B, 0xCA, 0x93, 0xD2, 0x11, 0xAA, 0x0D, 0x00, 0xE0, 0x98, 0x03, 0x2B, 0x8C])
            variable += encodedName + data
            result.replaceSubrange(offset ..< offset + variable.count, with: variable)
            offset = (offset + variable.count + 3) & ~3
        }
        return result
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

    private func readConfiguration(_ utmPath: String) throws -> UTMQemuConfiguration {
        try PropertyListDecoder().decode(UTMQemuConfiguration.self, from: Data(contentsOf: URL(fileURLWithPath: utmPath + "/config.plist")))
    }

    private func editConfiguration(_ utmPath: String, _ edit: (inout UTMQemuConfiguration) -> Void) throws {
        var configuration = try readConfiguration(utmPath)
        edit(&configuration)
        try PropertyListEncoder().encode(configuration).write(to: URL(fileURLWithPath: utmPath + "/config.plist"))
    }
}
