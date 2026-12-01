# MacMulator Guest Tools for Windows

Windows installer for the drivers and agents that a Windows guest needs under MacMulator's QEMU VMs:
virtio drivers, the SPICE agent (clipboard, display resolution), the SPICE WebDAV daemon (shared folders)
and the QEMU guest agent.

It's built from UTM Guest Tools, with one change that matters: **the virtio GPU driver is the standard
display-only `viogpudo` of Fedora's virtio-win**, with its VioGpu Resolution Service, instead of UTM's build,
which crashes and restarts the VM while it's installed. UTM's experimental 3D driver isn't included. The
full list of changes is at the top of `macmulator-guest-tools.nsis`.

## Build

Requires Homebrew's `makensis` and `sevenzip`:

```sh
brew install makensis sevenzip
./build.sh [version]
```

The script downloads UTM Guest Tools and Fedora's virtio-win at pinned versions, checks their SHA-256, takes
the binaries from UTM's, replaces its virtio GPU driver with virtio-win's, and produces in `build/out/`:

- `macmulator-guest-tools-<version>.exe`: the installer
- `macmulator-guest-tools-<version>.iso`: the installer, its license and this README, for attaching to a VM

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

The sources of the GPL components are available from their projects (spice-space.org, qemu.org) and from UTM.

## License

The installer script is under the zlib/libpng license, see `COPYING`.
