#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
# CI builds never touch the local signing identity or the installable bundle.
output="$PWD/.build"
if [[ "${1:-}" == --ci ]]; then
    shift
    identity=-
    output="$output/ci"
else
    name='NativeColumns Development'
    identity=$(/usr/bin/security find-identity -v -p codesigning |
        awk -F '"' -v name="$name" '$2 == name {split($1, fields, " "); print fields[2]}')
    if [[ ! "$identity" =~ ^[[:xdigit:]]{40}$ ]]; then
        echo "Se requiere una identidad válida y única de $name. Consulta docs/SIGNING.md y ejecuta Scripts/setup-signing.sh." >&2
        exit 1
    fi
fi

# Some standalone CLT installations lack the SwiftUI macros for the macOS 27 SDK.
developer=$(xcode-select -p)
if [[ "$developer" == /Library/Developer/CommandLineTools &&
      "$(xcrun --sdk macosx --show-sdk-version)" == 27.* &&
      -d "$developer/SDKs/MacOSX26.5.sdk" &&
      ! -e "$developer/usr/lib/swift/host/plugins/libSwiftUIMacros.dylib" ]]; then
    set -- --sdk "$developer/SDKs/MacOSX26.5.sdk" --build-system native "$@"
fi
swift build -c release "$@"
app="$output/NativeColumns.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$output/NativeColumns.iconset"
swift Scripts/icon.swift "$output/NativeColumns.iconset"
iconutil -c icns "$output/NativeColumns.iconset" -o "$app/Contents/Resources/NativeColumns.icns"
cp "$(swift build -c release "$@" --show-bin-path)/native-columns" "$app/Contents/MacOS/NativeColumns"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.nativecolumns.manager</string>
<key>CFBundleExecutable</key><string>NativeColumns</string>
<key>CFBundleIconFile</key><string>NativeColumns.icns</string>
<key>CFBundleName</key><string>NativeColumns</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>95</string>
<key>CFBundleShortVersionString</key><string>0.64</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>UTExportedTypeDeclarations</key><array><dict>
<key>UTTypeIdentifier</key><string>local.nativecolumns.panel-window</string>
<key>UTTypeConformsTo</key><array><string>public.data</string></array>
<key>UTTypeDescription</key><string>NativeColumns window</string>
</dict></array>
<key>LSMultipleInstancesProhibited</key><true/>
</dict></plist>
PLIST
plutil -lint "$app/Contents/Info.plist"
if [[ "$identity" == - ]]; then
    codesign --force --sign - "$app"
    codesign --verify --strict "$app"
else
    codesign --force --sign "$identity" "$app"
    codesign --verify --strict -R="identifier \"local.nativecolumns.manager\" and certificate leaf = H\"$identity\"" "$app"
    codesign -dr - "$app"
fi
