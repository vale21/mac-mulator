#!/bin/sh
#
# Xcode build phase: copies the MacMulator Tools discs attached by
# VM > Install MacMulator Tools into the application's resources:
#   - macmulator-tools.iso.zip, the installer for Windows (guest-tools/windows)
#   - macmulator-tools-linux.iso.zip, the install script for Linux (guest-tools/linux)
#   - macmulator-tools-macos.img.zip, the installer for macOS (guest-tools/macos)
#
# The archives are not in git: the build.sh of each guest-tools folder builds
# its archive from source into build/out (build/out-enthusiast for the macOS one of that flavor). This phase runs it when the archive
# is missing or older than its sources. The first Windows build downloads its
# inputs (UTM Guest Tools and Fedora's virtio-win, about 1 GB, cached in
# guest-tools/windows/build), the first macOS build the sources of GLib, gettext and
# UTM's spice-vdagent, and builds them (cached in ~/Library/Caches/MacMulator/guest-tools-macos
# and guest-tools/macos/build); later builds only copy the archives.
#
# The discs carry the version of MacMulator (MARKETING_VERSION and CURRENT_PROJECT_VERSION of the target), in a
# VERSION file at their root: an archive built for another version is built again.
#
# The Windows build needs Homebrew's makensis, sevenzip and zig, the macOS build Homebrew's meson, ninja and
# pkgconf: brew install makensis sevenzip zig meson ninja pkgconf
set -e

# Xcode Cloud actions that do not archive (Test, Analyze) leave the tools out: see ci_scripts/ci_pre_xcodebuild.sh
if [ -f "${PROJECT_DIR}/.skip-macmulator-tools" ]; then
    echo "MacMulator Tools not embedded: ${PROJECT_DIR}/.skip-macmulator-tools exists (CI action without archive)."
    exit 0
fi

TOOLS_VERSION="${MARKETING_VERSION:-0.0.0} (${CURRENT_PROJECT_VERSION:-0})"

DEST_DIR="${TARGET_BUILD_DIR}/${UNLOCALIZED_RESOURCES_FOLDER_PATH}"

# Xcode build phases do not get the Homebrew directories in their PATH
export PATH="/opt/homebrew/bin:/usr/local/bin:${PATH}"

# The tools of macOS use an API that the App Store does not allow only in the Enthusiast flavor. Anything else gets the
# others, as a flavor that is not recognized must not end up with it
case " ${SWIFT_ACTIVE_COMPILATION_CONDITIONS} " in
    *" ENTHUSIAST "*) MACOS_FLAVOR=enthusiast ;;
    *) MACOS_FLAVOR="" ;;
esac

# embed <guest-tools folder> <archive> <sources> [flavor]: the archive of a flavor is in build/out-<flavor>
embed() {
    TOOLS_DIR="${PROJECT_DIR}/guest-tools/$1"
    OUT_DIR="${TOOLS_DIR}/build/out${4:+-$4}"
    ARCHIVE="${OUT_DIR}/$2"

    NEEDS_BUILD=false
    if [ ! -f "${ARCHIVE}" ] || [ "$(cat "${OUT_DIR}/VERSION" 2>/dev/null)" != "${TOOLS_VERSION}" ]; then
        NEEDS_BUILD=true
    else
        for source in $3; do
            if [ "${TOOLS_DIR}/${source}" -nt "${ARCHIVE}" ]; then
                NEEDS_BUILD=true
            fi
        done
    fi

    if [ "${NEEDS_BUILD}" = true ]; then
        echo "Building $2 ${TOOLS_VERSION}"
        if ! "${TOOLS_DIR}/build.sh" "${MARKETING_VERSION:-0.0.0}" "${CURRENT_PROJECT_VERSION:-0}" ${4:+"$4"}; then
            echo "error: could not build $2: see guest-tools/$1/README.md" >&2
            exit 1
        fi
    fi

    mkdir -p "${DEST_DIR}"
    cp "${ARCHIVE}" "${DEST_DIR}/"
    echo "Embedded ${ARCHIVE} in ${DEST_DIR}"
}

embed windows macmulator-tools.iso.zip "build.sh macmulator-tools.nsis driver.nsh drvsetup.nsh DumpLog.nsh README.md virtio-win_license.txt sensors/sensors.h sensors/sensors.c sensors/macmulator-sensors-service.c sensors/macmulator-sensors.c sensors/macmulator-tray.c sensors/macmulator-tools.c sensors/manifest.xml sensors/resources.rc.in icon/make-ico.swift ../macos/icon/make-icon.swift ../../Resources/Originals/Icon/icon/MacMulator.icon/icon.json"
embed linux macmulator-tools-linux.iso.zip "build.sh install.sh uninstall.sh README.md dkms/macmulator_power.c dkms/dkms.conf"
embed macos macmulator-tools-macos.img.zip "build.sh Distribution.xml scripts/preinstall scripts/postinstall uninstall.sh README.md agent/macmulator-tools-agent.c agent/it.valedev.MacMulator.tools.agent.plist agent/macmulator-sensors-agent.c agent/smc-sensors.c agent/smc-sensors.h agent/macmulator-sensors agent/it.valedev.MacMulator.tools.sensors.plist battery/BatteryIcon.swift battery/BatteryMenu.swift battery/HostBattery.swift battery/Info.plist battery/RenderBoxDefaults.swift battery/de.lproj/Localizable.strings battery/en.lproj/Localizable.strings battery/es.lproj/Localizable.strings battery/fr.lproj/Localizable.strings battery/it.lproj/Localizable.strings battery/pt-PT.lproj/Localizable.strings battery/it.valedev.MacMulator.tools.battery.plist battery/main.swift sensors/HostSensors.swift sensors/Info.plist sensors/SensorNames.swift sensors/SensorsMenu.swift sensors/SensorsView.swift sensors/de.lproj/Localizable.strings sensors/en.lproj/Localizable.strings sensors/es.lproj/Localizable.strings sensors/fr.lproj/Localizable.strings sensors/it.lproj/Localizable.strings sensors/pt-PT.lproj/Localizable.strings sensors/it.valedev.MacMulator.tools.sensorsmenu.plist sensors/main.swift tools/Info.plist tools/SettingsWindow.swift tools/de.lproj/Localizable.strings tools/en.lproj/Localizable.strings tools/es.lproj/Localizable.strings tools/fr.lproj/Localizable.strings tools/it.lproj/Localizable.strings tools/pt-PT.lproj/Localizable.strings tools/main.swift shared/MenuBarPresence.swift shared/MenuBarSettings.swift shared/SensorsFile.swift icon/make-icon.swift ../../Resources/Originals/Icon/icon/MacMulator.icon/icon.json" "${MACOS_FLAVOR}"
