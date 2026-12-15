{ pkgs, dir }:
# Run the folder guest on a Linux host in a user-namespace container
# (bubblewrap). The first run copies the folder to a writable place
# ($GUEST_ROOT, default ~/.local/share/nix3a/guest); later runs keep its state.
# Pass a command, or get a login shell. Remove the copy to start over.
pkgs.writeShellApplication {
  name = "run-guest-dir";
  runtimeInputs = [
    pkgs.bubblewrap
    pkgs.coreutils
  ];
  text = ''
    root="''${GUEST_ROOT:-''${XDG_DATA_HOME:-$HOME/.local/share}/nix3a/guest}"
    if [ ! -e "$root/usr/bin/bash" ]; then
      mkdir -p "$root"
      cp -a --no-preserve=ownership --reflink=auto ${dir}/. "$root/"
      chmod -R u+w "$root"
    fi
    if [ "$#" -eq 0 ]; then set -- /usr/bin/bash -l; fi
    # Do not leak the host's TMPDIR (Nix build sandboxes set odd paths).
    exec bwrap \
      --bind "$root" / \
      --proc /proc --dev /dev --tmpfs /run \
      --unshare-user --uid 0 --gid 0 --unshare-pid --unshare-ipc --unshare-uts \
      --die-with-parent \
      --setenv HOME /root --setenv TERM "''${TERM:-xterm}" \
      --unsetenv TMPDIR --unsetenv TEMP --unsetenv TMP \
      --unsetenv NIX_BUILD_TOP --unsetenv NIX_BUILD_TOP_ORIG \
      -- "$@"
  '';
}
