#!/bin/sh
#
# MacMulator Tools for Linux.
#
# Installs the SPICE agent (clipboard, display resolution following the window), the SPICE WebDAV daemon
# (folders shared by MacMulator) and the QEMU guest agent, and mounts the shared folders at /mnt/MacMulator.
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
UNIT_DIR="/etc/systemd/system"
DAVFS_CONF="/etc/davfs2/davfs2.conf"
DAVFS_SECRETS="/etc/davfs2/secrets"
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

    if [ "$owner" != root ]; then
        add_file_manager_bookmark "$owner"
    fi
}

add_file_manager_bookmark() {
    home="$(getent passwd "$1" | cut -d: -f6)"
    [ -n "$home" ] || return 0
    bookmarks="$home/.config/gtk-3.0/bookmarks"
    if ! grep -qs "^file://$MOUNT_POINT " "$bookmarks"; then
        mkdir -p "$(dirname "$bookmarks")"
        printf 'file://%s MacMulator\n' "$MOUNT_POINT" >>"$bookmarks"
        chown -R "$1": "$home/.config/gtk-3.0"
    fi
}

uninstall() {
    info "Removing the MacMulator shared folders mount"
    systemctl disable --now "$AUTOMOUNT_UNIT" >/dev/null 2>&1 || true
    systemctl stop "$MOUNT_UNIT" >/dev/null 2>&1 || true
    rm -f "$UNIT_DIR/$AUTOMOUNT_UNIT" "$UNIT_DIR/$MOUNT_UNIT" "$UNIT_DIR/$CHECK_UNIT" "$CHECK_SCRIPT"
    systemctl daemon-reload
    remove_block "$DAVFS_CONF"
    remove_block "$DAVFS_SECRETS"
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

if ls "$MOUNT_POINT" >/dev/null 2>&1; then
    info "Done. The folders shared by MacMulator are in $MOUNT_POINT."
else
    info "Done. The folders shared by MacMulator will be in $MOUNT_POINT while the VM runs in a MacMulator window."
fi
