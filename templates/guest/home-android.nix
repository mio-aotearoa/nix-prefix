# Android home-manager config. Two backends share this file:
#   android-gvx       gvx + Termux plugins (bridge, X11)
#   android-rootless  nix-rootless in the app home (no bridge)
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
        # Small X client so `termux-x11` has something to show (see TODO).
        pkgs.xorg.xeyes
      ];

      home.sessionVariables = {
        # GuestBridge listens on the gvx NAT gateway; DISPLAY is set by the app
        # too, but keep a default for shells that miss it.
        DISPLAY = ":0";
      };

      home.file.".config/nix3a/android".text = ''
        Android guest tips (gvx backend):
          termux-battery-status
          termux-toast hello
          termux-x11   # then: xeyes
        Bridge env: GUEST_BRIDGE_HOST GUEST_BRIDGE_PORT GUEST_BRIDGE_TOKEN
      '';
    })

    (lib.mkIf (platform == "android-rootless") {
      home.file.".config/nix3a/android".text = ''
        Android guest tips (nix-rootless backend, no gvx):
          Install the aarch64 installer into a short path under the app, e.g.
          /data/data/n.n3a/files/n — the application id is deliberately short
          so patched store paths fit. Then:
            . /data/data/n.n3a/files/n/activate
            nix3a-update   # after setting NIX3A_FLAKE
      '';
    })
  ];
}
