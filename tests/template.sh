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

# Exercise a real in-tree vendor directory without checking in registry crates.
vendor=$(nix build "${args[@]}" --no-link --print-out-paths .#default.cargoDeps)
mkdir -p "$work/before/backend/vendor"
cp -R Cargo.toml Cargo.lock src "$work/before/backend/"
cp -RL "$vendor"/*/ "$work/before/backend/vendor/"
chmod -R u+w "$work/before/backend/vendor"
cp -R "$work/before" "$work/after"
echo '// source-only edit' >> "$work/after/backend/src/lib.rs"
nix build --impure --no-link -f "$root/tests/vendored.nix" --argstr work "$work"
