#!/bin/bash
# Перерисовать картинки для README (docs/screenshots) из настоящих окон Shotty поверх стоковых обоев macOS.
# История и настройки тестовые, во временной папке — личные снимки в картинки не попадают.
# Нужен ffmpeg (brew install ffmpeg) для демо-GIF. Первый аргумент — другие обои (по умолчанию Sonoma).
set -euo pipefail
cd "$(dirname "$0")/.."
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
mkdir -p docs/screenshots "$TMP/home/Library/Preferences" "$TMP/frames"
cp scripts/docs/RenderDocs.swift "$TMP/main.swift"
swiftc -swift-version 5 -target "$(uname -m)-apple-macos15.0" \
  -framework AppKit -framework Carbon -framework Vision -framework ServiceManagement -framework ScreenCaptureKit \
  -framework AVFoundation -framework CoreMedia -framework VisionKit \
  $(ls Sources/*.swift | grep -v '/main.swift$') "$TMP/main.swift" -o "$TMP/render"
CFFIXED_USER_HOME="$TMP/home" "$TMP/render" "$PWD/docs/screenshots" "$TMP/frames" "${1:-/System/Library/Desktop Pictures/Sonoma.heic}"
ffmpeg -loglevel error -y -framerate 25 -i "$TMP/frames/f%04d.png" \
  -vf "fps=25,split[a][b];[a]palettegen=max_colors=192:stats_mode=diff[p];[b][p]paletteuse=dither=sierra2_4a:diff_mode=rectangle" \
  docs/screenshots/demo.gif
ls -lh docs/screenshots
