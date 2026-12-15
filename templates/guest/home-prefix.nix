# Prefixed-store platforms (nix-prefix): rebuild the world for a custom storeDir.
#   android-prefix-termux  Termux Bionic → /data/data/com.termux/files/nix
#   android-prefix-app     own app Bionic → /data/data/n.n3a/files/nix
#   ios-prefix             rootless iOS → /var/jb/nix
{
  lib,
  platform,
  ...
}:
{
  config = lib.mkMerge [
    (lib.mkIf (platform == "android-prefix-termux") {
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
          Fixed aarch64 ISA: armv8.2-a
      '';
    })

    (lib.mkIf (platform == "android-prefix-app") {
      home.file.".config/nix3a/android-prefix".text = ''
        Android prefixed Nix in the nix3a app (rebuild the world):
          Application id n.n3a (short paths).
          Store: /data/data/n.n3a/files/nix/store
          No cache.nixos.org path reuse (custom storeDir + Bionic).
          Stage tooling: nix-prefix-stage1 / bionic-hello; Stage-2 for this
          prefix follows nix-prefix's bootstrap with storeDir pointed at
          /data/data/n.n3a/files/nix/store.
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
