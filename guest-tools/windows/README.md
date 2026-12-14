# MacMulator Tools for Windows

Windows installer for the drivers and agents that a Windows guest needs under MacMulator's QEMU VMs:
virtio drivers, the SPICE agent (clipboard, display resolution), the SPICE WebDAV daemon (shared folders),
the QEMU guest agent and, in Windows 10 and later, the battery and the sensors of the Mac (`sensors/`, see
`docs/host-sensors.md`): the MacMulator Sensors service, the `macmulator-sensors` command, MacMulator Tray, which
shows them in the notification area, and MacMulator Tools, in the Start menu, which shows again the icons that the user
hid.

It's built from UTM Guest Tools, with one change that matters: **the virtio GPU driver is the standard
display-only `viogpudo` of Fedora's virtio-win**, with its VioGpu Resolution Service, instead of UTM's build,
which crashes and restarts the VM while it's installed. UTM's experimental 3D driver isn't included. The
full list of changes is at the top of `macmulator-tools.nsis`.

MacMulator attaches it to a running Windows VM with **VM → Install MacMulator Tools**.

## Build

Requires Homebrew's `makensis`, `sevenzip` and `zig` (the C compiler of the sensors, for x86, x64 and ARM64), and Xcode,
whose `actool` compiles the icon of MacMulator Tools, the one of MacMulator with a wrench and a screwdriver, as for macOS:

```sh
brew install makensis sevenzip zig
./build.sh [--update-setup-disc] [version] [build number]
```

The script downloads UTM Guest Tools and Fedora's virtio-win at pinned versions, checks their SHA-256, takes
the binaries from UTM's, replaces its virtio GPU driver with virtio-win's, and produces in `build/out/`:

- `install-macmulator-tools-<version>.exe`: the installer
- `macmulator-tools.iso`: the installer, its license and this README, for attaching to a VM
- `windows-11-drivers.iso.zip`: the Windows 11 setup disc, attached to new Windows 11 VMs. It holds
  `setup/Autounattend.xml` (OEM information, hibernation off) and the drivers Windows Setup loads, such as the
  virtio network driver, which Windows lacks. It has no display driver: MacMulator Tools installs it later

Both ISOs are also zipped, `macmulator-tools.iso.zip` and `windows-11-drivers.iso.zip`.

`macmulator-tools.iso.zip` is not in git: the "Embed MacMulator Tools" build phase of both app targets
(`scripts/embed_macmulator_tools.sh`) runs this script when the archive is missing or older than its sources,
and copies it into the app. The first build downloads the inputs, about 1 GB, cached in `build/`.

`windows-11-drivers.iso.zip` is small and kept in git, in `MacMulator/Resources`: after changing
`setup/Autounattend.xml` or the setup drivers, update it with `./build.sh --update-setup-disc`.

## Where the binaries come from

The script and the NSIS helpers are in this folder. The binaries are not: they're taken, unchanged, from
UTM Guest Tools 0.1.271 (`utm-guest-tools-0.1.271.iso`, release `v10.0.2-utm` of utmapp/qemu), except the
virtio GPU driver, from Fedora's virtio-win 0.1.302 (`virtio-win-0.1.302.iso`):

| Component | License |
|---|---|
| virtio-win drivers, including viogpudo | see `virtio-win_license.txt` |
| SPICE vdagent | GPL-3.0-or-later |
| SPICE WebDAV daemon (spice-webdavd) | GPL-2.0-or-later |
| QEMU guest agent | GPL-2.0-only |
| Microsoft Visual C++ Redistributable (ARM64) | Microsoft redistributable license |
| MacMulator Sensors, `macmulator-sensors`, MacMulator Tray (`sensors/`, built from source) | as MacMulator |

The sources of the GPL components are available from their projects (spice-space.org, qemu.org) and from UTM.

## License

The installer script is under the zlib/libpng license, see `COPYING`.

## Version

MacMulator Tools has the version of the MacMulator build that embeds it: the "Embed MacMulator Tools" build phase
passes `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` to `build.sh`, and builds the disc again when they change.
The installer shows it as `1.0.0 Beta 29 (484)`, with `1.0.0.484` as file version, the disc has it in a `VERSION`
file at its root, and the installer copies that file to its install folder (`C:\Program Files (x86)\MacMulator
Tools\VERSION` on 64 bit Windows), where MacMulator reads it through the QEMU guest agent.
