#!/bin/sh
#
# Uninstalls MacMulator Tools for Linux: removes the mount of the folders shared by MacMulator and its configuration,
# Rosetta for the x86_64 programs and its translation cache, the link in the home folder and the version file, and puts
# back the scrolling direction of the desktop. Keeps the packages install.sh installed, which come from the distribution.
#
#   sudo sh uninstall.sh
#
# It is on the MacMulator Tools disc, and install.sh copies it to /usr/local/share/macmulator-tools/uninstall.sh. It
# removes the installations of both QEMU and Apple VMs: install.sh runs it first, to start from a clean state.

set -eu

MOUNT_POINT="/mnt/MacMulator"
MOUNT_UNIT="mnt-MacMulator.mount"
AUTOMOUNT_UNIT="mnt-MacMulator.automount"
CHECK_UNIT="macmulator-webdav-check.service"
CHECK_SCRIPT="/usr/local/libexec/macmulator-webdav-check"
VIRTFS_UNIT="macmulator-9p.service"
VIRTFS_SCRIPT="/usr/local/libexec/macmulator-9p-mount"
VIRTFS_STAGING="/run/macmulator-9p"
VIRTIOFS_MOUNT_UNIT="run-macmulator.mount"
VERSION_SOCKET_UNIT="macmulator-tools-version.socket"
VERSION_SERVICE_UNIT="macmulator-tools-version@.service"
SENSORS_SOCKET_UNIT="macmulator-sensors.socket"
SENSORS_SERVICE_UNIT="macmulator-sensors@.service"
SENSORS_SCRIPT="/usr/local/libexec/macmulator-sensors"
SENSORS_FILE="/run/macmulator-host-sensors"
SENSORS_CLI="/usr/local/bin/macmulator-sensors"
SENSORS_PORT_SERVICE_UNIT="macmulator-sensors-port.service"
SENSORS_PORT_SCRIPT="/usr/local/libexec/macmulator-sensors-port"
POWER_MODULE="macmulator_power"
POWER_DKMS_NAME="macmulator-power"
POWER_DKMS_VERSION="1.0"
POWER_SOURCES="/usr/src/macmulator-power-1.0"
POWER_MODULES_LOAD="/etc/modules-load.d/macmulator-power.conf"
ROSETTA_UNIT="macmulator-rosetta.service"
ROSETTA_SCRIPT="/usr/local/libexec/macmulator-rosetta"
ROSETTAD_UNIT="macmulator-rosettad.service"
ROSETTAD_CACHE="/var/cache/macmulator-rosettad"
# Written by earlier versions in Apple VMs
OLD_VIRTIOFS_UNIT="macmulator-virtiofs.service"
OLD_VIRTIOFS_SCRIPT="/usr/local/libexec/macmulator-virtiofs-mount"
HOME_LINK_NAME="MacMulator Shared Folders"
# File manager bookmarks added by earlier versions
KDE_PLACES=".local/share/user-places.xbel"
XML_BEGIN_MARK="<!-- BEGIN MacMulator Tools -->"
XML_END_MARK="<!-- END MacMulator Tools -->"
UNIT_DIR="/etc/systemd/system"
DAVFS_CONF="/etc/davfs2/davfs2.conf"
DAVFS_SECRETS="/etc/davfs2/secrets"
TOOLS_DIR="/usr/local/share/macmulator-tools"
BEGIN_MARK="# BEGIN MacMulator Tools"
END_MARK="# END MacMulator Tools"

fail() {
    printf 'Error: %s\n' "$*" >&2
    exit 1
}

remove_block() {
    if [ -f "$1" ]; then
        sed -i "/^${BEGIN_MARK}\$/,/^${END_MARK}\$/d" "$1"
    fi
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
    systemctl disable --now "$VERSION_SOCKET_UNIT" >/dev/null 2>&1 || true
    rm -f "$UNIT_DIR/$VERSION_SOCKET_UNIT" "$UNIT_DIR/$VERSION_SERVICE_UNIT"
    systemctl disable "$OLD_VIRTIOFS_UNIT" >/dev/null 2>&1 || true
    rm -f "$UNIT_DIR/$OLD_VIRTIOFS_UNIT" "$OLD_VIRTIOFS_SCRIPT"
    if mountpoint -q "$MOUNT_POINT" && [ "$(stat -f -c %T "$MOUNT_POINT")" = virtiofs ]; then
        umount "$MOUNT_POINT" || true
    fi
}

remove_sensors() {
    systemctl disable --now "$SENSORS_SOCKET_UNIT" >/dev/null 2>&1 || true
    # The connection that MacMulator keeps open runs an instance of the service
    systemctl stop "macmulator-sensors@*.service" >/dev/null 2>&1 || true
    # Qemu VMs: the service that reads the virtio serial port
    systemctl disable --now "$SENSORS_PORT_SERVICE_UNIT" >/dev/null 2>&1 || true
    rm -f "$UNIT_DIR/$SENSORS_PORT_SERVICE_UNIT" "$SENSORS_PORT_SCRIPT"
    rm -f "$UNIT_DIR/$SENSORS_SOCKET_UNIT" "$UNIT_DIR/$SENSORS_SERVICE_UNIT" "$SENSORS_SCRIPT" "$SENSORS_CLI" "$SENSORS_FILE"
    # The virtual battery: its module, its DKMS build and the sources DKMS has
    rm -f "$POWER_MODULES_LOAD"
    modprobe -r "$POWER_MODULE" >/dev/null 2>&1 || true
    if command -v dkms >/dev/null 2>&1; then
        dkms remove -m "$POWER_DKMS_NAME" -v "$POWER_DKMS_VERSION" --all >/dev/null 2>&1 || true
    fi
    rm -rf "$POWER_SOURCES"
}

remove_rosetta() {
    # Stopping the units unregisters Rosetta and unmounts its device
    systemctl disable --now "$ROSETTAD_UNIT" "$ROSETTA_UNIT" >/dev/null 2>&1 || true
    rm -f "$UNIT_DIR/$ROSETTAD_UNIT" "$UNIT_DIR/$ROSETTA_UNIT" "$ROSETTA_SCRIPT"
    rm -rf "$ROSETTAD_CACHE"
}

remove_qemu_vm_mount() {
    systemctl disable --now "$AUTOMOUNT_UNIT" "$VIRTFS_UNIT" >/dev/null 2>&1 || true
    if [ -f "$UNIT_DIR/$MOUNT_UNIT" ] && ! is_apple_vm_mount_unit; then
        systemctl stop "$MOUNT_UNIT" >/dev/null 2>&1 || true
        rm -f "$UNIT_DIR/$MOUNT_UNIT"
    fi
    for directory in "$MOUNT_POINT"/* "$VIRTFS_STAGING"/*; do
        if mountpoint -q "$directory" 2>/dev/null; then
            umount "$directory" || true
        fi
    done
    rm -f "$UNIT_DIR/$AUTOMOUNT_UNIT" "$UNIT_DIR/$CHECK_UNIT" "$CHECK_SCRIPT" "$UNIT_DIR/$VIRTFS_UNIT" "$VIRTFS_SCRIPT"
    remove_block "$DAVFS_CONF"
    remove_block "$DAVFS_SECRETS"
}

remove_home_link() {
    home="$(getent passwd "$1" | cut -d: -f6)"
    [ -n "$home" ] || return 0
    if [ "$(readlink "$home/$HOME_LINK_NAME" 2>/dev/null)" = "$MOUNT_POINT" ]; then
        rm -f "$home/$HOME_LINK_NAME"
    fi
    if [ -f "$home/.config/gtk-3.0/bookmarks" ]; then
        sed -i "\\|^file://$MOUNT_POINT\\( .*\\)\\?\$|d" "$home/.config/gtk-3.0/bookmarks"
    fi
    if [ -f "$home/$KDE_PLACES" ]; then
        sed -i "/^${XML_BEGIN_MARK}\$/,/^${XML_END_MARK}\$/d" "$home/$KDE_PLACES"
    fi
}

reset_mouse_scrolling() {
    uid="$(id -u "$1")"
    home="$(getent passwd "$1" | cut -d: -f6)"
    if command -v gsettings >/dev/null 2>&1; then
        for schema in org.gnome.desktop.peripherals.mouse org.cinnamon.desktop.peripherals.mouse; do
            gsettings list-keys "$schema" 2>/dev/null | grep -qx natural-scroll || continue
            # Applied at once when the user is logged in, at the next login otherwise
            if [ -S "/run/user/$uid/bus" ]; then
                runuser -u "$1" -- env DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$uid/bus" gsettings reset "$schema" natural-scroll >/dev/null 2>&1 || true
            elif command -v dbus-run-session >/dev/null 2>&1; then
                runuser -u "$1" -- dbus-run-session gsettings reset "$schema" natural-scroll >/dev/null 2>&1 || true
            fi
        done
    fi
    kwriteconfig="$(command -v kwriteconfig6 || command -v kwriteconfig5)" || return 0
    runuser -u "$1" -- env HOME="$home" "$kwriteconfig" --file kcminputrc --group Mouse --key XLbInptNaturalScroll --delete >/dev/null 2>&1 || true
    for event in /sys/class/input/event*; do
        [ -r "$event/device/name" ] || continue
        udevadm info -q property -n "/dev/input/${event##*/}" 2>/dev/null | grep -qE '^ID_INPUT_(MOUSE|TABLET)=1$' || continue
        name="$(cat "$event/device/name")"
        vendor="$(printf '%d' "0x$(cat "$event/device/id/vendor")")"
        product="$(printf '%d' "0x$(cat "$event/device/id/product")")"
        runuser -u "$1" -- env HOME="$home" "$kwriteconfig" --file kcminputrc --group Libinput --group "$vendor" --group "$product" --group "$name" --key NaturalScroll --delete >/dev/null 2>&1 || true
        if [ -S "/run/user/$uid/bus" ]; then
            runuser -u "$1" -- env DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$uid/bus" busctl --user set-property org.kde.KWin "/org/kde/KWin/InputDevice/${event##*/}" org.kde.KWin.InputDevice naturalScroll b false >/dev/null 2>&1 || true
        fi
    done
}

[ "$(id -u)" -eq 0 ] || fail "run it as root: sudo sh $0"
command -v systemctl >/dev/null 2>&1 || fail "systemd is required"

remove_apple_vm_mount
remove_sensors
remove_rosetta
remove_qemu_vm_mount
systemctl daemon-reload
# This script may be the copy in it: sh keeps reading it after its removal
rm -rf "$TOOLS_DIR"
if [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != root ]; then
    remove_home_link "$SUDO_USER"
    reset_mouse_scrolling "$SUDO_USER"
fi
printf '%s\n' "MacMulator Tools have been uninstalled. The packages they installed are kept."
