# Rust IDE playground

A small, dependency-free word statistics program for trying the RSCode Rust
profile. The example works offline once the Nix tools are available.

From the nix-pilot checkout, launch the Rust profile on this directory:

```sh
nix run .#rscode-rust -- ./examples/rust-ide-playground
```

Open the playground directory itself so Cargo and the module graph are scoped
to the example. The launcher generates its workspace outside the project.

## Try the program

From this directory:

```sh
cargo run --offline
cargo run --offline -- "Hello from Rust"
cargo test --offline
cargo test --offline --all-features
cargo run --offline --features shout
```

The optional `shout` feature uppercases the summary. Toggle it in RSCode with
Rust Feature Toggler, then inspect the active code in `src/summary.rs`. The
Cargo commands above select features explicitly.

## Explore the editor

| Feature | Where to try it |
| --- | --- |
| Type and argument hints | Open `src/summary.rs` and inspect `summarize` and its calls. |
| Chaining and closure return hints | Inspect the iterator chains in `src/summary.rs` and `src/words.rs`. |
| Lifetime hints | Inspect the borrowed `Summary` and `summarize` signature. |
| Macro expansion | Put the caret on `report_line!` in `src/main.rs` and run rust-analyzer's macro expansion command. |
| HIR and MIR | Put the caret in `summarize` and search the command palette for rust-analyzer's View HIR or View MIR. |
| Rust Use Graph | Open `src/lib.rs` and use the extension's graph command to explore the modules. |
| Debugger | Set a breakpoint in `summarize`, then choose **Rust: debug binary** in Run and Debug. |
| Tests and coverage | Run the profile's test or LCOV coverage task. Start Coverage Gutters' watch command after generating `lcov.info`. |

GUI extension activation, visual hints, and debugger interaction need a live
RSCode session. The Rust tests cover the default and optional feature paths.
