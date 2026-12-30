{
  description = "nix-pilot: Local package cache and toolsets";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/release-26.11";
  inputs.nib-src = {
    url = "github:manic-systems/nib";
    flake = false;
  };

  outputs = { nixpkgs, nib-src, ... }:
    let
      # Add a target here after checking package availability and platform-specific bundles.
      supportedSystems = [ "x86_64-linux" ];
      forSystems = nixpkgs.lib.genAttrs supportedSystems;
      perSystem = system:
    let
      pkgs = import nixpkgs {
        inherit system;
        config.allowUnfree = true;
      };

      generalTools = with pkgs; [
        rom
      ];

      # Keep the compiler, Cargo, formatter and Clippy on one toolchain.
      rust = pkgs.rustPackages_1_99;
      rustAnalyzer = pkgs.rust-analyzer.override { rustPlatform = rust.rustPlatform; };
      rustTools = assert rust.rustc.version == "1.99.1"; [
        rust.rustc
        rust.cargo
        rust.rustfmt
        rust.clippy
        rustAnalyzer
      ] ++ (with pkgs; [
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
      rustEnvironment = import ./profiles/rscode/rust-env.nix { inherit pkgs rust llvm; };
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

      # Mathlib's upstream cache needs the matching upstream Lean toolchain.
      # Fetch outside the Nix sandbox, validate, then import a local snapshot.
      mathlibApp = pkgs.writeShellApplication {
        name = "nix-pilot-mathlib";
        runtimeInputs = with pkgs; [ elan git curl coreutils util-linux zstd ];
        text = ''
          revision=56a005855ea17e0b0958f73ec801ae140b0a1679
          toolchain=leanprover/lean4:v4.35.0
          root="$(pwd -P)/result-mathlib"
          state="''${XDG_CACHE_HOME:-$HOME/.cache}/nix-pilot/mathlib-v4.35.0"
          workspace="$state/mathlib-4.35.0"
          export ELAN_HOME="$state/elan"
          export MATHLIB_CACHE_DIR="$state/archives"
          unset MATHLIB_CACHE_GET_URL MATHLIB_CACHE_DEBUG_USE_LEGACY
          mkdir -p "$workspace" "$MATHLIB_CACHE_DIR"
          exec 9>"$state/lock"
          flock 9

          if [[ -L "$root" && -f "$root/.nix-pilot-mathlib-revision" ]] &&
             [[ "$(cat "$root/.nix-pilot-mathlib-revision")" == "$revision" ]] &&
             nix-store --check-validity "$(readlink -f "$root")"; then
            echo "Mathlib already cached: $(readlink -f "$root")"
            exit 0
          fi
          if [[ -e "$root" || -L "$root" ]]; then
            echo "Unexpected existing result-mathlib; inspect it before removing it." >&2
            exit 1
          fi

          if [[ ! -d "$workspace/.git" ]]; then
            git -C "$workspace" init
          fi
          if ! git -C "$workspace" rev-parse --verify HEAD >/dev/null 2>&1; then
            git -C "$workspace" fetch --depth=1 https://github.com/leanprover-community/mathlib4.git "$revision"
            git -C "$workspace" checkout --detach "$revision"
          fi
          [[ "$(git -C "$workspace" rev-parse HEAD)" == "$revision" ]]
          git -C "$workspace" diff --exit-code HEAD
          cd "$workspace"
          [[ "$(cat lean-toolchain)" == "$toolchain" ]]
          elan toolchain install "$toolchain"
          elan run "$toolchain" lake exe cache get --repo=leanprover-community/mathlib4 --cache-from=master
          git diff --exit-code HEAD

          probe="$(mktemp "$workspace/NixPilotSmokeXXXXXX.lean")"
          trap 'rm -f "$probe"' EXIT
          printf 'import Mathlib\nexample : (1 : Nat) + 1 = 2 := by norm_num\n' > "$probe"
          elan run "$toolchain" lake env lean "$probe"
          rm -f "$probe"
          trap - EXIT

          printf '%s\n' "$revision" > .nix-pilot-mathlib-revision
          store_path="$(nix-store --add "$workspace")"
          nix-store --add-root "$root" --realise "$store_path"
          [[ "$(readlink -f "$root")" == "$store_path" ]]
          echo "Mathlib snapshot and retained download cache sizes:"
          du -sh "$store_path" "$MATHLIB_CACHE_DIR" "$ELAN_HOME" "$workspace"
        '';
      };

      # One interpreter and one coherent scientific package set.
      python = pkgs.python314.withPackages (ps: with ps; [
        pip setuptools wheel packaging pytest
        numpy scipy pandas sympy matplotlib scikit-learn requests ipython
      ]);
      pythonTools = [ python pkgs.uv pkgs.ruff ];

      # Use one SBCL ABI for all Nix-managed Lisp systems.
      lisp = pkgs.sbcl.withPackages (ps: with ps; [
        alexandria cffi fiveam slynk
      ]);
      lispTools = [ lisp pkgs.sbclPackages.qlot-cli ];

      # Lua 5.4 tools share one ABI. Expose LuaJIT separately to avoid
      # its competing lua executable and incompatible Lua 5.1 module paths.
      lua = pkgs.lua5_4.withPackages (ps: with ps; [
        luarocks busted luafilesystem
      ]);
      luaJitTool = pkgs.runCommand "nix-pilot-luajit" { } ''
        mkdir -p "$out/bin"
        ln -s ${pkgs.luajit}/bin/luajit "$out/bin/luajit"
      '';
      luaTools = [ lua luaJitTool pkgs.stylua ];

      # Target scientific papers, not the complete TeX Live distribution.
      tex = pkgs.texlive.withPackages (ps: with ps; [
        scheme-small collection-luatex collection-xetex
        latexmk latexindent chktex biblatex biber csquotes
        amsmath amscls amsfonts mathtools hyperref cleveref
        booktabs geometry pgf pgfplots microtype listings fontspec unicode-math
      ]);
      latexTools = [ tex pkgs.poppler-utils ];

      # Cache graphics development libraries and software-rendering drivers.
      # Do not change the host GPU driver or require a display in smoke tests.
      graphicsLibs = with pkgs; [
        raylib glfw sdl3 vulkan-headers vulkan-loader libglvnd
      ];
      graphicsTools = with pkgs; graphicsLibs ++ [
        mesa vulkan-tools glslang shaderc spirv-tools pkg-config
        (writeShellScriptBin "nix-pilot-graphics-env" ''
          export PKG_CONFIG_PATH="${lib.makeSearchPathOutput "dev" "lib/pkgconfig" graphicsLibs}:${lib.makeSearchPath "lib/pkgconfig" graphicsLibs}:''${PKG_CONFIG_PATH:-}"
          export VK_DRIVER_FILES="${mesa}/share/vulkan/icd.d/lvp_icd.x86_64.json"
          export __EGL_VENDOR_LIBRARY_FILENAMES="${mesa}/share/glvnd/egl_vendor.d/50_mesa.json"
          export LIBGL_DRIVERS_PATH="${mesa}/lib/dri"
          export LIBGL_ALWAYS_SOFTWARE=1
          exec "$@"
        '')
      ];

      # Modular CUDA compiler tools, using the upstream supported GCC backend.
      # No host driver replacement, no full toolkit or ML libraries.
      cuda = pkgs.cudaPackages;
      nvidiaTools = [
        cuda.cuda_nvcc cuda.cuda_cudart cuda.cuda_crt cuda.cccl
        cuda.cuda_cuobjdump cuda.cuda_nvdisasm
        pkgs.nvtopPackages.nvidia
        (pkgs.writeShellScriptBin "nix-pilot-nvcc" ''
          exec ${cuda.cuda_nvcc}/bin/nvcc \
            -I${cuda.cuda_cudart}/include -I${cuda.cuda_crt}/include \
            -I${cuda.cccl}/include -L${cuda.cuda_cudart}/lib \
            -Xlinker -rpath -Xlinker ${cuda.cuda_cudart}/lib "$@"
        '')
      ];

      # Reuse native Rust and LLVM 23 for freestanding WebAssembly.
      # WASI libc is target-specific; no separate SDK/compiler is needed.
      wasiLibc = pkgs.pkgsCross.wasi32.libc;
      wasiBuiltins = pkgs.pkgsCross.wasi32.llvmPackages_23.compiler-rt;
      # Clang's native resource directory lacks the WASI builtins archive.
      wasiResource = pkgs.runCommand "nix-pilot-wasi-resource" { } ''
        mkdir -p "$out/lib/wasm32-unknown-wasip1" "$out/lib/wasi"
        ln -s "${llvm.clang-unwrapped.lib}/lib/clang/23/include" "$out/include"
        archive="${wasiBuiltins}/lib/wasip1/libclang_rt.builtins-wasm32.a"
        test -f "$archive" || { echo "Missing WASI builtins: $archive" >&2; exit 1; }
        ln -s "$archive" "$out/lib/wasm32-unknown-wasip1/libclang_rt.builtins.a"
        ln -s "$archive" "$out/lib/wasi/libclang_rt.builtins-wasm32.a"
      '';
      wasmTools = with pkgs; [
        wasmtime binaryen wabt wasm-tools wasm-pack
        rust.rustc llvm.clang-unwrapped llvm.lld
        (writeShellScriptBin "nix-pilot-wasi-clang" ''
          exec ${llvm.clang-unwrapped}/bin/clang --target=wasm32-wasip1 \
            -resource-dir=${wasiResource} --sysroot=${wasiLibc} -isystem ${lib.getDev wasiLibc}${wasiLibc.incdir} \
            -L${lib.getLib wasiLibc}${wasiLibc.libdir} \
            -B${lib.getLib wasiLibc}${wasiLibc.libdir} -fuse-ld=${llvm.lld}/bin/wasm-ld "$@"
        '')
      ];

      nib = import ./packages/nib.nix { inherit pkgs; source = nib-src; };
      rscode = import ./packages/rscode.nix { inherit pkgs; };
      rscodeGraphics = import ./packages/rscode-graphics.nix { inherit pkgs; };
      rscodeFonts = import ./packages/rscode-fonts.nix { inherit pkgs; };
      rustEditor = import ./profiles/rscode/rust.nix { inherit pkgs rscode nib rust llvm rustTools; };
      nixEditor = import ./profiles/rscode/nix.nix { inherit pkgs rscode nib; };
      blood = pkgs.callPackage ./packages/blood.nix { };
      bloodProject = pkgs.writeShellApplication {
        name = "blood-project";
        runtimeInputs = [ pkgs.python3 blood ];
        text = ''exec python3 ${./profiles/rscode/blood-project.py} "$@"'';
      };
      bloodTools = [ blood bloodProject ];
      bloodEnvironment = import ./profiles/rscode/blood-env.nix { inherit pkgs blood bloodProject; };
      bloodEditor = import ./profiles/rscode/blood.nix { inherit pkgs rscode nib blood bloodEnvironment; };
      pythonEditor = import ./profiles/rscode/python.nix { inherit pkgs rscode nib; };
      rubyEditor = import ./profiles/rscode/ruby.nix { inherit pkgs rscode nib; };
      vls = import ./packages/vls.nix { inherit pkgs; };
      vEditor = import ./profiles/rscode/v.nix { inherit pkgs rscode nib vls; };

      bundles = {
        default = generalTools;
        rust = rustTools;
        cpp = cppTools;
        lean = leanTools;
        blood = bloodTools;
        python = pythonTools;
        lisp = lispTools;
        lua = luaTools;
        latex = latexTools;
        graphics = graphicsTools;
        nvidia = nvidiaTools;
        wasm = wasmTools;
      };

      # Nib is available in every development shell, including the default.
      mkDevShell = args: pkgs.mkShell (args // {
        packages = (args.packages or []) ++ [ nib.server ];
      });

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
            runtimeInputs = [ pkgs.rom ];
            text = ''
              exec rom build .#${name} -- --out-link ${if name == "default" then "result" else "result-${name}"} "$@"
            '';
          };
        in {
          type = "app";
          program = "${wrapper}/bin/nix-pilot-build-${name}";
        };
      # No ecosystem packages in the runner closure: inspect the store first.
      mkCheck = mode: selection:
        let
          runner = pkgs.writeShellScriptBin "nix-pilot-check" ''
            export PATH="${pkgs.lib.makeBinPath [ pkgs.coreutils pkgs.rom ]}:$PATH"
            exec ${pkgs.bash}/bin/bash ${./scripts/check.sh} ${mode} ${selection}
          '';
        in {
          type = "app";
          program = "${runner}/bin/nix-pilot-check";
        };
    in {
      packages = pkgs.lib.mapAttrs mkBundle bundles // {
        inherit rscode;
        nib = nib.server;
        rscode-nix = nixEditor.launcher;
        rscode-rust = rustEditor.launcher;
        rscode-blood = bloodEditor.launcher;
        rscode-python = pythonEditor.launcher;
        rscode-ruby = rubyEditor.launcher;
        rscode-v = vEditor.launcher;
        inherit vls;
      };
      checks = {
        nib = nib.check;
        rscode-graphics = rscodeGraphics.check;
        rscode-fonts = rscodeFonts.check;
        rscode-nix = nixEditor.check;
        rscode-rust = rustEditor.check;
        rscode-blood = bloodEditor.check;
        rscode-python = pythonEditor.check;
        rscode-ruby = rubyEditor.check;
        rscode-v = vEditor.check;
      };
      apps = (pkgs.lib.mapAttrs (name: _: mkApp name) bundles) // {
        build = mkApp "default";
        rscode = {
          type = "app";
          program = "${nixEditor.launcher}/bin/rscode-nix";
        };
        rscode-nix = {
          type = "app";
          program = "${nixEditor.launcher}/bin/rscode-nix";
        };
        rscode-rust = {
          type = "app";
          program = "${rustEditor.launcher}/bin/rscode-rust";
        };
        rscode-blood = {
          type = "app";
          program = "${bloodEditor.launcher}/bin/rscode-blood";
        };
        rscode-python = {
          type = "app";
          program = "${pythonEditor.launcher}/bin/rscode-python";
        };
        rscode-ruby = {
          type = "app";
          program = "${rubyEditor.launcher}/bin/rscode-ruby";
        };
        rscode-v = {
          type = "app";
          program = "${vEditor.launcher}/bin/rscode-v";
        };
        check = mkCheck "cached" "all";
        check-all = mkCheck "all" "all";
        versions = mkCheck "versions" "all";
        check-interop = mkCheck "cached" "interop";
        check-rust = mkCheck "cached" "rust";
        check-cpp = mkCheck "cached" "cpp";
        check-lean = mkCheck "cached" "lean";
        check-python = mkCheck "cached" "python";
        check-lisp = mkCheck "cached" "lisp";
        check-lua = mkCheck "cached" "lua";
        check-latex = mkCheck "cached" "latex";
        check-graphics = mkCheck "cached" "graphics";
        check-nvidia = mkCheck "cached" "nvidia";
        check-wasm = mkCheck "cached" "wasm";
        mathlib = {
          type = "app";
          program = "${mathlibApp}/bin/nix-pilot-mathlib";
        };
      };
      devShells = (pkgs.lib.mapAttrs (_: packages: mkDevShell {
        inherit packages;
      }) bundles) // {
        nix = mkDevShell {
          packages = [ pkgs.alejandra pkgs.rom ];
        };
        rust = mkDevShell {
          packages = rustTools ++ rustEnvironment.tools ++ (with pkgs; [ fish starship rom ]);
          buildInputs = rustEnvironment.libraries;
          shellHook = rustEnvironment.exports;
        };
        blood = mkDevShell {
          packages = bloodEnvironment.tools ++ (with pkgs; [
            jq fish starship mcfly mcfly-fzf fzf zoxide fd eza rom
          ]);
          shellHook = bloodEnvironment.exports + ''
            export MCFLY_FUZZY=2
            export MCFLY_KEY_SCHEME=vim
          '';
        };
        python = mkDevShell {
          packages = pythonTools ++ (with pkgs; [ ty git fish starship rom ]);
          UV_PYTHON = "${pkgs.python314}/bin/python3.14";
          UV_PYTHON_DOWNLOADS = "never";
        };
        ruby = mkDevShell {
          packages = with pkgs; [ ruby bundler bundix pkg-config gcc gnumake git fish starship rom ];
          buildInputs = with pkgs; [ openssl zlib libyaml libffi readline sqlite ];
          shellHook = ''
            export GEM_HOME="$PWD/.gem"
            export BUNDLE_PATH="$PWD/vendor/bundle"
            export PATH="$GEM_HOME/bin:$PATH"
            mkdir -p "$GEM_HOME"
          '';
        };
        v = mkDevShell {
          packages = with pkgs; [
            vlang vls gcc gdb pkg-config alejandra (taplo.override { withLsp = true; })
            jq git fish starship mcfly mcfly-fzf fzf zoxide fd eza rom
          ];
          shellHook = ''
            export MCFLY_FUZZY=2
            export MCFLY_KEY_SCHEME=vim
          '';
        };
      };
    };
    in {
      packages = forSystems (system: (perSystem system).packages);
      checks = forSystems (system: (perSystem system).checks);
      apps = forSystems (system: (perSystem system).apps);
      devShells = forSystems (system: (perSystem system).devShells);
    };
}
