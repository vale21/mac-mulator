#!/bin/sh
#
# Builds SMCMacMulator.kext, the VirtualSMC plugin that gives the sensors of the Mac to Intel macOS guests.
# scripts/build_opencore_image.sh runs it, and puts the kext in the OpenCore image.
#
#   build.sh <MacKernelSDK folder> <Lilu.kext of a DEBUG release, which has the headers> <VirtualSMC sources> <output folder>
#
# Requires: Xcode
set -e

VERSION="1.1.0"
# The oldest macOS of MacMulator Tools, which send the values: opencore/config.plist loads the kext from there on too
DEPLOYMENT_TARGET="12.0"

if [ $# -ne 4 ]; then
    echo "usage: $0 <MacKernelSDK> <Lilu.kext> <VirtualSMC sources> <output folder>" >&2
    exit 1
fi
KERNEL_SDK="$1"
LILU="$2"
VIRTUALSMC="$3"
OUTPUT="$4"
HERE="$(cd "$(dirname "$0")" && pwd)"
KEXT="$OUTPUT/SMCMacMulator.kext"
OBJECTS="$OUTPUT/SMCMacMulator.build"

rm -rf "$KEXT" "$OBJECTS"
mkdir -p "$KEXT/Contents/MacOS" "$OBJECTS"
sed "s/__VERSION__/$VERSION/g" "$HERE/Info.plist" > "$KEXT/Contents/Info.plist"

# What Xcode generates for a kernel extension
cat > "$OBJECTS/info.c" <<EOF
#include <mach/mach_types.h>
extern kern_return_t _start(kmod_info_t *ki, void *data);
extern kern_return_t _stop(kmod_info_t *ki, void *data);
extern kern_return_t SMCMacMulator_kern_start(kmod_info_t *ki, void *data);
extern kern_return_t SMCMacMulator_kern_stop(kmod_info_t *ki, void *data);
__attribute__((visibility("default"))) KMOD_EXPLICIT_DECL(it.valedev.MacMulator.SMCMacMulator, "$VERSION", _start, _stop)
__private_extern__ kmod_start_func_t *_realmain = SMCMacMulator_kern_start;
__private_extern__ kmod_stop_func_t *_antimain = SMCMacMulator_kern_stop;
__private_extern__ int _kext_apple_cc = __APPLE_CC__;
EOF

# The headers of the other projects are system ones: their warnings are not ours
COMMON="-arch x86_64 -mmacosx-version-min=$DEPLOYMENT_TARGET -mkernel -fno-builtin -fno-common -fno-stack-protector -Os -nostdinc -Wall -Werror
    -DKERNEL -DKERNEL_PRIVATE -DDRIVER_PRIVATE -DAPPLE -DNeXT"
xcrun clang $COMMON -isystem "$KERNEL_SDK/Headers" -c "$OBJECTS/info.c" -o "$OBJECTS/info.o"
for SOURCE in SMCMacMulator Battery; do
    xcrun clang++ $COMMON -std=c++14 -fapple-kext -fno-rtti -fno-exceptions -fvisibility=hidden \
        -DPRODUCT_NAME=SMCMacMulator -DMODULE_VERSION="$VERSION" \
        -isystem "$LILU/Contents/Resources" -isystem "$VIRTUALSMC" -isystem "$KERNEL_SDK/Headers" \
        -c "$HERE/$SOURCE.cpp" -o "$OBJECTS/$SOURCE.o"
done
xcrun clang++ -arch x86_64 -mmacosx-version-min="$DEPLOYMENT_TARGET" -nostdlib -static -Xlinker -kext -Xlinker -no_uuid \
    "$OBJECTS/info.o" "$OBJECTS/SMCMacMulator.o" "$OBJECTS/Battery.o" -L"$KERNEL_SDK/Library/x86_64" -lkmod \
    -o "$KEXT/Contents/MacOS/SMCMacMulator"
xcrun strip -x -S "$KEXT/Contents/MacOS/SMCMacMulator"
rm -rf "$OBJECTS"
echo "Built $KEXT"
