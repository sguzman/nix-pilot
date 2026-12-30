# Packaging adapted from https://github.com/rokartur/rscode/blob/main/flake.nix
{ pkgs }:
let
  graphics = import ./rscode-graphics.nix { inherit pkgs; };
  fonts = import ./rscode-fonts.nix { inherit pkgs; };
  release = builtins.fromJSON (builtins.readFile ./rscode-release.json);
  arch = { x86_64-linux = "x64"; aarch64-linux = "arm64"; }.${pkgs.stdenv.hostPlatform.system};
in
pkgs.stdenv.mkDerivation {
  pname = "rscode";
  inherit (release) version;
  src = pkgs.fetchurl {
    url = "https://github.com/rokartur/rscode/releases/download/v${release.version}/RSCode-${release.version}-linux-${arch}.tar.gz";
    hash = release.hashes.${pkgs.stdenv.hostPlatform.system};
  };
  nativeBuildInputs = with pkgs; [ autoPatchelfHook jq wrapGAppsHook3 ];
  buildInputs = with pkgs; [
    cairo glib glib-networking gtk3 libx11 libxcb libxkbcommon
    openssl sqlite stdenv.cc.cc.lib webkitgtk_4_1
  ];
  runtimeDependencies = with pkgs; [ vulkan-loader wayland ];
  dontStrip = true;
  dontWrapGApps = true;
  postPatch = ''
    jq 'del(.updateUrl)' resources/app/product.json > product.json.new
    mv product.json.new resources/app/product.json
  '';
  installPhase = ''
    runHook preInstall
    mkdir -p "$out/bin" "$out/lib"
    cp -R . "$out/lib/rscode"
    cat > "$out/bin/rscode" <<EOF
    #!${pkgs.runtimeShell}
    export FONTCONFIG_FILE=${fonts.config}
    export PATH="${pkgs.lib.getBin pkgs.fontconfig}/bin:\$PATH"
    exec ${graphics.wrapper}/bin/rscode-graphics "$out/lib/rscode/bin/rscode" "\$@"
    EOF
    chmod +x "$out/bin/rscode"
    install -Dm644 com.rokartur.rscode.desktop -t "$out/share/applications"
    install -Dm644 rscode.png -t "$out/share/icons/hicolor/512x512/apps"
    runHook postInstall
  '';
  postFixup = ''
    wrapGApp "$out/lib/rscode/rscode" --suffix PATH : ${pkgs.lib.makeBinPath [ pkgs.curl ]}
  '';
  meta = {
    description = "VS Code, rebuilt in Rust";
    homepage = "https://github.com/rokartur/rscode";
    license = pkgs.lib.licenses.asl20;
    mainProgram = "rscode";
    platforms = [ "x86_64-linux" "aarch64-linux" ];
    sourceProvenance = [ pkgs.lib.sourceTypes.binaryNativeCode ];
  };
}
