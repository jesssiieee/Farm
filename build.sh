#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

app="dist/Farm.app"
mkdir -p "$app/Contents/MacOS"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>Farm</string>
    <key>CFBundleIdentifier</key><string>local.codex.farm</string>
    <key>CFBundleName</key><string>Farm</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.2.0</string>
    <key>CFBundleVersion</key><string>2</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST

arch="$(uname -m)"
mkdir -p dist/module-cache
swiftc -O -target "${arch}-apple-macosx13.0" -module-cache-path dist/module-cache \
    Sources/Usage.swift Sources/Farm.swift -o "$app/Contents/MacOS/Farm"
codesign --force --sign - "$app"
