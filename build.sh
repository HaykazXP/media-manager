#!/bin/bash
# Builds "Media Manager.app" next to this script.
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release
APP="Media Manager.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
BIN="$APP/Contents/MacOS/MediaManager"
# SwiftPM records the oldest supported macOS as the SDK, which makes macOS draw the app in its old style.
# Record the SDK really used, so the app gets the current look.
vtool -set-build-version macos 14.0 "$(xcrun --show-sdk-version)" -replace \
  -output "$BIN" "$(swift build -c release --show-bin-path)/MediaManager" 2>/dev/null

if [ ! -f .build/AppIcon.icns ]; then
  swift scripts/icon.swift .build/AppIcon.iconset
  iconutil -c icns .build/AppIcon.iconset -o .build/AppIcon.icns
fi
cp .build/AppIcon.icns "$APP/Contents/Resources/"

WHY="Media Manager looks here for photos, videos and audio."
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Media Manager</string>
  <key>CFBundleIdentifier</key><string>local.mediamanager</string>
  <key>CFBundleExecutable</key><string>MediaManager</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSDesktopFolderUsageDescription</key><string>$WHY</string>
  <key>NSDocumentsFolderUsageDescription</key><string>$WHY</string>
  <key>NSDownloadsFolderUsageDescription</key><string>$WHY</string>
  <key>NSRemovableVolumesUsageDescription</key><string>$WHY</string>
</dict></plist>
PLIST
codesign --force --sign - "$APP"
echo "Built $APP"
