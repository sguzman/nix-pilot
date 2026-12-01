{
  description = "nix-pilot: Local package cache and toolset";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/release-26.11";
  };

  outputs = { self, nixpkgs }:
    let
      system = "x86_64-linux";
      pkgs = import nixpkgs {
        inherit system;
        config.allowUnfree = true;
      };

      # Add your desired packages to these categorized lists
      coreTools = with pkgs; [
        # git
        # ripgrep
      ];

      securityTools = with pkgs; [
        # burpsuite
        # nmap
      ];

      extraPackages = with pkgs; [
        # Add anything else here
      ];

      allPackages = coreTools ++ securityTools ++ extraPackages;
    in
    {
      packages.${system} = {
        # Building or installing `.#default` caches every package in allPackages
        default = pkgs.buildEnv {
          name = "nix-pilot-bundle";
          paths = allPackages;
          pathsToLink = [ "/bin" "/share" ];
        };
      };

      # Optional devShell if you want to drop into an ephemeral environment with everything
      devShells.${system}.default = pkgs.mkShell {
        packages = allPackages;
      };
    };
}
