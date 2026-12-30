{ pkgs, rscode, nib, vls }:
let
  common = import ./common.nix { inherit pkgs nib; };
  workspace = import ./workspace.nix { inherit pkgs; name = "v"; };
  profile = import ./profile.nix {
    inherit pkgs rscode;
    name = "v";
    extensions = common.extensions ++ [
      pkgs.vscode-extensions.vlanguage.vscode-vlang
      pkgs.vscode-extensions.vadimcn.vscode-lldb
    ];
    settings = common.settings // workspace.settings // {
      "editor.inlayHints.enabled" = "on";
      "v.executablePath" = "${pkgs.vlang}/bin/v";
      "v.vls.enable" = true;
      "v.vls.command" = "${vls}/bin/vls";
      "v.vls.diagnostics" = true;
      "v.vls.inlayHints.enabled" = true;
      "v.vls.coverage.enabled" = true;
      "code-runner.executorMap" = { v = "${pkgs.vlang}/bin/v run \"$dir\""; };
      "[v]" = {
        "editor.defaultFormatter" = "vlanguage.vscode-vlang";
        "editor.formatOnSave" = true;
        "editor.insertSpaces" = false;
        "editor.tabSize" = 4;
      };
    };
    workspaceDir = workspace.directory;
    runtimeInputs = (with pkgs; [ vlang vls gcc gdb pkg-config git alejandra common.taplo ]) ++ [ nib.server ];
    extraCheck = ''
      ${workspace.checkExtensions profile.extensionDir}
      jq -e '[.[].identifier.id | ascii_downcase] | index("vlanguage.vscode-vlang") != null and index("vadimcn.vscode-lldb") != null' ${profile.extensionDir}/extensions.json
      jq -e '."v.vls.enable" == true and ."[v]"."editor.insertSpaces" == false' ${profile.settings}
      export HOME="$TMPDIR/vls-home" XDG_CACHE_HOME="$TMPDIR/vls-cache"
      mkdir -p "$HOME" "$XDG_CACHE_HOME"
      ${pkgs.vlang}/bin/v version
      python3 - <<'PY'
      import json, subprocess
      message = {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"capabilities": {}}}
      body = json.dumps(message).encode()
      frame = f"Content-Length: {len(body)}\r\n\r\n".encode() + body
      proc = subprocess.run(["${vls}/bin/vls"], input=frame, capture_output=True, timeout=10)
      assert proc.returncode == 0, proc.stderr
      assert b'"capabilities"' in proc.stdout and b'"id":1' in proc.stdout, proc.stdout
      PY
    '';
  };
in profile
