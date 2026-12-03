#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

xcodebuild \
  -project PasteClone.xcodeproj \
  -scheme PasteClone \
  -configuration Debug \
  -derivedDataPath "$ROOT/.build/xcode" \
  CODE_SIGNING_ALLOWED=NO \
  build "$@"
