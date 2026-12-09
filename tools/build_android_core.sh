#!/bin/sh
# Build am_core and am_render for Android and place the .so files where Gradle packages them,
# then copy Alight Motion's effect and shape XML (from the git-ignored re/ folder) into the app.
# Needs: rustup targets aarch64-linux-android armv7-linux-androideabi x86_64-linux-android,
# cargo-ndk, and libclang on the host (rquickjs generates its Android bindings with bindgen).
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
: "${ANDROID_NDK_HOME:=$(ls -d "$HOME"/Library/Android/sdk/ndk/* 2>/dev/null | sort -V | tail -1)}"
export ANDROID_NDK_HOME
for crate in core render; do
  (cd "$root/$crate" && cargo ndk -t arm64-v8a -t armeabi-v7a -t x86_64 \
    -o "$root/app/android/app/src/main/jniLibs" build --release --lib)
done
src="$root/re/extracted/assets"
dst="$root/app/assets/am"
[ -d "$src/effects" ] || { echo "missing $src: extract the AM APK first" >&2; exit 1; }
rm -rf "$dst"
for d in effects shapes; do
  mkdir -p "$dst/$d"
  cp "$src/$d"/*.xml "$dst/$d/"
done
