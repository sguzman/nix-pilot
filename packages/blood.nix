{ lib, stdenv, fetchurl, autoPatchelfHook, zlib, zstd, libxml2, libffi, openssl, makeWrapper, llvmPackages, clang }:
let
  version = "0.0.25";
  target = {
    x86_64-linux = {
      name = "linux-x86_64";
      sha256 = "0c5e90877eda2a174500dbe02f37b35b0c5e771a7e60919b3eb42cb517fd7e84";
    };
    aarch64-linux = {
      name = "linux-arm64";
      sha256 = "68a0dd09f4386ee8a39c4120857e015fc94afa1830ca98341bb7a0fb294b2249";
    };
  }.${stdenv.hostPlatform.system};
in stdenv.mkDerivation {
  pname = "blood";
  inherit version;
  src = fetchurl {
    url = "https://github.com/anomalyco/blood/releases/download/v${version}/blood-${version}-${target.name}.tar.gz";
    inherit (target) sha256;
  };
  dontUnpack = true;
  dontBuild = true;
  nativeBuildInputs = [ autoPatchelfHook makeWrapper ];
  buildInputs = [ stdenv.cc.cc.lib zlib zstd libxml2 libffi openssl ];
  installPhase = ''
    runHook preInstall
    mkdir -p "$out/lib/blood" "$out/bin"
    tar -xzf "$src" -C "$out/lib/blood"
    chmod +x "$out/lib/blood/blood" "$out/lib/blood/blood-dev"
    llvm=$(find -L "${lib.getLib llvmPackages.libllvm}/lib" -maxdepth 1 -type f -name 'libLLVM*.so*' | head -n 1)
    test -n "$llvm"
    makeWrapper "$out/lib/blood/blood" "$out/bin/blood" \
      --set-default BLOOD_LIBLLVM "$llvm" \
      --set-default BLOOD_CLANG "${clang}/bin/clang" \
      --set-default BLOOD_CC "${clang}/bin/clang"
    runHook postInstall
  '';
  meta = {
    description = "Pinned Blood pre-alpha compiler and sealed standard library";
    homepage = "https://github.com/anomalyco/blood";
    platforms = [ "x86_64-linux" "aarch64-linux" ];
  };
}
