#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
export PATH="$PWD/build/tools/xcodegen/bin:$PATH"
cd vendor/iCTRL
xcodegen generate --spec DiveTouch.yml
xcodebuild build-for-testing -project DiveTouch.xcodeproj -scheme DiveTouch -derivedDataPath build/Dive -destination "generic/platform=iOS" -allowProvisioningUpdates ARCHS=arm64
# Package only the standalone runner. No VPN host, LAN service or legacy iOS shim.
src=build/Dive/Build/Products/Debug-iphoneos/iCTRLUITests-Runner.app
app=../../build/DiveTouch.app
identity=$(codesign -dvv "$src" 2>&1 | sed -n 's/^Authority=//p' | head -1)
test -n "$identity"
if [[ -d "$app" ]]; then mv "$app" "$(mktemp -d ../../build/old-touch.XXXXXX)/"; fi
ditto "$src" "$app"
cp Config/RunnerIcon/*.png "$app/"
python3 - "$app" <<'PY'
import plistlib,sys
from pathlib import Path
app=Path(sys.argv[1])
info=app/'Info.plist'
p=plistlib.loads(info.read_bytes())
p['CFBundleDisplayName']='Dive Touch'
p['CFBundleIcons']={'CFBundlePrimaryIcon':{'CFBundleIconFiles':['AppIcon20x20','AppIcon29x29','AppIcon40x40','AppIcon60x60']}}
info.write_bytes(plistlib.dumps(p))
test=app/'PlugIns/iCTRLUITests.xctest/Info.plist'
t=plistlib.loads(test.read_bytes())
t['CFBundleIdentifier']=p['CFBundleIdentifier']
test.write_bytes(plistlib.dumps(t))
PY
# Device developer services provide the XCTest frameworks for this runner.
if [[ -d "$app/Frameworks" ]]; then mv "$app/Frameworks" "$(mktemp -d ../../build/xctest.XXXXXX)/"; fi
codesign --force --sign "$identity" "$app/PlugIns/iCTRLUITests.xctest"
codesign --force --sign "$identity" --preserve-metadata=entitlements "$app"
codesign --verify --deep --strict "$app"
