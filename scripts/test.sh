#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

mkdir -p .build/modulecache .build/clangcache
export SWIFTPM_MODULECACHE_OVERRIDE="$ROOT/.build/modulecache"
export CLANG_MODULE_CACHE_PATH="$ROOT/.build/clangcache"

swift test \
  --package-path PasteCloneCore \
  --scratch-path "$ROOT/.build/core" \
  --disable-sandbox \
  "$@"
