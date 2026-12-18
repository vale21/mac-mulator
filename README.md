<div align="center">
  <img width="128" height="128" src="docs/images/icon.png" alt="MacMulator icon">
  <h1>MacMulator</h1>

[![develop](https://img.shields.io/github/checks-status/vale21/mac-mulator/develop?label=develop)](https://github.com/vale21/mac-mulator/commits/develop) [![main](https://img.shields.io/github/checks-status/vale21/mac-mulator/main?label=main)](https://github.com/vale21/mac-mulator/commits/main) [![License](https://img.shields.io/github/license/vale21/mac-mulator)](LICENSE) [![Sponsor](https://img.shields.io/github/sponsors/vale21?label=Sponsor&logo=GitHub)](https://github.com/sponsors/vale21)

</div>

MacMulator is the computer emulator for your Mac! It combines [Apple Virtualization Framework](https://developer.apple.com/documentation/virtualization) and [QEMU](https://www.qemu.org) with a nice, easy to use UI, to let you create any kind of Virtual Machine in a few clicks. Whatever OS you need to run on your Mac, MacMulator is the tool for you!

MacMulator is a Universal app that works on Intel and Apple Silicon Macs running macOS 12 Monterey or later. It recognizes its host hardware and picks the best way to run each guest: Apple Virtualization Framework for native macOS and Linux VMs, QEMU with Apple Hypervisor when the guest has the same architecture as the Mac, and QEMU emulation for everything else.

<img width="1800" height="1169" alt="Screenshot 2026-12-18 alle 22 33 52" src="https://github.com/user-attachments/assets/a63d54c2-7565-4af9-b95d-82cedd99f1a9" />

### Support the project

MacMulator is free and open source. It is maintained only by a single unpaid volunteer, who started developing it in 2020, during the pandemic, only for his own pleasure. Now it grew a lot (with a good help from Claude Code and GitHub Copilot) and it might be useful for you as well. Developing MacMulator comes with a cost: The Apple Developer subscription, the various AI subscriptions, the renting of cloud-based Macs to perform testing, not to mention the amount of time it requires. If you find it interesting, you can support its development through [GitHub Sponsors](https://github.com/sponsors/vale21).

[![Sponsor vale21](https://img.shields.io/badge/Sponsor-vale21-ea4aaa?logo=githubsponsors&logoColor=white&style=for-the-badge)](https://github.com/sponsors/vale21)

### Features

**QEMU included**

- QEMU is bundled with the app, together with the firmware of every emulated machine and swtpm for the TPM 2.0 of Windows 11: there is nothing else to install. MacMulator uses the macOS build of QEMU published by the [UTM](https://github.com/utmapp/UTM) project under the GNU GPL (see [Licenses and credits](#licenses-and-credits))
- The Enthusiast flavor can also use your own QEMU installation (Homebrew, MacPorts or a custom build): turn off "Use bundled QEMU" in Preferences to use it for every VM, or choose a different QEMU for a single VM in the Advanced tab of its settings
- MacMulator checks what each QEMU installation supports (3D acceleration, SPICE, TPM) and adapts the VM configuration to it

**Run almost any operating system**

- macOS on Apple Silicon with Apple Virtualization Framework, installed straight from an IPSW restore image, with Recovery mode, trackpad and Mac keyboard support
- Intel-based macOS with QEMU (Enthusiast flavor only): from Mac OS X Snow Leopard to macOS Sequoia virtualized with Apple Hypervisor on Intel Macs, and up to macOS Big Sur emulated on Apple Silicon
- Linux with Apple Virtualization Framework when it matches the architecture of the Mac (macOS 13 or later), with Rosetta to run x86_64 Linux binaries on Apple Silicon (macOS 14 or later)
- Linux with QEMU, for any distribution, Intel/AMD 32 and 64 bit or ARM 64 bit, accelerated with Apple Hypervisor when the guest architecture matches the Mac
- Windows with QEMU, from Windows 11 (ARM 64 bit on Apple Silicon, Intel 64 bit on Intel Macs, with TPM 2.0 and Secure Boot) down to Windows 95
- Other systems with QEMU: Mac OS X and classic Mac OS on PowerPC, System 7 on Motorola 68k (Enthusiast flavor only), ReactOS, and any other system for the emulated architectures
- 3D acceleration for macOS guests through Apple Paravirtualized Graphics, and for Linux guests in QEMU through VirGL, in the integrated SPICE display viewer
- Defaults, [minimum requirements](docs/guest-os-requirements.md) and download links tailored to each guest OS: create and run a VM in a few minutes, with a few clicks

**Automatic configuration with cloud-init**

Linux VMs (Intel/AMD 32 and 64 bit, ARM 64 bit) can be configured before their first boot, with no installer to go through: MacMulator generates the cloud-init volume that sets up the user (name, full name, password and SSH keys), the network (DHCP or static IPv4 and IPv6, gateways, DNS servers and domains) and upgrades the packages. It works with the cloud images published by most distributions. macOS 27 guests get the same kind of automatic setup (users, automatic login, SSH) when the Mac runs macOS 27 or later.

**Templates and linked clones**

- Turn any VM into a read-only template, and create new VMs from it in seconds
- Linked clones share the disks of their template and only store their own changes: they are created almost instantly and take very little disk space. Full clones are completely independent copies, and a linked clone can be converted into a full clone at any time
- Available for QEMU VMs and, from macOS 27, for Apple VMs

**Import and export**

- Import and export of Parallels VMs
- Import and export of UTM VMs (coming soon)
- Conversion between QEMU and Apple VMs, for instance to run an x86_64 Linux distribution as an Apple VM with Rosetta
- MacMulator VMs are self contained bundles, very easy to move and share

**Networking**

- NAT, the default: the VM reaches the internet and your network through the Mac, with port forwarding to reach the services of the VM (SSH, web servers, remote desktop) from the Mac
- Bridged: the VM joins your local network as a separate device, with its own address
- vmnet networks (macOS 26 or later), for Apple and QEMU VMs alike, managed in Preferences → Networks:
  - Shared: NAT with DHCP address reservations and port forwarding
  - Host-only: the VMs see each other and the Mac, but not the internet
  - Isolated VM: the VM only sees the Mac
  - Custom networks with their own subnet, and optional isolation of the VMs from each other
- SSH sessions find the address of the VM by themselves, whatever the network

**Snapshots and saved state**

- At rest snapshots of any stopped VM, QEMU or Apple, created, restored and deleted from the VM → Snapshots menu or the Snapshots tab of the VM settings
- Live snapshots of running Apple VMs (Apple Silicon, macOS 14 or later): the memory of the VM is saved too, with a screenshot to recognize it, and restoring it brings the VM back exactly where it was, with its apps running
- Pause for Apple VMs (macOS 14 or later): the state of the VM is saved to disk, and the next start resumes it where it was, even after quitting MacMulator or restarting the Mac

**Integration with your Mac**

- MacMulator Tools for Windows, Linux and macOS guests, installed from the VM menu: clipboard sharing, shared folders, and the battery and sensors of your Mac seen by the guest
- Shared folders: VirtioFS for Apple VMs, SPICE WebDAV or 9p for QEMU VMs
- USB passthrough: connect USB devices of your Mac directly to Apple VMs from the VM → USB devices menu (Apple Silicon, macOS 27 or later). USB passthrough for QEMU VMs is coming soon
- Disk images, ISOs and USB images attached while the VM runs, disk images created from a folder, ASIF disk images for Apple VMs (macOS 26 or later)
- Terminal, SSH and serial console sessions, and a fully customizable QEMU command line for pro users
- Available in English, Italian, French, German, Spanish and Portuguese

### Two flavors

MacMulator comes in two flavors, built from the same source code:

<table>
  <tr>
    <th width="20%"></th>
    <th width="40%"><img width="64" height="64" src="docs/images/icon.png" alt="MacMulator icon"><br>MacMulator (App Store)</th>
    <th width="40%"><img width="64" height="64" src="docs/images/icon-ee.png" alt="MacMulator EE icon"><br>MacMulator EE (Enthusiast)</th>
  </tr>
  <tr>
    <td>Distribution</td>
    <td>Mac App Store (coming soon), or <a href="https://github.com/vale21/mac-mulator/releases">GitHub releases</a>, signed with Developer ID and notarized</td>
    <td><a href="https://github.com/vale21/mac-mulator/releases">GitHub releases</a>, signed with Developer ID and notarized</td>
  </tr>
  <tr>
    <td>App Sandbox</td>
    <td>Yes</td>
    <td>No</td>
  </tr>
  <tr>
    <td>QEMU</td>
    <td>Bundled only</td>
    <td>Bundled, or your own installation (Homebrew, MacPorts, ...), globally or per VM</td>
  </tr>
  <tr>
    <td>macOS guests</td>
    <td>Apple VMs on Apple Silicon only</td>
    <td>Apple VMs on Apple Silicon, plus Intel, PowerPC and 68k Mac guests in QEMU</td>
  </tr>
    <tr>
    <td>Sensors</td>
    <td>Host Mac battery only</td>
    <td>Host Mac battery, fans and temperatures</td>
  </tr>
</table>

Everything else is the same in both flavors.

### How to use

⚠️ **MacMulator is still in beta.** Not all the features have been tested and there are still known bugs and limitations. Please [report](#reporting-bugs) the problems you find.

1. Download the latest release of MacMulator and install it on your Mac.
2. MacMulator comes with QEMU, so there is nothing else to install. If you prefer your own installation of QEMU (Enthusiast flavor only), open the Preferences panel, turn off "Use bundled QEMU" and fill in the path of your installation. If you used [Homebrew](https://brew.sh) or [MacPorts](https://www.macports.org) you will probably find it already filled with the right path (need help to install QEMU? Check [the official QEMU page](https://www.qemu.org/download/#macos) or [the E-Maculation forum](https://www.emaculation.com/forum/viewtopic.php?f=34&t=8848), that distributes good builds of PowerPC QEMU). Each VM can also use its own QEMU, from the Advanced tab of its settings.
3. Create your VM: you just need to give it a name and choose the OS you are going to install. MacMulator will do the rest.
4. Start the VM and install the guest OS. Then choose VM → Install MacMulator Tools to get clipboard sharing, shared folders and the other integrations with your Mac.
5. Enjoy your VM!

<img width="1800" height="1169" alt="Screenshot 2026-12-18 alle 22 19 35" src="https://github.com/user-attachments/assets/7dd30c67-5175-4dac-ae04-d970ac76e5f3" />

### Reporting bugs

Please report bugs, request features and ask questions through [GitHub issues](https://github.com/vale21/mac-mulator/issues/new/choose) only: requests sent by email are not handled. Before opening a new issue, check whether it has already been reported. Pick the template that fits:

- **Bug report**: something does not work as expected
- **Feature request**: a new feature or an improvement
- **Localization issue**: a wrong or missing translation, or a new language
- **UI issue**: layout, truncated text, icons, dark mode, accessibility
- **Question**: anything else

The templates ask for what is needed to reproduce the problem, such as the MacMulator version and flavor, your Mac and macOS version, the guest OS and the console output of the VM (VM → Show Console Output).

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

<table>
  <tr>
    <th width="20%">Scheme</th>
    <th width="40%">Builds</th>
    <th width="40%">Tests</th>
  </tr>
  <tr>
    <td>MacMulator Enthusiast</td>
    <td><code>MacMulator EE.app</code>: universal, not sandboxed</td>
    <td><code>MacMulatorTests</code> (unit tests) and <code>MacMulatorIntegrationTests</code> (tests that need real macOS services)</td>
  </tr>
  <tr>
    <td>MacMulator App Store</td>
    <td><code>MacMulator.app</code>: sandboxed</td>
    <td><code>MacMulatorAppStoreTests</code> (behavior specific to the App Store flavor)</td>
  </tr>
</table>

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
