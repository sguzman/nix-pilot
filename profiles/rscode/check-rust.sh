#!/usr/bin/env bash
# Run without network access against a disposable Cargo workspace.
set -euo pipefail
expected_version="${1:?expected Rust version}"
fixture="${2:?expected Rust fixture path}"
rustc --version | grep -F "rustc $expected_version "
cargo --version
rustfmt --version
cargo clippy --version
rust-analyzer --version
test -f "$RUST_SRC_PATH/core/src/lib.rs"
test -x "$LLVM_COV"
test -x "$LLVM_PROFDATA"
printf '#include <openssl/ssl.h>\n#include <zlib.h>\n#include <ffi.h>\n#include <sqlite3.h>\n' | gcc -x c -fsyntax-only -
for subcommand in nextest watch expand audit deny bloat llvm-cov flamegraph outdated machete add; do
  command -v "cargo-$subcommand" >/dev/null
done
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
export HOME="$work/home" CARGO_HOME="$work/cargo-home" CARGO_NET_OFFLINE=true
mkdir -p "$HOME" "$work/project"
cp -R "$fixture/." "$work/project/"
chmod -R u+w "$work/project"
cd "$work/project"
cargo fmt --all -- --check
cargo check --workspace --all-targets
cargo build --examples
[[ "$(cargo run --quiet)" == 'The answer is 42' ]]
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace
cargo nextest run --workspace
cargo llvm-cov --workspace --lcov --output-path "$work/lcov.info"
test -s "$work/lcov.info"
