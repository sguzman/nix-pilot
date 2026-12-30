{ pkgs, rscode, nib, blood, bloodEnvironment }:
let
  common = import ./common.nix { inherit pkgs; };
  workspace = import ./workspace.nix { inherit pkgs; name = "blood"; };
  support = pkgs.runCommand "vscode-extension-local-tools-blood-support-0.2.0" {
    passthru = {
      version = "0.2.0";
      vscodeExtPublisher = "local-tools";
      vscodeExtName = "blood-support";
      vscodeExtUniqueId = "local-tools.blood-support";
    };
  } ''
    target="$out/share/vscode/extensions/local-tools.blood-support"
    mkdir -p "$target"
    cp -r ${./blood-extension}/. "$target/"
  '';
  profile = import ./profile.nix {
    inherit pkgs rscode nib;
    name = "blood";
    extensions = common.extensions ++ [
      support
      pkgs.vscode-extensions.vadimcn.vscode-lldb
    ];
    settings = common.settings // workspace.settings // {
      "blood.server.path" = "${blood}/bin/blood";
    };
    workspaceDir = workspace.directory;
    runtimeInputs = bloodEnvironment.tools;
    prepare = bloodEnvironment.exports;
    extraCheck = ''
      ${workspace.checkExtensions profile.extensionDir}
      jq -e '."blood.server.path" == "${blood}/bin/blood"' ${profile.settings}
      jq -e '[.[].identifier.id | ascii_downcase] | index("local-tools.blood-support") != null and index("vadimcn.vscode-lldb") != null' ${profile.extensionDir}/extensions.json
      ${pkgs.nodejs}/bin/node --check ${./blood-extension}/extension.js
      ${pkgs.nodejs}/bin/node --test ${./blood-extension}/protocol.test.js
      python3 -m unittest discover -s ${./.} -p "test_blood_project.py"
      export PATH="${pkgs.lib.makeBinPath bloodEnvironment.tools}:$PATH"
      ${bloodEnvironment.exports}
      export HOME="$TMPDIR/blood-home" BLOOD_CPU=generic
      mkdir -p "$HOME" "$TMPDIR/blood-fixture"
      cp -r ${./fixtures/blood}/. "$TMPDIR/blood-fixture/"
      chmod -R u+w "$TMPDIR/blood-fixture"
      cd "$TMPDIR/blood-fixture"
      blood --version
      blood-project check
      blood-project test
      blood-project build
      test -x build/main
      blood-project run-file --file src/main.blood | grep -x 42
      python3 ${./check-blood-lsp.py} src/main.blood
    '';
  };
in profile
