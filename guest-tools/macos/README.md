# MacMulator Tools for macOS

Sets up a macOS VM running in MacMulator (an Apple VM with macOS 15 Sequoia or later):

- the SPICE agent of UTM (`spice-vdagent` and `spice-vdagentd`, from https://github.com/utmapp/vd_agent): copy and
  paste between the Mac and the VM
- `macmulator-sensors-agent` and the `macmulator-sensors` command: the battery, temperatures and fans of the Mac that
  runs the VM, in `/var/run/macmulator-host-sensors` (see docs/host-sensors.md). In Qemu VMs (Intel macOS guests)
  this and the next are the only parts of the tools that `Install.pkg` starts. There, the agent of the Enthusiast flavor also
  gives temperatures and fans to the SMC of the VM, for the apps that read it, and the battery to its kernel
- `MacMulator Battery.app`: shows the battery of the Mac in the menu bar of the VM, with an icon like the one of macOS.
  It starts at login, and only uses public API, as the App Store flavor of MacMulator embeds it too.
  It hides when macOS has a battery of its own, which the Enthusiast flavor gives to Intel Qemu VMs.
  In Intel VMs with paravirtualized graphics it also sets `RBUseBinaryArchive` = NO and `RBAllowDebuggingDefaults` in
  the global preferences of the user, without which SwiftUI apps like the Battery pane of System Settings crash in
  Metal (see docs/host-sensors.md); it removes them when the VM no longer has that GPU, and so does `uninstall.sh`

The agent is built from source, at the tag `v0.22.1-2` of UTM's repository, with GLib 2.90.0 and gettext 1.0 linked
statically, as UTM's own CI builds it. MacMulator adds its own install scripts, uninstaller and version file.

## Install

MacMulator attaches this disc to a running macOS VM, as a USB drive named "MacMulator Tools", with
**VM → Install MacMulator Tools**. In the VM, open it and double-click `Install.pkg`.

If `Install.pkg` is not signed, macOS refuses to open it: open System Settings → Privacy & Security, and click
**Open Anyway** next to the message about `Install.pkg`.

## Uninstall

Double-click `Uninstall.pkg` on the MacMulator Tools disc (unsigned, it needs **Open Anyway** too), or run:

```sh
sudo "/Library/Application Support/MacMulator Tools/uninstall.sh"
```

It stops the agents and removes them, their launchd jobs and logs, and the MacMulator Tools folder.

## Version

The disc has the version of the MacMulator build that embeds it, e.g. `1.0.0 Beta 29 (484)`, in a `VERSION` file at
its root. `Install.pkg` installs it to `/Library/Application Support/MacMulator Tools/VERSION`, with
`macmulator-tools-agent`, a launchd daemon (`it.valedev.MacMulator.tools.agent`) that answers MacMulator with it
on vsock port 19789 in Apple VMs, which have no guest agent. In Qemu VMs MacMulator reads the file through the Qemu
guest agent that comes with macOS (`AppleQEMUGuestAgent`), as in Linux and Windows. The package
version is `1.0.0.484` (`pkgutil --pkg-info it.valedev.MacMulator.tools`). The uninstaller removes it.

## Build

`./build.sh [version] [build number] [enthusiast]` puts the disc in `build/out` (`build/out-enthusiast` for that flavor), as `macmulator-tools-macos.img` and
`macmulator-tools-macos.img.zip`. The "Embed MacMulator Tools" build phase of the app runs it
(`scripts/embed_macmulator_tools.sh`) with the version of MacMulator, and builds the disc again when it changes.

It needs Xcode and Homebrew's meson, ninja and pkgconf (`brew install meson ninja pkgconf`). The first build downloads
the sources of gettext and GLib (checked with SHA-256) and of vd_agent (checked against the pinned commit) and builds
them for arm64 and x86_64, in about 8 minutes. The sources and the libraries are cached in
`~/Library/Caches/MacMulator/guest-tools-macos` (gettext doesn't build in folders with spaces in their path), the
agent in `build`, with the logs of these builds: later builds only make the package and the disc.

The binaries are signed ad hoc, with the identifiers of UTM's package. To sign them and `Install.pkg` with
Developer ID, set `MACMULATOR_APPLICATION_IDENTITY` to a "Developer ID Application" identity of the keychain and
`MACMULATOR_INSTALLER_IDENTITY` to a "Developer ID Installer" one, e.g.
`MACMULATOR_INSTALLER_IDENTITY="Developer ID Installer: Name (TEAMID)" ./build.sh`. A signed package also needs
notarization for macOS to open it without asking.
