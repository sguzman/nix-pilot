# Monaspace Krypton Bold and ExtraBold mapped to the editor's normal and bold.
{ pkgs }:
let
  python = pkgs.python3.withPackages (ps: [ ps.fonttools ]);
  font = pkgs.runCommand "rscode-editor-mono" { nativeBuildInputs = [ python ]; } ''
    python3 ${../profiles/rscode/fonts/remap.py} ${pkgs.monaspace.static} "$out/share/fonts"
    mkdir -p "$out/share/doc/rscode-editor-mono"
    cp ${../profiles/rscode/fonts/OFL.txt} "$out/share/doc/rscode-editor-mono/OFL.txt"
  '';
  config = pkgs.writeText "rscode-fonts.conf" ''
    <?xml version="1.0"?>
    <!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
    <fontconfig>
      <include ignore_missing="yes">/etc/fonts/fonts.conf</include>
      <dir>${font}/share/fonts</dir>
      <cachedir prefix="xdg">fontconfig</cachedir>
    </fontconfig>
  '';
  check = pkgs.runCommand "rscode-fonts-check" {
    nativeBuildInputs = [ pkgs.fontconfig python ];
  } ''
    export HOME="$TMPDIR/home" XDG_CACHE_HOME="$TMPDIR/cache" FONTCONFIG_FILE=${config}
    mkdir -p "$HOME" "$XDG_CACHE_HOME"
    regular="$(fc-match -f '%{file}' 'RSCode Editor Mono:weight=regular')"
    bold="$(fc-match -f '%{file}' 'RSCode Editor Mono:weight=bold')"
    italic="$(fc-match -f '%{file}' 'RSCode Editor Mono:weight=regular:slant=italic')"
    bolditalic="$(fc-match -f '%{file}' 'RSCode Editor Mono:weight=bold:slant=italic')"
    [[ "$regular" == ${font}/share/fonts/regular.* ]]
    [[ "$bold" == ${font}/share/fonts/bold.* ]]
    [[ "$italic" == ${font}/share/fonts/italic.* ]]
    [[ "$bolditalic" == ${font}/share/fonts/bolditalic.* ]]
    python3 - "$regular" "$bold" <<'PY'
    import sys
    from fontTools.ttLib import TTFont
    for path, weight in zip(sys.argv[1:], (400, 700)):
        with TTFont(path) as font:
            assert font["OS/2"].usWeightClass == weight
            assert font["name"].getDebugName(1) == "RSCode Editor Mono"
    PY
    touch "$out"
  '';
in {
  inherit font config check;
}
