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
          Installer path-patches /nix/store/<hash>-… into
            <prefix>/s/<padded-id>-…
          <prefix>/s/<id> must fit in 43 chars (/nix/store/ + 32-char hash).
          ~/.nix-rootless under Termux is too long
          (/data/data/com.termux/files/home/.nix-rootless = 46).
          Use a short prefix, e.g.:
            /data/data/com.termux/files/n
          Then: . /data/data/com.termux/files/n/activate
          Reuses cache.nixos.org. No gvx / guest-bridge.
            nix3a-update   # after setting NIX3A_FLAKE
      '';
    })

    (lib.mkIf (platform == "android-rootless-app") {
      home.file.".config/nix3a/android".text = ''
        Android nix-rootless in the nix3a app (application id n.n3a):
          Installer path-patches /nix/store/<hash>-… into
            /data/data/n.n3a/files/n/s/<padded-id>-…
          Short app id so rewritten paths fit. Then:
            . /data/data/n.n3a/files/n/activate
            nix3a-update   # after setting NIX3A_FLAKE
          Reuses cache.nixos.org. No bridge.
      '';
    })
  ];
}
