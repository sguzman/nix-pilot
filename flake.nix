{
  description = "nix-pilot: Local package cache and toolsets";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/release-26.11";

  outputs = { nixpkgs, ... }:
    let
      system = "x86_64-linux";
      pkgs = import nixpkgs {
        inherit system;
        config.allowUnfree = true;
      };

      generalTools = with pkgs; [
        nix-output-monitor
      ];

      # Keep the compiler, Cargo, formatter and Clippy on one toolchain.
      rust = pkgs.rustPackages_1_99;
      rustTools = assert rust.rustc.version == "1.99.1"; [
        rust.rustc
        rust.cargo
        rust.rustfmt
        rust.clippy
      ] ++ (with pkgs; [
        rust-analyzer
        cargo-nextest
        cargo-watch
        cargo-expand
        cargo-audit
        cargo-deny
        cargo-bloat
        cargo-llvm-cov
        cargo-flamegraph
        cargo-outdated
        cargo-machete
        cargo-edit
        sccache
        pkg-config
      ]);

      # GCC is the default C/C++ compiler; Clang is available explicitly.
      # LLVM 23 matches the major version used to build Rust 1.99.1.
      llvm = pkgs.llvmPackages_23;
      cppTools = with pkgs; [
        gcc
        binutils
        (lib.setPrio 15 llvm.clang)
        (lib.setPrio 20 llvm.clang-tools)
        (lib.setPrio 25 llvm.llvm)
        llvm.lld
        llvm.lldb
        mold
        gdb
        valgrind
        cmake
        ninja
        meson
        gnumake
        autoconf
        automake
        libtool
        pkg-config
        ccache
        sccache
        cppcheck
        bear
      ];

      # Native Lean and Lake, pinned by Nix rather than Elan downloads.
      # Expose Elan itself for older projects without its competing shims.
      elanManager = pkgs.runCommand "nix-pilot-elan-manager" { } ''
        mkdir -p "$out/bin"
        ln -s ${pkgs.elan}/bin/elan "$out/bin/elan"
      '';
      leanTools = assert pkgs.lean4.version == "4.35.0"; (with pkgs; [
        lean4
        (lib.setPrio 20 leangz)
        (cadical.override { version = "2.1.3"; })
        elanManager
        git
        curl
        zstd
        unzip
        jq
      ]);

      bundles = {
        default = generalTools;
        rust = rustTools;
        cpp = cppTools;
        lean = leanTools;
      };

      mkBundle = name: paths: pkgs.buildEnv {
        name = if name == "default" then "nix-pilot-bundle" else "nix-pilot-${name}";
        inherit paths;
        pathsToLink = [ "/bin" "/share" ];
      };

      # Each ecosystem has a separate GC root. Run from the checkout.
      mkApp = name:
        let
          wrapper = pkgs.writeShellApplication {
            name = "nix-pilot-build-${name}";
            runtimeInputs = [ pkgs.nix-output-monitor ];
            text = ''
              exec nom build .#${name} --out-link ${if name == "default" then "result" else "result-${name}"} "$@"
            '';
          };
        in {
          type = "app";
          program = "${wrapper}/bin/nix-pilot-build-${name}";
        };
    in {
      packages.${system} = pkgs.lib.mapAttrs mkBundle bundles;
      apps.${system} = (pkgs.lib.mapAttrs (name: _: mkApp name) bundles) // {
        build = mkApp "default";
      };
      devShells.${system} = pkgs.lib.mapAttrs (_: packages: pkgs.mkShell {
        inherit packages;
      }) bundles;
    };
}
