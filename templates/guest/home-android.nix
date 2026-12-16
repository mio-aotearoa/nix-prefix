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
          Host: nix build 'path:.#nix-rootless-termux-installer'
          On device: sh nix-rootless-termux-install.sh
          Then: . /data/data/com.termux/files/n/activate
          Prefix is baked in (/data/data/com.termux/files/n); ~/.nix-rootless
          under Termux is too long for path patching (46 > 43).
          Reuses cache.nixos.org. No gvx / guest-bridge.
            nix3a-update   # after setting NIX3A_FLAKE
      '';
    })

    (lib.mkIf (platform == "android-rootless-app") {
      home.file.".config/nix3a/android".text = ''
        Android nix-rootless in the nix3a app (application id n.n3a):
          Host: nix build 'path:.#nix-rootless-app-installer'
          On device (failsafe /system/bin/sh or a rootless session):
            sh nix-rootless-app-install.sh
          Then: . /data/data/n.n3a/files/n/activate
          Prefix is baked in (/data/data/n.n3a/files/n).
          Reuses cache.nixos.org. No bridge.
            nix3a-update   # after setting NIX3A_FLAKE
      '';
    })
  ];
}
