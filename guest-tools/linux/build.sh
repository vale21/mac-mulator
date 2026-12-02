#!/bin/zsh
#
# Builds the MacMulator Tools for Linux disc in build/out: macmulator-tools-linux.iso, and its zip, which the
# "Embed MacMulator Tools" build phase (scripts/embed_macmulator_tools.sh) copies into the app.
#
#   ./build.sh

set -euo pipefail

HERE="${0:A:h}"
BUILD="$HERE/build"
STAGE="$BUILD/stage"
OUT="$BUILD/out"

rm -rf "$STAGE" "$OUT"
mkdir -p "$STAGE" "$OUT"
cp "$HERE/install.sh" "$HERE/README.md" "$STAGE/"

# ISO 9660 volume names are limited to upper case letters, digits and underscores, Joliet ones to 16 characters
hdiutil makehybrid -quiet -iso -joliet \
    -default-volume-name "MACMULATOR_TOOLS" -joliet-volume-name "MacMulator Tools" \
    -o "$OUT/macmulator-tools-linux.iso" "$STAGE"
# AppDelegate.installToolsMenuBarClicked expects macmulator-tools-linux.iso inside the zip
(cd "$OUT" && zip -q -X macmulator-tools-linux.iso.zip macmulator-tools-linux.iso)

echo "Built in $OUT:"
ls -lh "$OUT"
