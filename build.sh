#!/bin/bash
# Сборка Shotty.app (без Xcode-проекта)
set -euo pipefail
cd "$(dirname "$0")"
VERSION=$(cat VERSION)
BUILD_NUMBER=$(git rev-list --count HEAD 2>/dev/null || echo 1)
APP=build/Shotty.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
# Универсальный бинарник: Apple Silicon + Intel
FW="-framework AppKit -framework Carbon -framework Vision -framework ServiceManagement -framework ScreenCaptureKit -framework AVFoundation -framework CoreMedia -framework VisionKit"
mkdir -p build/obj
for ARCH in arm64 x86_64; do
  swiftc -O -swift-version 5 -target $ARCH-apple-macos15.0 $FW Sources/*.swift -o build/obj/Shotty-$ARCH
done
lipo -create build/obj/Shotty-arm64 build/obj/Shotty-x86_64 -output "$APP/Contents/MacOS/Shotty"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Shotty</string>
  <key>CFBundleDisplayName</key><string>Shotty</string>
  <key>CFBundleIdentifier</key><string>io.github.sanyyxx.Shotty</string>
  <key>CFBundleExecutable</key><string>Shotty</string>
  <key>CFBundleIconFile</key><string>Shotty</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHumanReadableCopyright</key><string>© 2026 sanyyxx · MIT License</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSMicrophoneUsageDescription</key><string>Shotty records your microphone into videos when you turn it on.</string>
  <key>NSScreenCaptureUsageDescription</key><string>Shotty takes screenshots and records your screen.</string>
</dict></plist>
PLIST
# Подпись: Developer ID / Apple Development из Связки ключей, если есть; иначе ad-hoc.
# Постоянная подпись нужна, чтобы macOS не сбрасывал разрешение «Запись экрана» после каждой пересборки.
ID=$(security find-identity -v -p codesigning | awk '/Apple Development|Developer ID Application/ {print $2; exit}')
cp Icon/Shotty.icns "$APP/Contents/Resources/Shotty.icns"
codesign --force --options runtime --entitlements Shotty.entitlements --sign "${ID:--}" "$APP"
echo "OK: $APP"
