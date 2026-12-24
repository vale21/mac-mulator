//
//  UTMQemuConfiguration.swift
//  MacMulator
//

import Foundation
import Virtualization

struct UTMQemuConfiguration: Codable {
    struct System: Codable {
        var architecture: String
        var target: String
        var cpu: String?
        var cpuFlagsAdd: [String]?
        var cpuFlagsRemove: [String]?
        var cpuCount: Int
        var isForceMulticore: Bool?
        var memorySize: Int
        var jitCacheSize: Int?

        enum CodingKeys: String, CodingKey {
            case architecture = "Architecture"
            case target = "Target"
            case cpu = "CPU"
            case cpuFlagsAdd = "CPUFlagsAdd"
            case cpuFlagsRemove = "CPUFlagsRemove"
            case cpuCount = "CPUCount"
            case isForceMulticore = "ForceMulticore"
            case memorySize = "MemorySize"
            case jitCacheSize = "JITCacheSize"
        }
    }

    struct QEMU: Codable {
        var hasDebugLog: Bool?
        var hasUefiBoot: Bool
        var hasRNGDevice: Bool?
        var hasBalloonDevice: Bool?
        var hasTPMDevice: Bool
        var hasHypervisor: Bool
        var hasTSO: Bool?
        var hasRTCLocalTime: Bool?
        var hasPS2Controller: Bool?
        var hasInterruptRemapping: Bool?
        var additionalArguments: [String]?

        enum CodingKeys: String, CodingKey {
            case hasDebugLog = "DebugLog"
            case hasUefiBoot = "UEFIBoot"
            case hasRNGDevice = "RNGDevice"
            case hasBalloonDevice = "BalloonDevice"
            case hasTPMDevice = "TPMDevice"
            case hasHypervisor = "Hypervisor"
            case hasTSO = "TSO"
            case hasRTCLocalTime = "RTCLocalTime"
            case hasPS2Controller = "PS2Controller"
            case hasInterruptRemapping = "InterruptRemapping"
            case additionalArguments = "AdditionalArguments"
        }
    }

    struct Input: Codable {
        var usbBusSupport: String
        var hasUsbSharing: Bool
        var maximumUsbShare: Int

        enum CodingKeys: String, CodingKey {
            case usbBusSupport = "UsbBusSupport"
            case hasUsbSharing = "UsbSharing"
            case maximumUsbShare = "MaximumUsbShare"
        }
    }

    struct Sharing: Codable {
        var directoryShareMode: String
        var isDirectoryShareReadOnly: Bool
        var hasClipboardSharing: Bool

        enum CodingKeys: String, CodingKey {
            case directoryShareMode = "DirectoryShareMode"
            case isDirectoryShareReadOnly = "DirectoryShareReadOnly"
            case hasClipboardSharing = "ClipboardSharing"
        }
    }

    struct Display: Codable {
        var hardware: String
        var isDynamicResolution: Bool?
        var upscalingFilter: String?
        var downscalingFilter: String?
        var isNativeResolution: Bool?

        enum CodingKeys: String, CodingKey {
            case hardware = "Hardware"
            case isDynamicResolution = "DynamicResolution"
            case upscalingFilter = "UpscalingFilter"
            case downscalingFilter = "DownscalingFilter"
            case isNativeResolution = "NativeResolution"
        }
    }

    struct Drive: Codable {
        var imageName: String?
        var imageType: String
        var interface: String
        var interfaceVersion: Int?
        var identifier: String
        var isReadOnly: Bool?

        enum CodingKeys: String, CodingKey {
            case imageName = "ImageName"
            case imageType = "ImageType"
            case interface = "Interface"
            case interfaceVersion = "InterfaceVersion"
            case identifier = "Identifier"
            case isReadOnly = "ReadOnly"
        }
    }

    struct PortForward: Codable {
        var networkProtocol: String
        var hostPort: Int
        var guestPort: Int

        enum CodingKeys: String, CodingKey {
            case networkProtocol = "Protocol"
            case hostPort = "HostPort"
            case guestPort = "GuestPort"
        }

        // UTM before 4.4 wrote these keys in camel case
        enum LegacyCodingKeys: String, CodingKey {
            case networkProtocol = "protocol"
            case hostPort
            case guestPort
        }

        init(networkProtocol: String, hostPort: Int, guestPort: Int) {
            self.networkProtocol = networkProtocol
            self.hostPort = hostPort
            self.guestPort = guestPort
        }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            if values.contains(.networkProtocol) {
                networkProtocol = try values.decode(String.self, forKey: .networkProtocol)
                hostPort = try values.decode(Int.self, forKey: .hostPort)
                guestPort = try values.decode(Int.self, forKey: .guestPort)
            } else {
                let legacyValues = try decoder.container(keyedBy: LegacyCodingKeys.self)
                networkProtocol = try legacyValues.decode(String.self, forKey: .networkProtocol)
                hostPort = try legacyValues.decode(Int.self, forKey: .hostPort)
                guestPort = try legacyValues.decode(Int.self, forKey: .guestPort)
            }
        }
    }

    struct Network: Codable {
        var mode: String
        var hardware: String
        var macAddress: String
        var isIsolateFromHost: Bool?
        var portForward: [PortForward]?
        var bridgeInterface: String?

        enum CodingKeys: String, CodingKey {
            case mode = "Mode"
            case hardware = "Hardware"
            case macAddress = "MacAddress"
            case isIsolateFromHost = "IsolateFromHost"
            case portForward = "PortForward"
            case bridgeInterface = "BridgeInterface"
        }
    }

    struct Serial: Codable {
        var mode: String
        var target: String

        enum CodingKeys: String, CodingKey {
            case mode = "Mode"
            case target = "Target"
        }
    }

    struct Sound: Codable {
        var hardware: String

        enum CodingKeys: String, CodingKey {
            case hardware = "Hardware"
        }
    }

    static let NETWORK_EMULATED = "Emulated"
    static let NETWORK_SHARED = "Shared"
    static let NETWORK_HOST = "Host"
    static let NETWORK_BRIDGED = "Bridged"
    static let IMAGE_TYPE_DISK = "Disk"
    static let IMAGE_TYPE_CD = "CD"
    static let IMAGE_TYPE_LINUX_KERNEL = "LinuxKernel"
    static let INTERFACE_IDE = "IDE"
    static let INTERFACE_SCSI = "SCSI"
    static let INTERFACE_VIRTIO = "VirtIO"
    static let INTERFACE_NVME = "NVMe"
    static let INTERFACE_USB = "USB"
    static let PROTOCOL_TCP = "TCP"
    static let SHARE_NONE = "None"
    static let SHARE_WEBDAV = "WebDAV"
    static let ICON_MAC = "mac"
    static let ICON_MACOS = "macos"
    static let CPU_ARGUMENT = "-cpu"
    static let DEVICE_ARGUMENT = "-device"
    static let APPLE_SMC_DEVICE = "isa-applesmc"
    static let OPENCORE_CONFIG_PATH = "EFI/OC/config.plist"
    static let TPM_DATA_NAME = "tpmdata"
    static let TPM_STATE_FOLDER = "tpm"
    static let TPM_PERMANENT_STATE_NAME = "tpm2-00.permall"
    static let SWTPM_LINEAR_MAGIC: UInt64 = 0x7377_7470_6D6C_696E
    static let SWTPM_LINEAR_VERSION: UInt8 = 1
    static let SWTPM_LINEAR_STATES = 15
    static let SWTPM_LINEAR_HEADER_SIZE = 12 + SWTPM_LINEAR_STATES * 12
    static let INTEL_MAC_VERSIONS = Array(QemuConstants.ALL_MAC_VERSIONS.drop { $0 != QemuConstants.SUB_MAC_SNOW_LEOPARD }.prefix { $0 != QemuConstants.SUB_MAC_TAHOE })
    static let QCOW2_EXTENSION = "qcow2"

    static let ARCHITECTURES: [(utm: String, macMulator: String, target: String)] = [
        ("x86_64", QemuConstants.ARCH_X64, "q35"),
        ("i386", QemuConstants.ARCH_X86, "pc"),
        ("aarch64", QemuConstants.ARCH_ARM64, "virt"),
        ("arm", QemuConstants.ARCH_ARM, "versatilepb"),
        ("ppc", QemuConstants.ARCH_PPC, "mac99"),
        ("ppc64", QemuConstants.ARCH_PPC64, "pseries"),
        ("m68k", QemuConstants.ARCH_68K, "q800"),
    ]

    // First match wins on export, so each subtype has its closest UTM icon first
    static let ICONS: [(icon: String, os: String, subtype: String)] = [
        ("windows-11", QemuConstants.OS_WIN, QemuConstants.SUB_WINDOWS_11),
        ("windows", QemuConstants.OS_WIN, QemuConstants.SUB_WINDOWS_10),
        ("Windows7", QemuConstants.OS_WIN, QemuConstants.SUB_WINDOWS_7),
        ("windows-xp", QemuConstants.OS_WIN, QemuConstants.SUB_WINDOWS_XP),
        ("windows-9x", QemuConstants.OS_WIN, QemuConstants.SUB_WINDOWS_98),
        ("linux", QemuConstants.OS_LINUX, QemuConstants.SUB_LINUX_GENERIC),
        ("debian", QemuConstants.OS_LINUX, QemuConstants.SUB_DEBIAN),
        ("ubuntu", QemuConstants.OS_LINUX, QemuConstants.SUB_UBUNTU),
        ("kubuntu", QemuConstants.OS_LINUX, QemuConstants.SUB_KUBUNTU),
        ("lubuntu", QemuConstants.OS_LINUX, QemuConstants.SUB_LUBUNTU),
        ("xubuntu", QemuConstants.OS_LINUX, QemuConstants.SUB_XUBUNTU),
        ("fedora", QemuConstants.OS_LINUX, QemuConstants.SUB_FEDORA),
        ("mint", QemuConstants.OS_LINUX, QemuConstants.SUB_LINUX_MINT),
        ("opensuse", QemuConstants.OS_LINUX, QemuConstants.SUB_OPENSUSE),
        ("red-hat", QemuConstants.OS_LINUX, QemuConstants.SUB_RED_HAT),
        ("centos", QemuConstants.OS_LINUX, QemuConstants.SUB_CENTOS_LINUX),
        ("arch-linux", QemuConstants.OS_LINUX, QemuConstants.SUB_ARCH_LINUX),
        ("elementary-os", QemuConstants.OS_LINUX, QemuConstants.SUB_ELEMENTARY),
        ("pop-os", QemuConstants.OS_LINUX, QemuConstants.SUB_POP_OS),
        ("rocky-linux", QemuConstants.OS_LINUX, QemuConstants.SUB_ROCKY_LINUX),
        ("almalinux", QemuConstants.OS_LINUX, QemuConstants.SUB_ALMA_LINUX),
        ("slackware", QemuConstants.OS_LINUX, QemuConstants.SUB_SLACKWARE),
    ]

    static let OTHER_LINUX_ICONS = ["alpine", "gentoo", "nixos", "knoppix", "mandriva", "backtrack", "sabayon", "pardus", "pisi", "SUSE"]

    // UTM names the GL variants of the virtio GPUs after their PCI devices: MacMulator stores the base device and a 3D flag
    static let VIDEO_DEVICES = [
        "virtio-vga-gl": QemuConstants.VGA_VIRTIO,
        "virtio-gpu-pci": QemuConstants.VGA_VIRTIO_GPU,
        "virtio-gpu-gl-pci": QemuConstants.VGA_VIRTIO_GPU,
        "virtio-gpu-gl-device": QemuConstants.VGA_VIRTIO_GPU_DEVICE,
        "virtio-ramfb-gl": QemuConstants.VGA_VIRTIO_RAMFB,
    ]

    var information: UTMConfiguration.Information
    var system: System
    var qemu: QEMU
    var input: Input?
    var sharing: Sharing?
    var displays: [Display]?
    var drives: [Drive]?
    var networks: [Network]?
    var serials: [Serial]?
    var sound: [Sound]?
    var backend: String
    var configurationVersion: Int

    enum CodingKeys: String, CodingKey {
        case information = "Information"
        case system = "System"
        case qemu = "QEMU"
        case input = "Input"
        case sharing = "Sharing"
        case displays = "Display"
        case drives = "Drive"
        case networks = "Network"
        case serials = "Serial"
        case sound = "Sound"
        case backend = "Backend"
        case configurationVersion = "ConfigurationVersion"
    }

    var isSecureBootUsed: Bool {
        // As in UTM: the secure boot firmware comes with the TPM, on the machines that have one
        qemu.hasTPMDevice && ["x86_64", "i386", "aarch64"].contains(system.architecture)
    }

    static func macMulatorArchitecture(_ utmArchitecture: String) -> String? {
        ARCHITECTURES.first { $0.utm == utmArchitecture }?.macMulator
    }

    static func guestOS(icon: String?, architecture: String) -> (os: String, subtype: String) {
        if icon == ICON_MAC || icon == ICON_MACOS, Utils.QEMU_MAC_GUESTS_SUPPORTED {
            if [QemuConstants.ARCH_PPC, QemuConstants.ARCH_PPC64].contains(architecture) {
                return (QemuConstants.OS_MAC, QemuConstants.SUB_MAC_TIGER)
            } else if architecture == QemuConstants.ARCH_68K {
                return (QemuConstants.OS_MAC, QemuConstants.SUB_SYSTEM_7)
            } else if architecture == QemuConstants.ARCH_X64 {
                // Refined on the arguments of the VM by intelMacGuest
                return (QemuConstants.OS_MAC, QemuConstants.SUB_MAC_SEQUOIA)
            }
        }
        if let match = ICONS.first(where: { $0.icon == icon }) {
            return (match.os, match.subtype)
        }
        if let icon, OTHER_LINUX_ICONS.contains(icon) {
            return (QemuConstants.OS_LINUX, QemuConstants.SUB_LINUX_GENERIC)
        }
        return (QemuConstants.OS_OTHER, QemuConstants.SUB_OTHER_GENERIC)
    }

    static func icon(os: String, subtype: String) -> String? {
        if let match = ICONS.first(where: { $0.os == os && $0.subtype == subtype }) {
            return match.icon
        }
        return switch os {
        case QemuConstants.OS_WIN: "windows"
        case QemuConstants.OS_LINUX: "linux"
        case QemuConstants.OS_MAC: ICON_MAC
        default: nil
        }
    }

    static func isGLVideoDevice(_ hardware: String) -> Bool {
        hardware.contains("-gl")
    }

    static func macMulatorVideoDevice(_ hardware: String) -> String? {
        if let device = VIDEO_DEVICES[hardware] {
            return device
        }
        return QemuConstants.ALL_VIDEO_ADAPTERS_DESC.keys.contains(hardware) ? hardware : nil
    }

    // MacMulator leaves these machines with the video card of their board, while UTM starts every machine with -nodefaults
    static func boardVideoDevice(for architecture: String) -> String? {
        switch architecture {
        case QemuConstants.ARCH_PPC, QemuConstants.ARCH_PPC64, QemuConstants.ARCH_ARM: QemuConstants.VGA_STANDARD
        case QemuConstants.ARCH_68K: QemuConstants.VGA_NUBUS_MACFB
        case QemuConstants.ARCH_X86: QemuConstants.VGA_VIRTIO
        default: nil
        }
    }

    // UTM adds the RNG as a PCI device, which the Quadra has no bus for, and the classic guests have no driver for
    static func isRNGDeviceSupported(_ architecture: String) -> Bool {
        [QemuConstants.ARCH_X86, QemuConstants.ARCH_X64, QemuConstants.ARCH_ARM64].contains(architecture)
    }

    static func diskInterface(for architecture: String) -> String {
        switch architecture {
        case QemuConstants.ARCH_ARM64: INTERFACE_VIRTIO
        case QemuConstants.ARCH_ARM, QemuConstants.ARCH_PPC64, QemuConstants.ARCH_68K: INTERFACE_SCSI
        default: INTERFACE_IDE
        }
    }

    static func cdInterface(for architecture: String) -> String {
        architecture == QemuConstants.ARCH_ARM64 ? INTERFACE_USB : diskInterface(for: architecture)
    }

    static func variableStoreLength(_ firmware: Data) -> Int? {
        let signatureOffset = 0x28
        let lengthOffset = 0x20
        guard firmware.count >= signatureOffset + 4,
              firmware.subdata(in: signatureOffset ..< signatureOffset + 4) == Data("_FVH".utf8)
        else {
            return nil
        }
        let length = firmware.subdata(in: lengthOffset ..< lengthOffset + 8).withUnsafeBytes { UInt64(littleEndian: $0.loadUnaligned(as: UInt64.self)) }
        return length > 0 && length <= UInt64(firmware.count) ? Int(length) : nil
    }

    /// Whether the firmware would boot an installed system: the entries it creates by itself for the disks, the shell and
    /// the setup have no file in their path, while the ones installers write point to a boot loader
    static func hasInstalledSystemBootEntry(_ firmware: Data) -> Bool {
        let variables = globalVariables(firmware)
        guard let bootOrder = variables["BootOrder"] else { return false }
        return stride(from: 0, to: bootOrder.count - 1, by: 2).contains { offset in
            let number = Int(bootOrder[offset]) | Int(bootOrder[offset + 1]) << 8
            return variables[String(format: "Boot%04X", number)].map(isInstalledSystemBootOption) ?? false
        }
    }

    private static func globalVariables(_ firmware: Data) -> [String: [UInt8]] {
        guard let volumeLength = variableStoreLength(firmware) else { return [:] }
        let store = [UInt8](firmware.prefix(volumeLength))
        let integer: (Int, Int) -> Int = { offset, size in
            (0 ..< size).reduce(0) { $0 | Int(store[offset + $1]) << (8 * $1) }
        }
        // gEfiAuthenticatedVariableGuid: the variable format of the firmware of both UTM and MacMulator
        let storeSignature: [UInt8] = [0x78, 0x2C, 0xF3, 0xAA, 0x7B, 0x94, 0x9A, 0x43, 0xA1, 0x80, 0x2E, 0x14, 0x4E, 0xC3, 0x77, 0x92]
        let globalVariableGUID: [UInt8] = [0x61, 0xDF, 0xE4, 0x8B, 0xCA, 0x93, 0xD2, 0x11, 0xAA, 0x0D, 0x00, 0xE0, 0x98, 0x03, 0x2B, 0x8C]
        let storeHeaderLength = 28
        let variableHeaderLength = 60
        let stateAdded = 0x3F
        let stateBeingReplaced = 0x3E

        guard store.count >= 0x32 else { return [:] }
        let storeOffset = integer(0x30, 2)
        guard storeOffset + storeHeaderLength <= store.count, Array(store[storeOffset ..< storeOffset + 16]) == storeSignature else { return [:] }
        let end = min(storeOffset + integer(storeOffset + 16, 4), store.count)

        var variables: [String: [UInt8]] = [:]
        var offset = storeOffset + storeHeaderLength
        while offset + variableHeaderLength <= end, integer(offset, 2) == 0x55AA {
            let state = integer(offset + 2, 1)
            let nameOffset = offset + variableHeaderLength
            let dataOffset = nameOffset + integer(offset + 36, 4)
            let dataEnd = dataOffset + integer(offset + 40, 4)
            guard dataEnd <= end else { break }
            if state == stateAdded || state == stateBeingReplaced, Array(store[offset + 44 ..< nameOffset]) == globalVariableGUID {
                let name = String(decoding: stride(from: nameOffset, to: dataOffset - 1, by: 2).map { UInt16(integer($0, 2)) }.prefix { $0 != 0 }, as: UTF16.self)
                if state == stateAdded || variables[name] == nil {
                    variables[name] = Array(store[dataOffset ..< dataEnd])
                }
            }
            offset = (dataEnd + 3) & ~3
        }
        return variables
    }

    private static func isInstalledSystemBootOption(_ option: [UInt8]) -> Bool {
        let activeAttribute: UInt8 = 1
        let mediaType: UInt8 = 4
        let filePathSubtype: UInt8 = 4
        // Attributes, length of the device path, description and device path
        guard option.count >= 6, option[0] & activeAttribute != 0 else { return false }
        var offset = 6
        while offset + 1 < option.count, option[offset] != 0 || option[offset + 1] != 0 {
            offset += 2
        }
        offset += 2
        let end = min(offset + (Int(option[4]) | Int(option[5]) << 8), option.count)
        while offset + 4 <= end {
            if option[offset] == mediaType, option[offset + 1] == filePathSubtype {
                return true
            }
            let length = Int(option[offset + 2]) | Int(option[offset + 3]) << 8
            guard length >= 4 else { return false }
            offset += length
        }
        return false
    }

    static func qcow2VirtualSize(_ path: String) -> Int64? {
        guard let handle = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? handle.close() }
        guard let header = try? handle.read(upToCount: 32), header.count == 32, header.prefix(4) == Data([0x51, 0x46, 0x49, 0xFB]) else {
            return nil
        }
        return header.subdata(in: 24 ..< 32).withUnsafeBytes { Int64(bigEndian: $0.loadUnaligned(as: Int64.self)) }
    }

    static func macGuestArguments(subtype: String, hvf: Bool) -> [String] {
        // UTM has no CPU vendor and no Apple SMC: as additional arguments, the -cpu of UTM is replaced by this later one
        let isNative = Utils.hostArchitecture() == QemuConstants.HOST_X86_64 && !Utils.isRunningInEmulation()
        var arguments = [CPU_ARGUMENT, Utils.getCpuTypeForSubType(QemuConstants.OS_MAC, subtype, isNative && hvf)]
        #if ENTHUSIAST
            if !Utils.isVirtualSMCUsed(os: QemuConstants.OS_MAC, subtype: subtype) {
                arguments += [DEVICE_ARGUMENT, QemuConstants.APPLE_SMC.replacingOccurrences(of: "\"", with: "")]
            }
        #endif
        return arguments
    }

    static func intelMacGuest(arguments: [String], hvf: Bool) -> (subtype: String, remainingArguments: [String]) {
        var remaining = arguments
        // MacMulator adds the SMC of Qemu itself, up to Catalina: a second one would not start
        var hasAppleSMC = false
        while let index = remaining.indices.dropLast().first(where: { remaining[$0] == DEVICE_ARGUMENT && remaining[$0 + 1].hasPrefix(APPLE_SMC_DEVICE) }) {
            remaining.removeSubrange(index ... index + 1)
            hasAppleSMC = true
        }
        // UTM has no macOS version: the newest one that MacMulator runs with the same SMC and CPU of the VM
        let candidates = INTEL_MAC_VERSIONS.reversed().filter { Utils.isVirtualSMCUsed(os: QemuConstants.OS_MAC, subtype: $0) != hasAppleSMC }
        guard let cpuIndex = remaining.indices.dropLast().last(where: { remaining[$0] == CPU_ARGUMENT }) else {
            return (candidates.first ?? QemuConstants.SUB_MAC_SEQUOIA, remaining)
        }
        let cpu = remaining[cpuIndex + 1]
        if let subtype = candidates.first(where: { macGuestArguments(subtype: $0, hvf: hvf)[1] == cpu }) {
            remaining.removeSubrange(cpuIndex ... cpuIndex + 1)
            return (subtype, remaining)
        }
        return (candidates.first ?? QemuConstants.SUB_MAC_SEQUOIA, remaining)
    }

    static func linearTPMState(permanentState: Data) -> Data {
        // UTM keeps the swtpm state in one file (the "linear" file:// backend), MacMulator in a folder (the dir:// backend).
        // Both store the same blobs: the permanent state is the first one of the file, after its little-endian header
        var sectionLength = 1
        while sectionLength < permanentState.count {
            sectionLength <<= 1
        }
        var data = Data()
        withUnsafeBytes(of: SWTPM_LINEAR_MAGIC.littleEndian) { data.append(contentsOf: $0) }
        data.append(contentsOf: [SWTPM_LINEAR_VERSION, 0])
        withUnsafeBytes(of: UInt16(SWTPM_LINEAR_HEADER_SIZE).littleEndian) { data.append(contentsOf: $0) }
        for value in [UInt32(SWTPM_LINEAR_HEADER_SIZE), UInt32(permanentState.count), UInt32(sectionLength)] {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        data.append(Data(count: (SWTPM_LINEAR_STATES - 1) * 12))
        data.append(permanentState)
        data.append(Data(count: sectionLength - permanentState.count))
        return data
    }

    static func permanentTPMState(linearState: Data) -> Data? {
        func value<T: FixedWidthInteger>(_: T.Type, at offset: Int) -> T {
            linearState.subdata(in: offset ..< offset + MemoryLayout<T>.size).withUnsafeBytes { T(littleEndian: $0.loadUnaligned(as: T.self)) }
        }
        guard linearState.count >= SWTPM_LINEAR_HEADER_SIZE, value(UInt64.self, at: 0) == SWTPM_LINEAR_MAGIC, linearState[8] <= SWTPM_LINEAR_VERSION else {
            return nil
        }
        let headerSize = Int(value(UInt16.self, at: 10))
        let offset = Int(value(UInt32.self, at: 12))
        let length = Int(value(UInt32.self, at: 16))
        guard offset >= headerSize, length > 0, offset + length <= linearState.count else {
            return nil
        }
        return linearState.subdata(in: offset ..< offset + length)
    }

    static func isOpenCoreImage(_ path: String) -> Bool {
        (try? FatImage(path: path).readFile(OPENCORE_CONFIG_PATH)) != nil
    }
}

@available(macOS 11.0, *)
extension UTMQemuConfiguration {
    init(exporting vm: VirtualMachine, dataPath: String) throws {
        typealias Helper = VMImportExportHelper
        guard let architecture = Self.ARCHITECTURES.first(where: { $0.macMulator == vm.architecture }) else {
            throw VMImportExportError.utmArchitectureUnsupported(name: vm.displayName, architecture: vm.architecture)
        }

        let macGuestArguments = QemuUtils.requiresOpenCore(vm) ? Self.macGuestArguments(subtype: vm.subtype, hvf: vm.hvf ?? Utils.getAccelForSubType(vm.os, vm.subtype)) : []
        let additionalArguments = macGuestArguments + Self.additionalArguments(of: vm)
        let bootMode = vm.bootMode ?? Utils.getBootModeForSubType(vm.os, vm.subtype)
        let isUefi = bootMode == QemuConstants.BOOT_UEFI || bootMode == QemuConstants.BOOT_UEFI_SECURE
        let isSecureBoot = bootMode == QemuConstants.BOOT_UEFI_SECURE
        if isUefi {
            try Self.exportEfiVariables(of: vm, isSecureBoot: isSecureBoot, to: dataPath + "/" + Helper.UTM_EFI_VARIABLE_STORE_NAME)
        }
        // Windows seals the BitLocker key in the TPM: without its state UTM would ask for the recovery key
        if let permanentState = FileManager.default.contents(atPath: vm.path + "/" + Self.TPM_STATE_FOLDER + "/" + Self.TPM_PERMANENT_STATE_NAME) {
            try Self.linearTPMState(permanentState: permanentState).write(to: URL(fileURLWithPath: dataPath + "/" + Self.TPM_DATA_NAME))
        }

        var drives: [Drive] = []
        if QemuUtils.requiresOpenCore(vm) {
            // OpenCore is rebuilt by MacMulator on every start: UTM gets it as the first disk, so that the firmware boots it
            let identifier = UUID().uuidString
            let imageName = identifier + "." + Helper.UTM_DISK_EXTENSION
            try QemuUtils.writeOpenCoreImage(at: dataPath + "/" + imageName, screenResolution: Self.openCoreResolution(for: vm))
            drives.append(Drive(imageName: imageName, imageType: Self.IMAGE_TYPE_DISK, interface: Self.INTERFACE_IDE, interfaceVersion: 1, identifier: identifier, isReadOnly: false))
        }
        for drive in vm.drives {
            let identifier = UUID().uuidString
            if drive.mediaType == QemuConstants.MEDIATYPE_DISK || drive.mediaType == QemuConstants.MEDIATYPE_NVME {
                let imageName = identifier + "." + (drive.format == QemuConstants.FORMAT_QCOW2 ? Self.QCOW2_EXTENSION : Helper.UTM_DISK_EXTENSION)
                let (terminationCode, errorMessage) = DiskImageConversionHelper().copy(drive.path, to: dataPath + "/" + imageName, progress: nil)
                guard terminationCode == 0 else {
                    throw VMImportExportError.copyFailed(reason: errorMessage ?? drive.path)
                }
                let interface = drive.mediaType == QemuConstants.MEDIATYPE_NVME ? Self.INTERFACE_NVME : Self.diskInterface(for: vm.architecture)
                drives.append(Drive(imageName: imageName, imageType: Self.IMAGE_TYPE_DISK, interface: interface, interfaceVersion: 1, identifier: identifier, isReadOnly: false))
            } else if drive.mediaType == QemuConstants.MEDIATYPE_CDROM || drive.mediaType == QemuConstants.MEDIATYPE_USB_CDROM {
                // Install media stay on the Mac: UTM gets an empty drive, where they can be mounted again
                drives.append(Drive(imageName: nil, imageType: Self.IMAGE_TYPE_CD, interface: Self.cdInterface(for: vm.architecture), interfaceVersion: 1, identifier: identifier, isReadOnly: true))
            }
        }

        if !drives.contains(where: { $0.imageType == Self.IMAGE_TYPE_CD }) {
            // As in the VMs created by UTM: its guest tools and the images chosen at run time go in an empty removable drive
            drives.append(Drive(imageName: nil, imageType: Self.IMAGE_TYPE_CD, interface: Self.cdInterface(for: vm.architecture), interfaceVersion: 1, identifier: UUID().uuidString, isReadOnly: true))
        }

        var networks: [Network] = []
        if vm.isNetworkEnabled {
            let vmnetMode = vm.networkMode == QemuConstants.NETWORK_MODE_VMNET ? VmnetNetwork.effectiveNetwork(withId: vm.vmnetNetworkId)?.mode : nil
            let mode = switch vm.networkMode {
            case QemuConstants.NETWORK_MODE_BRIDGED: Self.NETWORK_BRIDGED
            case QemuConstants.NETWORK_MODE_VMNET: vmnetMode == .shared ? Self.NETWORK_SHARED : Self.NETWORK_HOST
            default: Self.NETWORK_EMULATED
            }
            let appleAttachments = [QemuConstants.ATTACHMENT_NAT, QemuConstants.ATTACHMENT_BRIDGED, QemuConstants.ATTACHMENT_VMNET]
            let hardware = vm.networkDevice.flatMap { appleAttachments.contains($0) ? nil : $0 } ?? Utils.getNetworkForSubType(vm.os, vm.subtype, MacMulatorConstants.QEMU_VM)
            let portForward = mode == Self.NETWORK_EMULATED ? (vm.portMappings ?? []).map { PortForward(networkProtocol: Self.PROTOCOL_TCP, hostPort: Int($0.hostPort), guestPort: Int($0.vmPort)) } : []
            networks.append(Network(
                mode: mode,
                hardware: hardware,
                macAddress: vm.macAddress ?? VZMACAddress.randomLocallyAdministered().string,
                isIsolateFromHost: vmnetMode == .isolated,
                portForward: portForward,
                bridgeInterface: mode == Self.NETWORK_BRIDGED ? vm.physicalBridgeNetworkDevice : nil
            ))
        }

        var displays: [Display] = []
        if !Utils.isHeadless(vm) {
            var videoDevice = vm.videoDevice ?? Utils.getVideoForSubType(vm.os, vm.subtype)
            if let boardVideoDevice = Self.boardVideoDevice(for: vm.architecture) {
                videoDevice = boardVideoDevice
            } else if QemuUtils.requiresOpenCore(vm) {
                // Never paravirtualized graphics: they draw through the main dispatch queue, which UTM blocks by running the
                // main loop of Qemu in the main thread, so the screen would stay at "Guest has not initialized the display"
                videoDevice = QemuConstants.VGA_VIRTIO
            } else if vm.enable3DAcceleration == true {
                videoDevice = Utils.convertDeviceToGLVariant(videoDevice)
            }
            displays.append(Display(hardware: videoDevice, isDynamicResolution: true, upscalingFilter: "Linear", downscalingFilter: "Linear", isNativeResolution: false))
        }

        let sound: [Sound] = switch vm.architecture {
        case QemuConstants.ARCH_X64: [Sound(hardware: Utils.getSoundForSubType(vm.os, vm.subtype))]
        case QemuConstants.ARCH_X86: [Sound(hardware: QemuConstants.SOUND_AC97)]
        case QemuConstants.ARCH_ARM64: [Sound(hardware: QemuConstants.SOUND_HDA)]
        default: []
        }

        self.init(
            information: UTMConfiguration.Information(name: vm.displayName, isIconCustom: false, icon: Self.icon(os: vm.os, subtype: vm.subtype), notes: vm.description.isEmpty ? nil : vm.description, uuid: UUID().uuidString),
            system: System(architecture: architecture.utm, target: architecture.target, cpu: "default", cpuFlagsAdd: [], cpuFlagsRemove: [], cpuCount: vm.cpus, isForceMulticore: false, memorySize: Int(vm.memory), jitCacheSize: 0),
            qemu: QEMU(
                hasDebugLog: false,
                hasUefiBoot: isUefi,
                hasRNGDevice: Self.isRNGDeviceSupported(vm.architecture),
                hasBalloonDevice: false,
                hasTPMDevice: isSecureBoot || Utils.getTPMForSubType(vm.os, vm.subtype),
                hasHypervisor: vm.hvf ?? Utils.getAccelForSubType(vm.os, vm.subtype),
                hasTSO: false,
                hasRTCLocalTime: Utils.isRtcInLocalTime(vm),
                hasPS2Controller: false,
                // UTM adds an Intel IOMMU by default: the macOS driver reads its registers with 64-bit instructions that
                // the HVF emulator of Qemu does not handle, and Qemu aborts ("bad size") while the kernel starts
                hasInterruptRemapping: vm.os == QemuConstants.OS_MAC ? false : nil,
                additionalArguments: additionalArguments
            ),
            input: Input(usbBusSupport: vm.architecture == QemuConstants.ARCH_ARM64 ? "3.0" : "2.0", hasUsbSharing: false, maximumUsbShare: 3),
            sharing: Sharing(directoryShareMode: (vm.sharedFolders ?? []).isEmpty ? Self.SHARE_NONE : Self.SHARE_WEBDAV, isDirectoryShareReadOnly: vm.isSharedFoldersShareReadOnly, hasClipboardSharing: true),
            displays: displays,
            drives: drives,
            networks: networks,
            serials: [],
            sound: sound,
            backend: Helper.UTM_BACKEND_QEMU,
            configurationVersion: Helper.UTM_CONFIGURATION_VERSION
        )
    }

    private static func openCoreResolution(for vm: VirtualMachine) -> String {
        // UTM gets virtio-vga, which supports fewer resolutions than paravirtualized graphics
        let enable3DAcceleration = vm.enable3DAcceleration
        vm.enable3DAcceleration = false
        defer { vm.enable3DAcceleration = enable3DAcceleration }
        return Utils.getResolutionOnly(Utils.allowedResolution(for: vm))
    }

    private static func additionalArguments(of vm: VirtualMachine) -> [String] {
        guard let command = vm.qemuCommand, let customArguments = Shell.splitArguments(command) else {
            return []
        }
        vm.qemuCommand = nil
        defer { vm.qemuCommand = command }
        guard let generatedArguments = Shell.splitArguments(QemuRunner(virtualMachine: vm).getQemuCommand()),
              customArguments.count > generatedArguments.count,
              Array(customArguments.prefix(generatedArguments.count)) == generatedArguments
        else {
            return []
        }
        return Array(customArguments.dropFirst(generatedArguments.count))
    }

    private static func exportEfiVariables(of vm: VirtualMachine, isSecureBoot: Bool, to path: String) throws {
        let url = URL(fileURLWithPath: path)
        if vm.architecture == QemuConstants.ARCH_ARM64 {
            // The variable store of the ARM firmware is a file of its own, in the same format as the UTM one
            let name = isSecureBoot ? QemuConstants.MEDIATYPE_EFI_SECURE_VARS : QemuConstants.MEDIATYPE_EFI_VARS
            let template = isSecureBoot ? "SECURE_EFI_VARS_ARM.fd" : "EFI_VARS_ARM.fd"
            let source = vm.path + "/" + name + "-0." + MacMulatorConstants.EFI_EXTENSION
            try FileManager.default.copyItem(atPath: FileManager.default.fileExists(atPath: source) ? source : Bundle.main.path(forResource: template, ofType: nil) ?? source, toPath: path)
        } else if vm.architecture == QemuConstants.ARCH_X64 {
            // The x86_64 firmware is in one file, with the variable store at its start: UTM keeps them apart
            let name = isSecureBoot ? QemuConstants.MEDIATYPE_EFI_SECURE : QemuConstants.MEDIATYPE_EFI
            let template = isSecureBoot ? "SECURE_EFI_x64.fd" : "EFI_x64.fd"
            let source = vm.path + "/" + name + "-0." + MacMulatorConstants.EFI_EXTENSION
            let firmwarePath = FileManager.default.fileExists(atPath: source) ? source : Bundle.main.path(forResource: template, ofType: nil) ?? source
            let firmware = try Data(contentsOf: URL(fileURLWithPath: firmwarePath))
            if let length = variableStoreLength(firmware) {
                try firmware.prefix(length).write(to: url)
            }
        }
    }
}
