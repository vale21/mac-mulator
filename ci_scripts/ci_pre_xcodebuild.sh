#!/bin/sh
#
# Xcode Cloud runs this before every xcodebuild action.
#
# The Enthusiast app hosts MacMulatorTests and the App Store app
# MacMulatorAppStoreTests. Their restricted entitlements (com.apple.vm.networking,
# USB accessory access) need a provisioning profile that lists the Mac running
# the app, and Xcode Cloud test runners are not
# registered devices, so the host app fails to launch ("Launchd job spawn
# failed"). The unit tests do not need these entitlements: drop them from the
# freshly cloned entitlements files only when building for testing. Archives are
# signed with the full entitlements.
set -e

if [ "$CI_XCODEBUILD_ACTION" = "build-for-testing" ]; then
    for FLAVOR in Enthusiast AppStore; do
        ENTITLEMENTS="$CI_PRIMARY_REPOSITORY_PATH/MacMulator/Resources/MacMulator-$FLAVOR.entitlements"
        for KEY in com.apple.vm.networking com.apple.developer.accessory-access.usb; do
            /usr/libexec/PlistBuddy -c "Delete :$KEY" "$ENTITLEMENTS" 2>/dev/null || true
        done
        echo "Restricted entitlements removed for testing:"
        cat "$ENTITLEMENTS"
    done
fi

# Only archives ship the MacMulator Tools. Building them (about 1 GB of downloads for Windows, GLib and the SPICE
# agent for macOS) is skipped for the other actions, which only add to the compute hours of the build: the marker
# makes scripts/embed_macmulator_tools.sh leave them out of the app.
MARKER="$CI_PRIMARY_REPOSITORY_PATH/.skip-macmulator-tools"
if [ "$CI_XCODEBUILD_ACTION" = "archive" ]; then
    rm -f "$MARKER"
else
    touch "$MARKER"
    echo "MacMulator Tools will not be built for $CI_XCODEBUILD_ACTION."
fi
