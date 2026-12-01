{
  description = "nix-pilot: Local package cache and toolset";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/release-26.11";

  outputs = { nixpkgs, ... }:
    let
      system = "x86_64-linux";
      pkgs = import nixpkgs {
        inherit system;
        config.allowUnfree = true;
      };

      # Add packages here as needed.
      coreTools = with pkgs; [
        nix-output-monitor
      ];

      securityTools = with pkgs; [
      ];

      extraPackages = with pkgs; [
      ];

      allPackages = coreTools ++ securityTools ++ extraPackages;

      # Bootstrap nom using Nix, then build the bundle from the local checkout.
      buildWithNom = pkgs.writeShellApplication {
        name = "nix-pilot-build";
        runtimeInputs = [ pkgs.nix-output-monitor ];
        text = ''
          exec nom build .#default "$@"
        '';
      };
      buildApp = {
        type = "app";
        program = "${buildWithNom}/bin/nix-pilot-build";
      };
    in
    {
      # nix build / nix profile install
      packages.${system}.default = pkgs.buildEnv {
        name = "nix-pilot-bundle";
        paths = allPackages;
        pathsToLink = [ "/bin" "/share" ];
      };

      # nix run / nix run .#build (from the checkout)
      apps.${system} = {
        default = buildApp;
        build = buildApp;
      };

      devShells.${system}.default = pkgs.mkShell {
        packages = allPackages;
      };
    };
}
