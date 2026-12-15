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
      Default image: switch2-sd-card — Btrfs compressed with zstd:3.
      Optional: switch2-sd-card-ext4 if you need ext4.
      Copy to the FAT32 SD card root:
        switch/NX2Linux/NX2Linux.nro
        switch/NX2Linux/disk/root.NNN
      Launcher tries Btrfs (compress=zstd:3) then ext4.
      After login: six-guest status | start | stop
      Store: /nix/store; reuses cache.nixos.org
  '';
}
