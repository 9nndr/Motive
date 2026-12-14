# Build am_core and am_render for Windows, build the Flutter app, and put both DLLs and ffmpeg
# beside motive.exe, where lib/core/am_core.dart, am_render.dart and render/src/lib.rs look first.
# Needs Rust (MSVC), Flutter, and Visual Studio with "Desktop development with C++". ffmpeg.exe
# and ffprobe.exe come from $env:FFMPEG_DIR (a downloaded build's bin folder) or from PATH.
# App assets (app/assets/am) are not in git: copy them from a machine that has them.
# Usage: powershell -ExecutionPolicy Bypass -File tools\build_windows.ps1 [release|profile|debug]
param([ValidateSet("release", "profile", "debug")][string]$Mode = "release")
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot

if (-not (Test-Path "$root\app\assets\am\effects")) {
  throw "app\assets\am is missing: copy it from the Mac, it is not in git"
}
foreach ($crate in "core", "render") {
  Push-Location "$root\$crate"
  cargo build --release --lib
  if ($LASTEXITCODE) { throw "cargo build failed in $crate" }
  Pop-Location
}
Push-Location "$root\app"
flutter build windows "--$Mode"
if ($LASTEXITCODE) { throw "flutter build windows failed" }
Pop-Location

$out = "$root\app\build\windows\x64\runner\" + $Mode.Substring(0, 1).ToUpper() + $Mode.Substring(1)
foreach ($crate in "core", "render") {
  Copy-Item "$root\$crate\target\release\am_$crate.dll" $out
}
foreach ($tool in "ffmpeg", "ffprobe") {
  $src = if ($env:FFMPEG_DIR) { Join-Path $env:FFMPEG_DIR "$tool.exe" }
         else { (Get-Command "$tool.exe" -ErrorAction SilentlyContinue).Source }
  if ($src -and (Test-Path $src)) {
    # A package manager's shim on PATH only works where it was installed: copy the real file.
    $item = Get-Item $src
    if ($item.LinkType) { $src = $item.Target }
    Copy-Item $src $out
  } else {
    Write-Warning "$tool.exe not found (set FFMPEG_DIR): video, sound and export will not work"
  }
}
Write-Output "$out\motive.exe"
