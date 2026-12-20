#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# The hosted runner has no user-managed windows or TCC grants.
unset NC_TEST_MENU NC_TEST_VISIBLE_MAP NC_TEST_WINDOW_ORDER
swift --version
swift test --no-parallel
Scripts/package.sh --ci

out=.build/ci
app="$out/NativeColumns.app"
binary="$app/Contents/MacOS/NativeColumns"
plist="$app/Contents/Info.plist"
version=$(plutil -extract CFBundleShortVersionString raw "$plist")
test "$(plutil -extract CFBundleIdentifier raw "$plist")" = local.nativecolumns.manager
test -s "$app/Contents/Resources/NativeColumns.icns"
grep -Fxq "# NativeColumns $version" README.md
grep -Fq "Text(\"$version\")" Sources/Preview/SettingsView.swift
python3 Scripts/test-agent.py "$binary"
ditto -c -k --keepParent "$app" "$out/NativeColumns-ci.zip"
unzip -tq "$out/NativeColumns-ci.zip"
