#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="$ROOT/.build/xcode/Build/Products/Debug/PasteClone.app"

if [[ ! -d "$APP" ]]; then
  echo "PasteClone.app not found. Run scripts/build.sh first." >&2
  exit 1
fi

open "$APP"
