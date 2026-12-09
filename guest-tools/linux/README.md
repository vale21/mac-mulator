# MacMulator Tools for Linux

Sets up a Linux QEMU VM running in MacMulator:

- the SPICE agent (`spice-vdagent`): copy and paste between the Mac and the VM, and a display resolution that follows
  the size of the MacMulator window
- the SPICE WebDAV daemon (`spice-webdavd`): the folders shared with the VM in MacMulator
- the QEMU guest agent (`qemu-guest-agent`), which lets MacMulator talk to the VM
- `davfs2` and a systemd automount, so that the shared folders are always in `/mnt/MacMulator`
- `bindfs` and a boot service for the VMs without the SPICE display, which get the shared folders through 9p

In an Apple VM (Virtualization framework), which it recognizes by the VirtioFS device MacMulator gives it, it only
installs the SPICE agent, for copy and paste, and bindfs, for the mount of the shared folders: Apple VMs have nothing
else of SPICE or QEMU.

It also turns on natural scrolling for the mouse of the user who ran `sudo`, so that the wheel scrolls as on the Mac,
in GNOME, Cinnamon and KDE Plasma (for each pointing device of the VM, as Plasma keeps the setting per device).
`uninstall.sh` puts back the default of the desktop.

The packages come from the repositories of the distribution: nothing is compiled or bundled.

## Install

MacMulator attaches this disc to a running Linux VM with **VM → Install MacMulator Tools**: as a CD drive in QEMU VMs,
as a USB drive in Apple VMs (macOS 15 or later on the Mac). In the VM, open the disc (desktops mount it by themselves;
otherwise `sudo mount /dev/sr0 /mnt` in QEMU VMs, `sudo mount /dev/sda /mnt` in Apple VMs), then run:

```sh
sudo sh install.sh
```

Supported package managers: apt (Debian, Ubuntu), dnf (Fedora, RHEL and derivatives, which need EPEL for davfs2),
zypper (openSUSE) and pacman (Arch). systemd is required.

The shared folders are owned by the user who ran `sudo`, and are also in the home folder of that user, through a
"MacMulator Shared Folders" link to `/mnt/MacMulator`. They are mounted
the first time `/mnt/MacMulator` is opened, and only while the VM runs in a MacMulator window: the WebDAV server is
part of the MacMulator SPICE viewer. Folders added or removed in MacMulator show up within a few seconds. The
`lost+found` folder next to them belongs to davfs2, which keeps there the files it could not upload.

Without the SPICE display, MacMulator shares the folders with 9p instead: at boot, the `macmulator-9p` service mounts
each one at `/mnt/MacMulator/<name>`, with spaces and other special characters of the name replaced by `_`. bindfs
shows the files as owned by the user who ran `sudo`; on the Mac they stay owned by the Mac user. These folders are
fixed while the VM runs. 9p needs a kernel with 9p support: the standard kernels of the distributions have it, some
cloud kernels (Debian's `cloud` flavor, for example) do not.

In Apple VMs, MacMulator shares the folders with VirtioFS: at boot, `run-macmulator.mount` mounts the VirtioFS device
at `/run/macmulator`, and `mnt-MacMulator.mount` shows it with bindfs at `/mnt/MacMulator`, each folder with its name
in MacMulator. bindfs hides the extended attributes of the root of the device, which refuses to list them and makes
GNOME Files fail, and shows the files as owned by the user who ran `sudo`; on the Mac they stay owned by the Mac user.
Folders added or removed in MacMulator, and changes to their read-only setting, show up at once, while the VM runs.
The kernel needs VirtioFS support (`CONFIG_VIRTIO_FS`), which the standard kernels have.

In ARM Apple VMs, it also sets up Rosetta, to run x86_64 programs. With **Support x86_64 binaries** on in the Hardware
settings of the VM (macOS 14 or later on the Mac), MacMulator gives the VM a VirtioFS device with the `rosetta` tag: at boot,
`macmulator-rosetta.service` mounts it at `/run/macmulator-rosetta` and registers Rosetta in binfmt_misc as the
interpreter of the x86_64 programs, after `systemd-binfmt`, so that it comes before a QEMU user mode handler. Without
the device it does nothing: turning the setting on or off takes effect at the next start of the VM.
`macmulator-rosettad.service` runs `rosettad`, which keeps the translated programs in `/var/cache/macmulator-rosettad`,
so that they start faster the next time; MacMulator connects Rosetta to it on the `rosetta` abstract socket. Programs linked statically run as they are; those linked dynamically need the x86_64 version of
their libraries, which the distribution provides through multiarch (e.g. `dpkg --add-architecture amd64` on Debian).

Files deleted in the VM are deleted on the Mac too.

## Uninstall

```sh
sudo sh /usr/local/share/macmulator-tools/uninstall.sh
```

or `sudo sh uninstall.sh` from the MacMulator Tools disc. It removes the mount of the shared folders and its
configuration, for QEMU and Apple VMs, Rosetta and its translation cache, the "MacMulator Shared Folders" link in the home folder of the user who ran
`sudo`, and the version file, and puts back the scrolling direction of the desktop. It keeps the packages, which come
from the distribution and other software may use. `install.sh` runs it first, so that installing again, or the tools
of another version, start from a clean state.

## Build

`./build.sh [version] [build number]` puts the disc in `build/out`, as `macmulator-tools-linux.iso` and
`macmulator-tools-linux.iso.zip`. The "Embed MacMulator Tools" build phase of the app runs it
(`scripts/embed_macmulator_tools.sh`) with the version of MacMulator, and builds the disc again when it changes.

## Version

The disc has the version of the MacMulator build that embeds it, e.g. `1.0.0 Beta 29 (484)`, in a `VERSION` file at
its root. `install.sh` copies it to `/usr/local/share/macmulator-tools/VERSION`, where MacMulator reads it through
the QEMU guest agent. Apple VMs have no guest agent: there, `install.sh` adds a systemd socket,
`macmulator-tools-version.socket`, that answers MacMulator with this file on vsock port 19789. `uninstall.sh` removes
both.
