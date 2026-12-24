#!/bin/sh
#
# Switches a Windows on ARM VM exported from MacMulator to Parallels from the
# virtio video adapter to the Parallels one, which gives the dynamic resolution
# of Parallels Tools.
#
# MacMulator exports Windows on ARM with virtio graphics, because Windows hangs
# at boot on the Parallels video adapter: on ARM it is an ACPI device
# (ACPI\PRL4005) that no driver in Windows matches, and the Parallels Tools
# driver cannot be installed for it while the adapter is absent. This script:
#   1. boots the VM once on the Parallels adapter, so that Windows registers the
#      device (that boot hangs, and is killed after a while);
#   2. boots on virtio and runs parallels_windows_arm_display.ps1 as SYSTEM,
#      which configures the device with the prl_dd driver of Parallels Tools;
#   3. switches to the Parallels adapter and checks that Windows boots with it.
# Step 1 is retried with a longer wait while Windows has not written the device
# to its registry yet.
#
# Install Parallels Tools in the guest first, with the VM on virtio graphics.
# BitLocker must not ask for a recovery key, because the VM is booted several
# times without anyone at the keyboard.
#
# Usage: scripts/parallels_windows_arm_display.sh "<VM name>" [seconds]
#
# [seconds] is how long the first hanging boot lasts (default 180). The VM must
# be registered in Parallels Desktop; it is shut down if it is running.
set -e

VM="$1"
HANG_SECONDS="${2:-180}"
SHARE="macmulator-display"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
GUEST_SCRIPT="parallels_windows_arm_display.ps1"
ATTEMPTS=3

if [ -z "$VM" ]; then
    echo "Usage: $0 \"<VM name>\" [seconds]" >&2
    exit 1
fi
if ! command -v prlctl >/dev/null 2>&1; then
    echo "prlctl not found: Parallels Desktop is not installed" >&2
    exit 1
fi
if ! prlctl list -i "$VM" >/dev/null 2>&1; then
    echo "No Parallels VM named \"$VM\"" >&2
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
cp "$SCRIPT_DIR/$GUEST_SCRIPT" "$SHARED_DIR/"
HOST_SHARING_WAS_ON=$(info | grep -q '^Host Shared Folders: (+)' && echo yes || echo no)

cleanup() {
    prlctl set "$VM" --shf-host-del "$SHARE" >/dev/null 2>&1 || true
    if [ "$HOST_SHARING_WAS_ON" = "no" ]; then
        prlctl set "$VM" --shf-host off >/dev/null 2>&1 || true
    fi
    rm -rf "$SHARED_DIR"
}
trap cleanup EXIT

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
