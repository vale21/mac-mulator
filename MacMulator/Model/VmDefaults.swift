//
//  VmDefaults.swift
//  MacMulator
//

import Foundation

class VmDefaults {
    // Technical limits of the emulated platform or of the guest OS, applied on top of the host limits
    static let MAX_CPUS: [String: Int] = [
        QemuConstants.ARCH_PPC: 1,
        QemuConstants.ARCH_PPC64: 4,
        QemuConstants.ARCH_X86: 4,
        QemuConstants.ARCH_ARM: 2,
        QemuConstants.ARCH_68K: 1,
    ]

    static let MAX_MEMORY_BY_ARCHITECTURE: [String: Int] = [
        // 32-bit guests cannot address more than 4 GB
        QemuConstants.ARCH_X86: 4096,
        QemuConstants.ARCH_PPC: 4096,
        QemuConstants.ARCH_68K: 4096,
        // The virt machine maps RAM from 1 GB, and arm1176 has no LPAE to address memory above 4 GB
        QemuConstants.ARCH_ARM: 3072,
    ]

    static let MAX_MEMORY_BY_MACHINE_TYPE: [String: Int] = [
        // QEMU refuses more than 2 GB on the New World Power Mac, like the real pre-G5 hardware
        QemuConstants.MACHINE_TYPE_MAC99: 2048,
        QemuConstants.MACHINE_TYPE_MAC99_PMU: 2048,
        // QEMU refuses more than 1 GB on the Quadra 800
        QemuConstants.MACHINE_TYPE_Q800: 1024,
    ]

    static let MAX_MEMORY_BY_SUBTYPE: [String: Int] = [
        // Windows 9x runs out of memory with more than 512 MB (Microsoft KB253912)
        QemuConstants.SUB_WINDOWS_95: 512,
        QemuConstants.SUB_WINDOWS_98: 512,
        QemuConstants.SUB_WINDOWS_ME: 512,
        // Addressable memory of the classic Mac OS Memory Manager
        QemuConstants.SUB_MAC_OS_8: 1024,
        QemuConstants.SUB_MAC_OS_9: 1536,
    ]

    static let MAX_DISK_SIZE_BY_SUBTYPE: [String: Int] = [
        // ATA drivers limited to LBA28 addressing (128 GB)
        QemuConstants.SUB_WINDOWS_95: 128,
        QemuConstants.SUB_WINDOWS_98: 128,
        QemuConstants.SUB_WINDOWS_ME: 128,
        QemuConstants.SUB_WINDOWS_NT: 128,
        QemuConstants.SUB_WINDOWS_2000: 128,
        QemuConstants.SUB_MAC_OS_8: 128,
        QemuConstants.SUB_MAC_OS_9: 128,
        QemuConstants.SUB_MAC_CHEETAH: 128,
        QemuConstants.SUB_MAC_PUMA: 128,
    ]

    // Minimum requirements and their sources are documented in docs/guest-os-requirements.md
    private static let MAC_PROFILE = GuestOSProfile(os: QemuConstants.OS_MAC, subtype: QemuConstants.SUB_MAC_GENERIC, architecture: Utils.getPreferredArchitecture(), minCpus: 2, cpus: 4, minMemory: 4096, memory: 8192, minDiskSize: 40, diskSize: 100, icon: QemuConstants.OS_MAC.lowercased(), machineType: Utils.getPreferredMachineType(), cpuType: nil, hvf: true, network: QemuConstants.NETWORK_VMXNET3, sound: nil, downloadURL: QemuConstants.URL_APPLE_COM, mediaType: QemuConstants.MEDIATYPE_NVME, tpm: false, videoDevice: QemuConstants.VGA_VIRTIO_GPU, bootMode: QemuConstants.BOOT_UEFI, display: QemuConstants.DISPLAY_COCOA)
    private static let INTEL_MAC_PROFILE = MAC_PROFILE.with(QemuConstants.SUB_MAC_GENERIC) {
        $0.architecture = QemuConstants.ARCH_X64
        $0.machineType = QemuConstants.MACHINE_TYPE_Q35
        $0.minCpus = 1
        $0.memory = 4096
        $0.diskSize = 80
        $0.videoDevice = QemuConstants.VGA_VIRTIO
    }

    private static let PPC_MAC_PROFILE = MAC_PROFILE.with(QemuConstants.SUB_MAC_GENERIC) {
        $0.architecture = QemuConstants.ARCH_PPC
        $0.machineType = QemuConstants.MACHINE_TYPE_MAC99_PMU
        $0.minCpus = 1
        $0.cpus = 1
        $0.minMemory = 128
        $0.memory = 512
        $0.minDiskSize = 2
        $0.diskSize = 20
        $0.hvf = false
        $0.network = QemuConstants.NETWORK_SUNGEM
        $0.mediaType = QemuConstants.MEDIATYPE_DISK
        $0.videoDevice = nil
        $0.bootMode = nil
    }

    // BIOS guests need a VGA compatible card: SeaBIOS has no video BIOS for virtio-gpu
    private static let WINDOWS_PROFILE = GuestOSProfile(os: QemuConstants.OS_WIN, subtype: QemuConstants.SUB_WIN_GENERIC, architecture: QemuConstants.ARCH_X64, minCpus: 1, cpus: 2, minMemory: 2048, memory: 4096, minDiskSize: 20, diskSize: 64, icon: QemuConstants.OS_WIN.lowercased(), machineType: QemuConstants.MACHINE_TYPE_Q35, cpuType: nil, hvf: true, network: QemuConstants.NETWORK_E1000, sound: nil, downloadURL: QemuConstants.URL_MICROSOFT_COM, mediaType: QemuConstants.MEDIATYPE_DISK, tpm: false, videoDevice: QemuConstants.VGA_VIRTIO, bootMode: QemuConstants.BOOT_BIOS, display: nil)
    private static let WINDOWS_32_PROFILE = WINDOWS_PROFILE.with(QemuConstants.SUB_WIN_GENERIC) {
        $0.architecture = QemuConstants.ARCH_X86
        $0.machineType = QemuConstants.MACHINE_TYPE_PC
        $0.cpus = 1
        $0.minMemory = 16
        $0.memory = 256
        $0.minDiskSize = 1
        $0.diskSize = 8
        $0.hvf = false
        $0.network = QemuConstants.NETWORK_VIRTIO_NET_PCI
        $0.sound = QemuConstants.SOUND_AC97
        $0.bootMode = nil
    }

    private static let LINUX_PROFILE = GuestOSProfile(os: QemuConstants.OS_LINUX, subtype: QemuConstants.SUB_LINUX_GENERIC, architecture: QemuConstants.ARCH_X64, minCpus: 1, cpus: 4, minMemory: 1024, memory: 4096, minDiskSize: 10, diskSize: 64, icon: QemuConstants.OS_LINUX.lowercased(), machineType: QemuConstants.MACHINE_TYPE_Q35, cpuType: nil, hvf: true, network: nil, sound: nil, downloadURL: QemuConstants.URL_LINUX_ORG, mediaType: QemuConstants.MEDIATYPE_DISK, tpm: false, videoDevice: QemuConstants.VGA_VIRTIO_GPU, bootMode: QemuConstants.BOOT_UEFI, display: nil)
    private static let NATIVE_LINUX_PROFILE = LINUX_PROFILE.with(QemuConstants.SUB_LINUX_GENERIC) {
        $0.architecture = Utils.getPreferredArchitecture()
        $0.machineType = Utils.getPreferredMachineType()
    }

    private static let RHEL_PROFILE = LINUX_PROFILE.with(QemuConstants.SUB_RED_HAT) {
        $0.minMemory = 1536
    }

    private static let FEDORA_PROFILE = LINUX_PROFILE.with(QemuConstants.SUB_FEDORA) {
        $0.minCpus = 2
        $0.minMemory = 2048
        $0.minDiskSize = 15
    }

    private static let OTHER_PROFILE = GuestOSProfile(os: QemuConstants.OS_OTHER, subtype: QemuConstants.SUB_OTHER_GENERIC, architecture: QemuConstants.ARCH_X64, minCpus: 1, cpus: 2, minMemory: 1, memory: 2048, minDiskSize: 1, diskSize: 64, icon: QemuConstants.OTHER, machineType: QemuConstants.MACHINE_TYPE_Q35, cpuType: nil, hvf: true, network: nil, sound: nil, downloadURL: nil, mediaType: nil, tpm: false, videoDevice: nil, bootMode: nil, display: nil)

    static let guestOSProfiles: [GuestOSProfile] = [
        PPC_MAC_PROFILE.with(QemuConstants.SUB_MAC_GENERIC, icon: QemuConstants.OS_MAC.lowercased(), url: QemuConstants.URL_APPLE_COM) {
            $0.minMemory = 32
            $0.memory = 1024
            $0.minDiskSize = 1
            $0.diskSize = 40
        },
        MAC_PROFILE.with(QemuConstants.SUB_MAC_GOLDEN_GATE, icon: QemuConstants.ICON_GOLDEN_GATE, url: QemuConstants.URL_MAC_GOLDEN_GATE) { $0.architecture = QemuConstants.ARCH_ARM64; $0.machineType = QemuConstants.MACHINE_TYPE_VIRT_HIGHMEM },
        MAC_PROFILE.with(QemuConstants.SUB_MAC_TAHOE, icon: QemuConstants.ICON_TAHOE, url: QemuConstants.URL_MAC_TAHOE) { $0.architecture = QemuConstants.ARCH_ARM64; $0.machineType = QemuConstants.MACHINE_TYPE_VIRT_HIGHMEM },
        MAC_PROFILE.with(QemuConstants.SUB_MAC_SEQUOIA, icon: QemuConstants.ICON_SEQUOIA, url: QemuConstants.URL_MAC_SEQUOIA),
        MAC_PROFILE.with(QemuConstants.SUB_MAC_SONOMA, icon: QemuConstants.ICON_SONOMA, url: QemuConstants.URL_MAC_SONOMA),
        MAC_PROFILE.with(QemuConstants.SUB_MAC_VENTURA, icon: QemuConstants.ICON_VENTURA, url: QemuConstants.URL_MAC_VENTURA),
        MAC_PROFILE.with(QemuConstants.SUB_MAC_MONTEREY, icon: QemuConstants.ICON_MONTEREY, url: QemuConstants.URL_MAC_MONTEREY),
        INTEL_MAC_PROFILE.with(QemuConstants.SUB_MAC_BIG_SUR, icon: QemuConstants.ICON_BIG_SUR, url: QemuConstants.URL_MAC_BIG_SUR) { $0.memory = 8192; $0.diskSize = 100 },
        INTEL_MAC_PROFILE.with(QemuConstants.SUB_MAC_CATALINA, icon: QemuConstants.ICON_CATALINA, url: QemuConstants.URL_MAC_CATALINA) { $0.minDiskSize = 20 },
        INTEL_MAC_PROFILE.with(QemuConstants.SUB_MAC_MOJAVE, icon: QemuConstants.ICON_MOJAVE, url: QemuConstants.URL_MAC_MOJAVE) { $0.minMemory = 2048; $0.minDiskSize = 20 },
        INTEL_MAC_PROFILE.with(QemuConstants.SUB_MAC_HIGH_SIERRA, icon: QemuConstants.ICON_HIGH_SIERRA, url: QemuConstants.URL_MAC_HIGH_SIERRA) { $0.minMemory = 2048; $0.minDiskSize = 15 },
        INTEL_MAC_PROFILE.with(QemuConstants.SUB_MAC_SIERRA, icon: QemuConstants.ICON_SIERRA, url: QemuConstants.URL_MAC_SIERRA) {
            $0.minMemory = 2048
            $0.minDiskSize = 10
            $0.diskSize = 64
            $0.cpuType = QemuConstants.CPU_PENRYN_SSE
            $0.mediaType = QemuConstants.MEDIATYPE_DISK
        },
        INTEL_MAC_PROFILE.with(QemuConstants.SUB_MAC_EL_CAPITAN, icon: QemuConstants.ICON_EL_CAPITAN, url: QemuConstants.URL_MAC_EL_CAPITAN) {
            $0.minMemory = 2048
            $0.minDiskSize = 10
            $0.diskSize = 64
            $0.cpuType = QemuConstants.CPU_PENRYN
            $0.mediaType = QemuConstants.MEDIATYPE_DISK
        },
        INTEL_MAC_PROFILE.with(QemuConstants.SUB_MAC_YOSEMITE, icon: QemuConstants.ICON_YOSEMITE, url: QemuConstants.URL_MAC_YOSEMITE) {
            $0.minMemory = 2048
            $0.minDiskSize = 8
            $0.diskSize = 64
            $0.cpuType = QemuConstants.CPU_PENRYN
            $0.hvf = false
            $0.mediaType = QemuConstants.MEDIATYPE_DISK
        },
        INTEL_MAC_PROFILE.with(QemuConstants.SUB_MAC_MAVERICKS, icon: QemuConstants.ICON_MAVERICKS, url: QemuConstants.URL_MAC_MAVERICKS) {
            $0.minMemory = 2048
            $0.minDiskSize = 8
            $0.diskSize = 64
            $0.cpuType = QemuConstants.CPU_PENRYN
            $0.hvf = false
            $0.network = QemuConstants.NETWORK_E1000_82545EM
            $0.mediaType = QemuConstants.MEDIATYPE_DISK
        },
        INTEL_MAC_PROFILE.with(QemuConstants.SUB_MAC_MOUNTAIN_LION, icon: QemuConstants.ICON_MOUNTAIN_LION, url: QemuConstants.URL_MAC_MOUNTAIN_LION) {
            $0.minMemory = 2048
            $0.minDiskSize = 8
            $0.diskSize = 64
            $0.cpuType = QemuConstants.CPU_PENRYN
            $0.hvf = false
            $0.network = QemuConstants.NETWORK_E1000
            $0.mediaType = QemuConstants.MEDIATYPE_DISK
        },
        INTEL_MAC_PROFILE.with(QemuConstants.SUB_MAC_LION, icon: QemuConstants.ICON_LION, url: QemuConstants.URL_MAC_LION) {
            $0.minMemory = 2048
            $0.minDiskSize = 8
            $0.diskSize = 64
            $0.cpuType = QemuConstants.CPU_PENRYN
            $0.hvf = false
            $0.network = QemuConstants.NETWORK_E1000
            $0.mediaType = QemuConstants.MEDIATYPE_DISK
        },
        INTEL_MAC_PROFILE.with(QemuConstants.SUB_MAC_SNOW_LEOPARD, icon: QemuConstants.ICON_MAC_SNOW_LEOPARD, url: QemuConstants.URL_MAC_SNOW_LEOPARD) {
            $0.cpus = 2
            $0.minMemory = 1024
            $0.memory = 2048
            $0.minDiskSize = 5
            $0.diskSize = 32
            $0.cpuType = QemuConstants.CPU_PENRYN_SSE
            $0.hvf = false
            $0.network = QemuConstants.NETWORK_E1000
            $0.mediaType = QemuConstants.MEDIATYPE_DISK
        },
        PPC_MAC_PROFILE.with(QemuConstants.SUB_MAC_LEOPARD, icon: QemuConstants.ICON_MAC_LEOPARD, url: QemuConstants.URL_MAC_LEOPARD) { $0.minMemory = 512; $0.memory = 1024; $0.minDiskSize = 9; $0.diskSize = 40 },
        PPC_MAC_PROFILE.with(QemuConstants.SUB_MAC_TIGER, icon: QemuConstants.ICON_MAC_TIGER, url: QemuConstants.URL_MAC_TIGER) { $0.minMemory = 256; $0.memory = 1024; $0.minDiskSize = 3; $0.diskSize = 40 },
        PPC_MAC_PROFILE.with(QemuConstants.SUB_MAC_PANTHER, icon: QemuConstants.ICON_MAC_PANTHER, url: QemuConstants.URL_MAC_PANTHER),
        PPC_MAC_PROFILE.with(QemuConstants.SUB_MAC_JAGUAR, icon: QemuConstants.ICON_MAC_JAGUAR, url: QemuConstants.URL_MAC_JAGUAR) { $0.machineType = QemuConstants.MACHINE_TYPE_MAC99 },
        PPC_MAC_PROFILE.with(QemuConstants.SUB_MAC_PUMA, icon: QemuConstants.ICON_MAC_CHEETAH, url: QemuConstants.URL_MAC_PUMA) { $0.machineType = QemuConstants.MACHINE_TYPE_MAC99 },
        PPC_MAC_PROFILE.with(QemuConstants.SUB_MAC_CHEETAH, icon: QemuConstants.ICON_MAC_CHEETAH, url: QemuConstants.URL_MAC_CHEETAH) { $0.machineType = QemuConstants.MACHINE_TYPE_MAC99 },
        PPC_MAC_PROFILE.with(QemuConstants.SUB_MAC_OS_9, icon: QemuConstants.ICON_MAC_OS_9, url: QemuConstants.URL_MAC_OS_9) {
            $0.machineType = QemuConstants.MACHINE_TYPE_MAC99
            $0.minMemory = 32
            $0.memory = 256
            $0.minDiskSize = 1
            $0.diskSize = 8
        },
        PPC_MAC_PROFILE.with(QemuConstants.SUB_MAC_OS_8, icon: QemuConstants.OS_MAC.lowercased(), url: QemuConstants.URL_MAC_OS_8) {
            $0.machineType = QemuConstants.MACHINE_TYPE_MAC99
            $0.minMemory = 16
            $0.memory = 128
            $0.minDiskSize = 1
            $0.diskSize = 4
        },
        PPC_MAC_PROFILE.with(QemuConstants.SUB_SYSTEM_7, icon: QemuConstants.OS_MAC.lowercased(), url: QemuConstants.URL_SYSTEM_7) {
            $0.architecture = QemuConstants.ARCH_68K
            $0.machineType = QemuConstants.MACHINE_TYPE_Q800
            $0.minMemory = 8
            $0.memory = 64
            $0.minDiskSize = 1
            $0.diskSize = 2
            $0.network = nil
        },
        WINDOWS_PROFILE.with(QemuConstants.SUB_WIN_GENERIC, icon: QemuConstants.OS_WIN.lowercased(), url: QemuConstants.URL_MICROSOFT_COM) {
            $0.minMemory = 16
            $0.minDiskSize = 1
            $0.network = nil
        },
        WINDOWS_PROFILE.with(QemuConstants.SUB_WINDOWS_11, icon: QemuConstants.ICON_WINDOWS_11, url: QemuConstants.URL_WINDOWS_11) {
            $0.architecture = Utils.getPreferredArchitecture()
            $0.minCpus = 2
            $0.cpus = 4
            $0.minMemory = 4096
            $0.memory = 8192
            $0.minDiskSize = 64
            $0.diskSize = 128
            $0.machineType = Utils.getPreferredMachineType()
            $0.cpuType = Utils.getWindows11CPU()
            $0.network = Utils.getPreferredNetworkCard()
            $0.mediaType = QemuConstants.MEDIATYPE_NVME
            $0.tpm = true
            $0.videoDevice = Utils.getPreferredVideoCard()
            $0.bootMode = QemuConstants.BOOT_UEFI_SECURE
        },
        WINDOWS_PROFILE.with(QemuConstants.SUB_WINDOWS_10, icon: QemuConstants.ICON_WINDOWS_10, url: QemuConstants.URL_WINDOWS_10) { $0.minDiskSize = 32 },
        WINDOWS_PROFILE.with(QemuConstants.SUB_WINDOWS_8_1, icon: QemuConstants.ICON_WINDOWS_8_1, url: QemuConstants.URL_WINDOWS_8_1) { $0.cpuType = QemuConstants.CPU_IVY_BRIDGE },
        WINDOWS_PROFILE.with(QemuConstants.SUB_WINDOWS_8, icon: QemuConstants.ICON_WINDOWS_8, url: QemuConstants.URL_WINDOWS_8) { $0.cpuType = QemuConstants.CPU_IVY_BRIDGE },
        WINDOWS_PROFILE.with(QemuConstants.SUB_WINDOWS_7, icon: QemuConstants.ICON_WINDOWS_7, url: QemuConstants.URL_WINDOWS_7) { $0.cpuType = QemuConstants.CPU_IVY_BRIDGE },
        WINDOWS_PROFILE.with(QemuConstants.SUB_WINDOWS_VISTA, icon: QemuConstants.ICON_WINDOWS_VISTA, url: QemuConstants.URL_WINDOWS_VISTA) {
            $0.minMemory = 1024
            $0.memory = 2048
            $0.diskSize = 40
            $0.cpuType = QemuConstants.CPU_PENRYN
            $0.sound = QemuConstants.SOUND_USB
        },
        WINDOWS_32_PROFILE.with(QemuConstants.SUB_WINDOWS_XP, icon: QemuConstants.ICON_WINDOWS_XP, url: QemuConstants.URL_WINDOWS_XP) {
            $0.minMemory = 64
            $0.memory = 1024
            $0.minDiskSize = 2
            $0.diskSize = 20
            $0.network = QemuConstants.NETWORK_RTL8139
        },
        WINDOWS_32_PROFILE.with(QemuConstants.SUB_WINDOWS_2000, url: QemuConstants.URL_WINDOWS_2000) { $0.minMemory = 32; $0.memory = 512; $0.minDiskSize = 2; $0.diskSize = 10 },
        WINDOWS_32_PROFILE.with(QemuConstants.SUB_WINDOWS_ME, url: QemuConstants.URL_WINDOWS_ME) { $0.minMemory = 32 },
        WINDOWS_32_PROFILE.with(QemuConstants.SUB_WINDOWS_98, url: QemuConstants.URL_WINDOWS_98) { $0.sound = nil },
        WINDOWS_32_PROFILE.with(QemuConstants.SUB_WINDOWS_NT, url: QemuConstants.URL_WINDOWS_NT) { $0.memory = 128; $0.diskSize = 4; $0.sound = nil },
        WINDOWS_32_PROFILE.with(QemuConstants.SUB_WINDOWS_95, url: QemuConstants.URL_WINDOWS_95) { $0.minMemory = 4; $0.memory = 64; $0.diskSize = 2; $0.sound = nil },
        NATIVE_LINUX_PROFILE.with(QemuConstants.SUB_LINUX_GENERIC, icon: QemuConstants.OS_LINUX.lowercased(), url: QemuConstants.URL_LINUX_ORG) {
            $0.minMemory = 128
            $0.minDiskSize = 1
            $0.videoDevice = Utils.getPreferredVideoCard()
        },
        RHEL_PROFILE.with(QemuConstants.SUB_ALMA_LINUX, icon: QemuConstants.ICON_ALMA_LINUX, url: QemuConstants.URL_ALMA_LINUX) { $0.architecture = Utils.getPreferredArchitecture(); $0.machineType = Utils.getPreferredMachineType() },
        NATIVE_LINUX_PROFILE.with(QemuConstants.SUB_ARCH_LINUX, icon: QemuConstants.ICON_ARCH_LINUX, url: QemuConstants.URL_ARCH_LINUX) { $0.minMemory = 512; $0.minDiskSize = 2 },
        LINUX_PROFILE.with(QemuConstants.SUB_BAZZITE, icon: QemuConstants.ICON_BAZZITE, url: QemuConstants.URL_BAZZITE) { $0.minCpus = 4; $0.minMemory = 8192; $0.memory = 8192; $0.minDiskSize = 50; $0.diskSize = 128 },
        LINUX_PROFILE.with(QemuConstants.SUB_BODHI, icon: QemuConstants.ICON_BODHI, url: QemuConstants.URL_BODHI),
        LINUX_PROFILE.with(QemuConstants.SUB_CACHY_OS, icon: QemuConstants.ICON_CACHY_OS, url: QemuConstants.URL_CACHY_OS) { $0.minMemory = 3072; $0.minDiskSize = 30 },
        RHEL_PROFILE.with(QemuConstants.SUB_CENTOS_LINUX, icon: QemuConstants.ICON_CENTOS, url: QemuConstants.URL_CENTOS_LINUX),
        NATIVE_LINUX_PROFILE.with(QemuConstants.SUB_DEBIAN, icon: QemuConstants.ICON_DEBIAN, url: QemuConstants.URL_DEBIAN),
        LINUX_PROFILE.with(QemuConstants.SUB_DEEPIN, icon: QemuConstants.ICON_DEEPIN, url: QemuConstants.URL_DEEPIN) { $0.minCpus = 2; $0.minMemory = 4096; $0.memory = 8192; $0.minDiskSize = 64; $0.diskSize = 128 },
        LINUX_PROFILE.with(QemuConstants.SUB_ELEMENTARY, icon: QemuConstants.ICON_ELEMENTARY, url: QemuConstants.URL_ELEMENTARY) { $0.minCpus = 2; $0.minMemory = 4096; $0.memory = 8192; $0.minDiskSize = 32 },
        FEDORA_PROFILE.with(QemuConstants.SUB_FEDORA, icon: QemuConstants.ICON_FEDORA, url: QemuConstants.URL_FEDORA) { $0.architecture = Utils.getPreferredArchitecture(); $0.machineType = Utils.getPreferredMachineType() },
        NATIVE_LINUX_PROFILE.with(QemuConstants.SUB_KALI_LINUX, icon: QemuConstants.ICON_KALI_LINUX, url: QemuConstants.URL_KALI_LINUX) { $0.minMemory = 2048; $0.minDiskSize = 20 },
        LINUX_PROFILE.with(QemuConstants.SUB_KUBUNTU, icon: QemuConstants.ICON_KUBUNTU, url: QemuConstants.URL_KUBUNTU) { $0.minCpus = 2; $0.minMemory = 2048; $0.minDiskSize = 25 },
        LINUX_PROFILE.with(QemuConstants.SUB_LUBUNTU, icon: QemuConstants.ICON_LUBUNTU, url: QemuConstants.URL_LUBUNTU) { $0.minDiskSize = 8 },
        LINUX_PROFILE.with(QemuConstants.SUB_MAGEIA, icon: QemuConstants.ICON_MAGEIA, url: QemuConstants.URL_MAGEIA) { $0.minMemory = 512; $0.minDiskSize = 5 },
        NATIVE_LINUX_PROFILE.with(QemuConstants.SUB_MANJARO, icon: QemuConstants.ICON_MANJARO, url: QemuConstants.URL_MANJARO) { $0.minCpus = 2; $0.minMemory = 2048; $0.minDiskSize = 30 },
        NATIVE_LINUX_PROFILE.with(QemuConstants.SUB_LINUX_MINT, icon: QemuConstants.ICON_LINUX_MINT, url: QemuConstants.URL_LINUX_MINT) { $0.minMemory = 2048; $0.minDiskSize = 20 },
        LINUX_PROFILE.with(QemuConstants.SUB_MX_LINUX, icon: QemuConstants.ICON_MX_LINUX, url: QemuConstants.URL_MX_LINUX) { $0.minDiskSize = 20 },
        LINUX_PROFILE.with(QemuConstants.SUB_NEPTUNE, icon: QemuConstants.ICON_NEPTUNE, url: QemuConstants.URL_NEPTUNE),
        LINUX_PROFILE.with(QemuConstants.SUB_NETRUNNER, icon: QemuConstants.ICON_NETRUNNER, url: QemuConstants.URL_NETRUNNER),
        FEDORA_PROFILE.with(QemuConstants.SUB_NOBARA, icon: QemuConstants.ICON_NOBARA, url: QemuConstants.URL_NOBARA),
        LINUX_PROFILE.with(QemuConstants.SUB_OMARCHY, icon: QemuConstants.ICON_OMARCHY, url: QemuConstants.URL_OMARCHY) { $0.minMemory = 4096; $0.memory = 8192; $0.minDiskSize = 20 },
        NATIVE_LINUX_PROFILE.with(QemuConstants.SUB_OPENSUSE, icon: QemuConstants.ICON_OPENSUSE, url: QemuConstants.URL_OPENSUSE) { $0.minMemory = 2048; $0.minDiskSize = 16 },
        LINUX_PROFILE.with(QemuConstants.SUB_PARROT_SECURITY, icon: QemuConstants.ICON_PARROT_SECURITY, url: QemuConstants.URL_PARROT_SECURITY) { $0.minMemory = 2048; $0.minDiskSize = 20 },
        LINUX_PROFILE.with(QemuConstants.SUB_PEAR_OS, icon: QemuConstants.ICON_PEAR_OS, url: QemuConstants.URL_PEAR_OS),
        LINUX_PROFILE.with(QemuConstants.SUB_POP_OS, icon: QemuConstants.ICON_POP_OS, url: QemuConstants.URL_POP_OS) { $0.minMemory = 4096; $0.minDiskSize = 16 },
        NATIVE_LINUX_PROFILE.with(QemuConstants.SUB_PROXMOX, icon: QemuConstants.ICON_PROXMOX, url: QemuConstants.URL_PROXMOX) { $0.minDiskSize = 8 },
        LINUX_PROFILE.with(QemuConstants.SUB_PUPPY, icon: QemuConstants.ICON_PUPPY, url: QemuConstants.URL_PUPPY) { $0.minMemory = 512; $0.memory = 2048; $0.minDiskSize = 4; $0.diskSize = 16 },
        LINUX_PROFILE.with(QemuConstants.SUB_PURE_OS, icon: QemuConstants.ICON_PURE_OS, url: QemuConstants.URL_PURE_OS),
        LINUX_PROFILE.with(QemuConstants.SUB_RASPBERRY_OS, icon: QemuConstants.ICON_RASPBERRY_OS, url: QemuConstants.URL_RASPBERRY_OS) {
            $0.architecture = QemuConstants.ARCH_ARM64
            $0.machineType = QemuConstants.MACHINE_TYPE_VIRT_HIGHMEM
            $0.cpuType = QemuConstants.CPU_MAX
            $0.minDiskSize = 8
            $0.diskSize = 32
            $0.videoDevice = QemuConstants.VGA_RAMFB
            $0.bootMode = nil
        },
        LINUX_PROFILE.with(QemuConstants.SUB_REACT_OS, icon: QemuConstants.ICON_REACT_OS, url: QemuConstants.URL_REACT_OS) { $0.cpus = 1; $0.minMemory = 64; $0.memory = 1024; $0.minDiskSize = 1; $0.diskSize = 8; $0.bootMode = QemuConstants.BOOT_BIOS; $0.videoDevice = QemuConstants.VGA_VIRTIO },
        RHEL_PROFILE.with(QemuConstants.SUB_RED_HAT, icon: QemuConstants.ICON_REDHAT, url: QemuConstants.URL_RED_HAT),
        RHEL_PROFILE.with(QemuConstants.SUB_ROCKY_LINUX, icon: QemuConstants.ICON_ROCKY_LINUX, url: QemuConstants.URL_ROCKY_LINUX) { $0.architecture = Utils.getPreferredArchitecture(); $0.machineType = Utils.getPreferredMachineType() },
        LINUX_PROFILE.with(QemuConstants.SUB_SLACKEL, icon: QemuConstants.ICON_SLACKEL, url: QemuConstants.URL_SLACKEL),
        LINUX_PROFILE.with(QemuConstants.SUB_SLACKWARE, icon: QemuConstants.ICON_SLACKWARE, url: QemuConstants.URL_SLACKWARE),
        LINUX_PROFILE.with(QemuConstants.SUB_SOLUS, icon: QemuConstants.ICON_SOLUS, url: QemuConstants.URL_SOLUS),
        NATIVE_LINUX_PROFILE.with(QemuConstants.SUB_UBUNTU, icon: QemuConstants.ICON_UBUNTU, url: QemuConstants.URL_UBUNTU) { $0.minCpus = 2; $0.minMemory = 6144; $0.memory = 8192; $0.minDiskSize = 25 },
        LINUX_PROFILE.with(QemuConstants.SUB_UBUNTU_MATE, icon: QemuConstants.ICON_UBUNTU_MATE, url: QemuConstants.URL_UBUNTU_MATE) { $0.machineType = Utils.getPreferredMachineType(); $0.minMemory = 2048; $0.minDiskSize = 16 },
        LINUX_PROFILE.with(QemuConstants.SUB_XUBUNTU, icon: QemuConstants.ICON_XUBUNTU, url: QemuConstants.URL_XUBUNTU),
        LINUX_PROFILE.with(QemuConstants.SUB_VANILLA, icon: QemuConstants.ICON_VANILLA, url: QemuConstants.URL_VANILLA) { $0.minMemory = 4096; $0.memory = 8192; $0.minDiskSize = 50 },
        LINUX_PROFILE.with(QemuConstants.SUB_ZORIN, icon: QemuConstants.ICON_ZORIN, url: QemuConstants.URL_ZORIN) { $0.minCpus = 2; $0.minMemory = 2048; $0.minDiskSize = 15 },
        OTHER_PROFILE,
        OTHER_PROFILE.with(QemuConstants.SUB_OTHER_x64),
        OTHER_PROFILE.with(QemuConstants.SUB_OTHER_x86) { $0.architecture = QemuConstants.ARCH_X86; $0.cpus = 1; $0.memory = 512; $0.diskSize = 32; $0.machineType = QemuConstants.MACHINE_TYPE_PC; $0.network = QemuConstants.NETWORK_VIRTIO_NET_PCI },
        OTHER_PROFILE.with(QemuConstants.SUB_OTHER_ARM_64) { $0.architecture = QemuConstants.ARCH_ARM64; $0.machineType = QemuConstants.MACHINE_TYPE_VIRT_HIGHMEM; $0.cpuType = QemuConstants.CPU_MAX },
        OTHER_PROFILE.with(QemuConstants.SUB_OTHER_ARM) { $0.architecture = QemuConstants.ARCH_ARM; $0.memory = 512; $0.diskSize = 32; $0.machineType = QemuConstants.MACHINE_TYPE_VIRT_HIGHMEM; $0.cpuType = QemuConstants.CPU_ARM1176; $0.hvf = false },
        OTHER_PROFILE.with(QemuConstants.SUB_OTHER_PPC_64) { $0.architecture = QemuConstants.ARCH_PPC64; $0.machineType = QemuConstants.MACHINE_TYPE_MAC99_PMU; $0.hvf = false; $0.network = QemuConstants.NETWORK_SUNGEM },
        OTHER_PROFILE.with(QemuConstants.SUB_OTHER_PPC) { $0.architecture = QemuConstants.ARCH_PPC; $0.cpus = 1; $0.memory = 512; $0.diskSize = 32; $0.machineType = QemuConstants.MACHINE_TYPE_MAC99_PMU; $0.hvf = false; $0.network = QemuConstants.NETWORK_SUNGEM },
        OTHER_PROFILE.with(QemuConstants.SUB_OTHER_M68K) { $0.architecture = QemuConstants.ARCH_68K; $0.cpus = 1; $0.memory = 128; $0.diskSize = 2; $0.machineType = QemuConstants.MACHINE_TYPE_Q800; $0.hvf = false },
    ]
}

struct GuestOSProfile {
    var os: String
    var subtype: String
    var architecture: String
    var minCpus: Int
    var cpus: Int
    var minMemory: Int
    var memory: Int
    var minDiskSize: Int
    var diskSize: Int
    var icon: String
    var machineType: String?
    var cpuType: String?
    var hvf: Bool
    var network: String?
    var sound: String?
    var downloadURL: String?
    var mediaType: String?
    var tpm: Bool
    var videoDevice: String?
    var bootMode: String?
    var display: String?

    func with(_ subtype: String, icon: String? = nil, url: String? = nil, _ changes: (inout GuestOSProfile) -> Void = { _ in }) -> GuestOSProfile {
        var profile = self
        profile.subtype = subtype
        if let icon {
            profile.icon = icon
        }
        if let url {
            profile.downloadURL = url
        }
        changes(&profile)
        return profile
    }
}
