{
  pkgs,
  guest,
  fsType ? "btrfs",
  diskSizeGiB ? 4,
}:
assert builtins.isInt diskSizeGiB && diskSizeGiB > 0 && diskSizeGiB <= 1000;
assert pkgs.lib.assertOneOf "fsType" fsType [
  "btrfs"
  "ext4"
];
let
  inherit (pkgs) runCommand;
  tree = runCommand "guest-root-tree" { } ''
    mkdir -p "$out"/usr/{bin,lib,share,local/bin,local/sbin} "$out"/etc/profile.d \
      "$out"/{root,home,mnt,opt,srv,tmp,proc,sys,dev,run} \
      "$out"/var/{empty,lib,log,tmp,cache} "$out"/nix/var/nix/{db,profiles,gcroots}
    ln -s usr/bin "$out/bin"
    ln -s usr/bin "$out/sbin"
    ln -s bin "$out/usr/sbin"
    ln -s ../run "$out/var/run"

    for d in bin lib share; do
      for f in ${guest.software}/"$d"/*; do
        [ -e "$f" ] || continue
        ln -s "$f" "$out/usr/$d/$(basename "$f")"
      done
    done
    test -x "$out/usr/bin/bash"
    if [ ! -e "$out/usr/bin/sh" ]; then ln -s bash "$out/usr/bin/sh"; fi
    cp -a ${guest.etc}/* "$out/etc/"

    # Keep host-provided network configuration writable.
    touch "$out/etc/resolv.conf"

    # PID 1 for hosts that boot a kernel and run /sbin/init (Kernarium's UML
    # kernel, LKL-based launchers). Hosts that start /usr/bin/bash directly
    # (gvx, the NX2Linux launcher) never run it.
    install -m 0755 ${guest.init} "$out/usr/bin/init"
  '';
  closure = pkgs.closureInfo { rootPaths = [ tree ]; };
  imageId = builtins.hashString "sha256" "${builtins.unsafeDiscardStringContext "${tree}"}:${toString diskSizeGiB}";
  uuidPart = offset: size: builtins.substring offset size imageId;
  btrfsUuid = "${uuidPart 0 8}-${uuidPart 8 4}-5${uuidPart 13 3}-8${uuidPart 17 3}-${uuidPart 20 12}";
  mkfs =
    if fsType == "btrfs" then
      ''
        # The deterministic directory walk uses lstat calls fakeroot can
        # intercept. The default libc nftw walk records the build user.
        SOURCE_DATE_EPOCH=1 DETERMINISTIC_SEED=1 \
          mkfs.btrfs --quiet --label six-guest --uuid ${btrfsUuid} --csum crc32c --nodesize 16k \
          --sectorsize 4k -O ^block-group-tree \
          --rootdir root --compress zstd:3 "$out"
      ''
    else
      ''
        mke2fs -q -t ext4 -b 4096 -L six-guest \
          -E lazy_itable_init=0,lazy_journal_init=0 -d root "$out"
      '';
  image =
    runCommand "six-guest-${fsType}.img"
      {
        nativeBuildInputs = [
          pkgs.fakeroot
          (if fsType == "btrfs" then pkgs.btrfs-progs else pkgs.e2fsprogs)
        ];
      }
      ''
        mkdir root
        cp -a ${tree}/. root/
        chmod -R u+w root
        mkdir -p root/nix/store
        # Do not rewrite the canonical permissions of the baked-in store paths.
        xargs -a ${closure}/store-paths -r cp -a --reflink=auto -t root/nix/store/
        chmod 1775 root/nix/store
        cp ${closure}/registration root/nix-path-registration
        ln -s ${tree} root/nix/var/nix/gcroots/baked-root

        truncate -s ${toString diskSizeGiB}G "$out"
        fakeroot sh -ec '
          chown -hR 0:0 root
          chmod 1777 root/tmp root/var/tmp
          chmod 0700 root/root
          chmod 0640 root/etc/shadow
          ${mkfs}
        '
        ${pkgs.lib.optionalString (fsType == "btrfs") ''
          btrfs inspect-internal dump-tree -t fs "$out" | awk '
            / mode .* uid .* gid / {
              inodes++
              if ($0 !~ / uid 0 gid 0 /) {
                print "Unexpected guest inode ownership:" $0 > "/dev/stderr"
                exit 1
              }
            }
            END { if (!inodes) exit 1 }
          '
        ''}
      '';
  segments = runCommand "six-guest-${fsType}-segments" { } ''
    mkdir -p "$out"
    for i in $(seq 0 ${toString (diskSizeGiB - 1)}); do
      seg="$out/root.$(printf %03d "$i")"
      truncate -s 1G "$seg"
      dd if=${image} of="$seg" bs=1M skip=$((i * 1024)) count=1024 conv=sparse,notrunc status=none
    done
  '';
in
{
  inherit tree image segments;
}
