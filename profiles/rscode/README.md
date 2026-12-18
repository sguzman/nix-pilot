# RSCode profiles

The Python profile is the first reusable editor profile. Its settings, tools and extensions live in `python.nix`. The additional Open VSX versions and hashes live in `open-vsx.json`. Other extensions come from the pinned nixpkgs revision.

## Use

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

Ruff formats Python on save and applies Ruff fixes and import organization on explicit saves. The Microsoft Python language server is disabled so the ty extension can provide language services. The launcher supplies Python, uv, Ruff, ty, Alejandra and nixd on PATH. Project virtual environments can still be selected in the editor.

## Verify

Run `nix build .#checks.x86_64-linux.rscode-python -L`. The check builds the editor and extension set and compares RSCode's CLI extension list with the declared set. GUI behavior and extension activation still need a desktop session.

RSCode packaging follows its [upstream Nix expression](https://github.com/rokartur/rscode/blob/main/flake.nix). Release hashes come from the upstream release manifest. The three Open VSX hashes come from the [nix-vscode-extensions index](https://github.com/nix-community/nix-vscode-extensions/blob/master/data/cache/open-vsx-latest.json). Update versions and hashes together.
