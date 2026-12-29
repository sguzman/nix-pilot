# V Language Server (https://github.com/vlang/vls) built from source with nixpkgs vlang.
{ pkgs, vlang ? pkgs.vlang }:
pkgs.stdenv.mkDerivation {
  pname = "vls";
  version = "0.0.2-unstable-2026-07-26";

  src = pkgs.fetchFromGitHub {
    owner = "vlang";
    repo = "vls";
    rev = "6725d02f7fd3904896afb1cb425ab4c6d2ba9cf8";
    hash = "sha256-P8Fg59C7NTMmWJAdjeoLLVS91jLLtH5zqdX+4AUgJtA=";
  };

  nativeBuildInputs = [ vlang pkgs.makeWrapper ];

  postPatch = ''
    cp ${./vls-stdin-reader.v} stdin_reader.v
    substituteInPlace main.v \
      --replace-fail \
      'io.new_buffered_reader(reader: os.stdin(), cap: transport_buffer_cap)' \
      'io.new_buffered_reader(reader: StdinPipeReader{}, cap: transport_buffer_cap)'
    substituteInPlace interop.v \
      --replace-fail \
      "return os.find_abs_path_of_executable('v') or { 'v' }" \
      "configured := os.getenv('VLS_V_COMMAND').trim_space()
    if configured.len > 0 {
      if resolved := os.find_abs_path_of_executable(configured) {
        return resolved
      }
    }
    return os.find_abs_path_of_executable('v') or { 'v' }"
    substituteInPlace interop.v \
      --replace-fail \
      'output:    out.str()' \
      "output:    if stderr_text.trim_space().starts_with('[') { stderr_text } else { out.str() }"
    substituteInPlace interop.v \
      --replace-fail \
      '// capturing stdout. stderr is captured separately and only logged, so it can
// never corrupt the JSON the compiler writes to stdout. This is the single,' \
      '// capturing both output streams separately. V emits -json-errors diagnostics on stderr, so preserve that JSON for the caller. This is the single,'
    substituteInPlace handlers.v \
      --replace-fail \
      '// Boolean' \
      "// Explicit casts have a known result type, e.g. u8(2) or f64(1).
	cast_open := r.index('(') or { -1 }
	if cast_open > 0 && r.ends_with(')') {
		cast_type := r[..cast_open].trim_space()
		if cast_type in ['bool', 'byte', 'f32', 'f64', 'i8', 'i16', 'i32', 'i64',
			'int', 'isize', 'rune', 'string', 'u8', 'u16', 'u32', 'u64', 'usize'] {
			return cast_type
		}
	}
	// Boolean"
  '';

  buildPhase = ''
    runHook preBuild
    export HOME="$(mktemp -d)"
    export XDG_CACHE_HOME="$HOME/.cache"
    mkdir -p "$XDG_CACHE_HOME"
    # Match upstream README: try -prod first, fall back to plain `v .` if toolchain rejects -prod.
    if ! ${vlang}/bin/v -prod . -o vls; then
      echo "v -prod failed; falling back to plain v build" >&2
      ${vlang}/bin/v . -o vls
    fi
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    install -Dm755 vls "$out/bin/vls"
    wrapProgram "$out/bin/vls" \
      --set-default VLS_V_COMMAND "${vlang}/bin/v"
    runHook postInstall
  '';

  meta = {
    description = "V Language Server";
    homepage = "https://github.com/vlang/vls";
    license = pkgs.lib.licenses.mit;
    mainProgram = "vls";
    platforms = [ "x86_64-linux" "aarch64-linux" ];
  };
}
