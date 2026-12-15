{ pkgs, guest }:
# Every layout of one guest. Which host takes which:
#   disk image   rootfs-btrfs[-image], rootfs-ext4[-image]  Switch 2, Kernarium, LinuxRunner (import)
#   folder       rootfs-dir, rootfs-tar                      LinuxRunner (tar import), Linux containers
#   OCI archive  rootfs-oci                                  Android and Windows (gvx)
let
  disk = import ./guest-image.nix { inherit pkgs guest; };
  ext4 = import ./guest-image.nix {
    inherit pkgs guest;
    fsType = "ext4";
  };
  dir = import ./guest-folder.nix {
    inherit pkgs;
    inherit (disk) tree;
  };
in
{
  root-tree = disk.tree;
  rootfs-btrfs-image = disk.image;
  rootfs-btrfs = disk.segments;
  rootfs-ext4-image = ext4.image;
  rootfs-ext4 = ext4.segments;
  rootfs-dir = dir;
  rootfs-tar = pkgs.runCommand "guest-root.tar" { nativeBuildInputs = [ pkgs.gnutar ]; } ''
    tar --sort=name --mtime=@1 --owner=0 --group=0 --numeric-owner -C ${dir} -cf "$out" .
  '';
  rootfs-oci = import ./guest-oci.nix {
    inherit pkgs;
    inherit (disk) tree;
  };
  default = disk.segments;
}
// pkgs.lib.optionalAttrs (guest ? database) {
  six-guest-services = guest.database;
}
