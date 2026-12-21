#!/bin/sh
# Builds Bytebar.app next to this script.
#   ./build.sh           build only
#   ./build.sh install   also copy it to /Applications and start it
#   ./build.sh dist      also zip it into dist/ with the latest.json the updater reads
# The version is the major.minor in VERSION plus the commit count, e.g. 0.2.14. The commit count is
# also CFBundleVersion, which the updater compares. UNIVERSAL=1 builds for arm64 and x86_64 (needs
# full Xcode, which CI has).
set -eu
cd "$(dirname "$0")"

build=${BUILD_NUMBER:-$(git rev-list --count HEAD 2>/dev/null || echo 0)}
version="$(tr -d '[:space:]' < VERSION).$build"

if [ "${UNIVERSAL:-}" = 1 ]; then
    swift build -c release --arch arm64 --arch x86_64
    bin=.build/apple/Products/Release/Bytebar
else
    swift build -c release
    bin=.build/release/Bytebar
fi

app=Bytebar.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
cp "$bin" "$app/Contents/MacOS/Bytebar"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>Bytebar</string>
    <key>CFBundleIdentifier</key><string>local.bytebar</string>
    <key>CFBundleName</key><string>Bytebar</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$version</string>
    <key>CFBundleVersion</key><string>$build</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign - "$app"
echo "Built $(pwd)/$app ($version)"

case "${1:-}" in
install)
    osascript -e 'quit app id "local.bytebar"' 2>/dev/null || true
    rm -rf "/Applications/$app"
    cp -R "$app" /Applications/
    open "/Applications/$app"
    echo "Installed /Applications/$app"
    ;;
dist)
    repo=${GITHUB_REPOSITORY:-keraliss/bytebar}
    zip="Bytebar-$version.zip"
    rm -rf dist && mkdir dist
    ditto -c -k --keepParent "$app" "dist/$zip"
    sha=$(shasum -a 256 "dist/$zip" | cut -d' ' -f1)
    notes=$(git log -1 --format=%s 2>/dev/null | sed 's/\\/\\\\/g; s/"/\\"/g')
    cat > dist/latest.json <<JSON
{
  "version": "$version",
  "build": $build,
  "url": "https://github.com/$repo/releases/download/v$version/$zip",
  "sha256": "$sha",
  "notes": "$notes"
}
JSON
    echo "version=$version" >> "${GITHUB_OUTPUT:-/dev/null}"
    echo "Wrote dist/$zip and dist/latest.json"
    ;;
esac
