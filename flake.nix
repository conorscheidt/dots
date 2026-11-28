{
  description = "crs - viator";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

    nix-darwin = {
      url = "github:nix-darwin/nix-darwin";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nixvim = {
      url = "github:nix-community/nixvim";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    neovim-nightly-overlay = {
      url = "github:nix-community/neovim-nightly-overlay";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    determinate = {
      url = "https://flakehub.com/f/DeterminateSystems/determinate/3";
      inputs.nixpkgs.follows = "nixpkgs";
      # Only the version of its nix is read here; no second nixpkgs to fetch.
      inputs.nix.inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-homebrew.url = "github:zhaofengli/nix-homebrew";

    fenix = {
      url = "github:nix-community/fenix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    spotx-nix = {
      url = "github:SpotX-Official/SpotX-Nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    spicetify-nix = {
      url = "github:Gerg-L/spicetify-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    inputs@{ nix-darwin, ... }:
    let
      system = "aarch64-darwin";
      inherit (viator) pkgs;

      viator = nix-darwin.lib.darwinSystem {
        specialArgs = { inherit inputs; };
        modules = [ ./hosts/viator ];
      };

      nvim = viator.config.home-manager.users.${viator.config.system.primaryUser}.programs.nixvim.build;
    in
    {
      darwinConfigurations.viator = viator;

      packages.${system} = {
        default = viator.system;
        nvim = nvim.package;
        inherit (pkgs) mixxx-bin openfader serato-dj-lite;
      };

      checks.${system} = {
        nvim = nvim.test;
        source =
          pkgs.runCommand "source-checks"
            {
              # Only what the linters read, so Lua, mpv or wallpaper edits keep
              # the check cached.
              src = pkgs.lib.fileset.toSource {
                root = ./.;
                fileset = pkgs.lib.fileset.unions [
                  ./statix.toml
                  (pkgs.lib.fileset.fileFilter (file: file.hasExt "nix") ./.)
                ];
              };
              nativeBuildInputs = with pkgs; [
                nixfmt
                deadnix
                statix
              ];
            }
            ''
              cd "$src"
              find . -name '*.nix' -exec nixfmt --check {} +
              deadnix --fail .
              statix check .
              touch "$out"
            '';
      };

      formatter.${system} = pkgs.nixfmt-tree;

      devShells.${system}.default = pkgs.mkShellNoCC {
        packages = with pkgs; [
          nixfmt
          deadnix
          statix
          nixd
        ];
      };
    };
}
