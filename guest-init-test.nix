{ pkgs, dir }:
# `nix run .#test-init`: boot the guest's /usr/bin/init as PID 1 in a
# container and check the console and power-off handling (guest-init-test.py).
pkgs.writeShellApplication {
  name = "test-init";
  runtimeInputs = [
    pkgs.coreutils
    pkgs.python3
  ];
  text = ''
    root=$(mktemp -d)
    trap 'chmod -R u+w "$root"; rm -rf "$root"' EXIT
    cp -a --no-preserve=ownership --reflink=auto ${dir}/. "$root/"
    chmod -R u+w "$root"
    python3 ${./guest-init-test.py} "$root" ${pkgs.bubblewrap}/bin/bwrap
  '';
}
