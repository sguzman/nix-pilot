# Shared Rust development environment for the shell and editor.
{ pkgs, rust, llvm }:
let
  inherit (pkgs) lib;
  libraries = with pkgs; [ openssl zlib libffi sqlite ];
  tools = with pkgs; [
    gcc gnumake cmake git pkg-config
    llvm.clang llvm.lldb llvm.llvm
  ];
  hostTarget = pkgs.stdenv.hostPlatform.rust.rustcTargetSpec;
  hostRunnerVariable = "CARGO_TARGET_${lib.toUpper (builtins.replaceStrings [ "-" ] [ "_" ] hostTarget)}_RUNNER";
  analyzer = pkgs.rust-analyzer.override { rustPlatform = rust.rustPlatform; };
  variables = {
    RUST_SRC_PATH = "${rust.rustPlatform.rustLibSrc}";
    LIBCLANG_PATH = "${lib.getLib llvm.libclang}/lib";
    LLVM_COV = "${llvm.llvm}/bin/llvm-cov";
    LLVM_PROFDATA = "${llvm.llvm}/bin/llvm-profdata";
  };
  exports = lib.concatStringsSep "\n" (lib.mapAttrsToList
    (name: value: "export ${name}=${lib.escapeShellArg value}") variables) + "\n" + ''
    # Keep Cargo's user configuration and Rust toolchain local to this profile.
    # Remove host tool directories before putting the Nix tools first.
    previous_cargo_home="''${CARGO_HOME:-$HOME/.cargo}"
    IFS=: read -r -a rust_path_entries <<< "$PATH"
    clean_path=""
    for entry in "''${rust_path_entries[@]}"; do
      case "$entry" in
        "$previous_cargo_home/bin"|"$HOME/.cargo/bin"|*/mbx/bin|*/.rustup/toolchains/*/bin) continue ;;
      esac
      if [ -n "$entry" ]; then clean_path="$clean_path''${clean_path:+:}$entry"; fi
    done
    export CARGO_HOME="''${XDG_CACHE_HOME:-$HOME/.cache}/nix-pilot/rust/cargo"
    ${pkgs.coreutils}/bin/mkdir -p "$CARGO_HOME"
    export CARGO=${rust.cargo}/bin/cargo
    export RUSTC=${rust.rustc}/bin/rustc
    export RUSTDOC=${rust.rustc}/bin/rustdoc
    export RUSTFMT=${rust.rustfmt}/bin/rustfmt
    export RUSTC_WRAPPER=
    export RUSTC_WORKSPACE_WRAPPER=
    unset RUSTUP_HOME RUSTUP_TOOLCHAIN
    unset CARGO_BUILD_RUSTC CARGO_BUILD_RUSTDOC CARGO_BUILD_RUSTC_WRAPPER CARGO_BUILD_RUSTC_WORKSPACE_WRAPPER
    for variable in "''${!CARGO_TARGET_@}"; do
      case "$variable" in *_RUNNER) unset "$variable" ;; esac
    done
    # Native binaries run directly through Nix's env even if an ancestor Cargo
    # config declares a target runner. Cross-target project runners remain usable.
    export ${hostRunnerVariable}=${pkgs.coreutils}/bin/env
    export PATH="${lib.makeBinPath [ analyzer rust.cargo rust.rustc rust.rustfmt rust.clippy ]}:$clean_path"
    export PKG_CONFIG_PATH="${lib.makeSearchPathOutput "dev" "lib/pkgconfig" libraries}:${lib.makeSearchPathOutput "dev" "share/pkgconfig" libraries}:${lib.makeSearchPath "lib/pkgconfig" libraries}:''${PKG_CONFIG_PATH:-}"
    export CPATH="${lib.makeSearchPathOutput "dev" "include" libraries}''${CPATH:+:$CPATH}"
    export LIBRARY_PATH="${lib.concatMapStringsSep ":" (p: "${lib.getLib p}/lib") libraries}''${LIBRARY_PATH:+:$LIBRARY_PATH}"
    export NIX_CFLAGS_COMPILE="${lib.concatMapStringsSep " " (p: "-I${lib.getDev p}/include") libraries} ''${NIX_CFLAGS_COMPILE:-}"
    export NIX_LDFLAGS="${lib.concatMapStringsSep " " (p: "-L${lib.getLib p}/lib -rpath ${lib.getLib p}/lib") libraries} ''${NIX_LDFLAGS:-}"
  '';
  cargoWrapper = pkgs.writeShellScriptBin "cargo" ''
    ${exports}
    exec ${rust.cargo}/bin/cargo "$@"
  '';
  analyzerServer = pkgs.writeShellScriptBin "rust-analyzer" ''
    ${exports}
    export XDG_CONFIG_HOME="''${XDG_CACHE_HOME:-$HOME/.cache}/nix-pilot/rust/analyzer-config"
    ${pkgs.coreutils}/bin/mkdir -p "$XDG_CONFIG_HOME"
    exec ${analyzer}/bin/rust-analyzer "$@"
  '';
  fishInit = pkgs.writeText "nix-pilot-rust-fish.fish" ''
    if status is-interactive
      ${pkgs.starship}/bin/starship init fish | source
      ${pkgs.zoxide}/bin/zoxide init fish | source
      ${pkgs.mcfly}/bin/mcfly init fish | source
    end
  '';
  fishShell = pkgs.writeShellScriptBin "nix-pilot-rust-fish" ''
    ${exports}
    export PATH="${cargoWrapper}/bin:$PATH"
    exec ${pkgs.fish}/bin/fish --no-config --init-command "source ${fishInit}" "$@"
  '';

in {
  inherit libraries tools variables exports analyzerServer cargoWrapper fishShell hostRunnerVariable;
}
