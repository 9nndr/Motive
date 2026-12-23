#!/bin/sh
# Build am_core and am_render for the iOS Simulator, build the Flutter app, and put both libraries
# in the app's Frameworks folder, where lib/core/am_core.dart and am_render.dart look.
# Needs: rustup target aarch64-apple-ios-sim. App assets come from build_android_core.sh.
# shortcut: simulator only; an iPhone needs target aarch64-apple-ios and the team's signature on
# both libraries.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
target=aarch64-apple-ios-sim
# render/src/os/mac.m reads files with AVSampleCursor, iOS 16's.
export IPHONEOS_DEPLOYMENT_TARGET=16.0
for crate in core render; do
  (cd "$root/$crate" && cargo build --release --lib --target $target)
done
cd "$root/app"
flutter build ios --simulator --debug
app=build/ios/iphonesimulator/Runner.app
for crate in core render; do
  lib="$app/Frameworks/libam_$crate.dylib"
  cp "$root/$crate/target/$target/release/libam_$crate.dylib" "$lib"
  install_name_tool -id "@rpath/libam_$crate.dylib" "$lib"
  codesign --force --sign - "$lib"
done
codesign --force --sign - --preserve-metadata=entitlements "$app"
echo "$app"
