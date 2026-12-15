{
  description = "My guest, built on nix3a";

  inputs = {
    nix3a.url = "github:mio-aotearoa/nixos-as-an-app";
    nixpkgs.follows = "nix3a/nixpkgs";
    home-manager.url = "github:nix-community/home-manager";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs =
    {
      nix3a,
      nixpkgs,
      home-manager,
      ...
    }:
    let
      lib = nixpkgs.lib;
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];

      sixos = import ./sixos.nix { inherit nix3a home-manager; };
      plain = import ./plain.nix { inherit nix3a home-manager; };

      # Example: Android cache backends (gvx + both rootless variants) and the
      # own-app rebuild track. Shorthands: "android", "android-rootless",
      # "android-prefix", "prefix".
      androidOnly = {
        platforms = [
          "android-gvx"
          "android-rootless-termux"
          "android-rootless-app"
          "android-prefix-app"
        ];
        platformOptions.android-rootless-app = {
          user.home = "/data/data/n.n3a/files/n/home";
        };
      };

      packagesFor =
        system:
        nix3a.lib.mkPackages (
          {
            inherit system;
            guestFor = sixos;
          }
          // androidOnly
        )
        // lib.mapAttrs' (name: package: lib.nameValuePair "${name}-plain" package) (
          nix3a.lib.mkGuestPackages (
            {
              inherit system;
              guestFor = plain;
            }
            // androidOnly
          )
        );
    in
    {
      packages = lib.genAttrs systems packagesFor;
      formatter = lib.genAttrs systems (system: nixpkgs.legacyPackages.${system}.nixfmt);
    };
}
