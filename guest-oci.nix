{
  pkgs,
  tree,
  architecture ? "arm64",
  # "none" for the APK (compressed once by zip); "zstd" for downloads.
  compressor ? "none",
}:
# The sixos guest as an OCI/docker archive, for `rungvx load -i`.
# Same userland as the disk images: the root tree plus its Nix closure.
let
  closure = pkgs.closureInfo { rootPaths = [ tree ]; };
in
pkgs.dockerTools.buildLayeredImage {
  name = "nix3a/guest";
  tag = "latest";
  inherit architecture compressor;

  # Not `contents`: that would link the tree's top-level entries into the
  # store, and gvx must be able to create /etc/resolv.conf in a real /etc.
  # The store paths the copied links point at are still pulled into the image.
  extraCommands = ''
    cp -a ${tree}/. .
    chmod -R u+w .
    chmod 1777 tmp var/tmp
    chmod 0700 root
    chmod 0640 etc/shadow
    # Lets the guest's `nix-register` oneshot register the baked-in store.
    cp ${closure}/registration nix-path-registration
  '';

  config = {
    Cmd = [
      "/usr/bin/bash"
      "-l"
    ];
    Env = [
      "HOME=/root"
      "PATH=/usr/local/sbin:/usr/local/bin:/usr/bin"
      "LANG=en_US.UTF-8"
    ];
    WorkingDir = "/root";
  };
}
