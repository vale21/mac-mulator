#!/bin/sh
#
# MacMulator Tools for Linux.
#
# Installs the SPICE agent (clipboard, display resolution following the window), the SPICE WebDAV daemon
# (folders shared by MacMulator) and the QEMU guest agent, and mounts the shared folders at /mnt/MacMulator:
# with VirtioFS in Apple VMs, with SPICE WebDAV in QEMU VMs with the SPICE display, with 9p and bindfs otherwise.
#
#   sudo sh install.sh               install, or update an existing installation
#   sudo sh install.sh --uninstall   remove the mount and its configuration, keeping the packages
#
# Supports apt (Debian, Ubuntu), dnf (Fedora, RHEL and derivatives), zypper (openSUSE) and pacman (Arch).

set -eu

MOUNT_POINT="/mnt/MacMulator"
# spice-webdavd only listens on IPv4: localhost could resolve to ::1
WEBDAV_URL="http://127.0.0.1:9843/"
MOUNT_UNIT="mnt-MacMulator.mount"
AUTOMOUNT_UNIT="mnt-MacMulator.automount"
CHECK_UNIT="macmulator-webdav-check.service"
CHECK_SCRIPT="/usr/local/libexec/macmulator-webdav-check"
VIRTFS_UNIT="macmulator-9p.service"
VIRTFS_SCRIPT="/usr/local/libexec/macmulator-9p-mount"
VIRTIOFS_UNIT="macmulator-virtiofs.service"
VIRTIOFS_SCRIPT="/usr/local/libexec/macmulator-virtiofs-mount"
# The tag of the VirtioFS device of Apple VMs (VirtualizationFrameworkSupport.SHARED_FOLDERS_TAG)
VIRTIOFS_TAG="MacMulator"
KDE_PLACES=".local/share/user-places.xbel"
XML_BEGIN_MARK="<!-- BEGIN MacMulator Tools -->"
XML_END_MARK="<!-- END MacMulator Tools -->"
UNIT_DIR="/etc/systemd/system"
DAVFS_CONF="/etc/davfs2/davfs2.conf"
DAVFS_SECRETS="/etc/davfs2/secrets"
# Read by MacMulator through the QEMU guest agent
VERSION_FILE="/usr/local/share/macmulator-tools/VERSION"
BEGIN_MARK="# BEGIN MacMulator Tools"
END_MARK="# END MacMulator Tools"

info() {
    printf '%s\n' "$*"
}

fail() {
    printf 'Error: %s\n' "$*" >&2
    exit 1
}

remove_block() {
    if [ -f "$1" ]; then
        sed -i "/^${BEGIN_MARK}\$/,/^${END_MARK}\$/d" "$1"
    fi
}

install_first_available() {
    # Package names differ between distributions: install the first one that exists
    for package in "$@"; do
        if install_package "$package"; then
            return 0
        fi
    done
    info "Warning: none of these packages could be installed: $*"
    return 1
}

install_package() {
    case "$PACKAGE_MANAGER" in
        apt) DEBIAN_FRONTEND=noninteractive apt-get install -y "$1" ;;
        dnf) dnf install -y "$1" ;;
        zypper) zypper --non-interactive install "$1" ;;
        pacman) pacman -S --needed --noconfirm "$1" ;;
    esac
}

detect_package_manager() {
    if command -v apt-get >/dev/null 2>&1; then
        PACKAGE_MANAGER=apt
        apt-get update
    elif command -v dnf >/dev/null 2>&1; then
        PACKAGE_MANAGER=dnf
    elif command -v zypper >/dev/null 2>&1; then
        PACKAGE_MANAGER=zypper
        zypper --non-interactive refresh
    elif command -v pacman >/dev/null 2>&1; then
        PACKAGE_MANAGER=pacman
        pacman -Sy
    else
        fail "no supported package manager found (apt, dnf, zypper or pacman)"
    fi
}

install_packages() {
    info "Installing the SPICE agent, the SPICE WebDAV daemon, the QEMU guest agent and davfs2"
    install_first_available spice-vdagent || true
    install_first_available qemu-guest-agent || true
    # On Arch, spice-webdavd is part of phodav
    install_first_available spice-webdavd phodav || true
    if ! install_package davfs2; then
        if [ "$PACKAGE_MANAGER" = dnf ]; then
            # RHEL and its derivatives ship davfs2 in EPEL
            dnf install -y epel-release && dnf install -y davfs2
        fi
    fi
    command -v mount.davfs >/dev/null 2>&1 || fail "davfs2 could not be installed: the shared folders cannot be mounted"
    # Without the SPICE display, MacMulator shares the folders with 9p: bindfs gives them to the user
    install_first_available bindfs || true
    modprobe 9pnet_virtio >/dev/null 2>&1 || true
    modprobe 9p >/dev/null 2>&1 || true
    if ! grep -qw 9p /proc/filesystems; then
        info "Warning: this kernel has no 9p support: the folders shared with VMs without the SPICE display will not be available"
    fi
    modprobe virtiofs >/dev/null 2>&1 || true
    if ! grep -qw virtiofs /proc/filesystems; then
        info "Warning: this kernel has no VirtioFS support: the folders shared with Apple VMs will not be available"
    fi
}

enable_services() {
    info "Enabling the SPICE services and the QEMU guest agent"
    systemctl enable --now spice-vdagentd.socket >/dev/null 2>&1 || systemctl enable --now spice-vdagentd >/dev/null 2>&1 || true
    # Usually started by udev when the SPICE WebDAV channel shows up
    systemctl enable --now spice-webdavd >/dev/null 2>&1 || systemctl start spice-webdavd >/dev/null 2>&1 || true
    systemctl enable --now qemu-guest-agent >/dev/null 2>&1 || systemctl start qemu-guest-agent >/dev/null 2>&1 || true
}

configure_davfs() {
    info "Configuring davfs2"
    mkdir -p /etc/davfs2
    touch "$DAVFS_CONF" "$DAVFS_SECRETS"
    chmod 600 "$DAVFS_SECRETS"
    remove_block "$DAVFS_CONF"
    remove_block "$DAVFS_SECRETS"
    # The share needs no credentials: without them, davfs2 would ask for a user name at every mount
    cat >>"$DAVFS_SECRETS" <<EOF
$BEGIN_MARK
$WEBDAV_URL "" ""
$END_MARK
EOF
    # Short delays show the folders added or removed in MacMulator, and the files written in the VM, quickly
    cat >>"$DAVFS_CONF" <<EOF
$BEGIN_MARK
[$MOUNT_POINT]
ask_auth 0
use_locks 0
dir_refresh 10
delay_upload 1
$END_MARK
EOF
}

install_mount() {
    owner="${SUDO_USER:-root}"
    owner_uid="$(id -u "$owner")"
    owner_gid="$(id -g "$owner")"

    info "Mounting the shared folders at $MOUNT_POINT for $owner"
    # davfs2 mounts an empty, offline folder when the server does not answer, and spice-webdavd accepts
    # connections even when no MacMulator viewer is connected: only mount after a real answer to an HTTP request
    mkdir -p "$(dirname "$CHECK_SCRIPT")"
    cat >"$CHECK_SCRIPT" <<'EOF'
#!/bin/bash
# Succeeds when the SPICE WebDAV server answers, that is while the VM runs in a MacMulator window
exec 3<>/dev/tcp/127.0.0.1/9843 || exit 1
printf 'OPTIONS / HTTP/1.0\r\n\r\n' >&3
timeout 3 head -c 4 <&3 | grep -q '^HTTP'
EOF
    chmod 755 "$CHECK_SCRIPT"
    cat >"$UNIT_DIR/$CHECK_UNIT" <<EOF
[Unit]
Description=Check that MacMulator shares folders with this VM

[Service]
Type=oneshot
ExecStart=$CHECK_SCRIPT
EOF
    # Mounted on first access, not at boot: spice-webdavd only answers while the MacMulator viewer is connected
    cat >"$UNIT_DIR/$MOUNT_UNIT" <<EOF
[Unit]
Description=Folders shared by MacMulator
Requires=$CHECK_UNIT
After=$CHECK_UNIT

[Mount]
What=$WEBDAV_URL
Where=$MOUNT_POINT
Type=davfs
Options=uid=$owner_uid,gid=$owner_gid,file_mode=0644,dir_mode=0755
TimeoutSec=15
EOF
    cat >"$UNIT_DIR/$AUTOMOUNT_UNIT" <<EOF
[Unit]
Description=Automount of the folders shared by MacMulator

[Automount]
Where=$MOUNT_POINT
TimeoutIdleSec=60

[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload
    # An existing installation may have the share mounted with the previous settings
    systemctl stop "$MOUNT_UNIT" >/dev/null 2>&1 || true
    systemctl enable --now "$AUTOMOUNT_UNIT"

    install_virtfs_mount "$owner_uid" "$owner_gid"
    install_virtiofs_mount

    if [ "$owner" != root ]; then
        add_file_manager_bookmarks "$owner"
    fi
}

install_virtiofs_mount() {
    # Apple VMs share every folder through one VirtioFS device, whose folders MacMulator changes while the VM runs.
    # VirtioFS shows the files as owned by whoever looks at them: no bindfs needed
    cat >"$VIRTIOFS_SCRIPT" <<EOF
#!/bin/sh
# Mounts the folders that MacMulator shares with VirtioFS, which it does in Apple VMs
TAG="$VIRTIOFS_TAG"
MOUNT_POINT="$MOUNT_POINT"
EOF
    cat >>"$VIRTIOFS_SCRIPT" <<'EOF'

modprobe virtiofs >/dev/null 2>&1 || true
if [ -d /sys/fs/virtiofs ]; then
    grep -qsx "$TAG" /sys/fs/virtiofs/*/tag || exit 0
else
    # Kernels older than 6.9 don't list the tags: a test mount tells whether the device is there
    mkdir -p /run/macmulator-virtiofs
    mount -t virtiofs "$TAG" /run/macmulator-virtiofs 2>/dev/null || exit 0
    umount /run/macmulator-virtiofs
fi
if mountpoint -q "$MOUNT_POINT" && [ "$(stat -f -c %T "$MOUNT_POINT")" = virtiofs ]; then
    exit 0
fi

# The folders come with VirtioFS in this VM: the WebDAV automount would hide them
systemctl stop mnt-MacMulator.automount mnt-MacMulator.mount >/dev/null 2>&1 || true
mkdir -p "$MOUNT_POINT"
mount -t virtiofs "$TAG" "$MOUNT_POINT"
EOF
    chmod 755 "$VIRTIOFS_SCRIPT"
    cat >"$UNIT_DIR/$VIRTIOFS_UNIT" <<EOF
[Unit]
Description=Folders shared by MacMulator with VirtioFS
After=local-fs.target $AUTOMOUNT_UNIT

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=$VIRTIOFS_SCRIPT

[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload
    systemctl enable "$VIRTIOFS_UNIT" >/dev/null 2>&1
    systemctl restart "$VIRTIOFS_UNIT" || true
}

install_virtfs_mount() {
    # 9p shows the files as owned by the Mac user: bindfs maps them to the user who ran the installer
    cat >"$VIRTFS_SCRIPT" <<EOF
#!/bin/sh
# Mounts the folders that MacMulator shares with 9p, which it does when the VM runs without the SPICE display
OWNER_UID=$1
OWNER_GID=$2
MOUNT_POINT="$MOUNT_POINT"
STAGING=/run/macmulator-9p
EOF
    cat >>"$VIRTFS_SCRIPT" <<'EOF'

tags=""
for file in /sys/bus/virtio/drivers/9pnet_virtio/virtio*/mount_tag; do
    [ -r "$file" ] || continue
    tag="$(tr -d '\000' <"$file")"
    case "$tag" in
        mm.*) tags="$tags $tag" ;;
    esac
done
[ -n "$tags" ] || exit 0

# The folders come with 9p and not with SPICE in this boot: the WebDAV automount would hide them
systemctl stop mnt-MacMulator.automount mnt-MacMulator.mount >/dev/null 2>&1 || true
for tag in $tags; do
    name="${tag#mm.}"
    mountpoint -q "$MOUNT_POINT/$name" && continue
    mkdir -p "$STAGING/$name" "$MOUNT_POINT/$name"
    mountpoint -q "$STAGING/$name" || mount -t 9p -o trans=virtio,version=9p2000.L,msize=524288 "$tag" "$STAGING/$name" || continue
    mac_uid="$(stat -c %u "$STAGING/$name")"
    mac_gid="$(stat -c %g "$STAGING/$name")"
    bindfs --map="$mac_uid/$OWNER_UID:@$mac_gid/@$OWNER_GID" -o allow_other "$STAGING/$name" "$MOUNT_POINT/$name"
done
EOF
    chmod 755 "$VIRTFS_SCRIPT"
    cat >"$UNIT_DIR/$VIRTFS_UNIT" <<EOF
[Unit]
Description=Folders shared by MacMulator with 9p
After=local-fs.target $AUTOMOUNT_UNIT

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=$VIRTFS_SCRIPT

[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload
    systemctl enable "$VIRTFS_UNIT" >/dev/null 2>&1
    systemctl restart "$VIRTFS_UNIT" || true
}

unmount_virtfs() {
    if mountpoint -q "$MOUNT_POINT" && [ "$(stat -f -c %T "$MOUNT_POINT")" = virtiofs ]; then
        umount "$MOUNT_POINT" || true
    fi
    for directory in "$MOUNT_POINT"/* /run/macmulator-9p/*; do
        if mountpoint -q "$directory" 2>/dev/null; then
            umount "$directory" || true
        fi
    done
}

add_file_manager_bookmarks() {
    home="$(getent passwd "$1" | cut -d: -f6)"
    [ -n "$home" ] || return 0
    # GNOME Files, Nemo, Caja, Thunar and PCManFM list the GTK bookmarks in their sidebar
    bookmarks="$home/.config/gtk-3.0/bookmarks"
    if ! grep -qs "^file://$MOUNT_POINT " "$bookmarks"; then
        mkdir -p "$(dirname "$bookmarks")"
        printf 'file://%s MacMulator\n' "$MOUNT_POINT" >>"$bookmarks"
        chown -R "$1": "$home/.config/gtk-3.0"
    fi
    # Dolphin lists its own places. Only added to an existing file: Dolphin fills a missing one with its defaults
    places="$home/$KDE_PLACES"
    if [ -f "$places" ] && ! grep -qs "$XML_BEGIN_MARK" "$places"; then
        sed -i "s|</xbel>|$XML_BEGIN_MARK\n <bookmark href=\"file://$MOUNT_POINT\"><title>MacMulator</title><info><metadata owner=\"http://freedesktop.org\"><bookmark:icon name=\"folder-remote\"/></metadata></info></bookmark>\n$XML_END_MARK\n</xbel>|" "$places"
    fi
}

remove_file_manager_bookmarks() {
    home="$(getent passwd "$1" | cut -d: -f6)"
    [ -n "$home" ] || return 0
    if [ -f "$home/.config/gtk-3.0/bookmarks" ]; then
        sed -i "\|^file://$MOUNT_POINT MacMulator\$|d" "$home/.config/gtk-3.0/bookmarks"
    fi
    if [ -f "$home/$KDE_PLACES" ]; then
        sed -i "/^${XML_BEGIN_MARK}\$/,/^${XML_END_MARK}\$/d" "$home/$KDE_PLACES"
    fi
}

install_version() {
    # build.sh puts the version of MacMulator that built the disc next to this script. Linux shows the names of the
    # disc in lower case when it ignores its Joliet names
    source_file="$(dirname "$0")/VERSION"
    [ -f "$source_file" ] || source_file="$(dirname "$0")/version"
    [ -f "$source_file" ] || return 0
    mkdir -p "$(dirname "$VERSION_FILE")"
    cp "$source_file" "$VERSION_FILE"
    chmod 644 "$VERSION_FILE"
    info "MacMulator Tools $(cat "$VERSION_FILE")"
}

uninstall() {
    info "Removing the MacMulator shared folders mount"
    systemctl disable --now "$AUTOMOUNT_UNIT" "$VIRTFS_UNIT" "$VIRTIOFS_UNIT" >/dev/null 2>&1 || true
    systemctl stop "$MOUNT_UNIT" >/dev/null 2>&1 || true
    unmount_virtfs
    rm -f "$UNIT_DIR/$AUTOMOUNT_UNIT" "$UNIT_DIR/$MOUNT_UNIT" "$UNIT_DIR/$CHECK_UNIT" "$CHECK_SCRIPT" "$UNIT_DIR/$VIRTFS_UNIT" "$VIRTFS_SCRIPT" "$UNIT_DIR/$VIRTIOFS_UNIT" "$VIRTIOFS_SCRIPT"
    rm -rf "$(dirname "$VERSION_FILE")"
    systemctl daemon-reload
    remove_block "$DAVFS_CONF"
    remove_block "$DAVFS_SECRETS"
    if [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != root ]; then
        remove_file_manager_bookmarks "$SUDO_USER"
    fi
    info "Done. The SPICE packages and davfs2 are still installed."
}

[ "$(id -u)" -eq 0 ] || fail "run it as root: sudo sh $0"
command -v systemctl >/dev/null 2>&1 || fail "systemd is required"

if [ "${1:-}" = "--uninstall" ]; then
    uninstall
    exit 0
fi

detect_package_manager
install_packages
enable_services
configure_davfs
install_mount
install_version

if ls "$MOUNT_POINT" >/dev/null 2>&1; then
    info "Done. The folders shared by MacMulator are in $MOUNT_POINT."
else
    info "Done. The folders shared by MacMulator will be in $MOUNT_POINT while the VM runs in a MacMulator window."
fi
