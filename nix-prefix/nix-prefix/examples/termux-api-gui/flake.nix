{
  description = "Home Manager example for Termux:API and Termux:GUI with prefixed Nix";

  inputs = {
    nixpkgs.follows = "nix-prefix/nixpkgs";
    nix-prefix = {
      url = "path:../..";
    };
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nix-prefix/nixpkgs";
    };
  };

  outputs =
    {
      home-manager,
      nixpkgs,
      nix-prefix,
      ...
    }:
    let
      # This configuration targets a 64-bit ARM Termux device.
      localSystem = "aarch64-linux";
      pkgs = nix-prefix.lib.mkTermuxPkgs {
        nixpkgs = nixpkgs.outPath;
        inherit localSystem;
        arch = "aarch64";
      };
    in
    {
      homeConfigurations.termux = home-manager.lib.homeManagerConfiguration {
        inherit pkgs;
        modules = [
          nix-prefix.homeManagerModules.termux
          ./home.nix
        ];
      };
    };
}
