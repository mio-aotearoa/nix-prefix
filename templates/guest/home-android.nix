# Android-only home-manager config. Enabled when platform == "android".
# The Android guest already gets `am`, `termux-x11` and the termux-* helpers
# via nix3a's extraPackages (guest-bridge); this file is for *your* Android
# preferences and extra tools on top.
{
  lib,
  pkgs,
  platform,
  ...
}:
lib.mkIf (platform == "android") {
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

    nix-rootless backend (no gvx): install the aarch64 installer into a short
    path under the app, e.g. /data/data/n.n3a/files/n — the application id is
    deliberately short so patched store paths fit. Then:
      . /data/data/n.n3a/files/n/activate
      nix3a-update   # after setting NIX3A_FLAKE
  '';
}
