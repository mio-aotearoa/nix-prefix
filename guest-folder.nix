{ pkgs, tree }:
# The guest as a plain directory: the root tree with its Nix closure copied to
# nix/store, as the disk images hold it. For hosts that take a directory (or
# an archive of one) instead of a disk image, and for trying the guest in a
# container on a Linux machine (`run-guest-dir`).
let
  closure = pkgs.closureInfo { rootPaths = [ tree ]; };
in
pkgs.runCommand "guest-root-dir" { } ''
  mkdir -p "$out"
  cp -a ${tree}/. "$out/"
  chmod -R u+w "$out"
  mkdir -p "$out/nix/store"
  xargs -a ${closure}/store-paths -r cp -a --reflink=auto -t "$out/nix/store/"
  chmod 1775 "$out/nix/store"
  chmod 1777 "$out/tmp" "$out/var/tmp"
  chmod 0700 "$out/root"
  # Non-root homes are created in the tree; leave mode for first-start chown.
  if [ -d "$out/home" ]; then chmod 0755 "$out/home" || true; fi
  # The first start registers the baked-in store (nix-register / guest setup).
  cp ${closure}/registration "$out/nix-path-registration"
''
