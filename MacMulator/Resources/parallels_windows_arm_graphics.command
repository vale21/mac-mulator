#!/bin/sh
#
# Written by MacMulator next to a Windows on ARM VM exported to Parallels. It
# switches the VM from the virtio video adapter to the Parallels one, which
# gives the dynamic resolution of Parallels Tools.
#
# Windows on ARM hangs at boot on the Parallels video adapter: on ARM it is an
# ACPI device (ACPI\PRL4005) that no driver in Windows matches, and the
# Parallels Tools driver cannot be installed for it while the adapter is absent.
# This script:
#   1. boots the VM once on the Parallels adapter, so that Windows registers the
#      device (that boot hangs, and is killed after a while);
#   2. boots on virtio and runs a PowerShell script as SYSTEM, which configures
#      the device with the prl_dd driver of Parallels Tools;
#   3. switches to the Parallels adapter and checks that Windows boots with it.
#
# Install Parallels Tools in the guest first. Usage: double-click it in Finder,
# or run it with the name of the VM in Parallels Desktop as argument.
set -e

PVM_NAME='@PVM_NAME@'
VM_NAME='@VM_NAME@'
HANG_SECONDS=180
ATTEMPTS=3
SHARE="macmulator-graphics"
GUEST_SCRIPT="parallels_windows_arm_graphics.ps1"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
export PATH="/usr/local/bin:/Applications/Parallels Desktop.app/Contents/MacOS:${PATH}"

if ! command -v prlctl >/dev/null 2>&1; then
    echo "prlctl not found: Parallels Desktop is not installed" >&2
    exit 1
fi

find_vm() {
    for uuid in $(prlctl list -a -o uuid 2>/dev/null | grep '^{'); do
        home=$(prlctl list -i "$uuid" | sed -n 's/^Home: //p')
        if [ "${home%/}" = "$SCRIPT_DIR/$PVM_NAME" ]; then
            echo "$uuid"
            return
        fi
    done
    if prlctl list -i "$VM_NAME" >/dev/null 2>&1; then
        echo "$VM_NAME"
    fi
}

VM="${1:-$(find_vm)}"
if [ -z "$VM" ] || ! prlctl list -i "$VM" >/dev/null 2>&1; then
    echo "Open \"$PVM_NAME\" in Parallels Desktop and install Parallels Tools first" >&2
    exit 1
fi

info() {
    prlctl list -i "$VM"
}

state() {
    info | awk '/^State:/ { print $2 }'
}

log() {
    echo "[$(date +%H:%M:%S)] $*"
}

stop_vm() {
    [ "$(state)" = "stopped" ] && return
    if [ "$1" = "kill" ]; then
        prlctl stop "$VM" --kill >/dev/null
    else
        prlctl stop "$VM" >/dev/null || prlctl stop "$VM" --kill >/dev/null
    fi
}

set_video() {
    prlctl set "$VM" --video-adapter-type "$1" >/dev/null
}

wait_for_guest() {
    elapsed=0
    while [ "$elapsed" -lt "$1" ]; do
        if prlctl exec "$VM" cmd /c echo ready 2>/dev/null | grep -q ready; then
            return 0
        fi
        sleep 10
        elapsed=$((elapsed + 10))
    done
    return 1
}

# The shared folder shows up in the guest a few seconds after Windows starts
guest_result() {
    elapsed=0
    while [ "$elapsed" -lt 180 ]; do
        result=$(prlctl exec "$VM" powershell -NoProfile -ExecutionPolicy Bypass -File "\\\\Mac\\$SHARE\\$GUEST_SCRIPT" 2>&1 | tr -d '\r' | sed -n 's/^RESULT=//p')
        if [ -n "$result" ]; then
            echo "$result"
            return 0
        fi
        sleep 10
        elapsed=$((elapsed + 10))
    done
    echo "error"
}

display_status() {
    prlctl exec "$VM" powershell -NoProfile -Command "(Get-PnpDevice -InstanceId 'ACPI\\PRL4005\\0').Status" 2>/dev/null | tr -d '\r' | sed '/^[[:space:]]*$/d' | tail -1
}

SHARED_DIR=$(mktemp -d)
HOST_SHARING_WAS_ON=$(info | grep -q '^Host Shared Folders: (+)' && echo yes || echo no)

cleanup() {
    prlctl set "$VM" --shf-host-del "$SHARE" >/dev/null 2>&1 || true
    if [ "$HOST_SHARING_WAS_ON" = "no" ]; then
        prlctl set "$VM" --shf-host off >/dev/null 2>&1 || true
    fi
    rm -rf "$SHARED_DIR"
}
trap cleanup EXIT

# Prints RESULT=configured when the device is ready for the Parallels video adapter, RESULT=unregistered when Windows
# never saw the adapter, RESULT=notools when the prl_dd driver of Parallels Tools is missing
cat > "$SHARED_DIR/$GUEST_SCRIPT" <<'PS1'
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$displayClass = '{4d36e968-e325-11ce-bfc1-08002be10318}'
$enum = 'HKLM:\SYSTEM\CurrentControlSet\Enum\ACPI\PRL4005\0'
$classRoot = "HKLM:\SYSTEM\CurrentControlSet\Control\Class\$displayClass"

$package = Get-ChildItem C:\Windows\System32\DriverStore\FileRepository -Directory -Filter 'prl_dd.inf_arm64*' | Select-Object -First 1
if (-not $package) { 'RESULT=notools'; exit }
if (-not (Test-Path $enum)) { 'RESULT=unregistered'; exit }

$inf = Select-String -Path C:\Windows\INF\oem*.inf -Pattern 'prl_kmdd\.sys' -List | Select-Object -First 1
if (-not $inf) { 'RESULT=notools'; exit }

$device = Get-ItemProperty $enum
if ($device.Service -eq 'prl_dd' -and $device.Driver) { 'RESULT=configured'; exit }

$src = Join-Path $package.FullName 'arm64'
Copy-Item "$src\prl_kmdd.sys" C:\Windows\System32\drivers\prl_kmdd.sys -Force
foreach ($name in 'prl_umdd', 'prl_umdd10', 'prl_umdd12', 'prl_gldd') {
    Copy-Item "$src\$name.da6" "C:\Windows\System32\$name.dll" -Force
}

$service = 'HKLM:\SYSTEM\CurrentControlSet\Services\prl_dd'
New-Item $service -Force | Out-Null
New-ItemProperty $service Type -Value 1 -PropertyType DWord -Force | Out-Null
New-ItemProperty $service Start -Value 3 -PropertyType DWord -Force | Out-Null
New-ItemProperty $service ErrorControl -Value 0 -PropertyType DWord -Force | Out-Null
New-ItemProperty $service Group -Value 'Video' -PropertyType String -Force | Out-Null
New-ItemProperty $service ImagePath -Value '\SystemRoot\System32\drivers\prl_kmdd.sys' -PropertyType ExpandString -Force | Out-Null
New-ItemProperty $service DisplayName -Value 'Parallels Display Adapter (WDDM)' -PropertyType String -Force | Out-Null

$used = Get-ChildItem $classRoot | Where-Object { $_.PSChildName -match '^\d{4}$' } | ForEach-Object { [int]$_.PSChildName }
$index = 0
while ($used -contains $index) { $index++ }
$classKeyName = '{0:D4}' -f $index
$classKey = "$classRoot\$classKeyName"
New-Item $classKey -Force | Out-Null

$strings = @{
    DriverDesc       = 'Parallels Display Adapter (WDDM)'
    ProviderName     = 'Parallels'
    InfPath          = $inf.Filename
    InfSection       = 'DDInstall64_6'
    InfSectionExt    = '.NTarm64'
    MatchingDeviceId = 'acpi\ven_prl&dev_4005'
}
foreach ($key in $strings.Keys) { New-ItemProperty $classKey $key -Value $strings[$key] -PropertyType String -Force | Out-Null }
$lists = @{
    InstalledDisplayDrivers = @('prl_umdd', 'prl_umdd10', 'prl_umdd10', 'prl_umdd12')
    UserModeDriverName      = @('prl_umdd.dll', 'prl_umdd10.dll', 'prl_umdd10.dll', 'prl_umdd12.dll')
    OpenGLDriverName        = @('prl_gldd.dll')
}
foreach ($key in $lists.Keys) { New-ItemProperty $classKey $key -Value $lists[$key] -PropertyType MultiString -Force | Out-Null }
$numbers = @{ VideoDebugLevel = 3; RemovableSources = 0xfffe; OpenGLVersion = 1; OpenGLFlags = 3 }
foreach ($key in $numbers.Keys) { New-ItemProperty $classKey $key -Value $numbers[$key] -PropertyType DWord -Force | Out-Null }

New-ItemProperty $enum Service -Value 'prl_dd' -PropertyType String -Force | Out-Null
New-ItemProperty $enum ClassGUID -Value $displayClass -PropertyType String -Force | Out-Null
New-ItemProperty $enum Class -Value 'Display' -PropertyType String -Force | Out-Null
New-ItemProperty $enum Driver -Value "$displayClass\$classKeyName" -PropertyType String -Force | Out-Null
New-ItemProperty $enum DeviceDesc -Value 'Parallels Display Adapter (WDDM)' -PropertyType String -Force | Out-Null
New-ItemProperty $enum Mfg -Value 'Parallels' -PropertyType String -Force | Out-Null
# 0x20 (CONFIGFLAG_REINSTALL) would make Windows wait for a user mode install that never runs
New-ItemProperty $enum ConfigFlags -Value 0 -PropertyType DWord -Force | Out-Null

'RESULT=configured'
PS1

log "Shutting down \"$VM\" and sharing the guest script with it"
stop_vm
set_video virtio
prlctl set "$VM" --shf-host on >/dev/null
prlctl set "$VM" --shf-host-add "$SHARE" --path "$SHARED_DIR" --mode ro >/dev/null

attempt=1
wait_seconds="$HANG_SECONDS"
while :; do
    log "Booting on the virtio video adapter"
    prlctl start "$VM" >/dev/null
    if ! wait_for_guest 600; then
        echo "The guest did not answer: are Parallels Tools installed, and does Windows boot without a BitLocker prompt?" >&2
        stop_vm kill
        exit 1
    fi
    result=$(guest_result)
    log "Guest script: $result"
    case "$result" in
        configured)
            break
            ;;
        notools)
            echo "The Parallels display driver is missing: install Parallels Tools in the guest first" >&2
            stop_vm
            exit 1
            ;;
        unregistered)
            if [ "$attempt" -gt "$ATTEMPTS" ]; then
                echo "Windows did not register the Parallels video adapter after $ATTEMPTS boots" >&2
                stop_vm
                exit 1
            fi
            stop_vm
            log "Booting on the Parallels video adapter for ${wait_seconds}s so that Windows registers it (it hangs, as expected)"
            set_video parallels
            prlctl start "$VM" >/dev/null
            sleep "$wait_seconds"
            stop_vm kill
            set_video virtio
            attempt=$((attempt + 1))
            wait_seconds=$((wait_seconds * 2))
            ;;
        *)
            echo "The guest script failed to run" >&2
            stop_vm
            exit 1
            ;;
    esac
done

log "Switching to the Parallels video adapter"
stop_vm
set_video parallels
prlctl start "$VM" >/dev/null
if wait_for_guest 300 && [ "$(display_status)" = "OK" ]; then
    log "\"$VM\" runs on the Parallels video adapter"
    exit 0
fi

echo "Windows did not start on the Parallels video adapter: going back to virtio" >&2
stop_vm kill
set_video virtio
exit 1
