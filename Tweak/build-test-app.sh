#!/bin/bash
# Build ScrollTest.ipa (one long scrollable page, no SideScroll inside) and
# ScrollTest-SideScroll.ipa (the same app with SideScrollTweak.dylib injected).
set -euo pipefail

cd "$(dirname "$0")/.."
sdk=$(xcrun --sdk iphoneos --show-sdk-path)
mkdir -p .build
stage=$(mktemp -d .build/testapp.XXXXXXXX)
trap 'rm -r "$stage"' EXIT
app="$stage/Payload/ScrollTest.app"
mkdir -p "$app"

echo "Building ScrollTest.app…"
xcrun --sdk iphoneos swiftc -target arm64-apple-ios18.0 -sdk "$sdk" -swift-version 6 -O \
  -parse-as-library Tweak/TestApp/main.swift -o "$app/ScrollTest"
plutil -convert binary1 -o "$app/Info.plist" Tweak/TestApp/Info.plist
printf 'APPL????' > "$app/PkgInfo"
(cd "$stage" && ditto -c -k --norsrc --noextattr --noqtn --keepParent Payload ScrollTest.ipa)
mv "$stage/ScrollTest.ipa" ScrollTest.ipa
printf 'Built %s/ScrollTest.ipa\n' "$PWD"

[ -f SideScrollTweak.dylib ] || bash build-tweak.sh
python3 -I Tweak/inject.py ScrollTest.ipa SideScrollTweak.dylib ScrollTest-SideScroll.ipa
