#!/bin/bash
# Install to one explicitly identified device. Never launch the runner or record audio.
set -euo pipefail
cd "$(dirname "$0")/.."
device="${1:?Supply the paired iPhone UDID from xcrun devicectl list devices}"
app=build/Release/Build/Products/Release-iphoneos/Stardive.app
bundle=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")
if [[ "${3:-}" != --key-only ]]; then
  for product in build/DiveTouch.app "$app"; do
    codesign --verify --deep --strict "$product"
    xcrun devicectl device install app --device "$device" "$product"
  done
elif [[ -z "${2:-}" ]]; then
  echo 'Pass the env file before --key-only.' >&2
  exit 1
fi
launch() {
  xcrun devicectl device process launch --device "$device" --terminate-existing "$bundle"
}
if [[ "${3:-}" != --key-only ]]; then launch; fi
if [[ -n "${2:-}" ]]; then
  input="$2"
  [[ -f "$input" && ! -L "$input" ]] || exit 1
  tmp=$(mktemp -d)
  opts=(--device "$device" --domain-type appDataContainer --domain-identifier "$bundle" --quiet)
  if [[ "${3:-}" != --key-only ]]; then sleep 3; fi
  xcrun devicectl device copy from "${opts[@]}" --source Documents/dive-install.pub --destination "$tmp/public"
  python3 - "$input" <<'PY' | swift tools/seal.swift "$tmp/public" "$tmp/sealed"
import sys, pathlib
for line in pathlib.Path(sys.argv[1]).read_text().splitlines():
    key, _, value = line.partition('=')
    if key.strip() == 'OPENAI_API_KEY':
        sys.stdout.write(value.strip().strip(chr(34)+chr(39))+'\n')
        break
else:
    raise SystemExit('OPENAI_API_KEY missing')
PY
  xcrun devicectl device copy to "${opts[@]}" --source "$tmp/sealed" --destination Documents/dive-key.sealed
  launch
  sleep 3
  xcrun devicectl device copy from "${opts[@]}" --source Documents/dive-key.saved --destination "$tmp/receipt"
  cmp -s "$tmp/sealed" "$tmp/receipt" || { echo 'No matching receipt. Check the existing key in Settings.'; exit 1; }
  echo "Verified Keychain transfer. Screen sharing remains under your control."
fi
