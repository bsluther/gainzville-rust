#!/usr/bin/env bash
# Packages the release dylibs cargo already built into
# swift-app/Frameworks/GvFfi.xcframework, as a dynamic framework per platform.
# Called by regen-bindings.sh and rebuild-xcframework.sh after their cargo
# builds; run it alone to repackage without rebuilding.
#
# Why a dynamic framework and not a static library: Xcode Previews link an
# app's object files and static archives themselves, in memory, and leave
# dynamic libraries to dyld. Linked that way, the bundled SQLite crashed every
# preview at the first sqlite3_open_v2 (its code was never mapped). As a
# framework the Rust core and SQLite are loaded by dyld in previews, as they
# are in the app. Full account, and what was used before:
# docs/swift-architecture/rust-core-dynamic-framework.md
#
# The framework carries only the binary. Swift finds the C header and module
# map in swift-app/Frameworks/ (SWIFT_INCLUDE_PATHS).
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$REPO_ROOT"

NAME=GvFfi
BUNDLE_ID=com.gainzville.GvFfi
STAGE=target/xcframework-stage
OUT=swift-app/Frameworks/$NAME.xcframework

# The minimum OS version the linker recorded in a dylib (first slice).
min_os() {
  vtool -show-build "$1" | awk '$1 == "minos" { print $2; exit }'
}

# $1 = min-OS plist key and value, as plist XML lines.
info_plist() {
  cat <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key>
	<string>en</string>
	<key>CFBundleExecutable</key>
	<string>$NAME</string>
	<key>CFBundleIdentifier</key>
	<string>$BUNDLE_ID</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleName</key>
	<string>$NAME</string>
	<key>CFBundlePackageType</key>
	<string>FMWK</string>
	<key>CFBundleShortVersionString</key>
	<string>1.0</string>
	<key>CFBundleVersion</key>
	<string>1</string>
$1
</dict>
</plist>
EOF
}

# iOS and simulator frameworks are flat: GvFfi.framework/{GvFfi,Info.plist}.
# $1 = dylib, $2 = stage subdirectory.
ios_framework() {
  local fw="$STAGE/$2/$NAME.framework"
  mkdir -p "$fw"
  cp "$1" "$fw/$NAME"
  # cargo records the build path as the install name; an embedded framework
  # is found through the app's rpath.
  install_name_tool -id "@rpath/$NAME.framework/$NAME" "$fw/$NAME" 2>/dev/null
  info_plist "	<key>MinimumOSVersion</key>
	<string>$(min_os "$fw/$NAME")</string>" > "$fw/Info.plist"
  # install_name_tool invalidated the linker's signature. Xcode signs again
  # when it embeds the framework.
  codesign --force --sign - "$fw"
}

# macOS frameworks are versioned, with symlinks at the top level.
# $1 = dylib, $2 = stage subdirectory.
macos_framework() {
  local fw="$STAGE/$2/$NAME.framework"
  mkdir -p "$fw/Versions/A/Resources"
  cp "$1" "$fw/Versions/A/$NAME"
  install_name_tool -id "@rpath/$NAME.framework/Versions/A/$NAME" "$fw/Versions/A/$NAME" 2>/dev/null
  info_plist "	<key>LSMinimumSystemVersion</key>
	<string>$(min_os "$fw/Versions/A/$NAME")</string>" > "$fw/Versions/A/Resources/Info.plist"
  ln -s A "$fw/Versions/Current"
  ln -s "Versions/Current/$NAME" "$fw/$NAME"
  ln -s Versions/Current/Resources "$fw/Resources"
  codesign --force --sign - "$fw"
}

echo "==> Packaging dynamic frameworks..."
rm -rf "$STAGE"
mkdir -p "$STAGE/macos"
lipo -create \
  target/aarch64-apple-darwin/release/libgv_ffi.dylib \
  target/x86_64-apple-darwin/release/libgv_ffi.dylib \
  -output "$STAGE/macos/libgv_ffi.dylib"

ios_framework   target/aarch64-apple-ios/release/libgv_ffi.dylib     ios
ios_framework   target/aarch64-apple-ios-sim/release/libgv_ffi.dylib ios-simulator
macos_framework "$STAGE/macos/libgv_ffi.dylib"                       macos

echo "==> Assembling XCFramework..."
rm -rf "$OUT"
xcodebuild -create-xcframework \
  -framework "$STAGE/ios/$NAME.framework" \
  -framework "$STAGE/ios-simulator/$NAME.framework" \
  -framework "$STAGE/macos/$NAME.framework" \
  -output "$OUT"
