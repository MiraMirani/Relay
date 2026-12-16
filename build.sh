#!/bin/bash
set -eu
cd "$(dirname "$0")"
APP="${APP:-Relay.app}"
D="$APP/Contents"
mkdir -p "$D/MacOS" "$D/Resources"
cp Assets/Relay.icns "$D/Resources/"
cp Info.plist "$D/"
version=$(plutil -extract CFBundleShortVersionString raw "$D/Info.plist")
plutil -replace CFBundleName -string "Relay v$version" "$D/Info.plist"
plutil -replace CFBundleDisplayName -string "Relay v$version" "$D/Info.plist"
cp Vendor/FluidAudio/{LICENSE,NOTICE} "$D/Resources/"
swiftc -target arm64-apple-macosx15.0 -D Diarizer -O -swift-version 5 -module-cache-path /tmp/interview-cache -I /opt/homebrew/opt/ggml/include -I /opt/homebrew/opt/whisper-cpp/include -import-objc-header Bridge.h -L /opt/homebrew/opt/ggml/lib -lggml -L /opt/homebrew/opt/whisper-cpp/lib -lwhisper Sources/*.swift Vendor/FluidAudio/*.swift -o "$D/MacOS/Relay"
if test -f English.bin; then cp English.bin "$D/Resources/ggml-base.en.bin"; fi
codesign --force --sign - "$APP"
