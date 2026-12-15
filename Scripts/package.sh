#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
app="$PWD/.build/NativeColumns.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" .build/NativeColumns.iconset
swift Scripts/icon.swift .build/NativeColumns.iconset
iconutil -c icns .build/NativeColumns.iconset -o "$app/Contents/Resources/NativeColumns.icns"
cp "$(swift build -c release --show-bin-path)/native-columns" "$app/Contents/MacOS/NativeColumns"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.nativecolumns.manager</string>
<key>CFBundleExecutable</key><string>NativeColumns</string>
<key>CFBundleIconFile</key><string>NativeColumns.icns</string>
<key>CFBundleName</key><string>NativeColumns</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>20</string>
<key>CFBundleShortVersionString</key><string>0.16</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>LSMultipleInstancesProhibited</key><true/>
</dict></plist>
PLIST
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
