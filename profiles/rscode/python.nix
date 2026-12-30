# RSCode Python profile. Other profiles can reuse the launcher and extension set.
{ pkgs, rscode, nib }:
let
  inherit (pkgs) lib;
  workspace = import ./workspace.nix { inherit pkgs; name = "python"; };
  locked = builtins.fromJSON (builtins.readFile ./open-vsx.json);
  # These universal VSIX hashes are from nix-community/nix-vscode-extensions'
  # data/cache/open-vsx-latest.json. Keep the URL spelling from that index.
  fromOpenVSX = entry:
    pkgs.vscode-utils.buildVscodeMarketplaceExtension {
      mktplcRef = {
        inherit (entry) publisher name version;
      };
      vsix = pkgs.fetchurl {
        url = "https://open-vsx.org/api/${entry.publisher}/${entry.name}/${entry.version}/file/${entry.publisher}.${entry.name}-${entry.version}.vsix";
        inherit (entry) hash;
      };
    };
  taplo = pkgs.taplo.override { withLsp = true; };
  testTools = pkgs.python314.withPackages (ps: [ ps.pytest ps.pytest-cov ps.coverage ]);
  ext = pkgs.vscode-extensions;
  # The launcher uses an immutable extension directory, so include local commands here.
  localShortcuts = pkgs.runCommand "vscode-extension-local-tools-rscode-shortcuts-0.2.1" {
    passthru = {
      version = "0.2.1";
      vscodeExtPublisher = "local-tools";
      vscodeExtName = "rscode-shortcuts";
      vscodeExtUniqueId = "local-tools.rscode-shortcuts";
    };
  } ''
    target="$out/share/vscode/extensions/local-tools.rscode-shortcuts"
    mkdir -p "$target"
    cp ${./shortcuts/package.json} "$target/package.json"
    cp ${./shortcuts/extension.js} "$target/extension.js"
  '';
  extensions = [
    localShortcuts
    ext.kamadorueda.alejandra
    (fromOpenVSX locked."formulahendry.code-runner")
    (fromOpenVSX locked."bbenoist.nix")
    nib.extension
    ext.ms-python.python
    ext.ms-python.debugpy
    ext.ms-python.vscode-python-envs
    ext.charliermarsh.ruff
    ext.vscode-icons-team.vscode-icons
    ext.astral-sh.ty
    (fromOpenVSX locked."tamasfe.even-better-toml")
    (fromOpenVSX locked."eamodio.gitlens")
    (fromOpenVSX locked."usernamehw.errorlens")
    (fromOpenVSX locked."ryanluker.vscode-coverage-gutters")
  ];
  extensionDir = pkgs.runCommand "rscode-python-extensions" { } ''
    mkdir -p "$out"
    ${lib.concatMapStringsSep "\n" (extension: ''
      ln -s "${extension}/share/vscode/extensions/${extension.vscodeExtUniqueId}" "$out/${extension.vscodeExtUniqueId}"
    '') extensions}
    cp ${pkgs.writeText "rscode-python-extensions.json" (pkgs.vscode-utils.toExtensionJson extensions)} "$out/extensions.json"
  '';
  settings = pkgs.writeText "rscode-python-settings.json" (builtins.toJSON ({
    "workbench.iconTheme" = "vscode-icons";
    "editor.minimap.enabled" = false;
    "editor.mouseWheelZoom" = true;
    "git.confirmSync" = false;
    "git.enableSmartCommit" = true;
    "git.smartCommitChanges" = "all";
    "evenBetterToml.taplo.bundled" = false;
    "evenBetterToml.taplo.path" = "${taplo}/bin/taplo";
    "[toml]" = {
      "editor.defaultFormatter" = "tamasfe.even-better-toml";
      "editor.formatOnSave" = true;
    };
    "extensions.autoUpdate" = false;
    "extensions.autoCheckUpdates" = false;
    "python.languageServer" = "None";
    "python.testing.pytestEnabled" = true;
    "python.testing.unittestEnabled" = false;
    "alejandra.program" = "${pkgs.alejandra}/bin/alejandra";
    "[python]" = {
      "editor.defaultFormatter" = "charliermarsh.ruff";
      "editor.formatOnSave" = true;
      "editor.codeActionsOnSave" = {
        "source.fixAll.ruff" = "explicit";
        "source.organizeImports.ruff" = "explicit";
      };
    };
  } // nib.settings // workspace.settings // {
    "python.defaultInterpreterPath" = "${pkgs.python314}/bin/python3.14";
    "ruff.path" = [ "${pkgs.ruff}/bin/ruff" ];
  }));
  launcher = pkgs.writeShellApplication {
    name = "rscode-python";
    runtimeInputs = [ pkgs.coreutils pkgs.jq pkgs.util-linux pkgs.python314 testTools pkgs.uv pkgs.ruff pkgs.ty taplo pkgs.alejandra nib.server pkgs.git ];
    text = ''
      if [[ "$#" -eq 0 ]]; then set -- .; fi
      state="''${XDG_STATE_HOME:-$HOME/.local/state}/rscode/python"
      mkdir -p "$state/User"
      state="$(realpath "$state")"
      target="$state/User/settings.json"
      # Preserve user files. Only replace links previously managed by Nix.
      if [[ -L "$target" ]]; then
        case "$(readlink "$target")" in
          /nix/store/*) ;;
          *) echo "Refusing to replace non-Nix settings link: $target" >&2; exit 1 ;;
        esac
      elif [[ -e "$target" ]]; then
        echo "Refusing to replace existing settings: $target" >&2
        exit 1
      fi
      ln -sfnT ${settings} "$target"
      # shellcheck disable=SC1091
      source ${./link-user-file.sh}
      remove_legacy_tasks "$state/User/tasks.json" python
      ${pkgs.python314}/bin/python3 ${./trust_project.py} "$state" ${rscode.version} "$@"
      project=""
      if [[ "$#" -eq 0 ]]; then
        project="$PWD"
      elif [[ "$#" -eq 1 && -d "$1" ]]; then
        project="$(realpath "$1")"
      fi
      if [[ -n "$project" && -f "$project/pyproject.toml" && -f "$project/uv.lock" ]]; then
        export UV_PYTHON="${pkgs.python314}/bin/python3.14" UV_PYTHON_DOWNLOADS=never
        uv sync --locked --project "$project"
      fi
      if [[ "$#" -eq 1 && -d "$1" ]]; then
        workspace_path="$(${pkgs.python314}/bin/python3 ${./prepare_workspace.py} \
          --python ${pkgs.python314}/bin/python3.14 --ruff ${pkgs.ruff}/bin/ruff \
          "$state" ${workspace.directory} "$1")"
        set -- "$workspace_path"
      fi
      # Launch the GUI directly so startup failures remain visible.
      exec > >(${pkgs.coreutils}/bin/tee -a "$state/launcher.log") 2>&1
      echo "Starting RSCode Python profile at $state"
      # The helper is checked separately from the generated launcher.
      # shellcheck disable=SC1091
      source ${./nvidia-wrapper.sh}
      gpu="''${RSCODE_GPU_WRAPPER:-none}"
      if [[ "$gpu" == auto ]]; then
        if command -v nvidia-smi >/dev/null; then gpu=nvidia; else gpu=none; fi
      fi
      editor="${rscode}/lib/rscode/rscode"
      cache="''${XDG_STATE_HOME:-$HOME/.local/state}/rscode/graphics"
      case "$gpu" in
        nvidia)
          if ! command -v nvidia-smi >/dev/null; then
            echo "nvidia-smi was not found. Set RSCODE_GPU_WRAPPER=none or mesa if appropriate." >&2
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
          exec "$wrapper/bin/nixVulkanNvidia-$version" ${pkgs.coreutils}/bin/env "''${egl_env[@]}" \
            "$editor" --user-data-dir "$state" --shared-data-dir "$state/shared" --extensions-dir ${extensionDir} --disable-extension tombi-toml.tombi "$@"
          ;;
        mesa)
          mkdir -p "$cache"
          wrapper="$(nix build --out-link "$cache/mesa" --print-out-paths \
            github:nix-community/nixGL/4306ae1d15adf3d386f1462b330d4f2648404711#nixVulkanIntel)"
          exec "$wrapper/bin/nixVulkanIntel" "$editor" --user-data-dir "$state" --shared-data-dir "$state/shared" --extensions-dir ${extensionDir} --disable-extension tombi-toml.tombi "$@"
          ;;
        none)
          exec "$editor" --user-data-dir "$state" --shared-data-dir "$state/shared" --extensions-dir ${extensionDir} --disable-extension tombi-toml.tombi "$@"
          ;;
        *) echo "RSCODE_GPU_WRAPPER must be auto, nvidia, mesa, or none." >&2; exit 2 ;;
      esac
    '';
  };
  check = pkgs.runCommand "rscode-python-check" { nativeBuildInputs = [ pkgs.jq pkgs.diffutils pkgs.python314 ]; } ''
    ${workspace.checkExtensions extensionDir}
    test -x ${nib.server}/bin/nib
    jq -e '."nib.server.path" == "${nib.server}/bin/nib"' ${settings}
    jq -e '[.[].identifier.id | ascii_downcase] | index("manic-systems.nib") != null' ${extensionDir}/extensions.json
    test -x ${rscode}/bin/rscode
    test -x ${launcher}/bin/rscode-python
    jq -e 'length == 15 and ([.[].identifier.id | ascii_downcase] | unique | length == 15)' ${extensionDir}/extensions.json
    ${lib.concatMapStringsSep "\n" (extension: ''
      test -f "${extensionDir}/${extension.vscodeExtUniqueId}/package.json"
    '') extensions}
    test -f ${extensionDir}/local-tools.rscode-shortcuts/extension.js
    jq -e '[.[].identifier.id] | index("local-tools.rscode-shortcuts") != null' ${extensionDir}/extensions.json
    jq -e '."python.languageServer" == "None" and ."[python]"."editor.defaultFormatter" == "charliermarsh.ruff"' ${settings}
    jq -e '."git.confirmSync" == false and ."git.enableSmartCommit" == true and ."git.smartCommitChanges" == "all"' ${settings}
    ${testTools}/bin/pytest --version
    ${testTools}/bin/coverage --version
    ${testTools}/bin/python3 -c "import pytest_cov"
    # Exercise RSCode's real CLI extension scanner without starting a GUI.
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
  inherit launcher check extensionDir settings;
}
