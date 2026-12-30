{ pkgs, blood, bloodProject }:
let
  tools = [
    blood bloodProject pkgs.clang pkgs.llvmPackages.llvm pkgs.llvmPackages.lld
    pkgs.llvmPackages.lldb pkgs.pkg-config pkgs.git
  ];
  exports = ''
    export BLOOD_CPU="''${BLOOD_CPU:-generic}"
    export BLOOD_CC="''${BLOOD_CC:-${pkgs.clang}/bin/clang}"
  '';
in {
  inherit tools exports;
}
