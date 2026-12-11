#!/bin/sh
#
# Xcode build phase: copies the MacMulator Tools discs attached by
# VM > Install MacMulator Tools into the application's resources:
#   - macmulator-tools.iso.zip, the installer for Windows (guest-tools/windows)
#   - macmulator-tools-linux.iso.zip, the install script for Linux (guest-tools/linux)
#   - macmulator-tools-macos.img.zip, the installer for macOS (guest-tools/macos)
#
# The archives are not in git: the build.sh of each guest-tools folder builds
# its archive from source into build/out. This phase runs it when the archive
# is missing or older than its sources. The first Windows build downloads its
# inputs (UTM Guest Tools and Fedora's virtio-win, about 1 GB, cached in
# guest-tools/windows/build), the first macOS build the sources of GLib, gettext and
# UTM's spice-vdagent, and builds them (cached in ~/Library/Caches/MacMulator/guest-tools-macos
# and guest-tools/macos/build); later builds only copy the archives.
#
# The discs carry the version of MacMulator (MARKETING_VERSION and CURRENT_PROJECT_VERSION of the target), in a
# VERSION file at their root: an archive built for another version is built again.
#
# The Windows build needs Homebrew's makensis and sevenzip, the macOS build Homebrew's meson, ninja and
# pkgconf: brew install makensis sevenzip meson ninja pkgconf
set -e

TOOLS_VERSION="${MARKETING_VERSION:-0.0.0} (${CURRENT_PROJECT_VERSION:-0})"

DEST_DIR="${TARGET_BUILD_DIR}/${UNLOCALIZED_RESOURCES_FOLDER_PATH}"

# Xcode build phases do not get the Homebrew directories in their PATH
export PATH="/opt/homebrew/bin:/usr/local/bin:${PATH}"

# embed <guest-tools folder> <archive> <sources>
embed() {
    TOOLS_DIR="${PROJECT_DIR}/guest-tools/$1"
    ARCHIVE="${TOOLS_DIR}/build/out/$2"

    NEEDS_BUILD=false
    if [ ! -f "${ARCHIVE}" ] || [ "$(cat "${TOOLS_DIR}/build/out/VERSION" 2>/dev/null)" != "${TOOLS_VERSION}" ]; then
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
        if ! "${TOOLS_DIR}/build.sh" "${MARKETING_VERSION:-0.0.0}" "${CURRENT_PROJECT_VERSION:-0}"; then
            echo "error: could not build $2: see guest-tools/$1/README.md" >&2
            exit 1
        fi
    fi

    mkdir -p "${DEST_DIR}"
    cp "${ARCHIVE}" "${DEST_DIR}/"
    echo "Embedded ${ARCHIVE} in ${DEST_DIR}"
}

embed windows macmulator-tools.iso.zip "build.sh macmulator-tools.nsis driver.nsh drvsetup.nsh DumpLog.nsh README.md virtio-win_license.txt"
embed linux macmulator-tools-linux.iso.zip "build.sh install.sh uninstall.sh README.md dkms/macmulator_power.c dkms/dkms.conf"
embed macos macmulator-tools-macos.img.zip "build.sh Distribution.xml scripts/preinstall scripts/postinstall uninstall.sh README.md agent/macmulator-tools-agent.c agent/it.valedev.MacMulator.tools.agent.plist"
