# Prefixed-store platforms (nix-prefix): rebuild the world for a custom storeDir.
#   android-prefix-termux  Termux Bionic → /data/data/com.termux/files/nix
#   android-prefix-app     own app Bionic → /data/data/nix3a.prefix/files/nix (APK id nix3a.prefix)
#   ios-prefix             rootless iOS → /var/jb/nix
{
  lib,
  platform,
  ...
}:
{
  config = lib.mkMerge [
    (lib.mkIf (platform == "android-prefix-termux") {
      # Declarative Termux apt + runit (termux-services):
      #   termux.packages = [ "git" "openssh" ];
      #   termux.onActivation.cleanup = "uninstall";
      #   termux.onActivation.autoremove = true;
      #   termux.services.enable = true;
      #   termux.services.services.sshd.enable = true;
      # Bootstrap zip pkgs are protected (apt shows them all as "manual").

      home.file.".config/nix3a/android-prefix".text = ''
        Android prefixed Nix on Termux (rebuild the world):
          Store: /data/data/com.termux/files/nix/store
          No cache.nixos.org path reuse (custom storeDir + Bionic).
          Build Stage 1: nix build path:.#nix-prefix-stage1
          Stage 2: nix-prefix build.sh / nix-prefix-termux-installer
          On device:
            . /data/data/com.termux/files/nix/etc/nix/termux-nix-env.sh
            nix --version
          Home Manager: nix-prefix.homeManagerModules.termux
          Apt: termux.packages = [ "git" /* … */ ]; (pkg/apt on activation)
          Services (runit): termux.services.enable = true;
            termux.services.services.sshd.enable = true;
          Fixed aarch64 ISA: armv8.2-a
      '';
    })

    (lib.mkIf (platform == "android-prefix-app") {
      home.file.".config/nix3a/android-prefix".text = ''
        Android prefixed Nix in the nix3a-prefix app (rebuild the world):
          Host APK: nix build 'path:.#nix-prefix-apk'  # application id nix3a.prefix
          Distinct from nix3a.gvx, rootless n.n3a, and stock com.termux.
          Store: /data/data/nix3a.prefix/files/nix/store
          No cache.nixos.org path reuse (custom storeDir + Bionic).
          Stage tooling: nix-prefix-stage1 / bionic-hello; Stage-2 must use
          storeDir=/data/data/nix3a.prefix/files/nix/store (not the Termux default).
      '';
    })

    (lib.mkIf (platform == "ios-prefix") {
      home.file.".config/nix3a/ios-prefix".text = ''
        Rootless iOS prefixed Nix (nix-prefix):
          Store: /var/jb/nix/store
          Rebuilds the world; native Mach-O closure still blocked.
          Toolkit: nix build path:.#nix-prefix-ios-toolkit
          See nix-prefix/ios/README.md
      '';
    })
  ];
}
