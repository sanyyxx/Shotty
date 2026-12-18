#!/bin/bash
# Перерисовать иконку из Icon/IconGenerator.swift и собрать Icon/Shotty.icns
set -euo pipefail
cd "$(dirname "$0")/.."
TMP=$(mktemp -d)
swiftc -O Icon/IconGenerator.swift -o "$TMP/gen"
"$TMP/gen" 3 Icon/icon-1024.png
IS="$TMP/Shotty.iconset"; mkdir -p "$IS"
for s in 16 32 128 256 512; do
  sips -z $s $s Icon/icon-1024.png --out "$IS/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) Icon/icon-1024.png --out "$IS/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$IS" -o Icon/Shotty.icns
rm -rf "$TMP"
echo "OK: Icon/Shotty.icns"
