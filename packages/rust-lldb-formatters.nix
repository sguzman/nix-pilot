# Matching upstream Rust visualizers for CodeLLDB. Nix's rustc need not
# install rustup's lib/rustlib/etc directory.
{ pkgs, version }:
assert version == "1.99.1";
let
  files = {
    "lldb_lookup.py" = "sha256-GDt60BGLLyfnE9+vQFKQjdxr1QVE5yRyURLRrkKR+ks=";
    "lldb_providers.py" = "sha256-ebY3KGMIizWNtKOGZVzt+td8bXr0q7yR0oD+p/bs/yA=";
    "rust_types.py" = "sha256-4btKRkYblDmZyeI0bHGAgWipgsv4Elh2ItnIB/MtW7U=";
  };
  sources = pkgs.lib.mapAttrs (name: hash: pkgs.fetchurl {
    url = "https://raw.githubusercontent.com/rust-lang/rust/${version}/src/etc/${name}";
    inherit hash;
  }) files;
in pkgs.runCommand "rust-lldb-formatters-${version}" { } ''
  mkdir -p "$out"
  # CodeLLDB 1.12.2 requires this file. Rust 1.99 registers its
  # providers in lldb_lookup.__lldb_init_module instead.
  echo '# Providers are registered by lldb_lookup.py on import.' > "$out/lldb_commands"
  ${pkgs.lib.concatStringsSep "\n" (pkgs.lib.mapAttrsToList
    (name: source: ''install -m644 ${source} "$out/${name}"'') sources)}
''
