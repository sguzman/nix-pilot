{ pkgs }:
let
  inherit (pkgs) lib;
  locked = builtins.fromJSON (builtins.readFile ./open-vsx.json);
  fromOpenVSX = entry: pkgs.vscode-utils.buildVscodeMarketplaceExtension {
    mktplcRef = { inherit (entry) publisher name version; };
    vsix = pkgs.fetchurl {
      url = "https://open-vsx.org/api/${entry.publisher}/${entry.name}/${entry.version}/file/${entry.publisher}.${entry.name}-${entry.version}.vsix";
      inherit (entry) hash;
    };
  };
  taplo = pkgs.taplo.override { withLsp = true; };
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
  ext = pkgs.vscode-extensions;
in {
  inherit taplo fromOpenVSX locked;
  extensions = [
    localShortcuts
    ext.kamadorueda.alejandra
    (fromOpenVSX locked."formulahendry.code-runner")
    (fromOpenVSX locked."bbenoist.nix")
    (fromOpenVSX locked."jnoortheen.nix-ide")
    ext.vscode-icons-team.vscode-icons
    (fromOpenVSX locked."tamasfe.even-better-toml")
    (fromOpenVSX locked."eamodio.gitlens")
    (fromOpenVSX locked."usernamehw.errorlens")
  ];
  settings = {
    "workbench.iconTheme" = "vscode-icons";
    "editor.minimap.enabled" = false;
    "editor.mouseWheelZoom" = true;
    "git.confirmSync" = false;
    "git.enableSmartCommit" = true;
    "git.smartCommitChanges" = "all";
    "extensions.autoUpdate" = false;
    "extensions.autoCheckUpdates" = false;
    "evenBetterToml.taplo.bundled" = false;
    "evenBetterToml.taplo.path" = "${taplo}/bin/taplo";
    "[toml]" = {
      "editor.defaultFormatter" = "tamasfe.even-better-toml";
      "editor.formatOnSave" = true;
    };
    "nix.enableLanguageServer" = true;
    "nix.serverPath" = "${pkgs.nixd}/bin/nixd";
    "alejandra.program" = "${pkgs.alejandra}/bin/alejandra";
    "terminal.integrated.profiles.linux" = {
      "Nix Bash" = {
        path = "${pkgs.bashInteractive}/bin/bash";
        args = [ "--noprofile" "--norc" ];
      };
    };
    "terminal.integrated.defaultProfile.linux" = "Nix Bash";
  };
}
