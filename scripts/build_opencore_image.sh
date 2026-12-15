#!/bin/sh
#
# Builds MacMulator/Resources/OPENCORE.zip, the OpenCore boot image used by
# Intel macOS guests.
#
# The image is a 200 MB GPT disk with a single FAT16 volume named OPENCORE,
# zipped as OPENCORE.img. It contains:
#   - OpenCore, OpenShell and the OpenHfsPlus, OpenPartitionDxe, OpenRuntime,
#     ResetNvramEntry and OpenCanopy drivers from the OpenCorePkg release
#   - Lilu and VirtualSMC from their releases
#   - SMCMacMulator.kext, a plugin of VirtualSMC that gives the sensors and the battery of the Mac
#     to the guest, built from opencore/SMCMacMulator
#   - FakeSMC-32.kext (needed by 32-bit kernels), taken from the current
#     OPENCORE.zip, or from FAKESMC_KEXT if set
#   - the OpenCanopy fonts, labels and GoldenGate icons from OcBinaryData
#     (no audio, no proprietary drivers)
#   - EFI/BOOT/.contentVisibility, which hides the OPENCORE volume from the picker
#   - opencore/config.plist. Its {placeholders} are replaced by
#     QemuUtils.populateOpenCoreConfig before each boot.
#
# Usage: scripts/build_opencore_image.sh
# Requires: Xcode
set -e

OPENCORE_VERSION="1.0.8"
LILU_VERSION="1.7.2"
VIRTUALSMC_VERSION="1.3.8"
OCBINARYDATA_COMMIT="c97da35bc2e0f3905c70a99c9e0ff22435cbf0a7"
MACKERNELSDK_COMMIT="3f750085caa17ec3a7880f11c11bf4f48cd6a164"
IMAGE_SIZE="200m"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEST="$ROOT/MacMulator/Resources/OPENCORE.zip"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/macmulator-opencore.XXXXXX")"
MOUNT="$WORK/mount"
cleanup () {
    if [ -d "$MOUNT" ]; then
        hdiutil detach "$MOUNT" -force >/dev/null 2>&1 || true
    fi
    rm -rf "$WORK"
}
trap cleanup EXIT

download () {
    echo "Downloading $1..."
    curl -fsSL -o "$2" "$1"
}

download "https://github.com/acidanthera/OpenCorePkg/releases/download/$OPENCORE_VERSION/OpenCore-$OPENCORE_VERSION-RELEASE.zip" "$WORK/opencore.zip"
download "https://github.com/acidanthera/Lilu/releases/download/$LILU_VERSION/Lilu-$LILU_VERSION-RELEASE.zip" "$WORK/lilu.zip"
download "https://github.com/acidanthera/VirtualSMC/releases/download/$VIRTUALSMC_VERSION/VirtualSMC-$VIRTUALSMC_VERSION-RELEASE.zip" "$WORK/virtualsmc.zip"
# The headers that SMCMacMulator builds with: the ones of Lilu are only in its DEBUG release
download "https://github.com/acidanthera/Lilu/releases/download/$LILU_VERSION/Lilu-$LILU_VERSION-DEBUG.zip" "$WORK/lilu-debug.zip"
download "https://codeload.github.com/acidanthera/VirtualSMC/tar.gz/refs/tags/$VIRTUALSMC_VERSION" "$WORK/virtualsmc-sources.tar.gz"
download "https://codeload.github.com/acidanthera/MacKernelSDK/tar.gz/$MACKERNELSDK_COMMIT" "$WORK/mackernelsdk.tar.gz"
download "https://codeload.github.com/acidanthera/OcBinaryData/tar.gz/$OCBINARYDATA_COMMIT" "$WORK/ocbinarydata.tar.gz"

mkdir -p "$WORK/opencore" "$WORK/lilu" "$WORK/lilu-debug" "$WORK/virtualsmc" "$WORK/virtualsmc-sources" "$WORK/mackernelsdk" "$WORK/ocbinarydata"
unzip -q "$WORK/opencore.zip" -d "$WORK/opencore"
unzip -q "$WORK/lilu.zip" -d "$WORK/lilu"
unzip -q "$WORK/lilu-debug.zip" -d "$WORK/lilu-debug"
unzip -q "$WORK/virtualsmc.zip" -d "$WORK/virtualsmc"
tar -xzf "$WORK/virtualsmc-sources.tar.gz" -C "$WORK/virtualsmc-sources" --strip-components 1
tar -xzf "$WORK/mackernelsdk.tar.gz" -C "$WORK/mackernelsdk" --strip-components 1
tar -xzf "$WORK/ocbinarydata.tar.gz" -C "$WORK/ocbinarydata" --strip-components 1

"$ROOT/opencore/SMCMacMulator/build.sh" "$WORK/mackernelsdk" "$WORK/lilu-debug/Lilu.kext" "$WORK/virtualsmc-sources" "$WORK/plugin"

mkdir -p "$MOUNT"
if [ -z "$FAKESMC_KEXT" ]; then
    echo "Extracting FakeSMC-32.kext from the current image..."
    mkdir -p "$WORK/previous"
    unzip -q "$DEST" OPENCORE.img -d "$WORK/previous"
    hdiutil attach -nobrowse -readonly -noverify -mountpoint "$MOUNT" "$WORK/previous/OPENCORE.img" >/dev/null
    cp -R "$MOUNT/EFI/OC/Kexts/FakeSMC-32.kext" "$WORK/FakeSMC-32.kext"
    hdiutil detach "$MOUNT" >/dev/null
    FAKESMC_KEXT="$WORK/FakeSMC-32.kext"
fi

echo "Assembling the EFI folder..."
OC_SOURCE="$WORK/opencore/X64/EFI"
EFI="$WORK/EFI"
OC="$EFI/OC"
mkdir -p "$EFI/BOOT" "$OC/ACPI" "$OC/Drivers" "$OC/Kexts" "$OC/Tools" "$OC/Resources/Font" "$OC/Resources/Label" "$OC/Resources/Image/Acidanthera" "$OC/Resources/Audio"
cp "$OC_SOURCE/BOOT/BOOTx64.efi" "$EFI/BOOT/"
# Hides the OPENCORE volume from the picker: as the default entry, it would start OpenCore again and halt
printf "Disabled" > "$EFI/BOOT/.contentVisibility"
cp "$OC_SOURCE/OC/OpenCore.efi" "$OC/"
for driver in OpenHfsPlus OpenPartitionDxe OpenRuntime ResetNvramEntry OpenCanopy; do
    cp "$OC_SOURCE/OC/Drivers/$driver.efi" "$OC/Drivers/"
done
cp "$OC_SOURCE/OC/Tools/OpenShell.efi" "$OC/Tools/"
cp -R "$WORK/lilu/Lilu.kext" "$WORK/virtualsmc/Kexts/VirtualSMC.kext" "$WORK/plugin/SMCMacMulator.kext" "$FAKESMC_KEXT" "$OC/Kexts/"
cp "$WORK/ocbinarydata/Resources/Font/"Font_*x.* "$OC/Resources/Font/"
cp "$WORK/ocbinarydata/Resources/Label/"* "$OC/Resources/Label/"
cp -R "$WORK/ocbinarydata/Resources/Image/Acidanthera/GoldenGate" "$OC/Resources/Image/Acidanthera/"
cp "$ROOT/opencore/config.plist" "$OC/"

echo "Creating the disk image..."
hdiutil create -size "$IMAGE_SIZE" -layout GPTSPUD -fs "MS-DOS FAT16" -volname OPENCORE "$WORK/opencore.dmg" >/dev/null
hdiutil attach -nobrowse -noverify -mountpoint "$MOUNT" "$WORK/opencore.dmg" >/dev/null
COPYFILE_DISABLE=1 cp -R "$EFI" "$MOUNT/"
rm -rf "$MOUNT/.fseventsd" "$MOUNT/.Spotlight-V100" "$MOUNT/.Trashes"
find "$MOUNT" -name '._*' -delete
hdiutil detach "$MOUNT" >/dev/null
rmdir "$MOUNT"

hdiutil convert "$WORK/opencore.dmg" -format UDTO -o "$WORK/OPENCORE" >/dev/null
mv "$WORK/OPENCORE.cdr" "$WORK/OPENCORE.img"

rm -f "$DEST"
(cd "$WORK" && zip -q -X -9 "$DEST" OPENCORE.img)
echo "Done: $DEST"
