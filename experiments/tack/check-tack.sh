#!/usr/bin/env bash
set -euo pipefail

trial_dir="$(cd "$(dirname "$0")" && pwd)"
temporary_dir="$(mktemp -d)"
trap 'rm -rf "$temporary_dir"' EXIT

revision="$(jq -er '.["nib-src"].rev' "$trial_dir/.tack/pins.lock.json")"
hash="$(jq -er '.["nib-src"].narHash' "$trial_dir/.tack/pins.lock.json")"

tack --version
cd "$temporary_dir"
tack init
cmp .tack/default.nix "$trial_dir/.tack/default.nix"
tack add nib-src "github:manic-systems/nib?rev=$revision" --fetch
jq -e --arg revision "$revision" --arg hash "$hash" \
  '.["nib-src"] | .rev == $revision and .narHash == $hash' \
  .tack/pins.lock.json
