#!/bin/sh
# Build am_core for Android and place the .so files where Gradle packages them.
# Needs: rustup targets aarch64-linux-android armv7-linux-androideabi x86_64-linux-android, cargo-ndk.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
: "${ANDROID_NDK_HOME:=$(ls -d "$HOME"/Library/Android/sdk/ndk/* 2>/dev/null | sort -V | tail -1)}"
export ANDROID_NDK_HOME
cd "$root/core"
cargo ndk -t arm64-v8a -t armeabi-v7a -t x86_64 \
  -o "$root/app/android/app/src/main/jniLibs" build --release
