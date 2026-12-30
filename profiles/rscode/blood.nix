{ pkgs, rscode, nib, blood, bloodProject }:
let
  common = import ./common.nix { inherit pkgs; };
  workspace = import ./workspace.nix { inherit pkgs; name = "blood"; };
  support = pkgs.runCommand "vscode-extension-local-tools-blood-support-0.1.0" {
    passthru = {
      version = "0.1.0";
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
    runtimeInputs = [ blood bloodProject ];
    prepare = ''export BLOOD_CPU="''${BLOOD_CPU:-generic}"'';
    extraCheck = ''
      ${workspace.checkExtensions profile.extensionDir}
      jq -e '."blood.server.path" == "${blood}/bin/blood"' ${profile.settings}
      jq -e '[.[].identifier.id | ascii_downcase] | index("local-tools.blood-support") != null and index("vadimcn.vscode-lldb") != null' ${profile.extensionDir}/extensions.json
      ${pkgs.nodejs}/bin/node --check ${./blood-extension}/extension.js
      ${pkgs.nodejs}/bin/node --test ${./blood-extension}/protocol.test.js
      export PATH="${blood}/bin:${bloodProject}/bin:$PATH"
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
    '';
  };
in profile
