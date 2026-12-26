#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$PWD/build/tools/xcodegen/bin:$PATH"
test -f Config/Local.xcconfig || { echo 'Configure Config/Local.xcconfig first.'; exit 1; }
tools/dive-touch.sh
xcodegen generate
xcodebuild -project Stardive.xcodeproj -scheme Stardive -destination 'generic/platform=iOS' \
  -configuration Release -derivedDataPath build/Release -allowProvisioningUpdates build
codesign --verify --deep --strict build/Release/Build/Products/Release-iphoneos/Stardive.app
