#!/usr/bin/env bash
# Exercise the profile against hostile host Cargo settings without touching
# the user's home directory or requiring network access.
set -euo pipefail
exports_file="${1:?expected generated environment exports}"
runner_variable="${2:?expected native runner variable name}"
fixture="${3:?expected Rust fixture}"
cargo_wrapper="${4:?expected Nix cargo wrapper}"
fish_shell="${5:?expected Nix Fish wrapper}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

export HOME="$work/home" XDG_CACHE_HOME="$work/cache"
export CARGO_HOME="$HOME/.cargo" RUSTUP_HOME="$HOME/.rustup" RUSTUP_TOOLCHAIN=unwanted
export RUSTC=/nonexistent/mbx-rustc RUSTC_WRAPPER=/nonexistent/mbx-wrapper
export RUSTC_WORKSPACE_WRAPPER=/nonexistent/mbx-workspace-wrapper
export CARGO_BUILD_RUSTC=/nonexistent/mbx-rustc
export CARGO_BUILD_RUSTC_WRAPPER=/nonexistent/mbx-wrapper
export CARGO_BUILD_RUSTC_WORKSPACE_WRAPPER=/nonexistent/mbx-workspace-wrapper
export "$runner_variable=/nonexistent/mbx-launch"
mkdir -p "$CARGO_HOME" "$HOME/.local/share/mbx/bin" "$work/project/.cargo"
printf '[build]\nrustc-wrapper = "/nonexistent/mbx-wrapper"\n' > "$CARGO_HOME/config.toml"
printf '[target."cfg(unix)"]\nrunner = ["/nonexistent/mbx-launch"]\n[build]\nrustc-wrapper = "/nonexistent/mbx-wrapper"\n' > "$work/project/.cargo/config.toml"
printf '#!/bin/sh\nexit 99\n' > "$HOME/.local/share/mbx/bin/cargo"
chmod +x "$HOME/.local/share/mbx/bin/cargo"
export PATH="$HOME/.local/share/mbx/bin:$PATH"
cp -R "$fixture/." "$work/project/"
chmod -R u+w "$work/project"

# Test the actual editor entry points before sanitizing the parent environment.
mkdir -p "$HOME/.config/fish"
printf 'echo HOST_FISH_CONFIG_LOADED >&2\n' > "$HOME/.config/fish/config.fish"
export CARGO_NET_OFFLINE=true
cd "$work/project"
output="$("$cargo_wrapper" run --offline 2>&1)"
[[ "$output" == *'The answer is 42'* && "$output" != *mbx* ]]
output="$("$fish_shell" -c 'command -s cargo; cargo run --offline' 2>&1)"
[[ "$output" == *'The answer is 42'* && "$output" == *'/bin/cargo'* && "$output" != *mbx* && "$output" != *HOST_FISH_CONFIG_LOADED* ]]

# shellcheck disable=SC1090
source "$exports_file"
[[ "$CARGO_HOME" == "$XDG_CACHE_HOME/nix-pilot/rust/cargo" ]]
[[ "$(command -v cargo)" == "$CARGO" ]]
[[ "$(command -v rustc)" == "$RUSTC" ]]
[[ "$RUSTC_WRAPPER" == "" && "$RUSTC_WORKSPACE_WRAPPER" == "" ]]
[[ ! -v RUSTUP_HOME && ! -v RUSTUP_TOOLCHAIN ]]
[[ ! -v CARGO_BUILD_RUSTC && ! -v CARGO_BUILD_RUSTC_WRAPPER && ! -v CARGO_BUILD_RUSTC_WORKSPACE_WRAPPER ]]
[[ "${!runner_variable}" == */bin/env ]]
[[ ":$PATH:" != *"/mbx/bin:"* ]]
export CARGO_NET_OFFLINE=true
cd "$work/project"
output="$(cargo run --offline 2>&1)"
[[ "$output" != *mbx* && "$output" == *'The answer is 42'* ]]
cargo clippy --offline --workspace --all-targets -- -D warnings
