#!/bin/zsh
#
# Builds the MacMulator Tools for Linux disc in build/out: macmulator-tools-linux.iso, and its zip, which the
# "Embed MacMulator Tools" build phase (scripts/embed_macmulator_tools.sh) copies into the app.
#
#   ./build.sh [version] [build number]
#
# The version is the one of MacMulator, e.g. "1.0.0 Beta 29" and 484: the disc has "1.0.0 Beta 29 (484)" in a VERSION
# file at its root, which install.sh copies to /usr/local/share/macmulator-tools/VERSION, the file MacMulator reads
# in the guest

set -euo pipefail

HERE="${0:A:h}"
BUILD="$HERE/build"
STAGE="$BUILD/stage"
OUT="$BUILD/out"

rm -rf "$STAGE" "$OUT"
mkdir -p "$STAGE" "$OUT"
# The disc keeps the permissions (Rock Ridge): the scripts are executable whatever the checkout gave them
install -m 755 "$HERE/install.sh" "$HERE/uninstall.sh" "$STAGE/"
install -m 644 "$HERE/README.md" "$STAGE/"
# The kernel module of the virtual battery of the Mac, built in the guest by DKMS
mkdir -p "$STAGE/dkms"
install -m 644 "$HERE/dkms/macmulator_power.c" "$HERE/dkms/dkms.conf" "$STAGE/dkms/"
printf '%s\n' "${1:-0.0.0} (${2:-0})" > "$STAGE/VERSION"
cp "$STAGE/VERSION" "$OUT/VERSION"

# ISO 9660 volume names are limited to upper case letters, digits and underscores, Joliet ones to 16 characters
hdiutil makehybrid -quiet -iso -joliet \
    -default-volume-name "MACMULATOR_TOOLS" -joliet-volume-name "MacMulator Tools" \
    -o "$OUT/macmulator-tools-linux.iso" "$STAGE"
# Apple VMs get the disc as a USB drive: attached live, images of a few hundred KB crash the guest or are rejected
# ("The disk image format is not recognized"), 16 MB ones work. The zeros cost nothing in the zip
truncate -s 16m "$OUT/macmulator-tools-linux.iso"
# AppDelegate.installToolsMenuBarClicked expects macmulator-tools-linux.iso inside the zip
(cd "$OUT" && zip -q -X macmulator-tools-linux.iso.zip macmulator-tools-linux.iso)

echo "Built in $OUT:"
ls -lh "$OUT"
