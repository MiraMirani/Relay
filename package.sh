#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
stage=$(mktemp -d /tmp/relay-package.XXXXXX)
export APP="$stage/Relay.app"
export MACOSX_DEPLOYMENT_TARGET=15.0
bash build.sh
D="$APP/Contents"
F="$D/Frameworks"
mkdir -p "$F"
cp -L /opt/homebrew/opt/ggml/lib/libggml{,-base}.0.dylib /opt/homebrew/opt/ggml/libexec/*.so /opt/homebrew/opt/whisper-cpp/lib/libwhisper.1.dylib /opt/homebrew/opt/libomp/lib/libomp.dylib "$F/"
cp /opt/homebrew/opt/ggml/LICENSE "$D/Resources/ggml-license.txt"
cp /opt/homebrew/opt/whisper-cpp/LICENSE "$D/Resources/whisper-license.txt"
cp /opt/homebrew/opt/libomp/LICENSE.TXT "$D/Resources/libomp-license.txt"
test -s "$D/Resources/ggml-base.en.bin"
for f in "$F"/* "$D/MacOS/Relay"; do
  chmod u+w "$f"
  base=@loader_path
  if [[ "$f" == "$D/MacOS/Relay" ]]; then base=@executable_path/../Frameworks; fi
  args=()
  if [[ "$f" == *.dylib ]]; then args+=(-id "@rpath/$(basename "$f")"); fi
  for dep in $(otool -L "$f" | awk '/^[[:space:]]+(\/opt\/|@rpath\/)/ {print $1}'); do
    name=$(basename "$dep")
    test -f "$F/$name"
    if [[ "$name" != "$(basename "$f")" ]]; then args+=(-change "$dep" "$base/$name"); fi
  done
  install_name_tool "${args[@]}" "$f"
  codesign --force --sign - "$f"
done
codesign --force --sign - "$APP"
codesign --verify --deep --strict "$APP"
plutil -lint "$D/Info.plist"
ln -s /Applications "$stage/Applications"
version=$(plutil -extract CFBundleShortVersionString raw "$D/Info.plist")
image="Relay-$version.dmg"
cat > "$stage/Install Relay.txt" <<GUIDE
Relay $version • Apple silicon • macOS 15 or later

Drag Relay into Applications. Eject this disk image and open Relay from Applications.
This is a locally signed build without Apple notarization. Only approve it if you trust its source.

English transcription is included. No Homebrew installation is needed.
For an offline session, turn off Persian translation under Live and all three response options under Assistant.
For translation or interview assistance, open Settings → Setup and enter your own provider key. Review the data sharing notice under Live before starting.
The microphone and system audio require permission on this Mac. Additional language and speaker models are optional downloads in Setup.
Candidate documents and credentials are not included.
GUIDE
hdiutil makehybrid -hfs -hfs-volume-name "Relay $version" -o "$stage-raw.dmg" "$stage"
hdiutil convert "$stage-raw.dmg" -format UDZO -o "$image"
hdiutil verify "$image"
