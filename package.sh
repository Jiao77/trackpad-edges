#!/bin/sh
set -eu

cd "$(dirname "$0")"
sh build.sh

app_version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Info.plist)
extension_version=$(plutil -extract version raw extension/manifest.json)
app_zip="Trackpad-Edges-$app_version-macos-arm64.zip"
extension_zip="Trackpad-Edges-Video-$extension_version.zip"
mkdir -p build/dist

ditto -c -k --norsrc --keepParent 'build/Trackpad Edges.app' "build/dist/$app_zip"
zip -q -j -FS -X "build/dist/$extension_zip" LICENSE extension/manifest.json extension/content.js extension/worker.js
(
    cd build/dist
    shasum -a 256 "$app_zip" "$extension_zip" > SHA256SUMS
)
printf 'Release files are in build/dist/\n'
