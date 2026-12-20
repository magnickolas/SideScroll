#!/bin/bash
# Build SideScrollTweak.dylib and optionally package it into an IPA.
#   bash build-tweak.sh          # dylib only
#   bash build-tweak.sh App.ipa  # also writes App-SideScroll.ipa
set -euo pipefail

if [ "$#" -gt 1 ]; then
  echo "Usage: bash build-tweak.sh [App.ipa]" >&2
  exit 2
fi

cd "$(dirname "$0")"
sdk=$(xcrun --sdk iphoneos --show-sdk-path)
target=arm64-apple-ios18.0
out=.build/tweak
mkdir -p "$out"

xcrun --sdk iphoneos clang -target "$target" -isysroot "$sdk" -fobjc-arc -O2 \
  -c Tweak/Source/Loader.m -o "$out/Loader.o"

name=SideScrollTweak
echo "Building $name.dylib…"
xcrun --sdk iphoneos swiftc -target "$target" -sdk "$sdk" -swift-version 6 -O \
  -module-name "$name" -parse-as-library -emit-library \
  -Xlinker -install_name -Xlinker "@executable_path/Frameworks/$name.dylib" \
  -framework UIKit -framework AVFoundation -framework AVKit \
  Sources/SideScroll/*.swift Tweak/Source/*.swift "$out/Loader.o" \
  -o "$name.dylib"
codesign --force --sign - "$name.dylib"
printf 'Built %s/%s.dylib\n' "$PWD" "$name"

if [ "$#" -eq 1 ]; then
  ipa=$1
  python3 -I Tweak/inject.py "$ipa" "$name.dylib" "${ipa%.ipa}-SideScroll.ipa"
  echo "Sign and install it with your sideloading app."
fi
