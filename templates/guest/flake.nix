{
  description = "My guest, built on nix3a";

  inputs = {
    nix3a.url = "github:mio-aotearoa/nixos-as-an-app";
    nixpkgs.follows = "nix3a/nixpkgs";
    # Standalone home-manager (no NixOS). See home.nix, sixos.nix and plain.nix.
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

      # guestFor: pkgs → { platform, extraPackages, options, user } → guest
      # Branch on platform; read platformOptions via `options`.
      sixos = import ./sixos.nix { inherit nix3a home-manager; };
      plain = import ./plain.nix { inherit nix3a home-manager; };

      # Example: Android cache backends + optional nix-prefix rebuild track.
      # Drop `platforms` to build everything. Shorthand "android" → gvx+rootless;
      # "prefix" → android-prefix+ios-prefix.
      androidOnly = {
        platforms = [
          "android-gvx"
          "android-rootless"
          "android-prefix"
        ];
        platformOptions.android-rootless = {
          # Short home so nix-rootless path patching fits under n.n3a.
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
