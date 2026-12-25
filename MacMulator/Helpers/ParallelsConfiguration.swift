//
//  ParallelsConfiguration.swift
//  MacMulator
//
//  Created by Vale on 22/12/2026.
//

import Foundation
import Virtualization

enum ParallelsConfigurationError: Error {
    case invalidConfiguration
    case invalidDiskDescriptor
    case unsupportedImageType
}

struct ParallelsConfiguration {
    struct HardDisk {
        var systemName: String
        var interfaceType: Int
        var sizeInMegabytes: Int
        var isImage = true
        var isEnabled = true
        var index = 0
    }

    struct NetworkAdapter {
        var emulatedType: Int
        var adapterType: Int
        var macAddress: String
        var adapterName: String?
        var isEnabled = true
    }

    struct DiskImage {
        var fileName: String
        var isCompressed: Bool
        var size: Int64?
    }

    static let CONFIG_NAME = "config.pvs"
    static let DISK_DESCRIPTOR_NAME = "DiskDescriptor.xml"
    static let DISK_EXTENSION = "hdd"
    static let IMAGE_EXTENSION = "hds"
    static let BASE_IMAGE_GUID = "{5fbaabe3-6958-40ff-92a7-860e329aab41}"
    /// The version of Parallels Desktop that made the VM which "xmlData" takes its elements and "_patch" attributes from.
    /// They belong together: to move to another version, compare all of them with a new VM made by it
    static let APP_VERSION = "27.1.0-58756"

    static let OS_TYPE_MAC = 7
    static let OS_TYPE_WINDOWS = 8
    static let OS_TYPE_LINUX = 9
    static let OS_TYPE_OTHER = 255
    static let OS_NUMBER_MAC_GENERIC = 1795
    static let OS_NUMBER_WINDOWS_GENERIC = 2303
    static let OS_NUMBER_LINUX_GENERIC = 2559
    static let OS_NUMBER_OTHER = 65535

    static let EFI_DISABLED = 0
    static let EFI_X64 = 1
    static let EFI_ARM64 = 5
    /// A value that is not a number: Parallels never writes it
    static let EFI_UNKNOWN = -1
    static let SECURE_BOOT_DISABLED = 0
    static let SECURE_BOOT_ENABLED = 1
    static let TPM_NONE = 0
    static let TPM_2 = 201
    static let VIDEO_PARALLELS = 0
    static let VIDEO_VIRTIO = 1
    static let VIDEO_APPLE = 2
    static let SOUND_AC97 = 0
    static let SOUND_HD_AUDIO = 2
    static let HYPERVISOR_PARALLELS = 0
    static let HYPERVISOR_APPLE = 1
    static let NETWORK_BUS_PCI = 0

    static let INTERFACE_IDE = 0
    static let INTERFACE_SATA = 2
    static let INTERFACE_NVME = 3

    static let NETWORK_HOST_ONLY = 0
    static let NETWORK_SHARED = 1
    static let NETWORK_BRIDGED = 2
    static let ADAPTER_RTL8139 = 1
    static let ADAPTER_E1000 = 2
    static let ADAPTER_VIRTIO = 3
    static let DEFAULT_ADAPTER_NAME = "Default Adapter"

    static let BOOT_DEVICE_CDROM = 5
    static let BOOT_DEVICE_HDD = 6

    static let WINDOWS_OS_NUMBERS: [Int: String] = [
        2049: QemuConstants.SUB_WINDOWS_3,
        2050: QemuConstants.SUB_WINDOWS_95,
        2051: QemuConstants.SUB_WINDOWS_98,
        2052: QemuConstants.SUB_WINDOWS_ME,
        2053: QemuConstants.SUB_WINDOWS_NT,
        2054: QemuConstants.SUB_WINDOWS_2000,
        2055: QemuConstants.SUB_WINDOWS_XP,
        2057: QemuConstants.SUB_WINDOWS_VISTA,
        2059: QemuConstants.SUB_WINDOWS_7,
        2060: QemuConstants.SUB_WINDOWS_8,
        2062: QemuConstants.SUB_WINDOWS_8_1,
        2063: QemuConstants.SUB_WINDOWS_10,
        2067: QemuConstants.SUB_WINDOWS_11,
    ]

    /// The versions with an NVMe driver of their own: the older ones only boot from the disk of their profile
    static let WINDOWS_WITH_NVME_DRIVER: Set<String> = [QemuConstants.SUB_WINDOWS_8_1, QemuConstants.SUB_WINDOWS_10, QemuConstants.SUB_WINDOWS_11]

    static let LINUX_OS_NUMBERS: [Int: String] = [
        2305: QemuConstants.SUB_RED_HAT,
        2310: QemuConstants.SUB_DEBIAN,
        2311: QemuConstants.SUB_FEDORA,
        2314: QemuConstants.SUB_UBUNTU,
        2317: QemuConstants.SUB_CENTOS_LINUX,
        2319: QemuConstants.SUB_OPENSUSE,
        2321: QemuConstants.SUB_MAGEIA,
        2322: QemuConstants.SUB_LINUX_MINT,
        2326: QemuConstants.SUB_ELEMENTARY,
        2327: QemuConstants.SUB_KALI_LINUX,
        2328: QemuConstants.SUB_MANJARO,
        2329: QemuConstants.SUB_ZORIN,
    ]

    var name: String
    var uuid: String
    var description: String
    var osType: Int
    var osNumber: Int
    var cpus: Int
    var memory: Int
    var efiMode: Int
    var secureBoot: Int
    var tpmType: Int
    var videoType: Int
    var isRosettaEnabled: Bool
    var hardDisks: [HardDisk]
    var cdRomCount: Int
    var networkAdapters: [NetworkAdapter]
    var bootDiskIndexes: [Int] = []

    var disksInBootOrder: [HardDisk] {
        let position: (HardDisk) -> Int = { bootDiskIndexes.firstIndex(of: $0.index) ?? Int.max }
        return hardDisks.enumerated().sorted { first, second in
            (position(first.element), first.offset) < (position(second.element), second.offset)
        }.map(\.element)
    }

    /// The architecture of the guest: Parallels has no element for it, but only ARM guests have the ARM firmware.
    /// None when the firmware is one that MacMulator does not know: guessing would make a VM that does not boot
    var architecture: String? {
        switch efiMode {
        case ParallelsConfiguration.EFI_ARM64:
            QemuConstants.ARCH_ARM64
        case ParallelsConfiguration.EFI_DISABLED, ParallelsConfiguration.EFI_X64:
            QemuConstants.ARCH_X64
        default:
            nil
        }
    }

    var isEfiEnabled: Bool {
        efiMode != ParallelsConfiguration.EFI_DISABLED
    }

    private var isIntelMac: Bool {
        osType == ParallelsConfiguration.OS_TYPE_MAC && efiMode != ParallelsConfiguration.EFI_ARM64
    }

    var isSecureBootEnabled: Bool {
        isEfiEnabled && secureBoot != ParallelsConfiguration.SECURE_BOOT_DISABLED
    }

    init(name: String, uuid: String = ParallelsConfiguration.newUUID(), description: String, osType: Int, osNumber: Int, cpus: Int, memory: Int, efiMode: Int, secureBoot: Int, tpmType: Int, videoType: Int, isRosettaEnabled: Bool, hardDisks: [HardDisk], cdRomCount: Int, networkAdapters: [NetworkAdapter]) {
        self.name = name
        self.uuid = uuid
        self.description = description
        self.osType = osType
        self.osNumber = osNumber
        self.cpus = cpus
        self.memory = memory
        self.efiMode = efiMode
        self.secureBoot = secureBoot
        self.tpmType = tpmType
        self.videoType = videoType
        self.isRosettaEnabled = isRosettaEnabled
        self.hardDisks = hardDisks
        self.cdRomCount = cdRomCount
        self.networkAdapters = networkAdapters
    }

    init(data: Data) throws {
        guard let document = try? XMLDocument(data: data, options: .nodeLoadExternalEntitiesNever), let root = document.rootElement(), root.name == "ParallelsVirtualMachine" else {
            throw ParallelsConfigurationError.invalidConfiguration
        }
        let text: (String) -> String? = { path in
            (try? root.nodes(forXPath: path))?.first?.stringValue
        }
        let number: (String) -> Int? = { path in
            text(path).flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        }
        let elements: (String) -> [XMLElement] = { path in
            ((try? root.nodes(forXPath: path)) ?? []).compactMap { $0 as? XMLElement }
        }
        let childText: (XMLElement, String) -> String? = { element, childName in
            element.elements(forName: childName).first?.stringValue
        }
        let childNumber: (XMLElement, String) -> Int? = { element, childName in
            childText(element, childName).flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        }

        name = text("Identification/VmName") ?? ""
        uuid = text("Identification/VmUuid") ?? ParallelsConfiguration.newUUID()
        description = text("Settings/General/VmDescription") ?? ""
        osType = number("Settings/General/OsType") ?? ParallelsConfiguration.OS_TYPE_OTHER
        osNumber = number("Settings/General/OsNumber") ?? ParallelsConfiguration.OS_NUMBER_OTHER
        cpus = number("Hardware/Cpu/Number") ?? 0
        memory = number("Hardware/Memory/RAM") ?? 0
        if text("Settings/Startup/Bios/EfiEnabled")?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true {
            // Without a value the guest is taken for one of the architecture of this Mac, the one Parallels runs, with UEFI
            efiMode = Utils.getPreferredArchitecture() == QemuConstants.ARCH_ARM64 ? ParallelsConfiguration.EFI_ARM64 : ParallelsConfiguration.EFI_X64
        } else {
            efiMode = number("Settings/Startup/Bios/EfiEnabled") ?? ParallelsConfiguration.EFI_UNKNOWN
        }
        secureBoot = number("Settings/Startup/Bios/EfiSecureBoot") ?? ParallelsConfiguration.SECURE_BOOT_DISABLED
        tpmType = number("Hardware/TpmChip/Type") ?? ParallelsConfiguration.TPM_NONE
        videoType = number("Hardware/Video/Type") ?? ParallelsConfiguration.VIDEO_PARALLELS
        isRosettaEnabled = number("Settings/Tools/RosettaLinux/Enabled") == 1
        hardDisks = elements("Hardware/Hdd").enumerated().map { position, element in
            HardDisk(
                systemName: childText(element, "SystemName") ?? "",
                interfaceType: childNumber(element, "InterfaceType") ?? ParallelsConfiguration.INTERFACE_SATA,
                sizeInMegabytes: childNumber(element, "Size") ?? 0,
                isImage: childNumber(element, "EmulatedType") == 1,
                isEnabled: childNumber(element, "Enabled") != 0,
                index: childNumber(element, "Index") ?? position
            )
        }
        bootDiskIndexes = elements("Settings/Startup/BootingOrder/BootDevice")
            .filter { childNumber($0, "Type") == ParallelsConfiguration.BOOT_DEVICE_HDD && childNumber($0, "InUse") != 0 }
            .sorted { (childNumber($0, "BootingNumber") ?? Int.max) < (childNumber($1, "BootingNumber") ?? Int.max) }
            .compactMap { childNumber($0, "Index") }
        cdRomCount = elements("Hardware/CdRom").count
        networkAdapters = elements("Hardware/NetworkAdapter").map { element in
            NetworkAdapter(
                emulatedType: childNumber(element, "EmulatedType") ?? ParallelsConfiguration.NETWORK_SHARED,
                adapterType: childNumber(element, "AdapterType") ?? ParallelsConfiguration.ADAPTER_VIRTIO,
                macAddress: childText(element, "MAC") ?? "",
                adapterName: childText(element, "AdapterName"),
                isEnabled: childNumber(element, "Enabled") != 0
            )
        }
    }

    func xmlData() -> Data {
        // Parallels rejects a configuration where an element misses some of the children it expects, or the children named
        // by its "_patch" attributes: these are the elements a new VM of Parallels Desktop 27 has, reduced to the ones it needs
        let typeOf = ParallelsConfiguration.self
        let root = element("ParallelsVirtualMachine", attributes: ["schemaVersion": "1.0", "dyn_lists": "VirtualAppliance 0"], [
            element("AppVersion", typeOf.APP_VERSION),
            element("ValidRc", "0"),
            element("Identification", attributes: ["dyn_lists": ""], [
                element("VmUuid", uuid),
                element("VmName", name),
                element("ServerUuid", ""),
                element("ServerHost", ""),
            ]),
            element("Settings", attributes: ["dyn_lists": ""], [
                element("General", attributes: ["dyn_lists": "PrevOsNumber"], [
                    element("OsType", String(osType)),
                    element("OsNumber", String(osNumber)),
                    element("VmDescription", description),
                    element("IsTemplate", "0"),
                ]),
                element("Startup", attributes: ["AutoStart_patch": "2", "dyn_lists": "", "BootingOrder_patch": "1"], [
                    element("AutoStart", "0"),
                    element("WindowMode", "0"),
                    bootingOrder(),
                    element("Bios", attributes: ["EfiEnabled_patch": "", "dyn_lists": ""], [
                        element("EfiEnabled", String(efiMode)),
                        element("EfiSecureBoot", String(secureBoot)),
                    ]),
                ]),
                element("Tools", attributes: ["BusType_patch": "1", "dyn_lists": ""], [
                    element("SharedFolders", attributes: ["dyn_lists": ""], [
                        element("HostSharing", attributes: ["dyn_lists": "SharedFolder 0", "MapSharedFoldersOnLetters_patch": "1"], [
                            element("Enabled", "0"),
                            element("ShareAllMacDisks", "0"),
                            element("ShareUserHomeDir", "0"),
                            element("MapSharedFoldersOnLetters", "1"),
                        ]),
                    ]),
                    element("RosettaLinux", attributes: ["dyn_lists": ""], [
                        element("Enabled", isRosettaEnabled ? "1" : "0"),
                    ]),
                ]),
                element("Runtime", attributes: ["StickyMouse_patch": "2", "OptimizePowerConsumptionMode_patch": "1", "HypervisorType_patch": "", "UndoDisks_patch": "1", "CompactMode_patch": "1", "dyn_lists": ""], [
                    element("ForegroundPriority", "1"),
                    element("BackgroundPriority", "1"),
                    element("DiskCachePolicy", "1"),
                    element("CloseAppOnShutdown", "0"),
                    element("DockIcon", "0"),
                    element("OsResolutionInFullScreen", "0"),
                    element("UndoDisks", "0"),
                    element("SystemFlags", ""),
                    // Parallels picks its own hypervisor when the element is missing, while a new ARM VM uses Apple's one
                    element("HypervisorType", String(efiMode == typeOf.EFI_ARM64 ? typeOf.HYPERVISOR_APPLE : typeOf.HYPERVISOR_PARALLELS)),
                    // Parallels writes it for new VMs: without it, the network card of an ARM VM is virtio-mmio instead of PCI
                    element("NetworkBusType", String(typeOf.NETWORK_BUS_PCI)),
                ]),
                element("UsbController", attributes: ["UhcEnabled_patch": "1", "dyn_lists": ""], [
                    // Without UHCI, an Intel macOS guest gets no input from the virtual keyboard and mouse
                    element("UhcEnabled", isIntelMac ? "1" : "0"),
                    element("EhcEnabled", "1"),
                    element("XhcEnabled", "1"),
                ]),
            ]),
            hardware(),
        ])
        let document = XMLDocument(rootElement: root)
        document.version = "1.0"
        document.characterEncoding = "UTF-8"
        return document.xmlData(options: [.nodePrettyPrint])
    }

    static func newUUID() -> String {
        "{" + UUID().uuidString.lowercased() + "}"
    }

    static func diskDescriptor(name: String, imageFileName: String, sectors: Int64, blockSize: Int) -> Data {
        let heads: Int64 = 16
        let sectorsPerTrack: Int64 = 32
        let root = element("Parallels_disk_image", attributes: ["Version": "1.0"], [
            element("Disk_Parameters", [
                element("Disk_size", String(sectors)),
                element("Cylinders", String(sectors / (heads * sectorsPerTrack))),
                element("PhysicalSectorSize", "4096"),
                element("LogicSectorSize", "512"),
                element("Heads", String(heads)),
                element("Sectors", String(sectorsPerTrack)),
                element("Padding", "0"),
                element("Encryption", [
                    element("Engine", "{00000000-0000-0000-0000-000000000000}"),
                    element("Data", ""),
                    element("Salt", ""),
                ]),
                element("UID", newUUID()),
                element("Name", name),
                element("Miscellaneous", [
                    element("CompatLevel", "level2"),
                ]),
            ]),
            element("StorageData", [
                element("Storage", [
                    element("Start", "0"),
                    element("End", String(sectors)),
                    element("Blocksize", String(blockSize)),
                    element("Image", [
                        element("GUID", BASE_IMAGE_GUID),
                        element("Type", "Compressed"),
                        element("File", imageFileName),
                    ]),
                ]),
            ]),
            element("Snapshots", [
                element("Shot", [
                    element("GUID", BASE_IMAGE_GUID),
                    element("ParentGUID", "{00000000-0000-0000-0000-000000000000}"),
                ]),
            ]),
        ])
        let document = XMLDocument(rootElement: root)
        document.version = "1.0"
        document.characterEncoding = "UTF-8"
        return document.xmlData(options: [.nodePrettyPrint])
    }

    static func diskImage(descriptor data: Data) throws -> DiskImage? {
        guard let document = try? XMLDocument(data: data, options: .nodeLoadExternalEntitiesNever), let root = document.rootElement(), root.name == "Parallels_disk_image" else {
            throw ParallelsConfigurationError.invalidDiskDescriptor
        }
        // qemu-img cannot read the chain of images of a disk with snapshots, nor a disk split in several images
        let images = ((try? root.nodes(forXPath: "StorageData/Storage/Image")) ?? []).compactMap { $0 as? XMLElement }
        let storageCount = ((try? root.nodes(forXPath: "StorageData/Storage")) ?? []).count
        guard storageCount == 1, images.count == 1, let image = images.first,
              let fileName = image.elements(forName: "File").first?.stringValue, !fileName.isEmpty
        else {
            return nil
        }
        let isCompressed: Bool
        switch image.elements(forName: "Type").first?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) {
        case "Compressed":
            isCompressed = true
        case "Plain":
            isCompressed = false
        default:
            throw ParallelsConfigurationError.unsupportedImageType
        }
        let sectors = (try? root.nodes(forXPath: "Disk_Parameters/Disk_size"))?.first?.stringValue
            .flatMap { Int64($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
        let size = sectors?.multipliedReportingOverflow(by: 512)
        return DiskImage(fileName: fileName, isCompressed: isCompressed, size: size?.overflow == false ? size?.partialValue : nil)
    }

    static func imageGeometry(_ path: String) -> (sectors: Int64, blockSize: Int)? {
        guard let handle = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? handle.close() }
        guard let header = try? handle.read(upToCount: 44), header.count == 44,
              let magic = String(data: header.prefix(16), encoding: .ascii),
              magic == "WithoutFreeSpace" || magic == "WithouFreSpacExt"
        else {
            return nil
        }
        let blockSize = header.subdata(in: 28 ..< 32).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self).littleEndian }
        let sectors = header.subdata(in: 36 ..< 44).withUnsafeBytes { $0.loadUnaligned(as: UInt64.self).littleEndian }
        return (Int64(sectors), Int(blockSize))
    }

    static func guestOS(osType: Int, osNumber: Int, architecture: String) -> (os: String, subtype: String) {
        let candidate: (os: String, subtype: String) = switch osType {
        case OS_TYPE_MAC:
            (QemuConstants.OS_MAC, intelMacSubtype())
        case OS_TYPE_WINDOWS:
            (QemuConstants.OS_WIN, WINDOWS_OS_NUMBERS[osNumber] ?? QemuConstants.SUB_WIN_GENERIC)
        case OS_TYPE_LINUX:
            (QemuConstants.OS_LINUX, LINUX_OS_NUMBERS[osNumber] ?? QemuConstants.SUB_LINUX_GENERIC)
        default:
            (QemuConstants.OS_OTHER, otherSubtype(architecture))
        }
        // All these systems have an Intel version, even when their profile is for the architecture of the Mac
        if architecture == QemuConstants.ARCH_X64 || Utils.getArchitectureForSubType(candidate.os, candidate.subtype) == architecture {
            return candidate
        }
        // The guest is an ARM one, while MacMulator only knows that system on Intel
        switch candidate.os {
        case QemuConstants.OS_WIN:
            return (QemuConstants.OS_WIN, QemuConstants.SUB_WINDOWS_11)
        case QemuConstants.OS_LINUX:
            return (QemuConstants.OS_LINUX, QemuConstants.SUB_LINUX_GENERIC)
        default:
            return (QemuConstants.OS_OTHER, otherSubtype(architecture))
        }
    }

    /// Parallels does not tell 32-bit Intel guests apart: they are the ones whose profile is x86
    static func virtualMachineArchitecture(os: String, subtype: String, architecture: String) -> String {
        let isX86 = architecture == QemuConstants.ARCH_X64 && Utils.getArchitectureForSubType(os, subtype) == QemuConstants.ARCH_X86
        return isX86 ? QemuConstants.ARCH_X86 : architecture
    }

    static func importedMediaType(os: String, subtype: String, interfaceType: Int) -> String {
        // OpenCore is set up for the disk of the macOS profile
        if os != QemuConstants.OS_MAC, interfaceType == INTERFACE_NVME || (os == QemuConstants.OS_WIN && WINDOWS_WITH_NVME_DRIVER.contains(subtype)) {
            return QemuConstants.MEDIATYPE_NVME
        }
        return os == QemuConstants.OS_LINUX ? QemuConstants.MEDIATYPE_DISK : Utils.getMediaTypeForSubType(os, subtype)
    }

    static func osIdentifiers(os: String, subtype: String) -> (type: Int, number: Int) {
        switch os {
        case QemuConstants.OS_MAC:
            (OS_TYPE_MAC, OS_NUMBER_MAC_GENERIC)
        case QemuConstants.OS_WIN:
            (OS_TYPE_WINDOWS, WINDOWS_OS_NUMBERS.first { $0.value == subtype }?.key ?? OS_NUMBER_WINDOWS_GENERIC)
        case QemuConstants.OS_LINUX:
            (OS_TYPE_LINUX, LINUX_OS_NUMBERS.first { $0.value == subtype }?.key ?? OS_NUMBER_LINUX_GENERIC)
        default:
            (OS_TYPE_OTHER, OS_NUMBER_OTHER)
        }
    }

    static func diskInterface(os: String, mediaType: String) -> Int {
        // macOS does not boot from the NVMe controller of Parallels
        os != QemuConstants.OS_MAC && mediaType == QemuConstants.MEDIATYPE_NVME ? INTERFACE_NVME : INTERFACE_SATA
    }

    static func videoType(os: String, subtype: String) -> Int {
        switch os {
        case QemuConstants.OS_LINUX:
            return VIDEO_VIRTIO
        case QemuConstants.OS_MAC:
            // The paravirtualized graphics of Apple need a driver that older versions of macOS do not have
            let versions = QemuConstants.ALL_MAC_VERSIONS
            guard let version = versions.firstIndex(of: subtype), let bigSur = versions.firstIndex(of: QemuConstants.SUB_MAC_BIG_SUR) else {
                return VIDEO_PARALLELS
            }
            return version >= bigSur ? VIDEO_APPLE : VIDEO_PARALLELS
        default:
            return VIDEO_PARALLELS
        }
    }

    static func parallelsMACAddress(_ macAddress: String?) -> String {
        let hex = (macAddress ?? "").replacingOccurrences(of: ":", with: "").replacingOccurrences(of: "-", with: "").uppercased()
        if hex.count == 12, hex.allSatisfy(\.isHexDigit) {
            return hex
        }
        return "001C42" + (0 ..< 3).map { _ in String(format: "%02X", UInt8.random(in: 0 ... 255)) }.joined()
    }

    static func macMulatorMACAddress(_ macAddress: String) -> String? {
        let hex = macAddress.lowercased()
        guard hex.count == 12, hex.allSatisfy(\.isHexDigit) else { return nil }
        return stride(from: 0, to: 12, by: 2).map { offset in
            let start = hex.index(hex.startIndex, offsetBy: offset)
            return String(hex[start ..< hex.index(start, offsetBy: 2)])
        }.joined(separator: ":")
    }

    // Parallels writes no version for macOS: the newest one that MacMulator runs on x86_64 on this Mac
    private static func intelMacSubtype() -> String {
        QemuConstants.ALL_MAC_VERSIONS.last { Utils.getArchitectureForSubType(QemuConstants.OS_MAC, $0) == QemuConstants.ARCH_X64 } ?? QemuConstants.SUB_MAC_GENERIC
    }

    private static func otherSubtype(_ architecture: String) -> String {
        architecture == QemuConstants.ARCH_ARM64 ? QemuConstants.SUB_OTHER_ARM_64 : QemuConstants.SUB_OTHER_x64
    }

    private func bootingOrder() -> XMLElement {
        var devices: [(type: Int, index: Int)] = hardDisks.indices.map { (ParallelsConfiguration.BOOT_DEVICE_HDD, $0) }
        devices += (0 ..< cdRomCount).map { (ParallelsConfiguration.BOOT_DEVICE_CDROM, $0) }
        return element("BootingOrder", attributes: ["dyn_lists": "BootDevice " + String(devices.count)], devices.enumerated().map { position, device in
            element("BootDevice", attributes: ["id": String(position), "dyn_lists": ""], [
                element("Index", String(device.index)),
                element("Type", String(device.type)),
                element("BootingNumber", String(position)),
                element("InUse", "1"),
            ])
        })
    }

    private func hardware() -> XMLElement {
        var children = [
            element("Cpu", attributes: ["AutoCountEnabled_patch": "1", "Type_patch": "2", "EnableVTxSupport_patch": "1", "dyn_lists": ""], [
                element("Number", String(cpus)),
                element("Mode", "0"),
                element("AccelerationLevel", "2"),
                element("EnableVTxSupport", "1"),
            ]),
            element("Memory", attributes: ["RamAutoSizeEnabled_patch": "1", "ExtendedMemoryLimits_patch": "1", "dyn_lists": ""], [
                element("RAM", String(memory)),
            ]),
            element("Video", attributes: ["ApertureOnlyCapable_patch": "2", "Type_patch": "1", "VideoMemorySize_patch": "1", "NativeScalingInGuest_patch": "", "dyn_lists": ""], [
                element("Enabled", "1"),
                element("Type", String(videoType)),
                element("VideoMemorySize", "0"),
                element("EnableDirectXShaders", "1"),
                element("Enable3DAcceleration", "1"),
            ]),
        ]
        children += (0 ..< cdRomCount).map { index in
            element("CdRom", attributes: ["id": String(index), "dyn_lists": ""], [
                element("Index", String(index)),
                element("Enabled", "1"),
                element("Connected", "0"),
                element("EmulatedType", "1"),
                element("SystemName", ""),
                element("UserFriendlyName", ""),
                element("Remote", "0"),
                element("InterfaceType", String(ParallelsConfiguration.INTERFACE_SATA)),
                element("StackIndex", String(hardDisks.count + index)),
                element("Passthrough", "1"),
            ])
        }
        children += hardDisks.enumerated().map { index, disk in
            element("Hdd", attributes: ["id": String(index), "dyn_lists": "Partition 0"], [
                element("Uuid", ParallelsConfiguration.newUUID()),
                element("Index", String(index)),
                element("Enabled", "1"),
                element("Connected", "1"),
                element("EmulatedType", "1"),
                element("SystemName", disk.systemName),
                element("UserFriendlyName", disk.systemName),
                element("Remote", "0"),
                element("InterfaceType", String(disk.interfaceType)),
                element("StackIndex", String(index)),
                element("DiskType", "1"),
                element("Size", String(disk.sizeInMegabytes)),
                element("SizeOnDisk", "0"),
                element("Passthrough", "0"),
                element("Splitted", "0"),
            ])
        }
        children += networkAdapters.enumerated().map { index, adapter in
            let isDefaultAdapter = adapter.adapterName == nil
            return element("NetworkAdapter", attributes: ["AdapterType_patch": "1", "id": String(index), "dyn_lists": "NetAddress DnsIPAddress SearchDomain"], [
                element("Index", String(index)),
                element("Enabled", "1"),
                element("Connected", "1"),
                element("EmulatedType", String(adapter.emulatedType)),
                element("SystemName", "eth" + String(index)),
                element("UserFriendlyName", "eth" + String(index)),
                element("Remote", "0"),
                element("AdapterNumber", isDefaultAdapter ? "-1" : "0"),
                element("AdapterName", adapter.adapterName ?? ParallelsConfiguration.DEFAULT_ADAPTER_NAME),
                element("MAC", adapter.macAddress),
                element("AdapterType", String(adapter.adapterType)),
            ])
        }
        children.append(element("Sound", attributes: ["Mixer_patch": "1", "AdvancedType_patch": "101", "id": "0", "dyn_lists": "", "Output_patch": "1"], [
            element("Enabled", "1"),
            element("Connected", "1"),
            element("EmulatedType", "0"),
            // macOS has no driver for AC'97, the default of Parallels on Intel, and ARM VMs get no sound card at all with it
            element("AdvancedType", String(isIntelMac || efiMode == ParallelsConfiguration.EFI_ARM64 ? ParallelsConfiguration.SOUND_HD_AUDIO : ParallelsConfiguration.SOUND_AC97)),
            element("SystemName", ""),
            element("UserFriendlyName", ""),
            element("Remote", "0"),
            element("Output", "Default"),
        ]))
        children.append(element("USB", attributes: ["id": "0", "dyn_lists": "", "Enabled_patch": ""], [
            element("Enabled", "1"),
            element("Connected", "1"),
            element("EmulatedType", "0"),
            element("SystemName", ""),
            element("UserFriendlyName", ""),
            element("Remote", "0"),
            element("AutoConnect", "0"),
        ]))
        children.append(element("TpmChip", attributes: ["Type_patch": "1", "dyn_lists": ""], [
            element("Type", String(tpmType)),
        ]))
        let dynamicLists = "Fdd 0 CdRom " + String(cdRomCount) + " Hdd " + String(hardDisks.count) + " Serial 0 Parallel 0 Printer 0 NetworkAdapter " + String(networkAdapters.count) + " Sound 1 USB 1"
        return element("Hardware", attributes: ["NetworkAdapter_patch": "1", "VirtIO_patch": "1", "dyn_lists": dynamicLists, "Hdd_patch": "1"], children)
    }
}

private func element(_ name: String, _ value: String) -> XMLElement {
    XMLElement(name: name, stringValue: value)
}

private func element(_ name: String, attributes: [String: String] = [:], _ children: [XMLElement]) -> XMLElement {
    let element = XMLElement(name: name)
    for key in attributes.keys.sorted() {
        if let attribute = XMLNode.attribute(withName: key, stringValue: attributes[key] ?? "") as? XMLNode {
            element.addAttribute(attribute)
        }
    }
    for child in children {
        element.addChild(child)
    }
    return element
}

@available(macOS 11.0, *)
extension ParallelsConfiguration {
    init(exporting vm: VirtualMachine, hardDisks: [HardDisk]) {
        typealias Parallels = ParallelsConfiguration
        let isQemu = Utils.isQemuVirtualMachine(vm)
        let osIdentifiers = Parallels.osIdentifiers(os: vm.os, subtype: vm.subtype)
        // VMs of older versions have no boot mode until they are started
        let bootMode = vm.bootMode ?? Utils.getBootModeForSubType(vm.os, vm.subtype)
        let efiMode = if vm.architecture == QemuConstants.ARCH_ARM64 {
            Parallels.EFI_ARM64
        } else if isQemu, bootMode == QemuConstants.BOOT_BIOS {
            Parallels.EFI_DISABLED
        } else {
            Parallels.EFI_X64
        }
        let hasTPM = isQemu && Utils.getTPMForSubType(vm.os, vm.subtype)

        var networkAdapters: [NetworkAdapter] = []
        if vm.isNetworkEnabled {
            let isBridged = isQemu ? vm.networkMode == QemuConstants.NETWORK_MODE_BRIDGED : vm.networkDevice == QemuConstants.ATTACHMENT_BRIDGED
            let isVmnet = isQemu ? vm.networkMode == QemuConstants.NETWORK_MODE_VMNET : vm.networkDevice == QemuConstants.ATTACHMENT_VMNET
            let emulatedType = if isBridged {
                Parallels.NETWORK_BRIDGED
            } else if isVmnet, VmnetNetwork.effectiveNetwork(withId: vm.vmnetNetworkId)?.mode != .shared {
                Parallels.NETWORK_HOST_ONLY
            } else {
                Parallels.NETWORK_SHARED
            }
            let networkDevice = vm.networkDevice ?? ""
            let adapterType = if !isQemu {
                Parallels.ADAPTER_VIRTIO
            } else if networkDevice.hasPrefix(QemuConstants.NETWORK_E1000) {
                Parallels.ADAPTER_E1000
            } else if networkDevice == QemuConstants.NETWORK_RTL8139 {
                Parallels.ADAPTER_RTL8139
            } else {
                Parallels.ADAPTER_VIRTIO
            }
            let bridgeName = isBridged ? VZBridgedNetworkInterface.networkInterfaces.first { $0.identifier == vm.physicalBridgeNetworkDevice }?.localizedDisplayName : nil
            networkAdapters.append(NetworkAdapter(emulatedType: emulatedType, adapterType: adapterType, macAddress: Parallels.parallelsMACAddress(vm.macAddress), adapterName: bridgeName))
        }

        self.init(
            name: vm.displayName,
            description: vm.description,
            osType: osIdentifiers.type,
            osNumber: osIdentifiers.number,
            cpus: vm.cpus,
            memory: Int(vm.memory),
            efiMode: efiMode,
            secureBoot: isQemu && bootMode == QemuConstants.BOOT_UEFI_SECURE ? Parallels.SECURE_BOOT_ENABLED : Parallels.SECURE_BOOT_DISABLED,
            tpmType: hasTPM ? Parallels.TPM_2 : Parallels.TPM_NONE,
            videoType: Parallels.videoType(os: vm.os, subtype: vm.subtype),
            isRosettaEnabled: !isQemu && vm.os == QemuConstants.OS_LINUX && vm.isRosettaEnabled,
            hardDisks: hardDisks,
            // Parallels Tools are installed from a CD
            cdRomCount: 1,
            networkAdapters: networkAdapters
        )
    }
}
