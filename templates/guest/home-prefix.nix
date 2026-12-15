# Prefixed-store platforms (nix-prefix): rebuild the world for a custom
# storeDir. Not the cache.nixos.org /nix/store guests.
#   android-prefix  Termux Bionic → /data/data/com.termux/files/nix
#   ios-prefix      rootless iOS → /var/jb/nix
{
  lib,
  platform,
  ...
}:
{
  config = lib.mkMerge [
    (lib.mkIf (platform == "android-prefix") {
      home.file.".config/nix3a/android-prefix".text = ''
        Android prefixed Nix (nix-prefix / Termux Bionic):
          Store: /data/data/com.termux/files/nix/store
          This platform rebuilds the world (no cache.nixos.org path reuse).
          Build Stage 1: nix build path:.#nix-prefix-stage1
          Stage 2 installer: use nix-prefix's build.sh (prefixed --store).
          On device:
            . /data/data/com.termux/files/nix/etc/nix/termux-nix-env.sh
            nix --version
          Home Manager: nix-prefix.homeManagerModules.termux
          Fixed aarch64 ISA: armv8.2-a (see nix-prefix docs/bionic-and-isa.md).
      '';
    })

    (lib.mkIf (platform == "ios-prefix") {
      home.file.".config/nix3a/ios-prefix".text = ''
        Rootless iOS prefixed Nix (nix-prefix):
          Store: /var/jb/nix/store
          This platform rebuilds the world; native Mach-O closure is still blocked.
          Toolkit: nix build path:.#nix-prefix-ios-toolkit
          See nix-prefix/ios/README.md for installer + CI notes.
      '';
    })
  ];
}
