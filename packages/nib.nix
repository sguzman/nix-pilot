# Nib and its upstream VS Code client, built from the same pinned source.
{ pkgs, source }:
let
  inherit (pkgs) lib;
  unwrapped = pkgs.callPackage "${source}/nix/package.nix" {
    rustPlatform = pkgs.rustPackages_1_99.rustPlatform;
  };
  server = pkgs.writeShellApplication {
    name = "nib";
    runtimeInputs = [ pkgs.alejandra ];
    text = ''
      exec ${unwrapped}/bin/nib "$@"
    '';
  };
  lock = builtins.fromJSON (builtins.readFile "${source}/editors/vscode/package-lock.json");
  runtime = lib.filterAttrs (name: entry: name != "" && !(entry.dev or false)) lock.packages;
  installRuntime = lib.concatStringsSep "\n" (lib.mapAttrsToList (name: entry:
    let archive = pkgs.fetchurl { url = entry.resolved; hash = entry.integrity; };
    in ''
      mkdir -p "$work/${name}"
      tar -xzf ${archive} --strip-components=1 -C "$work/${name}"
    ''
  ) runtime);
  extension = pkgs.runCommand "vscode-extension-manic-systems-nib-0.1.0" {
    nativeBuildInputs = [ pkgs.esbuild pkgs.gnutar pkgs.gzip pkgs.nodejs ];
    passthru = {
      version = "0.1.0";
      vscodeExtPublisher = "manic-systems";
      vscodeExtName = "nib";
      vscodeExtUniqueId = "manic-systems.nib";
    };
  } ''
    work="$TMPDIR/nib-client"
    target="$out/share/vscode/extensions/manic-systems.nib"
    mkdir -p "$work" "$target/out"
    cp -r ${source}/editors/vscode/src "$work/src"
    chmod -R u+w "$work"
    ${installRuntime}
    cd "$work"
    esbuild src/extension.ts --bundle --platform=node --format=cjs --target=node20 \
      --external:vscode --outfile="$target/out/extension.js"
    node --check "$target/out/extension.js"
    cp ${source}/editors/vscode/package.json "$target/"
    cp ${source}/LICENSE "$target/"
  '';
in {
  inherit server extension;
  check = pkgs.runCommand "nib-check" {
    nativeBuildInputs = [ pkgs.python3 pkgs.jq ];
  } ''
    export HOME="$TMPDIR/home" NIB_EVAL=0
    mkdir -p "$HOME"
    ${server}/bin/nib --version
    printf '42\n' > "$TMPDIR/smoke.nix"
    ${server}/bin/nib check "$TMPDIR/smoke.nix"
    python3 ${../scripts/check-nib-lsp.py} ${server}/bin/nib
    jq -e '.publisher == "manic-systems" and .name == "nib"'       ${extension}/share/vscode/extensions/manic-systems.nib/package.json
    touch "$out"
  '';
  settings = {
    "nib.server.path" = "${server}/bin/nib";
    "[nix]" = {
      "editor.inlayHints.enabled" = "on";
      "editor.defaultFormatter" = "kamadorueda.alejandra";
    };
  };
}
