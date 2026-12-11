# Guest OS requirements

The guest OS profiles live in `VmDefaults.guestOSProfiles` (`MacMulator/Model/VmDefaults.swift`). Each family
has a base profile (`MAC_PROFILE`, `INTEL_MAC_PROFILE`, `PPC_MAC_PROFILE`, `WINDOWS_PROFILE`, `WINDOWS_32_PROFILE`,
`LINUX_PROFILE`, `RHEL_PROFILE`, `FEDORA_PROFILE`, `OTHER_PROFILE`), and each subtype overrides only what differs.

This file lists the minimum values and where they come from. Memory is in MB, disk in GB.

## Maximums

The table has no maximums. A VM can get at most what the host has:

| Resource | Maximum | Where |
| --- | --- | --- |
| CPUs | `ProcessInfo.processorCount`, `VmDefaults.MAX_CPUS` for emulated architectures, `VZVirtualMachineConfiguration.maximumAllowedCPUCount` for Apple VMs | `Utils.getMaxCpus(_:)` |
| Memory | `ProcessInfo.physicalMemory`, the platform caps below, `VZVirtualMachineConfiguration.maximumAllowedMemorySize` for Apple VMs | `Utils.getMaxMemory(_:)` |
| Disk | Capacity of the volume that hosts the VM, the legacy OS caps below | `Utils.getMaxDiskSize(_:)` |

Apple VMs also respect `VZVirtualMachineConfiguration.minimumAllowedCPUCount` and `minimumAllowedMemorySize`.

Warnings, not blocks:

- Memory above `Utils.getSafeMemoryLimit(_:)` (host memory minus 4 GB, or half of it on small hosts): the memory field turns orange, with a tooltip.
- A new or enlarged drive that can grow beyond the free space of the volume: confirmation alert, since qcow2, ASIF and APFS sparse images only take the space the guest writes.

Defaults are clamped at VM creation: CPUs to the host CPU count, memory to the safe limit (never below the OS minimum).

### Platform caps

| Cap | Value | Reason |
| --- | --- | --- |
| `ARCH_X86`, `ARCH_PPC`, `ARCH_68K` memory | 4096 | 32-bit address space |
| `ARCH_ARM` memory | 3072 | `virt` maps RAM from 1 GB, `arm1176` has no LPAE |
| `mac99` memory | 2048 | QEMU refuses more ("RAM size more than 2 GiB is not supported", [QEMU bug 1922391](https://bugs.launchpad.net/qemu/+bug/1922391)), like pre-G5 Power Macs |
| `q800` memory | 1024 | QEMU's Quadra 800 model refuses more than 1 GB |
| Windows 95 / 98 / ME memory | 512 | Out of memory errors above 512 MB (Microsoft KB253912) |
| Mac OS 8 / Mac OS 9 memory | 1024 / 1536 | Memory addressable by the classic Mac OS |
| Windows 95 / 98 / ME / NT / 2000, Mac OS 8 / 9, Mac OS X 10.0 / 10.1 disk | 128 | ATA drivers limited to LBA28 |
| CPUs (`MAX_CPUS`) | PPC 1, PPC64 4, x86 4, ARM 2, 68k 1 | Emulated machine limits |

## Minimums

"No official figure" means the vendor publishes no minimum; those values come from the family base profile or from the
sources noted.

### macOS

| Subtype | CPUs | Memory | Disk | Source |
| --- | --- | --- | --- | --- |
| Golden Gate, Tahoe, Sequoia, Sonoma, Ventura, Monterey | 2 | 4096 | 40 | No official figure for VMs. Apple VMs also check `VZMacOSConfigurationRequirements` of the restore image. Monterey: 26 GB to upgrade from Big Sur ([Apple](https://support.apple.com/en-us/102861)) |
| Big Sur | 1 | 4096 | 40 | 35.5 GB of available storage ([Apple](https://support.apple.com/en-us/105114)) |
| Catalina | 1 | 4096 | 20 | 4 GB, 12.5 GB (18.5 GB from older versions) |
| Mojave | 1 | 2048 | 20 | 2 GB, 12.5 GB (18.5 GB from older versions) |
| High Sierra | 1 | 2048 | 15 | 2 GB, 14.3 GB |
| Sierra, El Capitan | 1 | 2048 | 10 | 2 GB, 8.8 GB |
| Yosemite, Mavericks, Mountain Lion, Lion | 1 | 2048 | 8 | 2 GB, 8 GB (Lion 7 GB) |
| Snow Leopard | 1 | 1024 | 5 | 1 GB, 5 GB |
| Leopard | 1 | 512 | 9 | 512 MB, 9 GB |
| Tiger | 1 | 256 | 3 | 256 MB, 3 GB |
| Panther, Jaguar, Puma, Cheetah | 1 | 128 | 2 | 128 MB, 1.5 GB |
| Mac OS 9 | 1 | 32 | 1 | 32 MB |
| Mac OS 8 | 1 | 16 | 1 | 12-24 MB depending on the release |
| System 7 | 1 | 8 | 1 | 4-8 MB depending on the release |
| Generic | 1 | 32 | 1 | Permissive |

### Windows

| Subtype | CPUs | Memory | Disk | Source |
| --- | --- | --- | --- | --- |
| Windows 11 | 2 | 4096 | 64 | [Microsoft](https://www.microsoft.com/windows/windows-11-specifications) |
| Windows 10 (64-bit) | 1 | 2048 | 32 | [Microsoft](https://support.microsoft.com/windows/windows-10-system-requirements-6d4e9a79-66bf-7950-467c-795cf0386715) |
| Windows 8.1, 8, 7 (64-bit) | 1 | 2048 | 20 | Microsoft system requirements |
| Windows Vista (64-bit) | 1 | 1024 | 20 | Microsoft system requirements (Home Premium and above) |
| Windows XP | 1 | 64 | 2 | 64 MB, 1.5 GB of free space |
| Windows 2000 | 1 | 32 | 2 | 32 MB, 2 GB disk with 650 MB free |
| Windows ME | 1 | 32 | 1 | 32 MB, 320 MB |
| Windows 98 | 1 | 16 | 1 | 16 MB, 195-355 MB |
| Windows NT 4.0 | 1 | 16 | 1 | 12-16 MB, 110 MB |
| Windows 95 | 1 | 4 | 1 | 4 MB, 50-55 MB |
| Generic | 1 | 16 | 1 | Permissive |

### Linux

| Subtype | CPUs | Memory | Disk | Source |
| --- | --- | --- | --- | --- |
| Generic | 1 | 128 | 1 | Permissive |
| AlmaLinux, CentOS Stream, Red Hat, Rocky Linux | 1 | 1536 | 10 | [RHEL 10 system requirements](https://docs.redhat.com/en/documentation/red_hat_enterprise_linux/10/html/automatically_installing_rhel/system-requirements-and-supported-architectures) |
| Arch Linux | 1 | 512 | 2 | Arch Linux installation guide (512 MiB) |
| Bazzite | 4 | 8192 | 50 | Bazzite docs (quad core, 8 GB, 50 GB SSD) |
| CachyOS | 1 | 3072 | 30 | CachyOS wiki |
| Debian | 1 | 1024 | 10 | [Debian installation guide](https://www.debian.org/releases/stable/amd64/ch03s04.en.html), with desktop |
| deepin | 2 | 4096 | 64 | [deepin 25 FAQ](https://www.deepin.org/en/deepin25-user-qa/), virtual machines |
| elementary OS | 2 | 4096 | 32 | elementary OS 8 requirements |
| Fedora, Nobara | 2 | 2048 | 15 | [Fedora hardware overview](https://docs.fedoraproject.org/en-US/fedora/latest/release-notes/hardware_overview/) |
| Kali Linux | 1 | 2048 | 20 | [Kali docs](https://www.kali.org/docs/installation/hard-disk-install/), desktop install |
| Kubuntu | 2 | 2048 | 25 | No official figure, community figures |
| Lubuntu | 1 | 1024 | 8 | No official figure since 18.04, community figures |
| Mageia | 1 | 512 | 5 | Mageia release notes |
| Manjaro | 2 | 2048 | 30 | No official figure, community figures |
| Linux Mint | 1 | 2048 | 20 | [Linux Mint 22.x release notes](https://blog.linuxmint.com/?p=4981) |
| MX Linux | 1 | 1024 | 20 | [MX-25 user manual](https://raw.githubusercontent.com/MX-Linux/mx-docs/master/mxum_en.pdf) |
| Omarchy | 1 | 4096 | 20 | No official figure, community figures |
| openSUSE | 1 | 2048 | 16 | No current official figure, community figures |
| Parrot Security | 1 | 2048 | 20 | No official figure, same as Kali |
| Pop!_OS | 1 | 4096 | 16 | System76 (4 GB, 16 GB) |
| Proxmox VE | 1 | 1024 | 8 | [Proxmox VE system requirements](https://github.com/proxmox/pve-docs/blob/master/pve-system-requirements.adoc) (1 GB for evaluation, the installer warns below 8 GB) |
| Puppy Linux | 1 | 512 | 4 | No official figure |
| Raspberry Pi OS | 1 | 1024 | 8 | No official figure for VMs |
| ReactOS | 1 | 64 | 1 | [ReactOS wiki](https://reactos.org/wiki/Installing_ReactOS) (64 MB, 450 MB) |
| Ubuntu | 2 | 6144 | 25 | [Ubuntu Desktop](https://ubuntu.com/download/desktop) (26.04: dual core, 6 GB, 25 GB) |
| Ubuntu MATE | 1 | 2048 | 16 | No official figure, community figures |
| Vanilla OS | 1 | 4096 | 50 | [Vanilla OS handbook](https://docs.vanillaos.org/handbook/en/installation) |
| Zorin OS | 2 | 2048 | 15 | Zorin OS 18 Core requirements |
| Bodhi, Neptune, Netrunner, Pear OS, PureOS, Slackel, Slackware, Solus, Xubuntu | 1 | 1024 | 10 | No official figure, Linux base profile |

### Other

All "Other" subtypes keep permissive minimums: 1 CPU, 1 MB of memory, 1 GB of disk.
