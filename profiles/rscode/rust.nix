{ pkgs, rscode, nib, rust, llvm, rustTools }:
let
  inherit (pkgs) lib;
  common = import ./common.nix { inherit pkgs nib; };
  workspace = import ./workspace.nix { inherit pkgs; name = "rust"; };
  environment = import ./rust-env.nix { inherit pkgs rust llvm; };
  analyzer = pkgs.rust-analyzer.override { rustPlatform = rust.rustPlatform; };
  profile = import ./profile.nix {
    inherit pkgs rscode;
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
      "rust-analyzer.server.path" = "${analyzer}/bin/rust-analyzer";
      "rust-analyzer.cargo.sysrootSrc" = "${rust.rustPlatform.rustLibSrc}";
    };
    workspaceDir = workspace.directory;
    runtimeInputs = rustTools ++ [ analyzer nib.server ] ++ environment.tools ++ environment.libraries;
    prepare = environment.exports;
    extraCheck = ''
      ${workspace.checkExtensions profile.extensionDir}
      python3 -m unittest discover -s ${./.} -p "test_rust_profile.py"
      jq -e '[.[].identifier.id | ascii_downcase] | index("rust-lang.rust-analyzer") != null and index("vadimcn.vscode-lldb") != null' ${profile.extensionDir}/extensions.json
      jq -e '."rust-analyzer.check.command" == "clippy" and ."[rust]"."editor.formatOnSave" == true' ${profile.settings}
      export PATH="${lib.makeBinPath (rustTools ++ [ analyzer nib.server ] ++ environment.tools)}:$PATH"
      ${environment.exports}
      bash ${./check-rust.sh} ${rust.rustc.version} ${./fixtures/rust}
    '';
  };
in profile
