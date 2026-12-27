#!/bin/bash
# Bakes the native libraries' hashes into the Dart source, so the app can tell at startup whether
# the renderer it is running is the one this build shipped. Run after cargo-ndk and before
# `flutter build`.
set -eu
cd "$(dirname "$0")/.."
out=app/lib/build_hashes.dart
{
  echo "// Written at build time by tools/write_build_hashes.sh. Do not edit."
  echo "const Map<String, String> expectedLibSha256 = {"
  for f in app/android/app/src/main/jniLibs/*/*.so; do
    abi=$(basename "$(dirname "$f")")
    echo "  '$abi/$(basename "$f")': '$(sha256sum "$f" | cut -d' ' -f1)',"
  done
  echo "};"
} > "$out"
cat "$out"
