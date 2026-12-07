#!/bin/sh
#
# MacMulator Tools for Linux.
#
# In QEMU VMs, installs the SPICE agent (clipboard, display resolution following the window), the SPICE WebDAV daemon
# (folders shared by MacMulator) and the QEMU guest agent, and mounts the shared folders at /mnt/MacMulator: with SPICE
# WebDAV when the VM has the SPICE display, with 9p and bindfs otherwise.
# In Apple VMs, installs the SPICE agent (clipboard) and mounts the shared folders at /mnt/MacMulator with VirtioFS.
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
# Written by earlier versions in Apple VMs
OLD_VIRTIOFS_UNIT="macmulator-virtiofs.service"
OLD_VIRTIOFS_SCRIPT="/usr/local/libexec/macmulator-virtiofs-mount"
# The tag of the VirtioFS device of Apple VMs (VirtualizationFrameworkSupport.SHARED_FOLDERS_TAG)
VIRTIOFS_TAG="MacMulator"
VIRTIOFS_MOUNT_POINT="/run/macmulator"
VIRTIOFS_MOUNT_UNIT="run-macmulator.mount"
HOME_LINK_NAME="MacMulator Shared Folders"
# File manager bookmarks added by earlier versions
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

install_qemu_vm_packages() {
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
}

install_apple_vm_packages() {
    info "Installing the SPICE agent and bindfs"
    # Apple VMs have a SPICE agent channel for the clipboard, and nothing else of SPICE or QEMU
    install_first_available spice-vdagent || true
    install_first_available bindfs || true
    command -v bindfs >/dev/null 2>&1 || fail "bindfs could not be installed: the shared folders cannot be mounted"
}

enable_service() {
    # The SPICE channels are only there with the SPICE display: some distributions bind the services to them, and
    # systemd would wait for a missing one in vain. Enabled, they start when the channel shows up
    systemctl enable "$1" >/dev/null 2>&1 || true
    if [ -e "$2" ]; then
        systemctl start --no-block "$1" >/dev/null 2>&1 || true
    fi
}

enable_spice_agent() {
    if systemctl cat spice-vdagentd.socket >/dev/null 2>&1; then
        enable_service spice-vdagentd.socket /dev/virtio-ports/com.redhat.spice.0
    else
        enable_service spice-vdagentd /dev/virtio-ports/com.redhat.spice.0
    fi
}

enable_qemu_vm_services() {
    info "Enabling the SPICE services and the QEMU guest agent"
    enable_spice_agent
    enable_service spice-webdavd /dev/virtio-ports/org.spice-space.webdav.0
    enable_service qemu-guest-agent /dev/virtio-ports/org.qemu.guest_agent.0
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

install_qemu_vm_mount() {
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

is_apple_vm() {
    # MacMulator gives Apple VMs a VirtioFS device for the shared folders, and never gives one to QEMU VMs
    modprobe virtiofs >/dev/null 2>&1 || true
    if [ -d /sys/fs/virtiofs ]; then
        grep -qsx "$VIRTIOFS_TAG" /sys/fs/virtiofs/*/tag
        return
    fi
    # Kernels older than 6.9 don't list the tags: a test mount tells whether the device is there
    if mountpoint -q "$VIRTIOFS_MOUNT_POINT"; then
        return 0
    fi
    mkdir -p /run/macmulator-virtiofs
    mount -t virtiofs "$VIRTIOFS_TAG" /run/macmulator-virtiofs 2>/dev/null || return 1
    umount /run/macmulator-virtiofs
}

install_apple_vm_mount() {
    owner="${SUDO_USER:-root}"

    info "Mounting the shared folders at $MOUNT_POINT for $owner"
    # MacMulator changes the folders of the device while the VM runs, so it is mounted at boot and stays mounted
    cat >"$UNIT_DIR/$VIRTIOFS_MOUNT_UNIT" <<EOF
[Unit]
Description=VirtioFS device of the folders shared by MacMulator

[Mount]
What=$VIRTIOFS_TAG
Where=$VIRTIOFS_MOUNT_POINT
Type=virtiofs
EOF
    # The root of the device refuses to list its extended attributes, which GNOME Files reports as an error: bindfs
    # hides them. bindfs runs as root, so it also gives the files to the user, who could not write them otherwise
    cat >"$UNIT_DIR/$MOUNT_UNIT" <<EOF
[Unit]
Description=Folders shared by MacMulator
Requires=$VIRTIOFS_MOUNT_UNIT
After=$VIRTIOFS_MOUNT_UNIT

[Mount]
What=$VIRTIOFS_MOUNT_POINT
Where=$MOUNT_POINT
Type=fuse.bindfs
Options=xattr-none,force-user=$(id -u "$owner"),force-group=$(id -g "$owner"),allow_other

[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload
    systemctl enable "$MOUNT_UNIT" >/dev/null 2>&1
    systemctl restart "$MOUNT_UNIT"
}

remove_old_virtiofs_service() {
    systemctl disable "$OLD_VIRTIOFS_UNIT" >/dev/null 2>&1 || true
    rm -f "$UNIT_DIR/$OLD_VIRTIOFS_UNIT" "$OLD_VIRTIOFS_SCRIPT"
}

is_apple_vm_mount_unit() {
    grep -qsE "^Type=(virtiofs|fuse\.bindfs)$" "$UNIT_DIR/$MOUNT_UNIT"
}

remove_apple_vm_mount() {
    if is_apple_vm_mount_unit; then
        systemctl disable --now "$MOUNT_UNIT" >/dev/null 2>&1 || true
        rm -f "$UNIT_DIR/$MOUNT_UNIT"
    fi
    systemctl stop "$VIRTIOFS_MOUNT_UNIT" >/dev/null 2>&1 || true
    rm -f "$UNIT_DIR/$VIRTIOFS_MOUNT_UNIT"
    remove_old_virtiofs_service
    if mountpoint -q "$MOUNT_POINT" && [ "$(stat -f -c %T "$MOUNT_POINT")" = virtiofs ]; then
        umount "$MOUNT_POINT" || true
    fi
    systemctl daemon-reload
}

remove_qemu_vm_mount() {
    systemctl disable --now "$AUTOMOUNT_UNIT" "$VIRTFS_UNIT" >/dev/null 2>&1 || true
    if ! is_apple_vm_mount_unit; then
        systemctl stop "$MOUNT_UNIT" >/dev/null 2>&1 || true
        rm -f "$UNIT_DIR/$MOUNT_UNIT"
    fi
    unmount_virtfs
    rm -f "$UNIT_DIR/$AUTOMOUNT_UNIT" "$UNIT_DIR/$CHECK_UNIT" "$CHECK_SCRIPT" "$UNIT_DIR/$VIRTFS_UNIT" "$VIRTFS_SCRIPT"
    systemctl daemon-reload
    remove_block "$DAVFS_CONF"
    remove_block "$DAVFS_SECRETS"
}

unmount_virtfs() {
    for directory in "$MOUNT_POINT"/* /run/macmulator-9p/*; do
        if mountpoint -q "$directory" 2>/dev/null; then
            umount "$directory" || true
        fi
    done
}

add_home_link() {
    home="$(getent passwd "$1" | cut -d: -f6)"
    [ -n "$home" ] && [ -d "$home" ] || return 0
    remove_old_file_manager_bookmarks "$home"
    link="$home/$HOME_LINK_NAME"
    # Never replaces something of the user with the same name
    if [ -L "$link" ] || [ ! -e "$link" ]; then
        ln -sfn "$MOUNT_POINT" "$link"
        chown -h "$1": "$link"
        HOME_LINK="$link"
    else
        info "Warning: $link already exists: the shared folders are only in $MOUNT_POINT"
    fi
}

remove_home_link() {
    home="$(getent passwd "$1" | cut -d: -f6)"
    [ -n "$home" ] || return 0
    remove_old_file_manager_bookmarks "$home"
    if [ "$(readlink "$home/$HOME_LINK_NAME" 2>/dev/null)" = "$MOUNT_POINT" ]; then
        rm -f "$home/$HOME_LINK_NAME"
    fi
}

user_gsettings() {
    user="$1"
    uid="$(id -u "$user")"
    shift
    # Applied at once when the user is logged in, at the next login otherwise
    if [ -S "/run/user/$uid/bus" ]; then
        runuser -u "$user" -- env DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$uid/bus" gsettings "$@" >/dev/null 2>&1 || true
    elif command -v dbus-run-session >/dev/null 2>&1; then
        runuser -u "$user" -- dbus-run-session gsettings "$@" >/dev/null 2>&1 || true
    fi
}

set_mouse_scrolling() {
    # $2 is "true" for the natural scrolling of the Mac, "reset" for the default of the desktop
    set_kde_mouse_scrolling "$1" "$2"
    command -v gsettings >/dev/null 2>&1 || return 0
    for schema in org.gnome.desktop.peripherals.mouse org.cinnamon.desktop.peripherals.mouse; do
        gsettings list-keys "$schema" 2>/dev/null | grep -qx natural-scroll || continue
        if [ "$2" = reset ]; then
            user_gsettings "$1" reset "$schema" natural-scroll
        else
            user_gsettings "$1" set "$schema" natural-scroll "$2"
        fi
    done
}

set_kde_mouse_scrolling() {
    kwriteconfig="$(command -v kwriteconfig6 || command -v kwriteconfig5)" || return 0
    uid="$(id -u "$1")"
    home="$(getent passwd "$1" | cut -d: -f6)"
    # Plasma 5 on X11 has one setting for all the mice
    if [ "$2" = reset ]; then
        runuser -u "$1" -- env HOME="$home" "$kwriteconfig" --file kcminputrc --group Mouse --key XLbInptNaturalScroll --delete >/dev/null 2>&1 || true
    else
        runuser -u "$1" -- env HOME="$home" "$kwriteconfig" --file kcminputrc --group Mouse --key XLbInptNaturalScroll "$2" >/dev/null 2>&1 || true
    fi
    # On Wayland, KWin keeps it per device, by decimal vendor and product ids and name: set for the pointing devices of the VM
    for event in /sys/class/input/event*; do
        [ -r "$event/device/name" ] || continue
        udevadm info -q property -n "/dev/input/${event##*/}" 2>/dev/null | grep -qE '^ID_INPUT_(MOUSE|TABLET)=1$' || continue
        name="$(cat "$event/device/name")"
        vendor="$(printf '%d' "0x$(cat "$event/device/id/vendor")")"
        product="$(printf '%d' "0x$(cat "$event/device/id/product")")"
        if [ "$2" = reset ]; then
            runuser -u "$1" -- env HOME="$home" "$kwriteconfig" --file kcminputrc --group Libinput --group "$vendor" --group "$product" --group "$name" --key NaturalScroll --delete >/dev/null 2>&1 || true
            value=false
        else
            runuser -u "$1" -- env HOME="$home" "$kwriteconfig" --file kcminputrc --group Libinput --group "$vendor" --group "$product" --group "$name" --key NaturalScroll "$2" >/dev/null 2>&1 || true
            value="$2"
        fi
        # Applied at once when the user is logged in to Plasma on Wayland, at the next login otherwise
        if [ -S "/run/user/$uid/bus" ]; then
            runuser -u "$1" -- env DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$uid/bus" busctl --user set-property org.kde.KWin "/org/kde/KWin/InputDevice/${event##*/}" org.kde.KWin.InputDevice naturalScroll b "$value" >/dev/null 2>&1 || true
        fi
    done
}

remove_old_file_manager_bookmarks() {
    home="$1"
    if [ -f "$home/.config/gtk-3.0/bookmarks" ]; then
        sed -i "\\|^file://$MOUNT_POINT\\( .*\\)\\?\$|d" "$home/.config/gtk-3.0/bookmarks"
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
    remove_apple_vm_mount
    remove_qemu_vm_mount
    rm -rf "$(dirname "$VERSION_FILE")"
    if [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != root ]; then
        remove_home_link "$SUDO_USER"
        set_mouse_scrolling "$SUDO_USER" reset
    fi
    info "Done. The installed packages are kept."
}

[ "$(id -u)" -eq 0 ] || fail "run it as root: sudo sh $0"
command -v systemctl >/dev/null 2>&1 || fail "systemd is required"

if [ "${1:-}" = "--uninstall" ]; then
    uninstall
    exit 0
fi

detect_package_manager
if is_apple_vm; then
    # Left by earlier versions of the tools, or by the tools of a QEMU VM before a conversion
    remove_qemu_vm_mount
    # An earlier installation may be mounted with other settings
    remove_apple_vm_mount
    install_apple_vm_packages
    info "Enabling the SPICE agent"
    enable_spice_agent
    install_apple_vm_mount
else
    remove_apple_vm_mount
    install_qemu_vm_packages
    enable_qemu_vm_services
    configure_davfs
    install_qemu_vm_mount
fi
HOME_LINK=""
if [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != root ]; then
    add_home_link "$SUDO_USER"
    # The mouse wheel scrolls as on the Mac, where natural scrolling is the default
    info "Turning on natural scrolling for the mouse, as on the Mac"
    set_mouse_scrolling "$SUDO_USER" true
fi
install_version

if ls "$MOUNT_POINT" >/dev/null 2>&1; then
    info "Done. The folders shared by MacMulator are in $MOUNT_POINT."
else
    info "Done. The folders shared by MacMulator will be in $MOUNT_POINT while the VM runs in a MacMulator window."
fi
if [ -n "$HOME_LINK" ]; then
    info "A link to them was created in the home folder: $HOME_LINK"
fi
