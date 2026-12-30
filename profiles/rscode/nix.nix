# General-purpose RSCode profile for Nix files and mixed repositories.
{ pkgs, rscode, nib }:
let
  common = import ./common.nix { inherit pkgs; };
in
import ./profile.nix {
  inherit pkgs rscode nib;
  name = "nix";
  extensions = common.extensions;
  settings = common.settings;
  runtimeInputs = [ pkgs.alejandra ];
}
