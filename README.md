# <img align="left" width="128" height="128" src="https://user-images.githubusercontent.com/47688632/131375200-1bb6224c-e6c9-4527-97a0-3814a2fccb16.png"> MacMulator
MacMulator is the computer emulator for your Mac! It engages the power of [Qemu](https://www.qemu.org) and [Apple Virtualization Framework](https://developer.apple.com/documentation/virtualization), together with a nice, easy to use UI, to let you create any kind of Virtual Machines in a few clicks. Whatever OS you need to run on your Mac, MacMulator is the tool for you!

MacMulator is a Universal app that works on Intel and Apple Silicon macs. It is able to recognize its host hardware and optimize the guest OS running in the operating system, to run it at almost native speed where possible. Whenever possible, it uses Apple Virtualization Framework to create a performant VM that enables 3D graphics and leverages macOS native features. For Qemu based VMs, It does not bundle Qemu executables, so it is very light, and lets you use the Qemu version you prefer. You have just to tell it where to find Qemu in your local machine, and you are ready to go.

![Screenshot 2021-08-30 at 16 27 13](https://user-images.githubusercontent.com/47688632/131355136-b78169e9-a401-4b45-b3db-2a57fd4ff748.png)

### Features

- Lets you create and run a VM in a few minutes, and with a few clicks
- Uses Apple Virtualization Framework to create native macOS VMs whenever possible (With Linux guests on macOS Ventura and higher, with macOS guests on macOS Monterey and higher, on Apple Silicon hosts)
- With Qemu, uses Apple Hypervisor to speed up your VM if the guest architecture is the same as the host one
- Emulates Intel, ARM, PowerPc and Motorola 68k and lets you install any kind of OS that works on these hardwares
- Lets you use the Qemu version you prefer, so that you can be very flexible. You can also custoimize the Qemu version for each VM
- If you are a pro user, lets you customize the Qemu command freely. MacMulator will use your version of the command in place of its own
- Vms are self contained and portable, very easy to share

### How to use

⚠️⚠️⚠️**WARNING! Beta software. Not all the features have been tested and there are still known bugs and limitations. Feel free to report bugs here if you find them**

1) Download the latest release of MacMulator and install it in your mac. The app is signed with Developer ID and notarized with Apple, so your Mac will accept it with no complain
2) MacMulator comes with Qemu, so there is nothing else to install. If you prefer your own installation of Qemu, open the Preferences panel, turn off "Use bundled QEMU" and fill the path of your installation. If you used [Homebrew](https://brew.sh) or [MacPorts](https://www.macports.org) to install Qemu you will probably find it already filled with the right path (Need help to install Qemu? Check [The official Qemu page](https://www.qemu.org/download/#macos) or [the E-macmulation forum](https://www.emaculation.com/forum/viewtopic.php?f=34&t=8848), that distributes good images of PowerPc Qemu). Each VM can also use its own Qemu, from the Advanced tab of its settings
4) Create your VM and launch it. You just need to specify a name and the OS you are going to install. MacMulator will do the rest
5) Enjoy your VM

![Screenshot 2021-08-30 at 16 30 30](https://user-images.githubusercontent.com/47688632/131355571-5dc96899-357b-4faa-838d-23e0be8a3904.png)

### Building from source

The SPICE display viewer links against the SPICE, GLib and GStreamer frameworks from the prebuilt universal sysroot that [UTM](https://github.com/utmapp/UTM) publishes from its CI; the App Store flavor also takes its bundled Qemu from it. They are not part of this repository: before the first build run

```sh
scripts/fetch_sysroot.sh
```

which downloads them into the git-ignored `Sysroot/` directory from a copy of the UTM sysroot attached to the [releases](https://github.com/vale21/mac-mulator/releases) of this repository (pass an artifact id to pick a specific copy; the newest is used otherwise). No GitHub token is needed. Xcode Cloud does the same in `ci_scripts/ci_post_clone.sh`. To pick up a newer sysroot from UTM's CI, `scripts/fetch_utm_sysroot.sh` downloads it and packages it for a new release. How to pin a sysroot version and update Qemu and CocoaSpice when UTM releases a new version is described in [docs/sysroot.md](docs/sysroot.md).

### Licenses and credits

MacMulator is released under the [Apache License 2.0](LICENSE). It is built on the work of other projects:

- [UTM](https://github.com/utmapp/UTM) and [CocoaSpice](https://github.com/utmapp/CocoaSpice) by osy and the UTM contributors (Apache License 2.0): the SPICE display client, the prebuilt SPICE, GLib and GStreamer frameworks and, in the App Store flavor, the QEMU and swtpm builds come from UTM's macOS sysroot.
- [QEMU](https://www.qemu.org) by Fabrice Bellard and the QEMU Project developers (GNU GPL version 2), bundled in the App Store flavor together with its firmware (SeaBIOS, iPXE, OpenBIOS, SLOF, OpenSBI).
- [SPICE](https://www.spice-space.org), [GLib](https://gitlab.gnome.org/GNOME/glib), [GStreamer](https://gstreamer.freedesktop.org) and the other libraries they depend on (GNU LGPL and BSD/MIT-style licenses), including OpenSSL: this product includes software developed by the OpenSSL Project for use in the OpenSSL Toolkit.

The complete list of third-party components, their versions, licenses, source code locations and license texts is in [MacMulator/Resources/ThirdPartyLicenses.txt](MacMulator/Resources/ThirdPartyLicenses.txt), which is also shipped inside the application and reachable from its About box. The [NOTICE](NOTICE) file carries the attributions required by the Apache License.

### Testing Status

Here is a summary of the testing done so far. If an OS is not in this table it means that it has not been tested at all

| Host Mac | Guest OS          | Guest Atchitecture | Status         | Notes                                                                                      |
| -------- | --------          | ------------------ | ------         | ------                                                                                     |
| Intel    | Mac OS X Cheetah   | PowerPc            | ✅ WORKING     | Tested with Qemu 6.1.0 via Homebrew and Qemu 5.2 from E-Macmulation                   |
| Intel    | Mac OS X Puma   | PowerPc            | ✅ WORKING     | Tested with Qemu 6.1.0 via Homebrew and Qemu 5.2 from E-Macmulation                   |
| Intel    | Mac OS X Jaguar   | PowerPc            | ✅ WORKING     | Tested with Qemu 6.0.0 via Homebrew and Qemu 5.2 from E-Macmulation                   |
| Intel    | Mac OS X Panther  | PowerPc            | ✅ WORKING     | Tested with Qemu 6.0.0 via Homebrew and Qemu 5.2 from E-Macmulation                   |
| Intel    | Mac OS X Tiger    | PowerPc            | ✅ WORKING     | Tested with Qemu 6.0.0 via Homebrew and Qemu 5.2 from E-Macmulation                   |
| Intel    | Mac OS X Leopard    | PowerPc            | ✅ WORKING     | Tested with Qemu 6.1.0 via Homebrew and Qemu 5.2 from E-Macmulation                   |
| Intel    | Mac OS X Snow Leopard | x86_64             | ⚠️ WORKING WITH ISSUES | Works in Beta 11 or later with no audio and no HVF |
| Intel    | Mac OS X Lion | x86_64             | ⚠️ WORKING WITH ISSUES |  Works in Beta 12 or later with no audio and no HVF |
| Intel    | OS X Mountain Lion | x86_64             | ⚠️ WORKING WITH ISSUES | Works in Beta 13 or later with no audio and no HVF |
| Apple Silicon | OS X Mountain Lion | x86_64             | ⚠️ WORKING WITH ISSUES | Works in Beta 13 or later with no audio |
| Intel    | OS X Mavericks | x86_64             | ⚠️ WORKING WITH ISSUES | Works in Beta 14 or later with no audio and no HVF |
| Intel    | OS X Yosemite | x86_64             | 🚫 NOT WORKING | Installs on Beta 13 or later, but with no networking and no HVF. It is too slow to be usable, even on powerful hardware. |
| Intel    | OS X El Capitan | x86_64             | ⚠️ WORKING WITH ISSUES | Works in Beta 13 or later with no audio |
| Intel    | macOS Sierra | x86_64             | 🚫 NOT WORKING | Did not have a successful boot. |
| Intel    | macOS High Sierra | x86_64             | ⚠️ WORKING WITH ISSUES | Works in Beta 11 or later with no audio |
| Intel    | macOS Catalina    | x86_64             | ⚠️ WORKING WITH ISSUES | Works in Beta 11 or later with no audio |
| Intel    | macOS Big Sur     | x86_64             | ⚠️ WORKING WITH ISSUES | Works in Beta 11 or later with no audio |
| Intel    | macOS Monterey    | x86_64             | 🚫 NOT WORKING  | 12.2 Does not boot. 12.0 and 12.1 do, if installed via an update to Big Sur |
| Apple Silicon | macOS Monterey    | aarch64             | ✅ WORKING  | Works in Beta 14 or later using Apple Virtualization Framework |
| Apple Silicon | macOS Ventura    | aarch64             | ✅ WORKING  | Works in Beta 14 or later using Apple Virtualization Framework |
| Intel    | Windows XP        | i386               | ✅ WORKING     | Works, but no HVF due to different architecture (32/64 bit). No 3D acceleration  |
| Intel    | Windows Vista        | x86_64             | ✅ WORKING     | Works in Beta 14 or later with HVF support. No 3D acceleration                                                 |
| Intel    | Windows 7        | x86_64             | ✅ WORKING     | Works in Beta 14 or later with HVF support. No 3D acceleration                                                 |
| Intel    | Windows 8        | x86_64             | ✅ WORKING     | Works in Beta 14 or later with HVF support. No 3D acceleration                                                 |
| Intel    | Windows 8.1        | x86_64             | ✅ WORKING     | Works in Beta 14 or later with HVF support. No 3D acceleration                                                 |
| Intel    | Windows 10        | x86_64             | ✅ WORKING     | Works with HVF support. No 3D acceleration                                                 |
| Apple M1 | Windows 10 ARM    | aarch64            | ⚠️ WORKING WITH ISSUES | Works in Beta 15 or later with no networking, only if booted from a VHDX image                                                         |
| Intel    | Ubuntu 21.04      | x86_64             | ⚠️ WORKING WITH ISSUES     | Works with HVF support. No 3D acceleration                                                 |
| Intel    | Ubuntu 22.10      | x86_64             | ✅ WORKING     | Works in Beta 16 or later using Apple Virtualization Framework                                                 |
| Intel    | Ubuntu 20.04 ARM  | aarch64            | ⚠️ WORKING WITH ISSUES     | Works, but no HVF due to different architecture. No 3D acceleration                   |
| Apple M1 | Ubuntu 20.04 ARM  | aarch64            | ⚠️ WORKING WITH ISSUES     | Works with HVF support if using Qemu 6.2 or later. No 3D acceleration |
| Apple M1 | Ubuntu 22.10 ARM  | aarch64            | ✅ WORKING     | Works in Beta 16 or later using Apple Virtualization Framework |
