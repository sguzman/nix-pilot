{ pkgs, rscode, nib, rust, llvm, rustTools }:
let
  inherit (pkgs) lib;
  common = import ./common.nix { inherit pkgs; };
  workspace = import ./workspace.nix { inherit pkgs; name = "rust"; };
  environment = import ./rust-env.nix { inherit pkgs rust llvm; };
  analyzer = environment.analyzerServer;
  formatters = import ../../packages/rust-lldb-formatters.nix {
    inherit pkgs;
    version = rust.rustc.version;
  };
  fishProfile = { "Nix Fish" = { path = "${environment.fishShell}/bin/nix-pilot-rust-fish"; args = []; }; };
  profile = import ./profile.nix {
    inherit pkgs rscode nib;
    name = "rust";
    extensions = common.extensions ++ [
      pkgs.vscode-extensions.rust-lang.rust-analyzer
      (common.fromOpenVSX common.locked."ryanluker.vscode-coverage-gutters")
      pkgs.vscode-extensions.vadimcn.vscode-lldb
      (common.fromOpenVSX common.locked."fill-labs.dependi")
      (common.fromOpenVSX common.locked."itsyaasir.rust-feature-toggler")
      (import ../../packages/rust-use-graph.nix { inherit pkgs; })
    ];
    settings = common.settings // workspace.settings // {
      "rust-analyzer.runnables.command" = "${environment.cargoWrapper}/bin/cargo";
      "rust-analyzer.cargo.extraEnv" = { CARGO = "${environment.cargoWrapper}/bin/cargo"; };
      "code-runner.executorMap" = { rust = "${environment.cargoWrapper}/bin/cargo run"; };
      "terminal.integrated.profiles.linux" = fishProfile;
      "terminal.integrated.profiles.osx" = fishProfile;
      "terminal.integrated.defaultProfile.linux" = "Nix Fish";
      "terminal.integrated.defaultProfile.osx" = "Nix Fish";
      "terminal.integrated.automationProfile.linux" = { path = "${environment.fishShell}/bin/nix-pilot-rust-fish"; };
      "terminal.integrated.automationProfile.osx" = { path = "${environment.fishShell}/bin/nix-pilot-rust-fish"; };
      "rust-analyzer.server.path" = "${analyzer}/bin/rust-analyzer";
      "rust-analyzer.cargo.sysrootSrc" = "${rust.rustPlatform.rustLibSrc}";
      "lldb.script" = {
        lang.rust.formatters = "${formatters}";
      };
    };
    workspaceDir = workspace.directory;
    workspaceCargo = "${environment.cargoWrapper}/bin/cargo";
    isolateInstance = true;
    runtimeInputs = rustTools ++ [ analyzer ] ++ environment.tools ++ environment.libraries;
    prepare = environment.exports + ''
      export PATH="${environment.cargoWrapper}/bin:$PATH"
      export VSCODE_CLI=1
    '';
    extraCheck = ''
      ${workspace.checkExtensions profile.extensionDir}
      python3 -m unittest discover -s ${./.} -p "test_rust_profile.py"
      jq -e '[.[].identifier.id | ascii_downcase] | index("rust-lang.rust-analyzer") != null and index("vadimcn.vscode-lldb") != null' ${profile.extensionDir}/extensions.json
      jq -e '."rust-analyzer.check.command" == "clippy" and ."[rust]"."editor.formatOnSave" == true' ${profile.settings}
      test -x ${analyzer}/bin/rust-analyzer
      test -f ${formatters}/lldb_lookup.py
      test -f ${formatters}/lldb_providers.py
      test -f ${formatters}/rust_types.py
      test -f ${formatters}/lldb_commands
      jq -e --arg path "${formatters}" '."lldb.script".lang.rust.formatters == $path' ${profile.settings}
      export PATH="${lib.makeBinPath (rustTools ++ [ analyzer ] ++ environment.tools)}:$PATH"
      export HOME="$TMPDIR/rscode-rust-home" XDG_CACHE_HOME="$TMPDIR/rscode-rust-cache"
      mkdir -p "$HOME"
      ${environment.exports}
      bash ${./check-rust.sh} ${rust.rustc.version} ${./fixtures/rust}
      jq -e --arg cargo "${environment.cargoWrapper}/bin/cargo" \
        '."rust-analyzer.runnables.command" == $cargo' ${profile.settings}
      test -x ${environment.fishShell}/bin/nix-pilot-rust-fish
      bash ${./check-rust-isolation.sh} ${pkgs.writeText "rust-profile-exports.sh" environment.exports} \
        ${environment.hostRunnerVariable} ${./fixtures/rust} \
        ${environment.cargoWrapper}/bin/cargo ${environment.fishShell}/bin/nix-pilot-rust-fish
    '';
  };
in profile
