#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p build
failed=0
for package in ActionModels AgentLoop RunnerClient StardiveProtocol SonioxSpeech; do
  log="build/$package.log"
  swift test --package-path "Core/$package" --skip Live > "$log" 2>&1 || failed=1
  echo "$package"
  grep -E 'error:|Executed [0-9]+ tests' "$log" | tail -4 || true
done
exit "$failed"
