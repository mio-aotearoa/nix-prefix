# Switch 2 home-manager config. Enabled when platform == "switch2".
# The guest is an aarch64-linux nixpkgs closure on Btrfs (or ext4) segments
# under switch/NX2Linux/disk/; NX2Linux + LKL provide the kernel.
{
  lib,
  platform,
  ...
}:
lib.mkIf (platform == "switch2") {
  home.file.".config/nix3a/switch2".text = ''
    Switch 2 guest tips (NX2Linux + LKL):
      Copy switch2-sd-card (or switch2-sd-card-ext4) to the FAT32 SD card root.
      Layout: switch/NX2Linux/NX2Linux.nro and switch/NX2Linux/disk/root.NNN
      Btrfs is tried first (compress=zstd:3); ext4 is the fallback image.
      After login: six-guest status | start | stop
  '';
}
