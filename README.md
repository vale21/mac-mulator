<div align="center">
  <h1>MacMulator</h1>

[![develop](https://img.shields.io/github/checks-status/vale21/mac-mulator/develop?label=develop)](https://github.com/vale21/mac-mulator/commits/develop) [![main](https://img.shields.io/github/checks-status/vale21/mac-mulator/main?label=main)](https://github.com/vale21/mac-mulator/commits/main) [![License](https://img.shields.io/github/license/vale21/mac-mulator)](LICENSE) [![Sponsor](https://img.shields.io/github/sponsors/vale21?label=Sponsor&logo=GitHub)](https://github.com/sponsors/vale21)

</div>

<img align="left" width="128" height="128" src="docs/images/icon.png" alt="MacMulator icon"><img align="left" width="128" height="128" src="docs/images/icon-ee.png" alt="MacMulator EE icon">
MacMulator is the computer emulator for your Mac! It combines [Apple Virtualization Framework](https://developer.apple.com/documentation/virtualization) and [QEMU](https://www.qemu.org) with a nice, easy to use UI, to let you create any kind of Virtual Machine in a few clicks. Whatever OS you need to run on your Mac, MacMulator is the tool for you!

MacMulator is a Universal app that works on Intel and Apple Silicon Macs running macOS 12 Monterey or later. It recognizes its host hardware and picks the best way to run each guest: Apple Virtualization Framework for native macOS and Linux VMs, QEMU with Apple Hypervisor when the guest has the same architecture as the Mac, and QEMU emulation for everything else.

![Screenshot 2021-08-30 at 16 27 13](https://user-images.githubusercontent.com/47688632/131355136-b78169e9-a401-4b45-b3db-2a57fd4ff748.png)

### Support the project

MacMulator is free and open source. It is maintained only by a single unpaid volunteer, who started developing it in 2020, during the pandemic, only for his own pleasure. Now it grew a lot (with a good help from Claude Code and GitHub Copilot) and it might be useful for you as well. If you find it interesting, you can support its development through [GitHub Sponsors](https://github.com/sponsors/vale21).

[![Sponsor vale21](https://img.shields.io/badge/Sponsor-vale21-ea4aaa?logo=githubsponsors&logoColor=white&style=for-the-badge)](https://github.com/sponsors/vale21)

### Features

- Create and run a VM in a few minutes, and with a few clicks, with defaults and download links tailored to the guest OS
- Apple Virtualization Framework VMs:
  - macOS guests on Apple Silicon, installed from an IPSW restore image, with Recovery mode, trackpad and Mac keyboard support (on recent guests)
  - Linux guests with the same architecture as the Mac (macOS 13 or later), with Rosetta to run x86_64 binaries on Apple Silicon (macOS 14 or later)
  - Pause and live snapshots of the running VM (macOS 14 or later), ASIF disk images (macOS 26 or later), automatic provisioning of macOS 27 guests (macOS 27 or later)
- QEMU VMs:
  - Intel/AMD 32 and 64 bit, ARM and ARM 64 bit, PowerPC 32 and 64 bit and Motorola 68k guests, accelerated with Apple Hypervisor when the guest architecture matches the host
  - Classic Mac OS, Mac OS X and Intel macOS guests (Enthusiast flavor), Windows 11 with TPM 2.0 and Secure Boot
  - A SPICE display viewer, a Terminal, SSH and serial console sessions, snapshots, and a fully customizable QEMU command line for pro users
  - QEMU is bundled with the app; the Enthusiast flavor can also use your own installation, globally or per VM
- MacMulator Tools for Windows, Linux and macOS guests: clipboard sharing, shared folders and the battery and sensors of your Mac, installed from the VM menu
- Shared folders: VirtioFS for Apple VMs, SPICE WebDAV or 9p for QEMU VMs
- Networking: NAT, bridged and custom vmnet networks (macOS 26 or later), port forwarding
- Disk images and USB images attached while the VM runs, images created from a folder, cloud-init for Linux guests
- Clones, linked clones and templates, conversion between QEMU and Apple VMs
- Import and export of Parallels VMs; MacMulator VMs are self contained bundles, very easy to share
- Available in English, Italian, French, German, Spanish and Portuguese

### Two flavors

MacMulator comes in two flavors, built from the same source code:

| | MacMulator EE (Enthusiast) | MacMulator (App Store) |
| --- | --- | --- |
| Distribution | [GitHub releases](https://github.com/vale21/mac-mulator/releases), signed with Developer ID and notarized | Mac App Store (coming soon) |
| App Sandbox | No | Yes |
| QEMU | Bundled, or your own installation (Homebrew, MacPorts, ...), globally or per VM | Bundled only |
| macOS guests | Apple VMs on Apple Silicon, plus Intel, PowerPC and 68k Mac guests in QEMU | Apple VMs on Apple Silicon only |

Everything else is the same in both flavors.

### How to use

⚠️ **MacMulator is still in beta.** Not all the features have been tested and there are still known bugs and limitations. Please [report](#reporting-bugs) the problems you find.

1. Download the latest release of MacMulator and install it on your Mac.
2. MacMulator comes with QEMU, so there is nothing else to install. If you prefer your own installation of QEMU (Enthusiast flavor only), open the Preferences panel, turn off "Use bundled QEMU" and fill in the path of your installation. If you used [Homebrew](https://brew.sh) or [MacPorts](https://www.macports.org) you will probably find it already filled with the right path (need help to install QEMU? Check [the official QEMU page](https://www.qemu.org/download/#macos) or [the E-Maculation forum](https://www.emaculation.com/forum/viewtopic.php?f=34&t=8848), that distributes good builds of PowerPC QEMU). Each VM can also use its own QEMU, from the Advanced tab of its settings.
3. Create your VM: you just need to give it a name and choose the OS you are going to install. MacMulator will do the rest.
4. Start the VM and install the guest OS. Then choose VM → Install MacMulator Tools to get clipboard sharing, shared folders and the other integrations with your Mac.
5. Enjoy your VM!

![Screenshot 2021-08-30 at 16 30 30](https://user-images.githubusercontent.com/47688632/131355571-5dc96899-357b-4faa-838d-23e0be8a3904.png)

### Supported guests

These are the guest systems offered when creating a VM, with the engine MacMulator uses for them by default. "Apple VM" is Apple Virtualization Framework. QEMU VMs run with Apple Hypervisor (near native speed) when the guest architecture matches the Mac, and are emulated otherwise. Any other system can be installed with the generic choices of each family, or with the "Other" family.

| Guest OS | Versions | Architecture | Apple Silicon Mac | Intel Mac | Flavors |
| --- | --- | --- | --- | --- | --- |
| macOS | 27 Golden Gate, 26 Tahoe | ARM 64 bit | Apple VM | Not supported | Both |
| macOS | 15 Sequoia, 14 Sonoma, 13 Ventura, 12 Monterey | ARM 64 bit on Apple Silicon, Intel 64 bit on Intel | Apple VM | QEMU with Hypervisor | Apple Silicon: both. Intel: Enthusiast |
| macOS | 11 Big Sur down to Mac OS X 10.6 Snow Leopard | Intel 64 bit | QEMU, emulated | QEMU with Hypervisor | Enthusiast |
| Mac OS X | 10.5 Leopard down to 10.0 Cheetah | PowerPC | QEMU, emulated | QEMU, emulated | Enthusiast |
| Mac OS | 9, 8 | PowerPC | QEMU, emulated | QEMU, emulated | Enthusiast |
| System | 7 | Motorola 68k | QEMU, emulated | QEMU, emulated | Enthusiast |
| Windows | 11 | ARM 64 bit on Apple Silicon, Intel 64 bit on Intel | QEMU with Hypervisor | QEMU with Hypervisor | Both |
| Windows | 10, 8.1, 8, 7, Vista | Intel 64 bit | QEMU, emulated | QEMU with Hypervisor | Both |
| Windows | XP, 2000, ME, 98, NT, 95 | Intel 32 bit | QEMU, emulated | QEMU, emulated | Both |
| Linux | Generic, AlmaLinux, Arch Linux, Debian, Fedora, Kali Linux, Linux Mint, Manjaro, openSUSE, Proxmox VE, Rocky Linux, Ubuntu | Same as the Mac | Apple VM (QEMU on macOS 12) | Apple VM (QEMU on macOS 12) | Both |
| Linux | Raspberry Pi OS | ARM 64 bit | Apple VM (QEMU on macOS 12) | QEMU, emulated | Both |
| Linux | Bazzite, Bodhi, CachyOS, CentOS, deepin, elementary OS, Kubuntu, Lubuntu, Mageia, MX Linux, Neptune, Netrunner, Nobara, Omarchy, Parrot Security, Pear OS, Pop!_OS, Puppy Linux, PureOS, Red Hat, Slackel, Slackware, Solus, Ubuntu MATE, Vanilla OS, Xubuntu, Zorin OS | Intel 64 bit | QEMU, emulated | QEMU with Hypervisor | Both |
| ReactOS | | Intel 64 bit | QEMU, emulated | QEMU with Hypervisor | Both |
| Other | Generic | Intel/AMD 32 and 64 bit, ARM and ARM 64 bit, PowerPC 32 and 64 bit, Motorola 68k | QEMU | QEMU | Both |

Apple and QEMU VMs can be converted into each other from the VM menu, for instance to run an x86_64 Linux distribution as an Apple VM with Rosetta. The minimum and maximum resources of each guest, and where they come from, are listed in [docs/guest-os-requirements.md](docs/guest-os-requirements.md).

### Reporting bugs

Please report bugs and request features through [GitHub issues](https://github.com/vale21/mac-mulator/issues) only: bug reports sent by email are not handled. Before opening a new issue, check whether it has already been reported. A good bug report includes:

- The MacMulator version and flavor (MacMulator EE or App Store), from the About box
- Your Mac model (Intel or Apple Silicon) and macOS version
- The guest OS and its version, and whether the VM is an Apple VM or a QEMU VM (and which QEMU, if not the bundled one)
- The steps to reproduce the problem, what you expected and what happened instead
- The console output of the VM (VM → Show Console Output), and screenshots if useful

### Contributing

Contributions are welcome! See [CONTRIBUTING.md](CONTRIBUTING.md) for how to build MacMulator, the branching model, the coding style and the checks a pull request must pass.

### Building from source

Requirements:

- A Mac with Xcode 27 (the CI uses Xcode 27.2)
- [Homebrew](https://brew.sh) and the tools used to build MacMulator Tools: `brew install makensis sevenzip zig meson ninja pkgconf`
- [pre-commit](https://pre-commit.com), to run the same lint checks as the CI: `brew install pre-commit`, then `pre-commit install` in the repository

The SPICE display viewer links against the SPICE, GLib and GStreamer frameworks from the prebuilt universal sysroot that [UTM](https://github.com/utmapp/UTM) publishes from its CI; both flavors also take their bundled QEMU and swtpm from it. They are not part of this repository: before the first build run

```sh
scripts/fetch_sysroot.sh
```

which downloads them into the git-ignored `Sysroot/` directory from a copy of the UTM sysroot attached to the [releases](https://github.com/vale21/mac-mulator/releases) of this repository (pass an artifact id to pick a specific copy; the newest is used otherwise). No GitHub token is needed. Xcode Cloud and GitHub Actions do the same in `ci_scripts/ci_post_clone.sh`. To pick up a newer sysroot from UTM's CI, `scripts/fetch_utm_sysroot.sh` downloads it and packages it for a new release. How to pin a sysroot version and update QEMU and CocoaSpice when UTM releases a new version is described in [docs/sysroot.md](docs/sysroot.md).

Then open `MacMulator.xcworkspace` and pick a scheme:

| Scheme | Builds | Tests |
| --- | --- | --- |
| MacMulator Enthusiast | `MacMulator EE.app`: universal, not sandboxed | `MacMulatorTests` (unit tests) and `MacMulatorIntegrationTests` (tests that need real macOS services) |
| MacMulator App Store | `MacMulator.app`: sandboxed | `MacMulatorAppStoreTests` (behavior specific to the App Store flavor) |

Build and run with ⌘R, run the tests with ⌘U, or from the command line:

```sh
xcodebuild test -workspace MacMulator.xcworkspace -scheme "MacMulator Enthusiast" -destination 'platform=macOS'
```

The entitlements include restricted ones (`com.apple.vm.networking`, `com.apple.developer.accessory-access.usb`) that need a provisioning profile from Apple. Without it, build with your own development team or with ad hoc signing (`CODE_SIGN_IDENTITY=-`) and remove those two keys from `MacMulator/Resources/MacMulator-Enthusiast.entitlements` and `MacMulator/Resources/MacMulator-AppStore.entitlements`, as the CI does in `.github/workflows/build-and-test.yaml`. Bridged networking and USB passthrough are not available in such builds.

### Licenses and credits

MacMulator is released under the [Apache License 2.0](LICENSE). It is built on the work of other projects:

- [UTM](https://github.com/utmapp/UTM) and [CocoaSpice](https://github.com/utmapp/CocoaSpice) by osy and the UTM contributors (Apache License 2.0): the SPICE display client, the prebuilt SPICE, GLib and GStreamer frameworks and the QEMU and swtpm builds bundled in both flavors come from UTM's macOS sysroot.
- [QEMU](https://www.qemu.org) by Fabrice Bellard and the QEMU Project developers (GNU GPL version 2), bundled in both flavors together with its firmware (SeaBIOS, iPXE, OpenBIOS, SLOF, OpenSBI).
- [SPICE](https://www.spice-space.org), [GLib](https://gitlab.gnome.org/GNOME/glib), [GStreamer](https://gstreamer.freedesktop.org) and the other libraries they depend on (GNU LGPL and BSD/MIT-style licenses), including OpenSSL: this product includes software developed by the OpenSSL Project for use in the OpenSSL Toolkit.

The complete list of third-party components, their versions, licenses, source code locations and license texts is in [MacMulator/Resources/ThirdPartyLicenses.txt](MacMulator/Resources/ThirdPartyLicenses.txt), which is also shipped inside the application and reachable from its About box. The [NOTICE](NOTICE) file carries the attributions required by the Apache License.
