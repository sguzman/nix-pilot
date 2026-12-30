# Build the Apache-2.0 extension from its upstream source.
{ pkgs }:
let
  source = pkgs.fetchurl {
    name = "rust-use-graph-source.tar.gz";
    url = "https://github.com/HexDimay/rust-use-graph/archive/92858f649795f88950348e93f53f26c161fcba3e.tar.gz";
    hash = "sha256-0xM0jvyZ2/bqfh3syByllW2TFOVbo71Voz/90hR3XUE=";
  };
in
pkgs.runCommand "vscode-extension-0xdimay-rust-use-graph-0.1.0" {
  nativeBuildInputs = [ pkgs.esbuild pkgs.gnutar pkgs.gzip ];
  passthru = {
    version = "0.1.0";
    vscodeExtPublisher = "0xDimay";
    vscodeExtName = "rust-use-graph";
    vscodeExtUniqueId = "0xdimay.rust-use-graph";
  };
} ''
  mkdir source
  tar -xzf ${source} --strip-components=1 -C source
  target="$out/share/vscode/extensions/0xdimay.rust-use-graph"
  mkdir -p "$target/out"
  cp source/package.json source/LICENSE source/README.md "$target/"
  cp -r source/assets "$target/"
  esbuild source/src/extension.ts --bundle --platform=node --format=cjs \
    --target=node20 --external:vscode --outfile="$target/out/extension.js"
''
