#!/bin/zsh
#
# Builds MacMulator Guest Tools for Windows from UTM Guest Tools, with the standard virtio GPU driver of
# Fedora's virtio-win instead of UTM's.
#
#   ./build.sh [version]
#
# Requires: brew install makensis sevenzip

set -euo pipefail

# makensis aborts with std::bad_alloc unless the locale is UTF-8
export LC_ALL=en_US.UTF-8

VERSION="${1:-1.0.0}"
UTM_VERSION="0.1.271"
UTM_URL="https://github.com/utmapp/qemu/releases/download/v10.0.2-utm/utm-guest-tools-${UTM_VERSION}.iso"
UTM_SHA256="65b6a69b392ee01dd314c10f3dad9ebbf9c4160be43f5f0dd6bb715944d9095b"
VIRTIO_WIN_VERSION="0.1.302"
VIRTIO_WIN_URL="https://fedorapeople.org/groups/virt/virtio-win/direct-downloads/archive-virtio/virtio-win-${VIRTIO_WIN_VERSION}-1/virtio-win-${VIRTIO_WIN_VERSION}.iso"
VIRTIO_WIN_SHA256="303f7ae40dad495d6ae474fdc571df58958a4dbc5c37a522d80f9a203867949d"
EXCLUDED_DRIVERS=(viogpudo viogpu3d)

HERE="${0:A:h}"
BUILD="$HERE/build"
UTM_ISO="$BUILD/utm-guest-tools-${UTM_VERSION}.iso"
VIRTIO_WIN_ISO="$BUILD/virtio-win-${VIRTIO_WIN_VERSION}.iso"
OUT="$BUILD/out"

for tool in makensis 7zz hdiutil; do
    command -v "$tool" >/dev/null || { echo "Missing $tool: brew install makensis sevenzip" >&2; exit 1; }
done

download() {
    local url="$1" file="$2" sha256="$3"
    if [[ ! -f "$file" ]]; then
        echo "Downloading ${file:t}"
        curl -fL --progress-bar -o "$file.part" "$url"
        mv "$file.part" "$file"
    fi
    echo "$sha256  $file" | shasum -a 256 -c - >/dev/null || { echo "Checksum mismatch for $file" >&2; exit 1; }
}

mkdir -p "$BUILD"
download "$UTM_URL" "$UTM_ISO" "$UTM_SHA256"
download "$VIRTIO_WIN_URL" "$VIRTIO_WIN_ISO" "$VIRTIO_WIN_SHA256"

rm -rf "$BUILD/iso" "$BUILD/payload" "$BUILD/virtio-win" "$BUILD/stage" "$BUILD/iso-stage"
7zz x -y -bso0 -bsp0 -o"$BUILD/iso" "$UTM_ISO"
7zz x -y -bso0 -bsp0 -o"$BUILD/payload" "$BUILD/iso/utm-guest-tools-${UTM_VERSION}.exe"
7zz x -y -bso0 -bsp0 -o"$BUILD/virtio-win" "$VIRTIO_WIN_ISO" 'viogpudo/*'

# Same layout as the bin/ and drivers/ trees of upstream spice-nsis
STAGE="$BUILD/stage"
mkdir -p "$STAGE/bin/vdagent_x86" "$STAGE/bin/vdagent_x64" "$STAGE/bin/vdagent_arm64" "$STAGE/drivers"
cp "$BUILD/payload/"*.msi "$BUILD/payload/vc_redist.arm64.exe" "$STAGE/bin/"
cp "$BUILD/payload/32/"* "$STAGE/bin/vdagent_x86/"
cp "$BUILD/payload/64/"* "$STAGE/bin/vdagent_x64/"
cp "$BUILD/payload/ARM64/"* "$STAGE/bin/vdagent_arm64/"
cp -R "$BUILD/payload/drivers" "$STAGE/drivers/virtio"
for driver in $EXCLUDED_DRIVERS; do
    rm -rf "$STAGE/drivers/virtio/$driver"
done
cp -R "$BUILD/virtio-win/viogpudo" "$STAGE/drivers/virtio/viogpudo"
cp "$HERE/macmulator-guest-tools.nsis" "$HERE/driver.nsh" "$HERE/drvsetup.nsh" "$HERE/DumpLog.nsh" "$HERE/virtio-win_license.txt" "$STAGE/"
cat > "$STAGE/version.txt" <<EOF
MacMulator Guest Tools $VERSION
Based on UTM Guest Tools $UTM_VERSION
virtio GPU display-only driver (viogpudo) from virtio-win $VIRTIO_WIN_VERSION
EOF

echo "Building the installer"
(cd "$STAGE" && makensis -V2 -DVERSION="$VERSION" macmulator-guest-tools.nsis)
INSTALLER="$STAGE/macmulator-guest-tools-$VERSION.exe"

# The installer carries all the drivers: during Windows Setup, they come from MacMulator's windows-11-drivers.iso
ISO_STAGE="$BUILD/iso-stage"
mkdir -p "$ISO_STAGE"
cp "$INSTALLER" "$ISO_STAGE/macmulator-guest-tools.exe"
cp "$HERE/virtio-win_license.txt" "$HERE/README.md" "$ISO_STAGE/"

mkdir -p "$OUT"
cp "$INSTALLER" "$OUT/"
rm -f "$OUT/macmulator-guest-tools-$VERSION.iso"
echo "Building the ISO"
hdiutil makehybrid -quiet -iso -joliet -udf \
    -default-volume-name "MMGUESTTOOLS" -joliet-volume-name "MacMulator Tools" -udf-volume-name "MacMulator Guest Tools" \
    -o "$OUT/macmulator-guest-tools-$VERSION.iso" "$ISO_STAGE"

echo "Built:"
ls -lh "$OUT"
