#!/bin/sh
# Build am_core and am_render for Android and place the .so files where Gradle packages them,
# then copy Alight Motion's effect and shape XML and the text fonts (from the git-ignored re/ folder)
# into the app.
# Needs: rustup targets aarch64-linux-android armv7-linux-androideabi x86_64-linux-android,
# cargo-ndk, and libclang on the host (rquickjs generates its Android bindings with bindgen).
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
: "${ANDROID_NDK_HOME:=$(ls -d "$HOME"/Library/Android/sdk/ndk/* 2>/dev/null | sort -V | tail -1)}"
export ANDROID_NDK_HOME
for crate in core render; do
  (cd "$root/$crate" && cargo ndk -P 26 -t arm64-v8a -t armeabi-v7a -t x86_64 \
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
# Images effects sample (`<texture src>`), at their paths under effects/.
grep -ho '<texture[^>]* src="[^"]*"' "$src/effects"/*.xml | sed -E 's/.* src="([^"]*)".*/\1/' | sort -u |
  while read -r f; do
    mkdir -p "$dst/effects/$(dirname "$f")"
    cp "$src/effects/$f" "$dst/effects/$f"
  done
# Fonts text layers name (AM's default Roboto); see render/src/text.rs `font_file`.
mkdir -p "$dst/fonts"
cp "$src/fonts"/*.ttf "$dst/fonts/"
# AM's own icons, only those the app's Dart code names: quoted ic_* and ac_* drawable names and
# add_layer_button. Resources come from apktool's decode of the base APK.
[ -d "$root/re/res-out/res" ] || apktool d -s -f "$(ls "$root"/re/apk/*/base.apk | tail -1)" -o "$root/re/res-out"
names=$(grep -rhoE "'((ic|ac|cap|join)_[a-z0-9_]+|add_layer_button)'" "$root/app/lib" | tr -d "'" | sort -u | paste -sd, -)
python3 "$root/tools/am_icons.py" --only "$names" "$root/re/res-out/res" "$dst/icons"
# Space Grotesk, the face of AM's project list, for the app's own start screen (pubspec fonts).
mkdir -p "$dst/ui-fonts"
cp "$root"/re/res-out/res/font/spacegrotesk_*.ttf "$dst/ui-fonts/"
