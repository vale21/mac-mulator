#!/bin/sh
#
# MacMulator Tools for Linux.
#
# In QEMU VMs, installs the SPICE agent (clipboard, display resolution following the window), the SPICE WebDAV daemon
# (folders shared by MacMulator) and the QEMU guest agent, and mounts the shared folders at /mnt/MacMulator: with SPICE
# WebDAV when the VM has the SPICE display, with 9p and bindfs otherwise.
# In Apple VMs, installs the SPICE agent (clipboard) and mounts the shared folders at /mnt/MacMulator with VirtioFS. On
# ARM, it also runs the x86_64 programs with Rosetta, when "Support x86_64 binaries" is on for the VM in MacMulator.
#
#   sudo sh install.sh   install, or update an existing installation
#
# It first runs uninstall.sh, next to it, to remove an earlier installation, and copies it to
# /usr/local/share/macmulator-tools/uninstall.sh, to uninstall without the disc.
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
# The tag of the VirtioFS device of Apple VMs (VirtualizationFrameworkSupport.SHARED_FOLDERS_TAG)
VIRTIOFS_TAG="MacMulator"
VIRTIOFS_MOUNT_POINT="/run/macmulator"
VIRTIOFS_MOUNT_UNIT="run-macmulator.mount"
# Apple VMs have no guest agent: MacMulator reads the version on this vsock port (MACMULATOR_TOOLS_VSOCK_PORT, "MM")
VERSION_SOCKET_UNIT="macmulator-tools-version.socket"
VERSION_SERVICE_UNIT="macmulator-tools-version@.service"
VERSION_VSOCK_PORT=19789
# MacMulator sends the sensors of the Mac on this vsock port (MACMULATOR_SENSORS_VSOCK_PORT, "MS")
SENSORS_SOCKET_UNIT="macmulator-sensors.socket"
SENSORS_SERVICE_UNIT="macmulator-sensors@.service"
SENSORS_SCRIPT="/usr/local/libexec/macmulator-sensors"
SENSORS_VSOCK_PORT=19795
SENSORS_FILE="/run/macmulator-host-sensors"
SENSORS_CLI="/usr/local/bin/macmulator-sensors"
# Qemu VMs get the sensors on a virtio serial port (MACMULATOR_SENSORS_VIRTIO_PORT_NAME)
SENSORS_PORT="/dev/virtio-ports/macmulator.sensors"
SENSORS_PORT_SERVICE_UNIT="macmulator-sensors-port.service"
SENSORS_PORT_SCRIPT="/usr/local/libexec/macmulator-sensors-port"
# The virtual battery of the Mac: a kernel module that DKMS builds for each kernel of the VM (dkms/)
POWER_MODULE="macmulator_power"
POWER_DKMS_NAME="macmulator-power"
POWER_DKMS_VERSION="1.0"
POWER_SOURCES="/usr/src/$POWER_DKMS_NAME-$POWER_DKMS_VERSION"
POWER_MODULES_LOAD="/etc/modules-load.d/macmulator-power.conf"
# The tag of the Rosetta device of Apple VMs (VirtualizationFrameworkSupport.ROSETTA_TAG)
ROSETTA_TAG="rosetta"
ROSETTA_DIR="/run/macmulator-rosetta"
ROSETTA_UNIT="macmulator-rosetta.service"
ROSETTA_SCRIPT="/usr/local/libexec/macmulator-rosetta"
ROSETTAD_UNIT="macmulator-rosettad.service"
ROSETTAD_CACHE="macmulator-rosettad"
HOME_LINK_NAME="MacMulator Shared Folders"
UNIT_DIR="/etc/systemd/system"
DAVFS_CONF="/etc/davfs2/davfs2.conf"
DAVFS_SECRETS="/etc/davfs2/secrets"
# Read by MacMulator through the QEMU guest agent
TOOLS_DIR="/usr/local/share/macmulator-tools"
VERSION_FILE="$TOOLS_DIR/VERSION"
BEGIN_MARK="# BEGIN MacMulator Tools"
END_MARK="# END MacMulator Tools"

info() {
    printf '%s\n' "$*"
}

fail() {
    printf 'Error: %s\n' "$*" >&2
    exit 1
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

install_apple_vm_version_socket() {
    modprobe vmw_vsock_virtio_transport >/dev/null 2>&1 || true
    cat >"$UNIT_DIR/$VERSION_SOCKET_UNIT" <<EOF
[Unit]
Description=MacMulator Tools version, for MacMulator

[Socket]
ListenStream=vsock::$VERSION_VSOCK_PORT
Accept=yes

[Install]
WantedBy=sockets.target
EOF
    cat >"$UNIT_DIR/$VERSION_SERVICE_UNIT" <<EOF
[Unit]
Description=MacMulator Tools version, for MacMulator

[Service]
ExecStart=/bin/cat $VERSION_FILE
StandardInput=socket
StandardOutput=socket
DynamicUser=yes
EOF
    systemctl daemon-reload
    systemctl enable --now "$VERSION_SOCKET_UNIT" >/dev/null 2>&1 || info "Warning: MacMulator will not see the version of the tools: this kernel has no vsock support"
}

install_apple_vm_power_module() {
    info "Building the virtual battery of the Mac, with DKMS"
    case "$PACKAGE_MANAGER" in
        apt)
            install_first_available dkms || true
            install_first_available build-essential gcc || true
            install_first_available "linux-headers-$(uname -r)" "linux-headers-$(dpkg --print-architecture)" linux-headers-generic || true
            ;;
        dnf)
            install_first_available dkms || true
            install_first_available gcc || true
            install_first_available make || true
            install_first_available "kernel-devel-$(uname -r)" kernel-devel || true
            ;;
        zypper)
            install_first_available dkms || true
            install_first_available gcc || true
            install_first_available make || true
            install_first_available kernel-default-devel kernel-devel || true
            ;;
        pacman)
            install_first_available dkms || true
            install_first_available gcc || true
            install_first_available make || true
            install_first_available linux-headers || true
            ;;
    esac
    command -v dkms >/dev/null 2>&1 || return 1
    mkdir -p "$POWER_SOURCES"
    cp "$(dirname "$0")/dkms/macmulator_power.c" "$(dirname "$0")/dkms/dkms.conf" "$POWER_SOURCES/"
    # Written here, not copied: the disc has lower case names (ISO 9660), and the kernel only reads "Kbuild" and "Makefile"
    printf 'obj-m := %s.o\n' "$POWER_MODULE" >"$POWER_SOURCES/Kbuild"
    registration=$(dkms status -m "$POWER_DKMS_NAME" -v "$POWER_DKMS_VERSION") || return 1
    if [ -z "$registration" ]; then
        dkms add -m "$POWER_DKMS_NAME" -v "$POWER_DKMS_VERSION" || return 1
    fi
    dkms install -m "$POWER_DKMS_NAME" -v "$POWER_DKMS_VERSION" || return 1
    modprobe "$POWER_MODULE" || return 1
    # Loaded at boot, so that the battery is there before MacMulator sends the first sensors
    printf '%s\n' "$POWER_MODULE" >"$POWER_MODULES_LOAD"
}

# The virtual battery, the script that applies the sensors, and the command that shows them: the same in Apple and Qemu
# VMs, which only differ in how the sensors reach the script
install_sensors_tools() {
    info "Setting up the sensors of the Mac (battery, temperatures, fans)"
    install_apple_vm_power_module || info "Warning: the virtual battery and sensors of the Mac could not be built (they need DKMS and the headers of the kernel): only the sensors file will be there"
    # The "sensors" command, which shows the hwmon devices: psensor and the desktops only need its library
    case "$PACKAGE_MANAGER" in
        apt) install_first_available lm-sensors || true ;;
        dnf | pacman) install_first_available lm_sensors || true ;;
        zypper) install_first_available sensors || true ;;
    esac
    mkdir -p "$(dirname "$SENSORS_SCRIPT")"
    cat >"$SENSORS_SCRIPT" <<EOF
#!/bin/sh
SENSORS_FILE="$SENSORS_FILE"
POWER_MODULE="$POWER_MODULE"
EOF
    cat >>"$SENSORS_SCRIPT" <<'EOF'
# Reads, from the connection that systemd gives it as standard input, the snapshots of the sensors of the Mac that
# MacMulator sends while "shareHostSensors" is on: a "macmulator-sensors 1" line, key=value lines, an empty line.
# The last one is in $SENSORS_FILE, and the battery of the Mac is the one of a virtual battery (the macmulator_power
# module, built by DKMS), which the desktop shows as any other. The temperatures and fans go to the hwmon device of the
# same module, for lm-sensors and psensor. Only known characters get past the checks of each line.
POWER_PARAMS="/sys/module/$POWER_MODULE/parameters"
TMP_FILE="$SENSORS_FILE.$$"
# MacMulator sends a snapshot every 5 seconds: older values would be misleading
STALE_SECONDS=30
NL='
'

set_power_param() {
    [ -w "$POWER_PARAMS/$1" ] && printf '%s' "$2" >"$POWER_PARAMS/$1" 2>/dev/null
    return 0
}

# No snapshot comes any more: on AC power, no battery, no hwmon device. A newline, as sysfs ignores empty writes
clear_values() {
    rm -f "$SENSORS_FILE"
    set_power_param battery_present 0
    set_power_param ac_online 1
    set_power_param hwmon_sensors "$NL"
}

# The file is shared by every connection: a newer one that keeps it fresh is not cleared by an older one left hanging
watch_staleness() {
    while sleep 10; do
        modified=$(stat -c %Y "$SENSORS_FILE" 2>/dev/null) || continue
        [ $(($(date +%s) - modified)) -gt "$STALE_SECONDS" ] && clear_values
    done
}

reset_values() {
    ac_online=0
    battery_present=0
    battery_percent=""
    battery_state=""
    minutes_to_empty=-1
    minutes_to_full=-1
    cycles=-1
    temperature=""
    hwmon_sensors=""
    temperature_count=0
    fan_index=""
}

# "30.3" in tenths of a degree: 303
temperature_tenths() {
    case "$1" in
        '' | *[!0-9.]* | *.*.*) echo "" ;;
        *.*)
            fraction="${1#*.}"
            echo $((${1%.*} * 10 + ${fraction%"${fraction#?}"}))
            ;;
        *) echo $(($1 * 10)) ;;
    esac
}

# The hwmon label of an SMC key: its name, when it has one that means something, and the key
temperature_label() {
    case "$1" in
        TC0P) name="CPU proximity" ;;
        TC0D) name="CPU die" ;;
        TC0E | TC0F) name="CPU" ;;
        TCXC) name="CPU PECI" ;;
        TCMX) name="CPU maximum" ;;
        TCSA) name="CPU system agent" ;;
        TG0P) name="GPU proximity" ;;
        TG1P) name="GPU 2 proximity" ;;
        TGDD) name="GPU die" ;;
        TM0P) name="Memory proximity" ;;
        TB0T) name="Battery 1" ;;
        TB1T) name="Battery 2" ;;
        TB2T) name="Battery 3" ;;
        TA0P | TA0V) name="Ambient" ;;
        TW0P) name="Wi-Fi proximity" ;;
        Ts0P) name="Palm rest" ;;
        TPCD) name="PCH die" ;;
        *) name="" ;;
    esac
    if [ -n "$name" ]; then echo "$name ($1)"; else echo "$1"; fi
}

# "1200.0" in whole rpm: 1200, or -1 when it is not a number
whole_number() {
    value="${1%.*}"
    case "$value" in
        '' | *[!0-9]*) echo -1 ;;
        *) echo "$value" ;;
    esac
}

# At most the 64 temperatures of the module, so that the text fits in the single write that sysfs takes
add_temperature() {
    tenths="$(temperature_tenths "$2")"
    [ -n "$tenths" ] && [ "$temperature_count" -lt 64 ] || return 0
    hwmon_sensors="${hwmon_sensors}t|$(temperature_label "$1")|$((tenths * 100))$NL"
    temperature_count=$((temperature_count + 1))
}

# The lines of a fan come one after the other: the fan is complete when the next one, or the end, comes
flush_fan() {
    [ -n "$fan_index" ] && [ "$fan_rpm" != -1 ] && hwmon_sensors="${hwmon_sensors}f|Fan $fan_index|$fan_rpm|$fan_min|$fan_max$NL"
    fan_index=""
}

add_fan_value() {
    index="${1%%.*}"
    if [ "$index" != "$fan_index" ]; then
        flush_fan
        fan_index="$index"
        fan_rpm=-1
        fan_min=-1
        fan_max=-1
    fi
    case "${1#*.}" in
        rpm) fan_rpm="$(whole_number "$2")" ;;
        min) fan_min="$(whole_number "$2")" ;;
        max) fan_max="$(whole_number "$2")" ;;
    esac
}

apply_hwmon() {
    flush_fan
    [ -n "$hwmon_sensors" ] && set_power_param hwmon_sensors "$hwmon_sensors"
}

apply_battery() {
    [ -d "/sys/module/$POWER_MODULE" ] || modprobe "$POWER_MODULE" >/dev/null 2>&1 || return 0
    # The numbers of POWER_SUPPLY_STATUS_*
    case "$battery_state" in
        charging) status=1 ;;
        not_charging) status=3 ;;
        charged) status=4 ;;
        *) status=2 ;;
    esac
    set_power_param ac_online "$ac_online"
    set_power_param battery_status "$status"
    case "$battery_percent" in
        '' | *[!0-9]*) ;;
        *) set_power_param battery_capacity "$battery_percent" ;;
    esac
    set_power_param time_to_empty "$minutes_to_empty"
    set_power_param time_to_full "$minutes_to_full"
    set_power_param cycle_count "$cycles"
    tenths="$(temperature_tenths "$temperature")"
    [ -n "$tenths" ] && set_power_param temperature "$tenths"
    set_power_param battery_present "$battery_present"
}

watch_staleness &
WATCHDOG=$!
trap 'kill "$WATCHDOG" 2>/dev/null; rm -f "$TMP_FILE"; clear_values' EXIT
# systemd stops it with SIGTERM, which would skip the EXIT trap
trap 'exit 0' TERM INT HUP
reset_values
: >"$TMP_FILE"
while IFS= read -r line; do
    case "$line" in
        "macmulator-sensors 1")
            : >"$TMP_FILE"
            reset_values
            ;;
        "")
            if [ -s "$TMP_FILE" ]; then
                chmod 644 "$TMP_FILE"
                mv "$TMP_FILE" "$SENSORS_FILE"
                apply_battery
                apply_hwmon
                : >"$TMP_FILE"
                reset_values
            fi
            ;;
        *=*)
            key="${line%%=*}"
            value="${line#*=}"
            case "$key" in *[!A-Za-z0-9._]*) continue ;; esac
            case "$value" in *[!A-Za-z0-9._-]*) continue ;; esac
            printf '%s\n' "$line" >>"$TMP_FILE"
            case "$key" in
                ac.online) ac_online="$value" ;;
                battery.present) battery_present="$value" ;;
                battery.percent) battery_percent="$value" ;;
                battery.state) battery_state="$value" ;;
                battery.minutes_to_empty) minutes_to_empty="$value" ;;
                battery.minutes_to_full) minutes_to_full="$value" ;;
                battery.cycles) cycles="$value" ;;
                battery.temperature) temperature="$value" ;;
                temp.*) add_temperature "${key#temp.}" "$value" ;;
                fan.[0-9]*.*) add_fan_value "${key#fan.}" "$value" ;;
            esac
            ;;
    esac
done
EOF
    chmod 755 "$SENSORS_SCRIPT"
    # What the sensors file has, with names that mean something
    cat >"$SENSORS_CLI" <<'EOF'
#!/bin/sh
# Shows the sensors of the Mac that MacMulator sends to this VM. "macmulator-sensors --raw" shows the file as it is.
FILE="/run/macmulator-host-sensors"
if [ ! -r "$FILE" ]; then
    echo "MacMulator has not sent the sensors of the Mac yet: turn on the sharing in MacMulator and wait a few seconds." >&2
    exit 1
fi
if [ "${1:-}" = "--raw" ]; then
    exec cat "$FILE"
fi
awk -F= '
BEGIN {
    names["TC0P"] = "CPU proximity"; names["TC0D"] = "CPU die"; names["TC0E"] = "CPU"; names["TC0F"] = "CPU"
    names["TCXC"] = "CPU PECI"; names["TCMX"] = "CPU maximum"; names["TCSA"] = "CPU system agent"
    names["TG0P"] = "GPU proximity"; names["TG1P"] = "GPU 2 proximity"; names["TGDD"] = "GPU die"
    names["TM0P"] = "Memory proximity"; names["TB0T"] = "Battery 1"; names["TB1T"] = "Battery 2"; names["TB2T"] = "Battery 3"
    names["TA0P"] = "Ambient"; names["TA0V"] = "Ambient"; names["TW0P"] = "Wi-Fi proximity"; names["Ts0P"] = "Palm rest"
    names["TPCD"] = "PCH die"
}
$1 == "ac.online" { ac = $2 }
$1 == "battery.present" { present = $2 }
$1 == "battery.percent" { percent = $2 }
$1 == "battery.state" { state = $2 }
$1 == "battery.minutes_to_empty" { empty = $2 }
$1 == "battery.minutes_to_full" { full = $2 }
$1 == "battery.cycles" { cycles = $2 }
$1 == "battery.temperature" { batteryTemp = $2 }
$1 ~ /^temp\./ { key = substr($1, 6); temps[++temperatureCount] = key; temperature[key] = $2 }
$1 ~ /^fan\.[0-9]+\.rpm$/ { split($1, part, "."); fans[++fanCount] = part[2]; rpm[part[2]] = $2 }
$1 ~ /^fan\.[0-9]+\.min$/ { split($1, part, "."); fanMin[part[2]] = $2 }
$1 ~ /^fan\.[0-9]+\.max$/ { split($1, part, "."); fanMax[part[2]] = $2 }
END {
    if (present == 1) {
        line = "Battery: " percent "% (" state ")"
        if (empty != "") line = line ", " empty " min left"
        if (full != "") line = line ", " full " min to full"
        if (cycles != "") line = line ", " cycles " cycles"
        if (batteryTemp != "") line = line ", " batteryTemp " °C"
        print line
    } else {
        print "Battery: none"
    }
    print "Power: " (ac == 1 ? "AC" : "battery")
    if (temperatureCount > 0) {
        print "Temperatures:"
        for (i = 1; i <= temperatureCount; i++) {
            key = temps[i]
            printf "  %-30s %6.1f °C\n", (key in names) ? names[key] " (" key ")" : key, temperature[key]
        }
    }
    if (fanCount > 0) {
        print "Fans:"
        for (i = 1; i <= fanCount; i++) {
            n = fans[i]
            range = (n in fanMin && n in fanMax) ? "  (" fanMin[n] "-" fanMax[n] ")" : ""
            printf "  Fan %s: %s rpm%s\n", n, rpm[n], range
        }
    }
}' "$FILE"
EOF
    chmod 755 "$SENSORS_CLI"
}

install_apple_vm_sensors() {
    install_sensors_tools
    cat >"$UNIT_DIR/$SENSORS_SOCKET_UNIT" <<EOF
[Unit]
Description=Sensors of the Mac, from MacMulator

[Socket]
ListenStream=vsock::$SENSORS_VSOCK_PORT
Accept=yes

[Install]
WantedBy=sockets.target
EOF
    cat >"$UNIT_DIR/$SENSORS_SERVICE_UNIT" <<EOF
[Unit]
Description=Sensors of the Mac, from MacMulator

[Service]
ExecStart=$SENSORS_SCRIPT
StandardInput=socket
StandardOutput=null
EOF
    systemctl daemon-reload
    systemctl enable --now "$SENSORS_SOCKET_UNIT" >/dev/null 2>&1 || info "Warning: the sensors of the Mac will not reach the VM: this kernel has no vsock support"
}

install_qemu_vm_sensors() {
    # Only if MacMulator gave this VM the port: it does while it shares the sensors, in the VMs it starts from this version on
    if [ ! -e "$SENSORS_PORT" ]; then
        info "This VM has no port for the sensors of the Mac (MacMulator adds it when it starts the VM, if it shares them): skipping them"
        return 0
    fi
    install_sensors_tools
    cat >"$SENSORS_PORT_SCRIPT" <<EOF
#!/bin/sh
# Gives the sensors script what MacMulator writes on the virtio serial port. A port that the host has not opened reads
# as an end of file, so it tries again every few seconds, and does nothing while the port is not there
PORT="$SENSORS_PORT"
SCRIPT="$SENSORS_SCRIPT"
EOF
    cat >>"$SENSORS_PORT_SCRIPT" <<'EOF'
while :; do
    if [ -e "$PORT" ]; then
        "$SCRIPT" <"$PORT"
    fi
    sleep 2
done
EOF
    chmod 755 "$SENSORS_PORT_SCRIPT"
    cat >"$UNIT_DIR/$SENSORS_PORT_SERVICE_UNIT" <<EOF
[Unit]
Description=Sensors of the Mac, from MacMulator

[Service]
ExecStart=$SENSORS_PORT_SCRIPT
Restart=on-failure
RestartSec=2

[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload
    systemctl enable --now "$SENSORS_PORT_SERVICE_UNIT" >/dev/null 2>&1 || info "Warning: the sensors of the Mac could not be started"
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

install_apple_vm_rosetta() {
    # Rosetta only translates for ARM guests, on Macs with Apple silicon
    [ "$(uname -m)" = aarch64 ] || return 0

    info "Setting up Rosetta for the x86_64 programs"
    mkdir -p "$(dirname "$ROSETTA_SCRIPT")"
    cat >"$ROSETTA_SCRIPT" <<EOF
#!/bin/sh
# Mounts the Rosetta device that MacMulator gives the VM when "Support x86_64 binaries" is on, and makes Rosetta the
# interpreter of the x86_64 programs. Without the device, x86_64 support is off in MacMulator, and it does nothing
ROSETTA_TAG="$ROSETTA_TAG"
ROSETTA_DIR="$ROSETTA_DIR"
EOF
    cat >>"$ROSETTA_SCRIPT" <<'EOF'
BINFMT_DIR=/proc/sys/fs/binfmt_misc
BINFMT_NAME=macmulator-rosetta

if [ "${1:-}" = stop ]; then
    [ -e "$BINFMT_DIR/$BINFMT_NAME" ] && echo -1 >"$BINFMT_DIR/$BINFMT_NAME"
    mountpoint -q "$ROSETTA_DIR" && umount "$ROSETTA_DIR"
    exit 0
fi

mkdir -p "$ROSETTA_DIR"
mountpoint -q "$ROSETTA_DIR" || mount -t virtiofs "$ROSETTA_TAG" "$ROSETTA_DIR" 2>/dev/null || exit 0
[ -x "$ROSETTA_DIR/rosetta" ] || exit 0
mountpoint -q "$BINFMT_DIR" || mount -t binfmt_misc binfmt_misc "$BINFMT_DIR"
[ -e "$BINFMT_DIR/$BINFMT_NAME" ] && echo -1 >"$BINFMT_DIR/$BINFMT_NAME"
# The x86_64 ELF header and its mask, from Apple's documentation: the kernel decodes the \x escapes. With the F flag
# the kernel opens Rosetta now, so it works in containers and chroots too
printf '%s' ":$BINFMT_NAME:M::"'\x7fELF\x02\x01\x01\x00\x00\x00\x00\x00\x00\x00\x00\x00\x02\x00\x3e\x00:\xff\xff\xff\xff\xff\xfe\xfe\x00\xff\xff\xff\xff\xff\xff\xff\xff\xfe\xff\xff\xff'":$ROSETTA_DIR/rosetta:CPF" >"$BINFMT_DIR/register"
EOF
    chmod 755 "$ROSETTA_SCRIPT"
    # After systemd-binfmt: the last handler registered comes first, so Rosetta wins over a QEMU user mode one
    cat >"$UNIT_DIR/$ROSETTA_UNIT" <<EOF
[Unit]
Description=Rosetta for the x86_64 programs, from MacMulator
After=local-fs.target systemd-binfmt.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=$ROSETTA_SCRIPT
ExecStop=$ROSETTA_SCRIPT stop

[Install]
WantedBy=multi-user.target
EOF
    # MacMulator connects Rosetta to rosettad, which keeps the translated programs, on the "rosetta" abstract socket
    # (VirtualizationFrameworkSupport.ROSETTA_CACHE_SOCKET)
    cat >"$UNIT_DIR/$ROSETTAD_UNIT" <<EOF
[Unit]
Description=Rosetta translation cache, from MacMulator
Requires=$ROSETTA_UNIT
After=$ROSETTA_UNIT
ConditionPathExists=$ROSETTA_DIR/rosettad

[Service]
ExecStart=$ROSETTA_DIR/rosettad daemon /var/cache/$ROSETTAD_CACHE
CacheDirectory=$ROSETTAD_CACHE
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload
    systemctl enable "$ROSETTA_UNIT" "$ROSETTAD_UNIT" >/dev/null 2>&1
    systemctl restart "$ROSETTA_UNIT" || true
    systemctl restart "$ROSETTAD_UNIT" >/dev/null 2>&1 || true
    if [ -e /proc/sys/fs/binfmt_misc/macmulator-rosetta ]; then
        ROSETTA_STATUS=on
    else
        ROSETTA_STATUS=off
    fi
}

add_home_link() {
    home="$(getent passwd "$1" | cut -d: -f6)"
    [ -n "$home" ] && [ -d "$home" ] || return 0
    link="$home/$HOME_LINK_NAME"
    # Never replaces something of the user with the same name
    if [ ! -e "$link" ] && [ ! -L "$link" ]; then
        ln -sfn "$MOUNT_POINT" "$link"
        chown -h "$1": "$link"
        HOME_LINK="$link"
    else
        info "Warning: $link already exists: the shared folders are only in $MOUNT_POINT"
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

set_natural_scrolling() {
    set_kde_natural_scrolling "$1"
    command -v gsettings >/dev/null 2>&1 || return 0
    for schema in org.gnome.desktop.peripherals.mouse org.cinnamon.desktop.peripherals.mouse; do
        gsettings list-keys "$schema" 2>/dev/null | grep -qx natural-scroll || continue
        user_gsettings "$1" set "$schema" natural-scroll true
    done
}

set_kde_natural_scrolling() {
    kwriteconfig="$(command -v kwriteconfig6 || command -v kwriteconfig5)" || return 0
    uid="$(id -u "$1")"
    home="$(getent passwd "$1" | cut -d: -f6)"
    # Plasma 5 on X11 has one setting for all the mice
    runuser -u "$1" -- env HOME="$home" "$kwriteconfig" --file kcminputrc --group Mouse --key XLbInptNaturalScroll true >/dev/null 2>&1 || true
    # On Wayland, KWin keeps it per device, by decimal vendor and product ids and name: set for the pointing devices of the VM
    for event in /sys/class/input/event*; do
        [ -r "$event/device/name" ] || continue
        udevadm info -q property -n "/dev/input/${event##*/}" 2>/dev/null | grep -qE '^ID_INPUT_(MOUSE|TABLET)=1$' || continue
        name="$(cat "$event/device/name")"
        vendor="$(printf '%d' "0x$(cat "$event/device/id/vendor")")"
        product="$(printf '%d' "0x$(cat "$event/device/id/product")")"
        runuser -u "$1" -- env HOME="$home" "$kwriteconfig" --file kcminputrc --group Libinput --group "$vendor" --group "$product" --group "$name" --key NaturalScroll true >/dev/null 2>&1 || true
        # Applied at once when the user is logged in to Plasma on Wayland, at the next login otherwise
        if [ -S "/run/user/$uid/bus" ]; then
            runuser -u "$1" -- env DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$uid/bus" busctl --user set-property org.kde.KWin "/org/kde/KWin/InputDevice/${event##*/}" org.kde.KWin.InputDevice naturalScroll b true >/dev/null 2>&1 || true
        fi
    done
}

install_uninstaller() {
    mkdir -p "$TOOLS_DIR"
    install -m 755 "$(dirname "$0")/uninstall.sh" "$TOOLS_DIR/uninstall.sh"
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

[ "$(id -u)" -eq 0 ] || fail "run it as root: sudo sh $0"
command -v systemctl >/dev/null 2>&1 || fail "systemd is required"

[ -f "$(dirname "$0")/uninstall.sh" ] || fail "uninstall.sh is missing: run install.sh from the MacMulator Tools disc"

# An earlier installation, of this or an earlier version, for a QEMU or an Apple VM
info "Removing an earlier installation, if any"
sh "$(dirname "$0")/uninstall.sh" >/dev/null

ROSETTA_STATUS=""
detect_package_manager
if is_apple_vm; then
    install_apple_vm_packages
    info "Enabling the SPICE agent"
    enable_spice_agent
    install_apple_vm_mount
    install_apple_vm_version_socket
    install_apple_vm_sensors
    install_apple_vm_rosetta
else
    install_qemu_vm_packages
    enable_qemu_vm_services
    configure_davfs
    install_qemu_vm_mount
    install_qemu_vm_sensors
fi
HOME_LINK=""
if [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != root ]; then
    add_home_link "$SUDO_USER"
    # The mouse wheel scrolls as on the Mac, where natural scrolling is the default
    info "Turning on natural scrolling for the mouse, as on the Mac"
    set_natural_scrolling "$SUDO_USER"
fi
install_uninstaller
install_version

if ls "$MOUNT_POINT" >/dev/null 2>&1; then
    info "Done. The folders shared by MacMulator are in $MOUNT_POINT."
else
    info "Done. The folders shared by MacMulator will be in $MOUNT_POINT while the VM runs in a MacMulator window."
fi
if [ -n "$HOME_LINK" ]; then
    info "A link to them was created in the home folder: $HOME_LINK"
fi
if [ "$ROSETTA_STATUS" = on ]; then
    info "x86_64 programs run with Rosetta. Those linked dynamically need the x86_64 version of their libraries."
elif [ "$ROSETTA_STATUS" = off ]; then
    info "To run x86_64 programs, turn on \"Support x86_64 binaries\" for this VM in MacMulator, then restart the VM."
fi
