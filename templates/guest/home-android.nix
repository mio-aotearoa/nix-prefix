# Android home-manager config (cache platforms):
#   android-gvx                 gvx + Termux plugins (bridge, X11) in nix3a.gvx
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
        Android guest tips (gvx backend, app id nix3a.gvx):
          Host APK: nix build 'path:.#nix-gvx-apk'
          termux-battery-status
          termux-toast hello
          termux-x11   # then: xeyes
        Bridge env: GUEST_BRIDGE_HOST GUEST_BRIDGE_PORT GUEST_BRIDGE_TOKEN
        Store: /nix/store (mapped by gvx); reuses cache.nixos.org
      '';
    })

    (lib.mkIf (platform == "android-rootless-termux") {
      # Declarative Termux apt + runit (termux-services), via
      # nix3a.homeManagerModules.termuxPackages / termuxServices:
      #   termux.packages = [ "git" "openssh" ];
      #   termux.onActivation.cleanup = "uninstall";
      #   termux.onActivation.autoremove = true;  # drop unused auto deps
      #   termux.services.enable = true;
      #   termux.services.services.sshd.enable = true;
      # Bootstrap zip pkgs are protected (apt shows them all as "manual").
      # Apply this HM config on the Termux host after the installer + activate
      # (not inside a Linux guest image).

      home.file.".config/nix3a/android".text = ''
        Android nix-rootless on Termux (com.termux):
          Host: nix build 'path:.#nix-rootless-termux-installer'
          Release: GitHub nightly-rootless-termux (install script + SHA256SUMS)
          On device: sh nix-rootless-termux-install.sh
          Then: . /data/data/com.termux/files/n/activate
            (installer also appends that line to ~/.bashrc when possible)
          Prefix is baked in (/data/data/com.termux/files/n); ~/.nix-rootless
          under Termux is too long for path patching (46 > 43).
          Reuses cache.nixos.org. No gvx / guest-bridge.
            nix3a-update   # after setting NIX3A_FLAKE
          Apt: termux.packages = [ "git" /* … */ ];
            (optional termux.onActivation.cleanup = "uninstall").
          Services (runit): termux.services.enable = true;
            termux.services.services.sshd.enable = true;
      '';
    })

    (lib.mkIf (platform == "android-rootless-app") {
      home.file.".config/nix3a/android".text = ''
        Android nix-rootless in its own app (application id n.n3a):
          Host APK: nix build 'path:.#nix-rootless-apk'
          Installer: nix build 'path:.#nix-rootless-app-installer'
          On device: sh nix-rootless-app-install.sh
          Then: . /data/data/n.n3a/files/n/activate
          Prefix is baked in (/data/data/n.n3a/files/n). Distinct from nix3a.gvx.
          Reuses cache.nixos.org. No bridge.
            nix3a-update   # after setting NIX3A_FLAKE
      '';
    })
  ];
}
