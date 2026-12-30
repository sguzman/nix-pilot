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
  nixBashProfiles = {
    "Nix Bash" = {
      path = "${pkgs.bashInteractive}/bin/bash";
      args = [ "--noprofile" "--norc" ];
    };
  };
in {
  inherit taplo fromOpenVSX locked;
  extensions = [
    localShortcuts
    ext.kamadorueda.alejandra
    (fromOpenVSX locked."formulahendry.code-runner")
    (fromOpenVSX locked."bbenoist.nix")
    ext.vscode-icons-team.vscode-icons
    (fromOpenVSX locked."tamasfe.even-better-toml")
    (fromOpenVSX locked."eamodio.gitlens")
    (fromOpenVSX locked."usernamehw.errorlens")
    (fromOpenVSX locked."mechatroner.rainbow-csv")
    (fromOpenVSX locked."oderwat.indent-rainbow")
    (fromOpenVSX locked."gruntfuggly.scoper")
  ];
  settings = {
    "workbench.iconTheme" = "vscode-icons";
    "editor.minimap.enabled" = false;
    "editor.fontFamily" = "'RSCode Editor Mono', 'Monaspace Krypton', monospace";
    "editor.fontWeight" = "400";
    "editor.fontSize" = 14;
    "editor.lineHeight" = 22;
    "terminal.integrated.fontFamily" = "'RSCode Editor Mono', 'Monaspace Krypton', monospace";
    "terminal.integrated.fontWeight" = "400";
    "editor.bracketPairColorization.enabled" = true;
    "editor.guides.bracketPairs" = true;
    "editor.guides.indentation" = true;
    "editor.guides.highlightActiveIndentation" = true;
    "editor.stickyScroll.enabled" = true;
    "editor.stickyScroll.maxLineCount" = 4;
    "breadcrumbs.enabled" = true;
    "editor.renderWhitespace" = "selection";
    "indentRainbow.colors" = [
      "rgba(255,255,64,0.07)" "rgba(127,255,127,0.07)"
      "rgba(255,127,255,0.07)" "rgba(79,236,236,0.07)"
    ];
    "scoper.highlightColor" = "#8090b018";
    "scoper.endColor" = "#8090b050";
    "scoper.overviewColor" = "#8090b080";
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
    "alejandra.program" = "${pkgs.alejandra}/bin/alejandra";
    "terminal.integrated.profiles.linux" = nixBashProfiles;
    "terminal.integrated.defaultProfile.linux" = "Nix Bash";
    # RSCode 1.151 uses the osx profile keys on Unix, including Linux.
    "terminal.integrated.profiles.osx" = nixBashProfiles;
    "terminal.integrated.defaultProfile.osx" = "Nix Bash";
  };
}
