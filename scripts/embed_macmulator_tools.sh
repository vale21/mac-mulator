#!/bin/sh
#
# Xcode build phase: copies macmulator-tools.iso.zip, the MacMulator Tools for
# Windows installer attached by VM > Install MacMulator Tools, into the
# application's resources.
#
# The archive is not in git: guest-tools/windows/build.sh builds it from source
# into guest-tools/windows/build/out. This phase runs that script when the
# archive is missing or older than its sources, so the first build downloads
# its inputs (UTM Guest Tools and Fedora's virtio-win, about 1 GB, cached in
# guest-tools/windows/build) and later builds only copy the archive.
#
# Needs Homebrew's makensis and sevenzip: brew install makensis sevenzip
set -e

TOOLS_DIR="${PROJECT_DIR}/guest-tools/windows"
ARCHIVE="${TOOLS_DIR}/build/out/macmulator-tools.iso.zip"
DEST_DIR="${TARGET_BUILD_DIR}/${UNLOCALIZED_RESOURCES_FOLDER_PATH}"
SOURCES="build.sh macmulator-tools.nsis driver.nsh drvsetup.nsh DumpLog.nsh README.md virtio-win_license.txt"

# Xcode build phases do not get the Homebrew directories in their PATH
export PATH="/opt/homebrew/bin:/usr/local/bin:${PATH}"

NEEDS_BUILD=false
if [ ! -f "${ARCHIVE}" ]; then
    NEEDS_BUILD=true
else
    for source in ${SOURCES}; do
        if [ "${TOOLS_DIR}/${source}" -nt "${ARCHIVE}" ]; then
            NEEDS_BUILD=true
        fi
    done
fi

if [ "${NEEDS_BUILD}" = true ]; then
    echo "Building MacMulator Tools"
    if ! "${TOOLS_DIR}/build.sh"; then
        echo "error: could not build MacMulator Tools: see guest-tools/windows/README.md (brew install makensis sevenzip)" >&2
        exit 1
    fi
fi

mkdir -p "${DEST_DIR}"
cp "${ARCHIVE}" "${DEST_DIR}/"
echo "Embedded ${ARCHIVE} in ${DEST_DIR}"
