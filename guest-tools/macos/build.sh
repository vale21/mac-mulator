#!/bin/zsh
#
# Builds MacMulator Tools for macOS in build/out: macmulator-tools-macos.img, a disk named "MacMulator Tools" with
# Install.pkg and Uninstall.pkg, and its zip, which the "Embed MacMulator Tools" build phase
# (scripts/embed_macmulator_tools.sh) copies into the app.
#
#   ./build.sh [version] [build number] [enthusiast]
#
# With "enthusiast", for that flavor of MacMulator, the tools also give the battery, the temperatures and the fans of the
# Mac to Intel Qemu VMs, through a plugin in the OpenCore image (agent/smc-sensors.h), and go in build/out-enthusiast.
# The App Store flavor has no OpenCore. Both only use public API.
#
# Install.pkg holds the SPICE agent for macOS (copy and paste with the Mac), built from source from UTM's fork of
# spice-vdagent, https://github.com/utmapp/vd_agent, as UTM's own CI builds it: GLib and gettext as static libraries
# for arm64 and x86_64, then the Xcode project of vd_agent. The sources and libraries are cached in
# ~/Library/Caches/MacMulator/guest-tools-macos, the binaries in build: later builds only make the package and the disc
# again.
#
# The version is the one of MacMulator, e.g. "1.0.0 Beta 29" and 484: the disc and
# /Library/Application Support/MacMulator Tools/VERSION have "1.0.0 Beta 29 (484)", the file MacMulator reads in the
# guest; the package version is 1.0.0.484.
#
# Signing, both optional, with identities of the keychain:
#   MACMULATOR_APPLICATION_IDENTITY  a "Developer ID Application" identity for the binaries (ad hoc otherwise)
#   MACMULATOR_INSTALLER_IDENTITY    a "Developer ID Installer" identity for Install.pkg. Unsigned, macOS only opens
#                                    it from System Settings > Privacy & Security > Open Anyway
#
# Requires: Xcode, and brew install meson ninja pkgconf

set -euo pipefail

# The "Embed MacMulator Tools" build phase passes the build settings of MacMulator (ARCHS, SDKROOT...) in the
# environment, which would change how GLib and vd_agent build
if [[ -n "${TARGET_BUILD_DIR:-}" ]]; then
    exec env -i PATH="$PATH" HOME="$HOME" TMPDIR="${TMPDIR:-/tmp}" DEVELOPER_DIR="${DEVELOPER_DIR:-}" \
        MACMULATOR_APPLICATION_IDENTITY="${MACMULATOR_APPLICATION_IDENTITY:-}" \
        MACMULATOR_INSTALLER_IDENTITY="${MACMULATOR_INSTALLER_IDENTITY:-}" \
        /bin/zsh "$0" "$@"
fi
[[ -n "${DEVELOPER_DIR:-}" ]] || unset DEVELOPER_DIR
# Within Xcode the PATH has the clang of the toolchain, not the /usr/bin/clang shim: without SDKROOT (removed above)
# it finds no system headers at all, and every configure check of GLib fails
export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"

MARKETING_VERSION="${1:-0.0.0}"
BUILD_NUMBER="${2:-0}"
FLAVOR="${3:-}"
if [[ -n "$FLAVOR" && "$FLAVOR" != enthusiast ]]; then
    echo "error: unknown flavor $FLAVOR" >&2
    exit 1
fi
VERSION="$MARKETING_VERSION ($BUILD_NUMBER)"
NUMBERS=(${(s:.:)${MARKETING_VERSION%%[^0-9.]*}} 0 0 0)
PACKAGE_VERSION="${NUMBERS[1]:-0}.${NUMBERS[2]:-0}.${NUMBERS[3]:-0}.${BUILD_NUMBER//[^0-9]/}"
PACKAGE_ID="it.valedev.MacMulator.tools"

VD_AGENT_URL="https://github.com/utmapp/vd_agent"
VD_AGENT_TAG="v0.22.1-2"
VD_AGENT_COMMIT="b0b83b7f07b613f0b1e516b08d677c480fb62005"
# The versions and checksums of UTM's CI (.github/workflows/build.yaml of vd_agent)
GLIB_VERSION="2.90.0"
GLIB_SHA256="17d15cac2af80a33271127408e0abc2748eb297c595c2a26409e81e14e7d1b8f"
GETTEXT_VERSION="1.0"
GETTEXT_SHA256="71132a3fb71e68245b8f2ac4e9e97137d3e5c02f415636eb508ae607bc01add7"
ARCHS=(arm64 x86_64)
# The oldest macOS of the guests that get the tools: Monterey, in Intel Qemu VMs and Apple VMs. The
# libraries must not need a later macOS than the binaries
export MACOSX_DEPLOYMENT_TARGET="12.0"

HERE="${0:A:h}"
BUILD="$HERE/build"
# gettext's makefiles and libtool break on paths with spaces, which the folder of the repository may have: the sources
# and the libraries are in the cache folder of the user
WORK="$HOME/Library/Caches/MacMulator/guest-tools-macos"
if [[ "$WORK" == *" "* ]]; then
    echo "error: MacMulator Tools for macOS can't build in $WORK, which has spaces in its path" >&2
    exit 1
fi
mkdir -p "$BUILD" "$WORK"
SOURCES="$WORK/sources"
DEPS="$WORK/deps/glib-$GLIB_VERSION-gettext-$GETTEXT_VERSION"
VD_AGENT="$SOURCES/vd_agent"
ARCHIVE="$BUILD/vd_agent-$VD_AGENT_COMMIT.xcarchive"
ROOT="$BUILD/root"
STAGE="$BUILD/stage"
OUT="$BUILD/out${FLAVOR:+-$FLAVOR}"

# "error:" lines show up in Xcode's issues: the "Embed MacMulator Tools" build phase runs this script
missing=()
for tool in meson ninja pkgconf; do
    command -v $tool >/dev/null || missing+=($tool)
done
if (( ${#missing} )); then
    echo "error: MacMulator Tools for macOS needs Homebrew's ${(j:, :)missing} to build. Install with: brew install ${missing}" >&2
    exit 1
fi

# logged <log> <command...>: the builds of GLib and vd_agent print hundreds of warnings of their own, and xcodebuild
# "error:" lines for commands that only warned, which Xcode would list as errors of MacMulator
logged() {
    local log="$1"
    shift
    if ! "$@" >"$log" 2>&1; then
        tail -40 "$log" >&2
        echo "error: $1 failed, see $log" >&2
        exit 1
    fi
}

# download <sha256> <file> <url>...: the URLs are tried in order, until one gives the expected checksum
download() {
    local sha256="$1" file="$2" url
    shift 2
    [[ -f "$file" ]] && [[ "$(shasum -a 256 "$file" | cut -d' ' -f1)" == "$sha256" ]] && return
    for url in "$@"; do
        echo "Downloading $url"
        if curl -fsSL --retry 5 --retry-all-errors --retry-delay 10 --connect-timeout 30 -o "$file" "$url" \
            && [[ "$(shasum -a 256 "$file" | cut -d' ' -f1)" == "$sha256" ]]; then
            return
        fi
        echo "Could not download $url with the expected checksum"
        rm -f "$file"
    done
    echo "error: could not download ${file:t} from $*" >&2
    exit 1
}

build_gettext() {
    local arch=$1 prefix="$DEPS/$1"
    rm -rf "$SOURCES/gettext-$GETTEXT_VERSION"
    tar xf "$SOURCES/gettext-$GETTEXT_VERSION.tar.xz" -C "$SOURCES"
    (
        cd "$SOURCES/gettext-$GETTEXT_VERSION/gettext-runtime"
        ./configure --quiet --host="${arch/arm64/aarch64}-apple-darwin" --prefix="$prefix" --enable-static --disable-shared \
            --with-included-gettext --disable-java --disable-csharp --disable-libasprintf --without-libintl-prefix \
            --without-libiconv-prefix CC="clang -arch $arch"
        make -s -C intl -j"$(sysctl -n hw.ncpu)"
        make -s -C intl install
    )
}

build_glib() {
    local arch=$1 prefix="$DEPS/$1" sdk="$(xcrun --sdk macosx --show-sdk-path)"
    mkdir -p "$prefix/lib/pkgconfig"
    cat >"$prefix/lib/pkgconfig/libffi.pc" <<EOF
Name: libffi
Description: Library supporting Foreign Function Interfaces
Version: 3.4
Cflags: -I$sdk/usr/include/ffi
Libs: -lffi
EOF
    # The other architecture's binaries can't run here without Rosetta
    local needs_exe_wrapper=true
    [[ "$arch" == "$(uname -m)" ]] && needs_exe_wrapper=false
    cat >"$WORK/cross-$arch.ini" <<EOF
[binaries]
c = ['clang', '-arch', '$arch']
cpp = ['clang++', '-arch', '$arch']
objc = ['clang', '-arch', '$arch']
ar = 'ar'
strip = 'strip'
pkg-config = 'pkg-config'

[built-in options]
c_args = ['-I$prefix/include', '-Werror=unguarded-availability-new']
cpp_args = ['-I$prefix/include']
objc_args = ['-I$prefix/include', '-Werror=unguarded-availability-new']
c_link_args = ['-L$prefix/lib']
cpp_link_args = ['-L$prefix/lib']
objc_link_args = ['-L$prefix/lib']

[properties]
needs_exe_wrapper = $needs_exe_wrapper
pkg_config_libdir = ['$prefix/lib/pkgconfig']
has_function_pipe2 = false

[host_machine]
system = 'darwin'
subsystem = 'macos'
kernel = 'xnu'
cpu_family = '${arch/arm64/aarch64}'
cpu = '${arch/arm64/aarch64}'
endian = 'little'
EOF
    rm -rf "$WORK/glib-build-$arch"
    meson setup "$WORK/glib-build-$arch" "$SOURCES/glib-$GLIB_VERSION" --cross-file "$WORK/cross-$arch.ini" \
        --prefix="$prefix" --buildtype=release --default-library=static --wrap-mode=nofallback \
        --force-fallback-for=libpcre2-8 -Dbsymbolic_functions=false -Ddtrace=disabled -Dintrospection=disabled \
        -Dnls=disabled -Dman-pages=disabled -Ddocumentation=false -Dtests=false
    meson compile -C "$WORK/glib-build-$arch"
    meson install -C "$WORK/glib-build-$arch"
}

mkdir -p "$SOURCES"

# Static GLib and gettext for each architecture, built once
for arch in $ARCHS; do
    [[ -f "$DEPS/$arch/lib/libglib-2.0.a" ]] && continue
    # ftp.gnu.org is often unreachable from CI machines: ftpmirror.gnu.org redirects to a nearby mirror
    download "$GETTEXT_SHA256" "$SOURCES/gettext-$GETTEXT_VERSION.tar.xz" \
        "https://ftpmirror.gnu.org/gnu/gettext/gettext-$GETTEXT_VERSION.tar.xz" \
        "https://ftp.gnu.org/gnu/gettext/gettext-$GETTEXT_VERSION.tar.xz"
    download "$GLIB_SHA256" "$SOURCES/glib-$GLIB_VERSION.tar.xz" \
        "https://download.gnome.org/sources/glib/${GLIB_VERSION%.*}/glib-$GLIB_VERSION.tar.xz"
    if [[ ! -d "$SOURCES/glib-$GLIB_VERSION" ]]; then
        tar xf "$SOURCES/glib-$GLIB_VERSION.tar.xz" -C "$SOURCES"
        # girepository is unused and requires macOS 10.15
        sed -i '' "/^subdir('girepository')$/d" "$SOURCES/glib-$GLIB_VERSION/meson.build"
    fi
    echo "Building gettext $GETTEXT_VERSION and GLib $GLIB_VERSION for $arch"
    rm -rf "$DEPS/$arch"
    logged "$BUILD/gettext-$arch.log" build_gettext $arch
    logged "$BUILD/glib-$arch.log" build_glib $arch
done

# The sources of vd_agent: also needed with a cached archive, for the launchd jobs
if [[ "$(git -C "$VD_AGENT" rev-parse HEAD 2>/dev/null)" != "$VD_AGENT_COMMIT" ]]; then
    rm -rf "$VD_AGENT"
    git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$VD_AGENT_TAG" "$VD_AGENT_URL" "$VD_AGENT"
    if [[ "$(git -C "$VD_AGENT" rev-parse HEAD)" != "$VD_AGENT_COMMIT" ]]; then
        echo "error: the tag $VD_AGENT_TAG of $VD_AGENT_URL is not the expected commit $VD_AGENT_COMMIT" >&2
        exit 1
    fi
fi

# vd_agent, built once per commit
if [[ ! -d "$ARCHIVE" ]]; then
    echo "Building vd_agent $VD_AGENT_TAG"
    rm -rf "$BUILD"/vd_agent-*.xcarchive(N)
    logged "$BUILD/vd_agent.log" xcodebuild archive -quiet -project "$VD_AGENT/vd_agent.xcodeproj" -scheme vd_agent -archivePath "$ARCHIVE" \
        -derivedDataPath "$BUILD/DerivedData" -destination "generic/platform=macOS" ARCHS="$ARCHS" ONLY_ACTIVE_ARCH=NO \
        MACOSX_DEPLOYMENT_TARGET="$MACOSX_DEPLOYMENT_TARGET" \
        GLIB_ARM64_PREFIX="$DEPS/arm64" GLIB_X86_64_PREFIX="$DEPS/x86_64" \
        CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM=
fi

rm -rf "$ROOT" "$STAGE" "$OUT"
mkdir -p "$ROOT/usr/local/bin" "$ROOT/Library/LaunchDaemons" "$ROOT/Library/LaunchAgents" "$STAGE" "$OUT"
for binary in spice-vdagent spice-vdagentd; do
    cp "$ARCHIVE/Products/usr/local/bin/$binary" "$ROOT/usr/local/bin/"
    # The identifiers of UTM's package; ad hoc without a Developer ID Application identity
    if [[ -n "${MACMULATOR_APPLICATION_IDENTITY:-}" ]]; then
        TIMESTAMP=(--timestamp)
    else
        TIMESTAMP=()
    fi
    codesign --sign "${MACMULATOR_APPLICATION_IDENTITY:--}" --force --identifier "com.redhat.${binary/-/.}" --options runtime \
        "${TIMESTAMP[@]}" "$ROOT/usr/local/bin/$binary"
done
cp "$VD_AGENT/data/com.redhat.spice.vdagentd.plist" "$ROOT/Library/LaunchDaemons/"
cp "$VD_AGENT/data/com.redhat.spice.vdagent.plist" "$ROOT/Library/LaunchAgents/"
SUPPORT="$ROOT/Library/Application Support/MacMulator Tools"
mkdir -p "$SUPPORT"
printf '%s\n' "$VERSION" > "$SUPPORT/VERSION"
install -m 755 "$HERE/uninstall.sh" "$SUPPORT/uninstall.sh"
# Answers MacMulator with the version on vsock, as Apple VMs have no guest agent
xcrun --sdk macosx clang -isysroot "$(xcrun --sdk macosx --show-sdk-path)" -O2 -Wall -Werror -arch arm64 -arch x86_64 \
    -mmacosx-version-min="$MACOSX_DEPLOYMENT_TARGET" \
    -o "$SUPPORT/macmulator-tools-agent" "$HERE/agent/macmulator-tools-agent.c"
codesign --sign "${MACMULATOR_APPLICATION_IDENTITY:--}" --force --identifier "$PACKAGE_ID.agent" --options runtime \
    "${TIMESTAMP[@]}" "$SUPPORT/macmulator-tools-agent"
cp "$HERE/agent/$PACKAGE_ID.agent.plist" "$ROOT/Library/LaunchDaemons/"
# Keeps the sensors of the Mac that MacMulator sends (vsock in Apple VMs, a virtio serial port in Qemu VMs)
SENSORS_SOURCES=("$HERE/agent/macmulator-sensors-agent.c")
if [[ "$FLAVOR" == enthusiast ]]; then
    SENSORS_SOURCES+=("$HERE/agent/smc-sensors.c" -DSMC_SENSORS -framework IOKit -framework CoreFoundation)
fi
xcrun --sdk macosx clang -isysroot "$(xcrun --sdk macosx --show-sdk-path)" -O2 -Wall -Werror -arch arm64 -arch x86_64 \
    -mmacosx-version-min="$MACOSX_DEPLOYMENT_TARGET" \
    -o "$SUPPORT/macmulator-sensors-agent" $SENSORS_SOURCES
codesign --sign "${MACMULATOR_APPLICATION_IDENTITY:--}" --force --identifier "$PACKAGE_ID.sensors" --options runtime \
    "${TIMESTAMP[@]}" "$SUPPORT/macmulator-sensors-agent"
cp "$HERE/agent/$PACKAGE_ID.sensors.plist" "$ROOT/Library/LaunchDaemons/"
install -m 755 "$HERE/agent/macmulator-sensors" "$ROOT/usr/local/bin/macmulator-sensors"
# swift_app <app bundle> <module> <folder>: an app of <folder>/*.swift and the code shared by the apps, for both
# architectures, with the Info.plist and the localizations of the folder
SWIFT_FLAGS=()
if [[ "$FLAVOR" == enthusiast ]]; then
    SWIFT_FLAGS=(-D ENTHUSIAST)
fi
swift_app() {
    local app="$1" executable="${${1:t}%.app}"
    mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
    for arch in $ARCHS; do
        xcrun --sdk macosx swiftc -sdk "$SDKROOT" -O -warnings-as-errors "${SWIFT_FLAGS[@]}" -module-name "$2" \
            -target "$arch-apple-macos$MACOSX_DEPLOYMENT_TARGET" -o "$BUILD/$2-$arch" "$HERE/$3"/*.swift "$HERE"/shared/*.swift
    done
    lipo -create "$BUILD/$2"-${^ARCHS} -output "$app/Contents/MacOS/$executable"
    sed "s/__PACKAGE_VERSION__/$PACKAGE_VERSION/g" "$HERE/$3/Info.plist" > "$app/Contents/Info.plist"
    cp -R "$HERE/$3"/*.lproj "$app/Contents/Resources/"
}
sign_app() {
    codesign --sign "${MACMULATOR_APPLICATION_IDENTITY:--}" --force --options runtime "${TIMESTAMP[@]}" "$1"
}
# Shows the battery of the Mac in the menu bar
BATTERY_APP="$SUPPORT/MacMulator Battery.app"
swift_app "$BATTERY_APP" MacMulatorBattery battery
sign_app "$BATTERY_APP"
cp "$HERE/battery/$PACKAGE_ID.battery.plist" "$ROOT/Library/LaunchAgents/"
# Shows the temperatures and the fans of the Mac in the menu bar, which only the Enthusiast flavor sends
if [[ "$FLAVOR" == enthusiast ]]; then
    SENSORS_APP="$SUPPORT/MacMulator Sensors.app"
    swift_app "$SENSORS_APP" MacMulatorSensors sensors
    sign_app "$SENSORS_APP"
    cp "$HERE/sensors/$PACKAGE_ID.sensorsmenu.plist" "$ROOT/Library/LaunchAgents/"
fi
# Shows again the items of the menu bar that the user hid. Its icon is the standard one of MacMulator, in both flavors, as
# in Windows, with a wrench and a screwdriver (icon/make-icon.swift), compiled by actool as Xcode does for MacMulator
TOOLS_APP="$ROOT/Applications/MacMulator Tools.app"
mkdir -p "$ROOT/Applications"
swift_app "$TOOLS_APP" MacMulatorTools tools
xcrun --sdk macosx swiftc -O -warnings-as-errors -o "$BUILD/make-icon" "$HERE/icon/make-icon.swift"
"$BUILD/make-icon" "$HERE/../../Resources/Originals/Icon/icon/MacMulator.icon" "$BUILD/AppIcon.icon"
logged "$BUILD/actool.log" xcrun actool "$BUILD/AppIcon.icon" --compile "$TOOLS_APP/Contents/Resources" --app-icon AppIcon \
    --platform macosx --minimum-deployment-target "$MACOSX_DEPLOYMENT_TARGET" \
    --output-partial-info-plist "$BUILD/AppIcon-partial.plist"
sign_app "$TOOLS_APP"

# The App Store flavor embeds these tools: nothing in them may know of a kernel extension
if [[ "$FLAVOR" != enthusiast ]] && LC_ALL=C /usr/bin/grep -raqE "SMCMacMulator" "$ROOT"; then
    echo "error: MacMulator Tools for macOS use a kernel extension without the enthusiast flavor" >&2
    exit 1
fi

SIGN=()
if [[ -n "${MACMULATOR_INSTALLER_IDENTITY:-}" ]]; then
    SIGN=(--sign "$MACMULATOR_INSTALLER_IDENTITY")
else
    echo "warning: Install.pkg and Uninstall.pkg are not signed: set MACMULATOR_INSTALLER_IDENTITY to sign them (see guest-tools/macos/README.md)"
fi

# product <title> <package id> <component package> <product package>
product() {
    sed -e "s/__TITLE__/$1/g" -e "s/__PACKAGE_ID__/$2/g" -e "s/__PACKAGE_VERSION__/$PACKAGE_VERSION/g" \
        -e "s/__PACKAGE_FILE__/${3:t}/g" "$HERE/Distribution.xml" > "$BUILD/Distribution.xml"
    productbuild --quiet --distribution "$BUILD/Distribution.xml" --package-path "$BUILD" "${SIGN[@]}" "$4"
}

# By default Installer updates an app wherever it finds it, and keeps a newer one: launchd starts MacMulator Battery
# and MacMulator Sensors from here, and MacMulator Tools.app starts them: they have to be of the same version as the
# other tools
pkgbuild --quiet --analyze --root "$ROOT" "$BUILD/components.plist"
# One component for each app
i=0
while plutil -extract $i.RootRelativeBundlePath raw "$BUILD/components.plist" >/dev/null 2>&1; do
    plutil -replace $i.BundleIsRelocatable -bool NO "$BUILD/components.plist"
    plutil -replace $i.BundleIsVersionChecked -bool NO "$BUILD/components.plist"
    i=$((i + 1))
done
pkgbuild --quiet --root "$ROOT" --component-plist "$BUILD/components.plist" --scripts "$HERE/scripts" \
    --identifier "$PACKAGE_ID" --version "$PACKAGE_VERSION" \
    --install-location / "$BUILD/tools.pkg"
product "MacMulator Tools" "$PACKAGE_ID" "$BUILD/tools.pkg" "$STAGE/Install.pkg"

# Installs nothing: Installer runs uninstall.sh, as root, as its postinstall script
rm -rf "$BUILD/uninstall-scripts"
mkdir -p "$BUILD/uninstall-scripts"
install -m 755 "$HERE/uninstall.sh" "$BUILD/uninstall-scripts/postinstall"
pkgbuild --quiet --nopayload --scripts "$BUILD/uninstall-scripts" --identifier "$PACKAGE_ID.uninstall" \
    --version "$PACKAGE_VERSION" "$BUILD/uninstall.pkg"
product "Uninstall MacMulator Tools" "$PACKAGE_ID.uninstall" "$BUILD/uninstall.pkg" "$STAGE/Uninstall.pkg"

cp "$HERE/README.md" "$STAGE/"
printf '%s\n' "$VERSION" > "$STAGE/VERSION"
cp "$STAGE/VERSION" "$OUT/VERSION"

# HFS+ keeps the volume name. Raw, as Apple VMs attach images as USB drives, and 16 MB:
# Virtualization rejects some images of a few MB ("The disk image format is not recognized")
# A run that stopped halfway leaves it, and hdiutil does not overwrite it
rm -f "$BUILD/disc.cdr"
hdiutil create -quiet -size 16m -fs HFS+ -volname "MacMulator Tools" -srcfolder "$STAGE" -format UDTO -o "$BUILD/disc"
mv "$BUILD/disc.cdr" "$OUT/macmulator-tools-macos.img"
# AppDelegate.installToolsMenuBarClicked expects macmulator-tools-macos.img inside the zip
(cd "$OUT" && zip -q -X macmulator-tools-macos.img.zip macmulator-tools-macos.img)

echo "Built in $OUT:"
ls -lh "$OUT"
