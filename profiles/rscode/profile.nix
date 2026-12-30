# Shared isolated RSCode launcher and checks for language profiles.
{ pkgs, rscode, nib, name, extensions, settings, workspaceDir ? null, workspaceCargo ? null, isolateInstance ? false, runtimeInputs ? [], prepare ? "", extraCheck ? "" }:
let
  inherit (pkgs) lib;
  # Every managed profile gets the Nix client, server and settings.
  profileExtensions = [ nib.extension ] ++ extensions;
  graphics = import ../../packages/rscode-graphics.nix { inherit pkgs; };
  fonts = import ../../packages/rscode-fonts.nix { inherit pkgs; };
  extensionDir = pkgs.runCommand "rscode-${name}-extensions" { } ''
    mkdir -p "$out"
    ${lib.concatMapStringsSep "\n" (extension: ''
      ln -s "${extension}/share/vscode/extensions/${extension.vscodeExtUniqueId}" "$out/${extension.vscodeExtUniqueId}"
    '') profileExtensions}
    cp ${pkgs.writeText "rscode-${name}-extensions.json" (pkgs.vscode-utils.toExtensionJson profileExtensions)} "$out/extensions.json"
  '';
  settingsFile = pkgs.writeText "rscode-${name}-settings.json" (builtins.toJSON (settings // nib.settings));
  launcher = pkgs.writeShellApplication {
    name = "rscode-${name}";
    runtimeInputs = [ pkgs.coreutils pkgs.jq pkgs.util-linux pkgs.python3 pkgs.fontconfig nib.server ] ++ runtimeInputs;
    text = ''
      export FONTCONFIG_FILE=${fonts.config}
      if [[ "$#" -eq 0 ]]; then set -- .; fi
      state="''${XDG_STATE_HOME:-$HOME/.local/state}/rscode/${name}"
      mkdir -p "$state/User"
      state="$(realpath "$state")"
      user_data="$state"
      ${lib.optionalString isolateInstance ''
        # A running editor otherwise reuses the old process environment.
        user_data="$state/instances/${builtins.hashString "sha256" (toString settingsFile + toString extensionDir + prepare)}"
      ''}
      mkdir -p "$user_data/User"
      target="$user_data/User/settings.json"
      if [[ -L "$target" ]]; then
        case "$(readlink "$target")" in
          /nix/store/*) ;;
          *) echo "Refusing to replace non-Nix settings link: $target" >&2; exit 1 ;;
        esac
      elif [[ -e "$target" ]]; then
        echo "Refusing to replace existing settings: $target" >&2
        exit 1
      fi
      ln -sfnT ${settingsFile} "$target"
      # shellcheck disable=SC1091
      source ${./link-user-file.sh}
      remove_legacy_tasks "$user_data/User/tasks.json" "${name}"
      ${pkgs.python3}/bin/python3 ${./trust_project.py} "$user_data" ${rscode.version} "$@"
      ${prepare}
      ${lib.optionalString (workspaceDir != null) ''
        if [[ "$#" -eq 1 && -d "$1" ]]; then
          workspace_path="$(${pkgs.python3}/bin/python3 ${./prepare_workspace.py} ${lib.optionalString (workspaceCargo != null) "--cargo ${lib.escapeShellArg workspaceCargo}"} "$state" ${workspaceDir} "$1")"
          set -- "$workspace_path"
        fi
      ''}
      exec > >(${pkgs.coreutils}/bin/tee -a "$state/launcher.log") 2>&1
      echo "Starting RSCode ${name} profile at $state"
      # shellcheck disable=SC1091
      source ${./nvidia-wrapper.sh}
      # Prefer Mesa on non-NixOS systems, including hybrid AMD/NVIDIA hosts.
      gpu="''${RSCODE_GPU_WRAPPER:-auto}"
      editor="${rscode}/lib/rscode/rscode"
      cache="''${XDG_STATE_HOME:-$HOME/.local/state}/rscode/graphics"
      args=(--user-data-dir "$user_data" --shared-data-dir "$state/shared" --extensions-dir ${extensionDir} --disable-extension tombi-toml.tombi)
      case "$gpu" in
        none) exec "$editor" "''${args[@]}" "$@" ;;
        auto|mesa) exec ${graphics.wrapper}/bin/rscode-graphics "$editor" "''${args[@]}" "$@" ;;
        nvidia)
          if ! command -v nvidia-smi >/dev/null; then
            echo "nvidia-smi was not found. Use RSCODE_GPU_WRAPPER=none if appropriate." >&2
            exit 1
          fi
          driver_output="$(nvidia-smi --query-gpu=driver_version --format=csv,noheader)"
          IFS= read -r version <<< "$driver_output"
          wrapper="$(prepare_nvidia_wrapper "$cache/nvidia" "$version" "${pkgs.jq}/bin/jq" "${pkgs.util-linux}/bin/flock")"
          egl_env=()
          if [[ -r /usr/share/glvnd/egl_vendor.d/50_mesa.json ]]; then
            egl_env+=( "__EGL_VENDOR_LIBRARY_FILENAMES=/usr/share/glvnd/egl_vendor.d/50_mesa.json" )
          fi
          export RUST_BACKTRACE="''${RUST_BACKTRACE:-1}"
          exec "$wrapper/bin/nixVulkanNvidia-$version" ${pkgs.coreutils}/bin/env "''${egl_env[@]}" "$editor" "''${args[@]}" "$@"
          ;;
        *) echo "RSCODE_GPU_WRAPPER must be none, auto, nvidia, or mesa." >&2; exit 2 ;;
      esac
    '';
  };
  count = builtins.length profileExtensions;
  check = pkgs.runCommand "rscode-${name}-check" {
    nativeBuildInputs = [ pkgs.jq pkgs.diffutils pkgs.python3 ];
  } ''
    test -x ${nib.server}/bin/nib
    jq -e '."nib.server.path" == "${nib.server}/bin/nib"' ${settingsFile}
    jq -e '[.[].identifier.id | ascii_downcase] | index("manic-systems.nib") != null' ${extensionDir}/extensions.json
    test -x ${rscode}/bin/rscode
    test -x ${launcher}/bin/rscode-${name}
    jq -e 'length == ${toString count} and ([.[].identifier.id | ascii_downcase] | unique | length == ${toString count})' ${extensionDir}/extensions.json
    ${lib.concatMapStringsSep "\n" (extension: ''
      test -f "${extensionDir}/${extension.vscodeExtUniqueId}/package.json"
    '') profileExtensions}
    jq -e '."terminal.integrated.defaultProfile.osx" == "Nix Fish" and
      ."terminal.integrated.profiles.osx"."Nix Fish" == ."terminal.integrated.profiles.linux"."Nix Fish"' ${settingsFile}
    test -x "$(jq -r '."terminal.integrated.profiles.osx"."Nix Fish".path' ${settingsFile})"
    jq -e '."git.confirmSync" == false and ."git.enableSmartCommit" == true and ."git.smartCommitChanges" == "all"' ${settingsFile}
    ${extraCheck}
    mkdir -p "$TMPDIR/home"
    export HOME="$TMPDIR/home"
    ELECTRON_RUN_AS_NODE=1 ${rscode}/lib/rscode/rscode /app/out/cli.js \
      --user-data-dir "$TMPDIR/user" --extensions-dir ${extensionDir} \
      --list-extensions > "$TMPDIR/actual"
    jq -r '.[].identifier.id | ascii_downcase' ${extensionDir}/extensions.json | sort > "$TMPDIR/expected"
    tr '[:upper:]' '[:lower:]' < "$TMPDIR/actual" | sort > "$TMPDIR/sorted"
    diff -u "$TMPDIR/expected" "$TMPDIR/sorted"
    python3 -m unittest discover -s ${./.} -p "test_trust_project.py"
    python3 -m unittest discover -s ${./.} -p "test_workspace_profiles.py"
    python3 -m unittest discover -s ${./.} -p "test_prepare_workspace.py"
    touch "$out"
  '';
in {
  inherit launcher check extensionDir;
  settings = settingsFile;
}
