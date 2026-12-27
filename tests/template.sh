#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# Test the checkout rather than the published default branch.
nix flake new -t "$root" "$work/app"
cd "$work/app"
args=(--override-input workers "$root" --no-write-lock-file)
nix build "${args[@]}"
test -s result/index.js
test -s result/index_bg.wasm
nix develop "${args[@]}" -c env WRANGLER_SEND_METRICS=false wrangler deploy --dry-run
