#!/bin/zsh
#
# Builds MacMulator Tools for Windows from UTM Guest Tools, with the standard virtio GPU driver of
# Fedora's virtio-win instead of UTM's, and the Windows 11 setup disc, in build/out:
#   - macmulator-tools.iso.zip, unzipped and attached live by VM > Install MacMulator Tools. Not in git: the
#     "Embed MacMulator Tools" build phase (scripts/embed_macmulator_tools.sh) runs this script and copies it
#     into the app
#   - windows-11-drivers.iso.zip, attached to new Windows 11 VMs: Autounattend.xml and the drivers Windows Setup
#     needs. It is small and kept in git: --update-setup-disc copies it to MacMulator/Resources
#
#   ./build.sh [--update-setup-disc] [version] [build number]
#
# The version is the one of MacMulator, e.g. "1.0.0 Beta 29" and 484: the installer, install-macmulator-tools-1.0.0-beta-29.exe,
# shows "1.0.0 Beta 29 (484)", has 1.0.0.484 as file version, and writes it in its install folder as VERSION, the file MacMulator reads in the guest.
# The ISO has the same VERSION file at its root
#
# The battery and the sensors of the Mac (sensors/) are built here, for x86, x64 and ARM64, with zig as a C compiler.
# Their icon is the one of MacMulator Tools for macOS (guest-tools/macos/icon/make-icon.swift), compiled by actool of
# Xcode and made an .ico by icon/make-ico.swift
#
# Requires: brew install makensis sevenzip zig

set -euo pipefail

# makensis aborts with std::bad_alloc unless the locale is UTF-8
export LC_ALL=en_US.UTF-8

UPDATE_SETUP_DISC=false
if [[ "${1:-}" == "--update-setup-disc" ]]; then
    UPDATE_SETUP_DISC=true
    shift
fi
MARKETING_VERSION="${1:-0.0.0}"
BUILD_NUMBER="${2:-0}"
VERSION="$MARKETING_VERSION ($BUILD_NUMBER)"
# Windows file versions are four numbers: the numeric part of the version, padded to three, and the build number
NUMBERS=(${(s:.:)${MARKETING_VERSION%%[^0-9.]*}} 0 0 0)
FILE_VERSION="${NUMBERS[1]:-0}.${NUMBERS[2]:-0}.${NUMBERS[3]:-0}.${BUILD_NUMBER//[^0-9]/}"
# For the name of the installer: "1.0.0 Beta 29" becomes 1.0.0-beta-29
FILENAME_VERSION="${${(L)MARKETING_VERSION}//[^a-z0-9.]/-}"
UTM_VERSION="0.1.271"
UTM_URL="https://github.com/utmapp/qemu/releases/download/v10.0.2-utm/utm-guest-tools-${UTM_VERSION}.iso"
UTM_SHA256="65b6a69b392ee01dd314c10f3dad9ebbf9c4160be43f5f0dd6bb715944d9095b"
VIRTIO_WIN_VERSION="0.1.302"
VIRTIO_WIN_URL="https://fedorapeople.org/groups/virt/virtio-win/direct-downloads/archive-virtio/virtio-win-${VIRTIO_WIN_VERSION}-1/virtio-win-${VIRTIO_WIN_VERSION}.iso"
VIRTIO_WIN_SHA256="303f7ae40dad495d6ae474fdc571df58958a4dbc5c37a522d80f9a203867949d"
EXCLUDED_DRIVERS=(viogpudo viogpu3d)
# Loaded by Windows Setup through setup/Autounattend.xml: no display driver, MacMulator Tools installs it later
SETUP_DRIVERS=(qemufwcfg vioscsi viostor vioserial viorng NetKVM Balloon)

HERE="${0:A:h}"
BUILD="$HERE/build"
UTM_ISO="$BUILD/utm-guest-tools-${UTM_VERSION}.iso"
VIRTIO_WIN_ISO="$BUILD/virtio-win-${VIRTIO_WIN_VERSION}.iso"
OUT="$BUILD/out"
RESOURCES="${HERE:h:h}/MacMulator/Resources"

# "error:" lines show up in Xcode's issues: the "Embed MacMulator Tools" build phase runs this script
missing=()
command -v makensis >/dev/null || missing+=(makensis)
command -v 7zz >/dev/null || missing+=(sevenzip)
command -v zig >/dev/null || missing+=(zig)
if (( ${#missing} )); then
    (( ${#missing} == 1 )) && verb="is" || verb="are"
    echo "error: MacMulator Tools for Windows needs Homebrew's ${(j: and :)missing}, which $verb not installed. Install with: brew install ${missing}" >&2
    exit 1
fi
for tool in hdiutil zip xcrun; do
    command -v "$tool" >/dev/null || { echo "error: MacMulator Tools for Windows needs $tool, which is part of macOS but was not found" >&2; exit 1; }
done

download() {
    local url="$1" file="$2" sha256="$3"
    if [[ ! -f "$file" ]]; then
        echo "Downloading ${file:t}"
        # Xcode Cloud and GitHub runners sometimes drop these large downloads: retry instead of failing the build
        curl -fL --progress-bar --retry 5 --retry-all-errors --retry-delay 10 --connect-timeout 30 -o "$file.part" "$url" \
            || { echo "error: could not download $url" >&2; exit 1; }
        mv "$file.part" "$file"
    fi
    echo "$sha256  $file" | shasum -a 256 -c - >/dev/null || { echo "Checksum mismatch for $file" >&2; exit 1; }
}

make_iso() {
    local source="$1" output="$2" name="$3" short_name="$4"
    rm -f "$output"
    # Joliet volume names are limited to 16 characters
    hdiutil makehybrid -quiet -iso -joliet -udf \
        -default-volume-name "$short_name" -joliet-volume-name "${name[1,16]}" -udf-volume-name "$name" \
        -o "$output" "$source"
}

mkdir -p "$BUILD"
download "$UTM_URL" "$UTM_ISO" "$UTM_SHA256"
download "$VIRTIO_WIN_URL" "$VIRTIO_WIN_ISO" "$VIRTIO_WIN_SHA256"

rm -rf "$BUILD/iso" "$BUILD/payload" "$BUILD/virtio-win" "$BUILD/stage" "$BUILD/iso-stage" "$BUILD/setup-stage" "$BUILD/out"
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
# The sensors: the service, the command, the tray app and MacMulator Tools, with no runtime but the Universal C Runtime
# of Windows 10
echo "Building the icon of MacMulator Tools"
RESOURCES_DIR="$BUILD/sensors-resources"
rm -rf "$RESOURCES_DIR"
mkdir -p "$RESOURCES_DIR/actool"
xcrun --sdk macosx swiftc -O -warnings-as-errors -o "$RESOURCES_DIR/make-icon" "$HERE/../macos/icon/make-icon.swift"
xcrun --sdk macosx swiftc -O -warnings-as-errors -o "$RESOURCES_DIR/make-ico" "$HERE/icon/make-ico.swift"
"$RESOURCES_DIR/make-icon" "$HERE/../../Resources/Originals/Icon/icon/MacMulator.icon" "$RESOURCES_DIR/AppIcon.icon"
if ! xcrun actool "$RESOURCES_DIR/AppIcon.icon" --compile "$RESOURCES_DIR/actool" --app-icon AppIcon --platform macosx \
    --minimum-deployment-target 12.0 --output-partial-info-plist "$RESOURCES_DIR/AppIcon-partial.plist" >"$RESOURCES_DIR/actool.log" 2>&1; then
    tail -40 "$RESOURCES_DIR/actool.log" >&2
    echo "error: actool failed, see $RESOURCES_DIR/actool.log" >&2
    exit 1
fi
"$RESOURCES_DIR/make-ico" "$RESOURCES_DIR/actool/AppIcon.icns" "$RESOURCES_DIR/AppIcon.ico"
cp "$HERE/sensors/manifest.xml" "$RESOURCES_DIR/"
# resources <name> <description>: the .rc of a program
resources() {
    sed -e "s|@ICON_FILE@|AppIcon.ico|" -e "s|@MANIFEST_FILE@|manifest.xml|" -e "s|@FILE_VERSION_NUMBERS@|${FILE_VERSION//./,}|" \
        -e "s|@VERSION_STRING@|$VERSION|" -e "s|@DESCRIPTION@|$2|" "$HERE/sensors/resources.rc.in" > "$RESOURCES_DIR/$1.rc"
    echo "$RESOURCES_DIR/$1.rc"
}
SERVICE_RC="$(resources service "MacMulator Sensors")"
COMMAND_RC="$(resources command "MacMulator Sensors")"
TOOLS_RC="$(resources tools "MacMulator Tools")"

export ZIG_GLOBAL_CACHE_DIR="$BUILD/zig-cache" ZIG_LOCAL_CACHE_DIR="$BUILD/zig-cache"
SENSORS="$HERE/sensors"
for arch target in x86 x86-windows-gnu x64 x86_64-windows-gnu arm64 aarch64-windows-gnu; do
    echo "Building the sensors for $arch"
    out="$STAGE/bin/sensors_$arch"
    mkdir -p "$out"
    flags=(-target "$target" -std=c11 -O2 -s -Wall -Wextra -Werror -DUNICODE -D_UNICODE -I"$SENSORS")
    gui=(-Wl,--subsystem,windows)
    zig cc $flags -o "$out/macmulator-sensors-service.exe" "$SENSORS/macmulator-sensors-service.c" "$SENSORS/sensors.c" \
        "$SERVICE_RC" -ladvapi32 -lshell32
    zig cc $flags -o "$out/macmulator-sensors.exe" "$SENSORS/macmulator-sensors.c" "$SENSORS/sensors.c" "$COMMAND_RC" \
        -ladvapi32 -lshell32
    zig cc $flags $gui -o "$out/macmulator-tray.exe" "$SENSORS/macmulator-tray.c" "$SENSORS/sensors.c" "$TOOLS_RC" \
        -luser32 -lgdi32 -lshell32 -ladvapi32
    zig cc $flags $gui -o "$out/MacMulator Tools.exe" "$SENSORS/macmulator-tools.c" "$SENSORS/sensors.c" "$TOOLS_RC" \
        -luser32 -lgdi32 -ladvapi32
    rm -f "$out"/*.(pdb|lib)(N)
done

cp "$HERE/macmulator-tools.nsis" "$HERE/driver.nsh" "$HERE/drvsetup.nsh" "$HERE/DumpLog.nsh" "$HERE/virtio-win_license.txt" "$STAGE/"
printf '%s\n' "MacMulator Tools $VERSION" "Based on UTM Guest Tools $UTM_VERSION" \
    "virtio GPU display-only driver (viogpudo) from virtio-win $VIRTIO_WIN_VERSION" > "$STAGE/version.txt"
printf '%s\n' "$VERSION" > "$STAGE/VERSION"

echo "Building the installer $VERSION"
(cd "$STAGE" && makensis -V2 -DVERSION="$VERSION" -DFILE_VERSION="$FILE_VERSION" -DFILENAME_VERSION="$FILENAME_VERSION" macmulator-tools.nsis)
INSTALLER="$STAGE/install-macmulator-tools-$FILENAME_VERSION.exe"

mkdir -p "$OUT"
cp "$INSTALLER" "$OUT/"
cp "$STAGE/VERSION" "$OUT/VERSION"

echo "Building the MacMulator Tools ISO"
ISO_STAGE="$BUILD/iso-stage"
mkdir -p "$ISO_STAGE"
cp "$INSTALLER" "$ISO_STAGE/install-macmulator-tools.exe"
cp "$HERE/virtio-win_license.txt" "$HERE/README.md" "$STAGE/VERSION" "$ISO_STAGE/"
make_iso "$ISO_STAGE" "$OUT/macmulator-tools.iso" "MacMulator Tools" "MMTOOLS"
# AppDelegate.installToolsMenuBarClicked expects macmulator-tools.iso inside the zip
(cd "$OUT" && zip -q -X macmulator-tools.iso.zip macmulator-tools.iso)

echo "Building the Windows 11 setup disc"
SETUP_STAGE="$BUILD/setup-stage"
for driver in $SETUP_DRIVERS; do
    for arch in amd64 ARM64; do
        if [[ -d "$STAGE/drivers/virtio/$driver/w11/$arch" ]]; then
            mkdir -p "$SETUP_STAGE/Drivers/$driver/w11"
            cp -R "$STAGE/drivers/virtio/$driver/w11/$arch" "$SETUP_STAGE/Drivers/$driver/w11/"
        fi
    done
done
find "$SETUP_STAGE/Drivers" -name '*.pdb' -delete
cp "$HERE/setup/Autounattend.xml" "$HERE/virtio-win_license.txt" "$SETUP_STAGE/"
make_iso "$SETUP_STAGE" "$OUT/windows-11-drivers.iso" "MacMulator Setup" "MMSETUP"
# QemuUtils.createAuxiliaryDriveFilesOnDisk expects windows-11-drivers.iso inside the zip
(cd "$OUT" && zip -q -X windows-11-drivers.iso.zip windows-11-drivers.iso)

if $UPDATE_SETUP_DISC; then
    cp "$OUT/windows-11-drivers.iso.zip" "$RESOURCES/"
    echo "Copied windows-11-drivers.iso.zip to $RESOURCES"
fi

echo "Built in $OUT:"
ls -lh "$OUT"
