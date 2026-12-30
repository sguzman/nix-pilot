{
  description = "Isolated tack and rom trial for nix-pilot";

  outputs = { self }:
    let
      system = "x86_64-linux";
      pins = import ./.tack;
      pkgs = import pins.nixpkgs { inherit system; };
      smoke = pkgs.runCommand "nix-pilot-tack-rom-smoke" {
        nativeBuildInputs = [ pkgs.tack pkgs.rom pkgs.fish ];
      } ''
        tack --version > "$out"
        rom --version >> "$out"
        fish --version >> "$out"
        test -f ${pins.nib-src}/flake.nix
        echo "nib source available" >> "$out"
      '';
    in
    assert pkgs.tack.version == "1.0.1";
    {
      packages.${system} = {
        default = smoke;
        inherit (pkgs) tack rom;
      };
      checks.${system}.smoke = smoke;
      devShells.${system}.default = pkgs.mkShell {
        packages = with pkgs; [
          tack rom fish starship mcfly mcfly-fzf fzf zoxide fd eza jq
        ];
        MCFLY_FUZZY = "2";
        MCFLY_KEY_SCHEME = "vim";
      };
    };
}
