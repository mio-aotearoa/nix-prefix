# Android home-manager config (cache platforms):
#   android-gvx                 gvx + Termux plugins (bridge, X11) in n.n3a
#   android-rootless-termux     nix-rootless inside stock Termux
#   android-rootless-app        nix-rootless inside the short-id n.n3a app
{
  lib,
  pkgs,
  platform,
  ...
}:
{
  config = lib.mkMerge [
    (lib.mkIf (platform == "android-gvx") {
      home.packages = [
        pkgs.xorg.xeyes
      ];

      home.sessionVariables = {
        DISPLAY = ":0";
      };

      home.file.".config/nix3a/android".text = ''
        Android guest tips (gvx backend, app id n.n3a):
          termux-battery-status
          termux-toast hello
          termux-x11   # then: xeyes
        Bridge env: GUEST_BRIDGE_HOST GUEST_BRIDGE_PORT GUEST_BRIDGE_TOKEN
        Store: /nix/store (mapped by gvx); reuses cache.nixos.org
      '';
    })

    (lib.mkIf (platform == "android-rootless-termux") {
      home.file.".config/nix3a/android".text = ''
        Android nix-rootless on Termux (com.termux):
          Install the aarch64 nix-rootless installer into the Termux files tree,
          e.g. under $PREFIX or a short path you choose inside Termux home.
          Then activate and use nix as usual. Store stays /nix/store (patched
          in place); reuses cache.nixos.org. No gvx / guest-bridge.
            nix3a-update   # after setting NIX3A_FLAKE
      '';
    })

    (lib.mkIf (platform == "android-rootless-app") {
      home.file.".config/nix3a/android".text = ''
        Android nix-rootless in the nix3a app (application id n.n3a):
          Short id so patched store paths fit under /data/data/n.n3a/files/….
          Install into e.g. /data/data/n.n3a/files/n then:
            . /data/data/n.n3a/files/n/activate
            nix3a-update   # after setting NIX3A_FLAKE
          Store: /nix/store (path-patched); reuses cache.nixos.org. No bridge.
      '';
    })
  ];
}
