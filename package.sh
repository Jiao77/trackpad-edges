#!/bin/sh
set -eu

cd "$(dirname "$0")"
sh build.sh

app_version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Info.plist)
extension_version=$(plutil -extract version raw extension/manifest.json)
app_dmg="Trackpad-Edges-$app_version-macos-arm64.dmg"
app_zip="Trackpad-Edges-$app_version-macos-arm64.zip"
extension_zip="Trackpad-Edges-Video-$extension_version.zip"
mkdir -p build/dist

dmg_source=$(mktemp -d 'build/dmg-source.XXXXXX')
trap 'rm -rf "$dmg_source"' 0
ditto 'build/Trackpad Edges.app' "$dmg_source/Trackpad Edges.app"
ln -s /Applications "$dmg_source/Applications"
hdiutil create -ov -format UDZO -volname 'Trackpad Edges' -srcfolder "$dmg_source" "build/dist/$app_dmg"

ditto -c -k --norsrc --keepParent 'build/Trackpad Edges.app' "build/dist/$app_zip"
zip -q -j -FS -X "build/dist/$extension_zip" LICENSE extension/manifest.json extension/content.js extension/worker.js
(
    cd build/dist
    shasum -a 256 "$app_dmg" "$app_zip" "$extension_zip" > SHA256SUMS
)
printf 'Release files are in build/dist/\n'
