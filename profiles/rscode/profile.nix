# Shared isolated RSCode launcher and checks for language profiles.
{ pkgs, rscode, name, extensions, settings, workspaceDir, runtimeInputs ? [], prepare ? "", extraCheck ? "" }:
let
  inherit (pkgs) lib;
  extensionDir = pkgs.runCommand "rscode-${name}-extensions" { } ''
    mkdir -p "$out"
    ${lib.concatMapStringsSep "\n" (extension: ''
      ln -s "${extension}/share/vscode/extensions/${extension.vscodeExtUniqueId}" "$out/${extension.vscodeExtUniqueId}"
    '') extensions}
    cp ${pkgs.writeText "rscode-${name}-extensions.json" (pkgs.vscode-utils.toExtensionJson extensions)} "$out/extensions.json"
  '';
  settingsFile = pkgs.writeText "rscode-${name}-settings.json" (builtins.toJSON settings);
  launcher = pkgs.writeShellApplication {
    name = "rscode-${name}";
    runtimeInputs = [ pkgs.coreutils pkgs.jq pkgs.util-linux pkgs.python3 ] ++ runtimeInputs;
    text = ''
      if [[ "$#" -eq 0 ]]; then set -- .; fi
      state="''${XDG_STATE_HOME:-$HOME/.local/state}/rscode/${name}"
      mkdir -p "$state/User"
      state="$(realpath "$state")"
      target="$state/User/settings.json"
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
      remove_legacy_tasks "$state/User/tasks.json" "${name}"
      ${pkgs.python3}/bin/python3 ${./trust_project.py} "$state" ${rscode.version} "$@"
      ${prepare}
      if [[ "$#" -eq 1 && -d "$1" ]]; then
        workspace_path="$(${pkgs.python3}/bin/python3 ${./prepare_workspace.py} "$state" ${workspaceDir} "$1")"
        set -- "$workspace_path"
      fi
      exec > >(${pkgs.coreutils}/bin/tee -a "$state/launcher.log") 2>&1
      echo "Starting RSCode ${name} profile at $state"
      # shellcheck disable=SC1091
      source ${./nvidia-wrapper.sh}
      # Use the host's default graphics selection unless explicitly overridden.
      gpu="''${RSCODE_GPU_WRAPPER:-none}"
      if [[ "$gpu" == auto ]]; then
        if command -v nvidia-smi >/dev/null; then gpu=nvidia; else gpu=none; fi
      fi
      editor="${rscode}/lib/rscode/rscode"
      cache="''${XDG_STATE_HOME:-$HOME/.local/state}/rscode/graphics"
      args=(--user-data-dir "$state" --shared-data-dir "$state/shared" --extensions-dir ${extensionDir} --disable-extension tombi-toml.tombi)
      case "$gpu" in
        none) exec "$editor" "''${args[@]}" "$@" ;;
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
        mesa)
          mkdir -p "$cache"
          wrapper="$(nix build --out-link "$cache/mesa" --print-out-paths github:nix-community/nixGL/4306ae1d15adf3d386f1462b330d4f2648404711#nixVulkanIntel)"
          exec "$wrapper/bin/nixVulkanIntel" "$editor" "''${args[@]}" "$@"
          ;;
        *) echo "RSCODE_GPU_WRAPPER must be none, auto, nvidia, or mesa." >&2; exit 2 ;;
      esac
    '';
  };
  count = builtins.length extensions;
  check = pkgs.runCommand "rscode-${name}-check" {
    nativeBuildInputs = [ pkgs.jq pkgs.diffutils pkgs.python3 ];
  } ''
    test -x ${rscode}/bin/rscode
    test -x ${launcher}/bin/rscode-${name}
    jq -e 'length == ${toString count} and ([.[].identifier.id | ascii_downcase] | unique | length == ${toString count})' ${extensionDir}/extensions.json
    ${lib.concatMapStringsSep "\n" (extension: ''
      test -f "${extensionDir}/${extension.vscodeExtUniqueId}/package.json"
    '') extensions}
    jq -e '."git.confirmSync" == false and ."git.enableSmartCommit" == true and ."git.smartCommitChanges" == "all"' ${settingsFile}
    ${extraCheck}
    mkdir -p "$TMPDIR/home"
    export HOME="$TMPDIR/home"
    ELECTRON_RUN_AS_NODE=1 ${rscode}/lib/rscode/rscode /app/out/cli.js \
      --user-data-dir "$TMPDIR/user" --extensions-dir ${extensionDir} \
      --list-extensions > "$TMPDIR/actual"
    jq -r '.[].identifier.id | ascii_downcase' ${extensionDir}/extensions.json | sort > "$TMPDIR/expected"
    sort "$TMPDIR/actual" > "$TMPDIR/sorted"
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
