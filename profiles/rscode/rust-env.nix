# Shared Rust development environment for the shell and editor.
{ pkgs, rust, llvm }:
let
  inherit (pkgs) lib;
  libraries = with pkgs; [ openssl zlib libffi sqlite ];
  tools = with pkgs; [
    gcc gnumake cmake git pkg-config
    llvm.clang llvm.lldb llvm.llvm
  ];
  variables = {
    RUST_SRC_PATH = "${rust.rustPlatform.rustLibSrc}";
    LIBCLANG_PATH = "${lib.getLib llvm.libclang}/lib";
    LLVM_COV = "${llvm.llvm}/bin/llvm-cov";
    LLVM_PROFDATA = "${llvm.llvm}/bin/llvm-profdata";
  };
  exports = lib.concatStringsSep "\n" (lib.mapAttrsToList
    (name: value: "export ${name}=${lib.escapeShellArg value}") variables) + "\n" + ''
    export PKG_CONFIG_PATH="${lib.makeSearchPathOutput "dev" "lib/pkgconfig" libraries}:${lib.makeSearchPathOutput "dev" "share/pkgconfig" libraries}:${lib.makeSearchPath "lib/pkgconfig" libraries}:''${PKG_CONFIG_PATH:-}"
    export CPATH="${lib.makeSearchPathOutput "dev" "include" libraries}''${CPATH:+:$CPATH}"
    export LIBRARY_PATH="${lib.concatMapStringsSep ":" (p: "${lib.getLib p}/lib") libraries}''${LIBRARY_PATH:+:$LIBRARY_PATH}"
    export NIX_CFLAGS_COMPILE="${lib.concatMapStringsSep " " (p: "-I${lib.getDev p}/include") libraries} ''${NIX_CFLAGS_COMPILE:-}"
    export NIX_LDFLAGS="${lib.concatMapStringsSep " " (p: "-L${lib.getLib p}/lib -rpath ${lib.getLib p}/lib") libraries} ''${NIX_LDFLAGS:-}"
  '';
in {
  inherit libraries tools variables exports;
}
