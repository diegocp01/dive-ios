#!/bin/bash
# Regenerate every icon from Shared/DiveMark.swift, then render each system appearance.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
xcrun swiftc -o "$work/icon" Shared/DiveMark.swift tools/icon/main.swift
"$work/icon" "$PWD"
ictool="$(xcode-select -p)/../Applications/Icon Composer.app/Contents/Executables/ictool"
render() { # document, output prefix, appearance
  "$ictool" "$1" --export-image --output-file "Docs/Design/Icon/$2-$3.png" \
    --platform iOS --rendition "$3" --width 512 --height 512 --scale 1 > /dev/null
}
if [[ -x "$ictool" ]]; then
  for look in Default Dark TintedLight TintedDark ClearLight ClearDark; do
    render App/AppIcon.icon Dive "$look" &
    render vendor/iCTRL/Config/DiveTouch.icon DiveTouch "$look" &
  done
  wait
fi
