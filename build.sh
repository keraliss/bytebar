#!/bin/sh
# Builds Bytebar.app next to this script. `./build.sh install` also copies it to /Applications.
set -eu
cd "$(dirname "$0")"

swift build -c release
app=Bytebar.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
cp .build/release/Bytebar "$app/Contents/MacOS/Bytebar"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>Bytebar</string>
    <key>CFBundleIdentifier</key><string>local.bytebar</string>
    <key>CFBundleName</key><string>Bytebar</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign - "$app"
echo "Built $(pwd)/$app"

if [ "${1:-}" = install ]; then
    osascript -e 'quit app id "local.bytebar"' 2>/dev/null || true
    rm -rf "/Applications/$app"
    cp -R "$app" /Applications/
    open "/Applications/$app"
    echo "Installed /Applications/$app"
fi
