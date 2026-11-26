#!/bin/sh
set -eu

cd "$(dirname "$0")"
bundle='build/Trackpad Edges.app'
executable="$bundle/Contents/MacOS/TrackpadEdges"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
cp Info.plist "$bundle/Contents/Info.plist"
cp LICENSE "$bundle/Contents/Resources/LICENSE"

xcrun swiftc -swift-version 5 -target arm64-apple-macosx14.0 -O -debug-prefix-map "$PWD=." \
    Sources/Gesture.swift Sources/GestureChecks.swift Sources/TrackpadDriver.swift \
    Sources/BrowserPage.swift Sources/Settings.swift Sources/AppSwitcher.swift \
    Sources/main.swift -o "$executable"

codesign --force --timestamp=none --sign "${CODE_SIGN_IDENTITY:--}" "$bundle"
codesign --verify --strict "$bundle"
"$executable" --self-test
printf 'Built %s\n' "$bundle"
