#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"
if ! xcodebuild -version >/dev/null 2>&1 || ! xcrun --sdk iphoneos --show-sdk-path >/dev/null 2>&1; then
  echo "Install Xcode with iOS support, open it once, and select it under Xcode → Settings → Locations → Command Line Tools." >&2
  exit 1
fi

echo "Building SideScroll for iPhone…"
mkdir -p .build
if ! xcodebuild -quiet \
  -project Demo/SideScrollDemo.xcodeproj \
  -scheme SideScrollDemo \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -derivedDataPath .build/demo \
  CODE_SIGNING_ALLOWED=NO >.build/demo.log 2>&1; then
  tail -n 25 .build/demo.log >&2
  echo "Build failed. Full log at $PWD/.build/demo.log" >&2
  exit 1
fi

# Keep the last working IPA until the new archive passes verification.
stage=$(mktemp -d .build/ipa.XXXXXXXX)
trap 'rm -r "$stage"' EXIT
app=SideScrollDemo.app
mkdir "$stage/Payload"
ditto ".build/demo/Build/Products/Release-iphoneos/$app" "$stage/Payload/$app"
ditto -c -k --keepParent "$stage/Payload" "$stage/demo.ipa"
unzip -tq "$stage/demo.ipa" "Payload/$app/Info.plist" "Payload/$app/SideScrollDemo" >/dev/null
mv "$stage/demo.ipa" SideScrollDemo.ipa
printf 'Built %s/SideScrollDemo.ipa\nSign and install it with your sideloading app.\n' "$PWD"
