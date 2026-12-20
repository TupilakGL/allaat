#!/bin/sh
# Builds "Kukkuniiaat Explorer.app" into ../../build/ — double-click to open.
set -e
cd "$(dirname "$0")"
swift build -c release
APP="../../build/Kukkuniiaat Explorer.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/KukkuniiaatExplorer "$APP/Contents/MacOS/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Kukkuniiaat Explorer</string>
  <key>CFBundleDisplayName</key><string>Kukkuniiaat Explorer</string>
  <key>CFBundleIdentifier</key><string>local.kukkuniiaat.explorer</string>
  <key>CFBundleExecutable</key><string>KukkuniiaatExplorer</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$APP" >/dev/null 2>&1 || true
echo "Built: $APP"
