# RSCode profiles

## Rust

The Rust profile targets `x86_64-linux` through the flake’s `supportedSystems` list. Add a platform there after checking package availability and the platform-specific graphics, CUDA, and WASI bundles. Only x86_64 Linux is currently configured.

From a Rust project, run `nix run github:sguzman/nix-pilot#rscode-rust -- .`. Use `nix develop github:sguzman/nix-pilot#rust` for the matching command-line environment. From a nix-pilot checkout, run `nix build .#checks.x86_64-linux.rscode-rust -L` for the profile and offline Cargo smoke checks.

The profile includes Rust 1.99.1, Cargo, rustfmt, Clippy, rust-analyzer with matching standard-library sources, CodeLLDB, and Coverage Gutters. The workspace supplies tasks for checking, building, running, testing, formatting, linting, documentation, coverage, dependency inspection, macro expansion, benchmarking, size analysis, and profiling. Choose **Rust: debug binary**, **Rust: debug tests**, or **Rust: debug examples** in Run and Debug. CodeLLDB selects a Cargo target when multiple targets match. Projects with their own `.vscode/tasks.json` or `launch.json` retain those files.

Dependi shows dependency versions and links in `Cargo.toml`. Rust Feature Toggler controls the features and target used by rust-analyzer. Use **Rust: Show use/mod Graph** to explore local module and crate references. The graph extension is built from its pinned Apache-2.0 source.

Feature Toggler saves its selection in workspace settings. For a generated Rust workspace, the launcher preserves these selections when reopening the same project. Existing project workspace settings follow RSCode's normal precedence. Changes to other generated workspace content still require inspection before relaunching.

The Rust profile and Rust development shell use the pinned Nix Cargo, compiler,
formatter, Clippy and analyzer. They keep Cargo's user configuration and cache
under `$XDG_CACHE_HOME/nix-pilot/rust/cargo` (default `~/.cache/nix-pilot/rust/cargo`)
and isolate the analyzer's user configuration. Native runs use Nix's `env` as a
pass-through runner. Host compiler wrappers and runner environment variables
are cleared for the profile. Project Cargo configuration remains available for
cross-target builds. The isolated Cargo home does not inherit credentials or
registry settings from `~/.cargo`.

The default Rust debug configurations send program output to the Debug Console.
Use **Rust: debug binary (integrated terminal)** when the program needs interactive
stdin and the editor terminal is available. CodeLLDB is given the Rust 1.99.1
visualizers from the matching upstream release. The terminal uses Nix-provided Fish. The Rust terminal starts Fish without
loading host Fish configuration and initializes Nix-provided Starship, zoxide
and McFly. Rust tasks and analyzer runnables invoke a Nix Cargo wrapper by
absolute path. The launcher uses a separate editor instance for each Rust
profile revision so an older running instance cannot retain its environment.
Existing project task and launch files are preserved. The shared terminal
profile sets both Linux and macOS-named settings because RSCode 1.151 reads
the latter on Unix.

Rust inlay hints show inferred local types, argument names, method-chain types, closure return types, and elided lifetimes. Use the command palette for **rust-analyzer: Expand macro recursively at caret**, **rust-analyzer (debug command): View Hir**, and **rust-analyzer (debug command): View Mir**. Place the caret inside the relevant Rust expression or macro first.

Use **Rust: coverage (LCOV)** and then **Coverage Gutters: Watch** to view `lcov.info`. Audit and outdated checks may access the network. Flamegraphs require a working `perf` setup and host permissions. Dependency policy checks use the project’s `deny.toml` or cargo-deny defaults. Features are left at each project’s defaults because some projects have mutually exclusive features. Add project-specific settings in `.vscode/settings.json`.

The environment provides native OpenSSL, zlib, libffi and SQLite development libraries, GCC, Clang, LLDB, CMake, pkg-config and LLVM coverage tools. It sets the Rust source and LLVM paths and exposes native library discovery paths. No GPU wrapper is enabled by default. For desktop QA, launch `nix run .#rscode-rust -- profiles/rscode/fixtures/rust` from this checkout. Try the default build task, tests, formatting, a breakpoint in `double`, and the coverage task. The fixture has a binary, library, integration test and example. GUI extension activation, debugger interaction, and visual appearance still require desktop QA.


The Python, Ruby, V and Rust profiles are reusable editor profiles. Their settings, tools and extensions live in `python.nix`, `ruby.nix`, `v.nix` and `rust.nix`. Ruby and V share `common.nix` and `profile.nix` for extensions and launching. The original settings, tasks, launch configurations and extension recommendations from the basics repos and Rust workspace profile are copied under `workspaces/<language>/.vscode/`. The additional Open VSX versions and hashes live in `open-vsx.json`. Other extensions come from the pinned nixpkgs revision.

## Use

| Language | Launch | Build and verify |
| --- | --- | --- |
| Python | `nix run .#rscode-python -- .` | `nix build .#checks.x86_64-linux.rscode-python -L` |
| Ruby | `nix run .#rscode-ruby -- .` | `nix build .#checks.x86_64-linux.rscode-ruby -L` |
| V | `nix run .#rscode-v -- .` | `nix build .#checks.x86_64-linux.rscode-v -L` |

These commands also work from another project using `nix run github:sguzman/nix-pilot#rscode-ruby -- .` (substitute the language as needed). Each launcher has a separate persistent state directory.

For a single folder, the launcher creates a workspace file in that state directory when the project lacks a tasks or launch file. The generated workspace supplies the missing configurations and points to the original project. Existing project configurations are preserved. Open a single folder with `-- /path/to/project` or run without arguments to open the current directory. Other argument combinations are passed through to RSCode.

The profiles use workspace launch configurations because RSCode's folder debugger reads workspace or folder launch settings. The earlier launcher wrote global tasks and launch settings. A previous nix-pilot-managed tasks link is removed during launch; user-managed files are preserved. Debugger activation and task execution still require a desktop check.

The Python launcher syncs a project with both `pyproject.toml` and `uv.lock` using `uv sync --locked` before opening it. Generated configurations use the project's `.venv` when available and the Nix-provided Python and Ruff otherwise. Existing project settings retain their normal precedence.

The Ruby launcher checks and installs the bundle when a single project with a Gemfile is supplied, using `.gem` and `vendor/bundle` in that project. The Gemfile should include `ruby-lsp` and the desired formatter or debugger. The V profile includes VLS and CodeLLDB. The VLS package is built from the pinned source in `packages/vls.nix`.

Standalone development shells are available with `nix develop .#python`, `nix develop .#ruby` and `nix develop .#v`. The Ruby shell includes native gem build libraries. The V shell includes VLS and the command-line tools from the V playground. These outputs use the nix-pilot lockfile and currently target `x86_64-linux`.

From the repository root, run `nix run .#rscode-python -- .` to open the current directory. Build a GC root with `nix build .#rscode-python`. The launcher is also available as `packages.<system>.rscode-python` for Home Manager consumers.

The launcher uses `$XDG_STATE_HOME/rscode/python`, or `~/.local/state/rscode/python` when the variable is unset. Settings and extensions are linked to Nix store outputs. Logs, window state and caches remain writable. An existing settings file is preserved and the launcher stops with an explanation. Move it aside if you want the profile to manage that directory.

The extension directory is immutable. Add or update extensions in the profile and rebuild. Workspace settings can override user settings according to RSCode's normal precedence. Extensions may also keep their own state in the writable user data directory.

## Included extensions

- Alejandra
- Code Runner
- Nix
- Nix IDE
- Python
- Python Debugger
- Python Environments
- Ruff
- VSCode Icons
- ty
- Even Better TOML
- GitLens
- Error Lens
- Coverage Gutters
- Local RSCode Shortcuts

The local shortcut extension is bundled in the immutable profile. Hyprland can
send Ctrl+Alt+Shift+F6/F7 for previous/next tab, F8/F9 for scrolling, and
F10/F11 for editor font zoom. Scrolling reveals the next line outside the
visible viewport and may move several lines to accommodate sticky scroll.
Tab switching uses tab order for text tabs
when the extension API exposes tab groups, with a recent-editor fallback.
Close existing Python-profile windows before launching the rebuilt profile.
A separate VSIX installation is unnecessary.

Ruff formats Python on save and applies Ruff fixes and import organization on explicit saves. The Microsoft Python language server is disabled so the ty extension can provide language services. The launcher supplies Python, uv, Ruff, ty, Taplo, pytest, pytest-cov, coverage, Alejandra and Nib on PATH. Project virtual environments can still be selected in the editor.

## Verify

Run `nix build .#checks.x86_64-linux.rscode-python -L`. The check builds the editor and extension set and compares RSCode's CLI extension list with the declared set. GUI behavior and extension activation still need a desktop session.

RSCode packaging follows its [upstream Nix expression](https://github.com/rokartur/rscode/blob/main/flake.nix). Release hashes come from the upstream release manifest. The Open VSX hashes come from the [nix-vscode-extensions index](https://github.com/nix-community/nix-vscode-extensions/blob/master/data/cache/open-vsx-latest.json). Update versions and hashes together.

## Editor comfort

All language profiles include Rainbow CSV, Indent Rainbow and Scoper. Bracket guides, sticky scroll, breadcrumbs and selection whitespace are enabled. The color theme remains unchanged.

The editor and terminal use Monaspace Krypton Bold for ordinary text and ExtraBold for bold text. RSCode's syntax renderer requests weights 400 and 700, so the Nix build remaps those two original faces into a family named `RSCode Editor Mono`. The original outlines are preserved. The remapped family is isolated to the launcher through Fontconfig and includes the upstream OFL license. The font is available on Linux through the launcher without a separate installation.

Run `nix build .#checks.x86_64-linux.rscode-fonts -L` to verify font discovery and weight selection. Extension loading and the visual appearance still need desktop QA.

## Nix language server

Every managed RSCode profile uses the upstream **manic-systems.nib** VS Code client with
`nib lsp`. The Nix syntax extension remains installed for highlighting.
Nib's inlay hints are enabled for Nix files. Alejandra remains the default
formatter, and Nib fixes can be invoked through the editor's code actions.

Nib is pinned as a source-only flake input in `flake.lock`. Its server is built
using upstream's Nix package expression, and its VS Code client is bundled
from the same source with the runtime dependencies pinned by the upstream
npm lockfile. No marketplace installation is required.

Upstream describes Nib as early development and warns about false positives
and breaking changes. Evaluation-assisted features require Nix 2.35+ or Lix
and Nixpkgs 26.11+. Set `NIB_EVAL=0` to disable evaluation queries when needed.
See [Nib's configuration](https://github.com/manic-systems/nib/blob/main/docs/configuration.md)
for rules and hints.

Run `nix run .#rscode` or `nix run .#rscode-nix -- .` for the general-purpose
RSCode profile. All development shells also put `nib` on PATH.

Run `nix develop .#nix` for the Nib command-line environment, or
`nix run .#nib -- check .` from the checkout. Run
`nix build .#checks.x86_64-linux.nib -L` to verify the server, client bundle,
and LSP initialization. Desktop activation and visual appearance still need
a live RSCode session.

## Graphics on Linux

RSCode uses a pinned, Nix-built Mesa and Vulkan wrapper by default on non-NixOS systems. It is included in the package and all language launchers. No separate nixGL installation or per-launch build is needed. Systems with `/run/opengl-driver` use their native graphics environment.

On hybrid AMD/NVIDIA systems the wrapper selects the Mesa RADV driver when an AMD render node is present. The wrapper sets the Vulkan loader paths and Mesa library paths for the editor process.

| Setting | Behavior |
| --- | --- |
| `RSCODE_GPU_WRAPPER=auto` | Default selection |
| `RSCODE_GPU_WRAPPER=mesa` | Force the bundled Mesa wrapper |
| `RSCODE_GPU_WRAPPER=none` | Use the host graphics environment |
| `RSCODE_GPU_WRAPPER=nvidia` | Explicit NVIDIA wrapper for language launchers |

To select a particular Vulkan manifest, set `RSCODE_MESA_ICD` to its absolute path. Set `RSCODE_GRAPHICS_DEBUG=1` with Mesa to log Vulkan loader diagnostics. The profile launcher also writes output to its `launcher.log` under the profile state directory.

The NVIDIA cache helper is adapted from [python-basics](https://github.com/sguzman/python-basics/blob/main/nix/nvidia-wrapper.sh). Its installer and wrapper are rooted under `$XDG_STATE_HOME/rscode/graphics/nvidia`. The Mesa wrapper is adapted from [nixGL](https://github.com/nix-community/nixGL) under the included MIT license.

## Folder trust and TOML

Launching with one explicit local directory, such as `nix run .#rscode-python -- .`,
registers that directory in the Python profile's isolated RSCode trust database.
Descendants inherit trust. Root and home directories are never automatically
trusted. Set `RSCODE_TRUST_PROJECT=0` to skip registration. Other argument
combinations are left to RSCode's normal trust prompt.

The bootstrap uses RSCode's current `content.trust.model.key` SQLite storage
format. If the profile is already running and the folder is new, close its
windows and relaunch, or use the editor's trust UI. Existing global trust
settings are left untouched. Review code before trusting a folder because
extensions and workspace tasks can execute code.

Even Better TOML uses the Nix-provided Taplo language server and formatter.
The bundled Tombi extension is disabled for this launcher to avoid competing
TOML language services. Mouse-wheel editor zoom is enabled.

## Testing and diagnostics

Pytest discovery is enabled through the Python extension. Select the project's
Python environment in RSCode. That environment needs pytest for discovery and
pytest-cov for coverage. The Nix-provided tools are also available on the
launcher's PATH as a standalone tool environment.

For a uv project, add the development dependencies if they are missing with
```bash
uv add --dev pytest pytest-cov
```

Generate a report from the project root with
```bash
uv run pytest --cov=. --cov-report=xml:coverage.xml
```

Run **Coverage Gutters: Watch** from the command palette to display coverage.
Adjust `--cov=.` to the package name or source directory for narrower reports.
GitLens provides Git history and blame views. Error Lens shows existing
language-server diagnostics inline. Some GitLens features require a paid plan.

## Git confirmations

The profile disables confirmation before Git Sync and enables Smart Commit.
When nothing is staged, committing automatically stages all changes, including
untracked files. If changes are already staged, the normal staged commit applies.

## Blood

Open a Blood project with `nix run github:sguzman/nix-pilot#rscode-blood -- .`.
Enter the command-line environment with `nix develop github:sguzman/nix-pilot#blood`.
The shell provides Blood 0.0.25, Clang, LLVM, LLDB and `blood-project`.
It also includes Fish, Starship, McFly, mcfly-fzf, fzf, zoxide, fd, eza,
jq and rom, matching the V development shell. McFly uses fuzzy level 2 and
Vim key bindings. Run `fish` inside the shell to enter Fish.
It defaults to generic CPU code generation. Set `BLOOD_CPU` or `BLOOD_CC` to
override the defaults.

The profile includes the upstream TextMate grammar, a client for `blood lsp`,
CodeLLDB, Code Runner, Error Lens and GitLens. The server supplies diagnostics,
hover, definitions, document and workspace symbols, and folding. Use **Blood:
Show Language Server Log** or **Blood: Restart Language Server** from the
command palette for troubleshooting.

Open a `.blood` source file. **Ctrl+Shift+B** runs the active file. **Run Task**
also offers package checks, debug and release builds, test modes, linting,
outlines, signatures, benchmarks and profiling. The lint-fix task edits files
when explicitly run. **F5** builds a package with symbols and launches CodeLLDB.
Existing project `.vscode/` files take precedence over generated tasks and
launch settings. Code Runner can run a saved standalone Blood file as well.

From the shell, use `blood-project run-file --file path/to/file.blood` for a
standalone file or `blood-project run --file path/to/file.blood` for the package
entry. Pass program arguments after `--`. Use `blood-project --help` for the
other actions. Blood is pre-alpha. The pinned release has no formatter, and its
language server does not provide completion or rename.

The local extension is under `profiles/rscode/blood-extension/` and includes
the upstream MIT license. Build and test the profile with
`nix build .#checks.x86_64-linux.rscode-blood -L` from a nix-pilot checkout.
The check exercises the compiler, active-file execution, LSP requests and
diagnostics, and the editor extension scanner.
