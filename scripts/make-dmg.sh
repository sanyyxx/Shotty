#!/bin/bash
# Собрать Shotty и упаковать в DMG для релиза: build/Shotty-<версия>.dmg
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION=$(cat VERSION)
./build.sh
ST=build/dmg
rm -rf "$ST"; mkdir -p "$ST"
cp -R build/Shotty.app "$ST/"
ln -s /Applications "$ST/Applications"
OUT="build/Shotty-$VERSION.dmg"
rm -f "$OUT"
hdiutil create -volname "Shotty $VERSION" -srcfolder "$ST" -ov -format UDZO "$OUT" >/dev/null
(cd build && ditto -c -k --keepParent Shotty.app "Shotty-$VERSION.zip")
shasum -a 256 "$OUT" "build/Shotty-$VERSION.zip"
echo "OK: $OUT"
