{
  pkgs,
  nx2linux,
  termux-app,
  termux-api,
  termux-gui,
  termux-x11,
  gvx,
  linuxrunner,
  linuxrunnerSubmodules,
  kernarium,
}:
# Upstream trees with our changes applied. Keep the diffs in patches small
# and regenerate them against the pinned revisions in flake.lock.
let
  termux-base = pkgs.applyPatches {
    name = "termux-app-base-source";
    src = termux-app;
    patches = map (name: ./patches/termux + "/${name}") (
      builtins.attrNames (builtins.readDir ./patches/termux)
    );
  };
  termux-merged = pkgs.runCommand "termux-app-with-plugins" { } ''
    cp -r ${termux-base} $out
    chmod -R u+w $out
    cp -r ${termux-api}/app $out/termux-api-app
    cp -r ${termux-gui}/app $out/termux-gui
    cp -r ${termux-gui}/hbuffers $out/termux-gui-hbuffers
    cp -r ${termux-x11}/lorie $out/lorie
    mkdir -p $out/shell-loader/src/main
    cp -r ${termux-x11}/shell-loader/stub $out/shell-loader/stub
    cp -r ${termux-x11}/shell-loader/src/main/c $out/shell-loader/src/main/c
    chmod -R u+w $out
    # A test signing key; the one app is signed by its own build.
    rm $out/termux-api-app/testkey_untrusted.jks
  '';

  # LinuxRunner's Git submodules fetched as their own flake inputs, merged
  # into the tree under the paths its build expects (deps/<name>).
  linuxrunner-with-submodules = pkgs.runCommand "linuxrunner-with-submodules" { } ''
    mkdir -p $out
    cp -R ${linuxrunner}/. $out/
    chmod -R u+w $out
    ${pkgs.lib.concatStringsSep "\n" (
      pkgs.lib.mapAttrsToList (name: source: ''
        mkdir -p "$out/deps/${name}"
        cp -R ${source}/. "$out/deps/${name}/"
      '') linuxrunnerSubmodules
    )}
    chmod -R u+w $out
  '';
in
{
  # Switch 2 launcher: no Arch overlay or KDE menu (the sixos guest ships its
  # own userland), and a Btrfs root with zstd compression.
  nx2linux = pkgs.applyPatches {
    name = "nx2linux-source";
    src = nx2linux;
    patches = [
      ./patches/nx2linux/0001-sixos-guest.patch
      ./patches/nx2linux/0002-btrfs-root.patch
    ];
  };

  # Termux, reduced to a terminal emulator that runs the sixos guest in gvx,
  # with Termux:API, Termux:GUI and Termux:X11 merged in as library modules of
  # the one app (patches/termux-plugins). The plugins keep their own Java
  # packages, so their code and the guest-side protocols stay as upstream
  # wrote them. Application id n.n3a.
  termux = pkgs.applyPatches {
    name = "termux-app-source";
    src = termux-merged;
    patches = map (name: ./patches/termux-plugins + "/${name}") (
      builtins.attrNames (builtins.readDir ./patches/termux-plugins)
    );
  };

  # Rebuild-the-world own-app host: normal Termux (bootstrap kept), application
  # id nix3a.prefix — installs beside n.n3a and com.termux. No gvx, no plugin merge.
  termux-prefix = pkgs.applyPatches {
    name = "termux-prefix-app-source";
    src = termux-app;
    patches = [
      ./patches/termux-prefix/0001-own-application-id.patch
      ./patches/termux-prefix/0002-bootstrap-aarch64-only.patch
      ./patches/termux/0003-arm64-only.patch
      ./patches/termux-prefix/0003-ndk-abi-arm64-only.patch
    ];
  };

  # The plugins copied into the patched Termux tree, before the patches that
  # join them. Regenerate patches/termux-plugins against this.
  inherit termux-merged;

  # gvx pins a Go patch release that nixpkgs does not have yet.
  gvx = pkgs.applyPatches {
    name = "gvx-source";
    src = gvx;
    patches = [ ./patches/gvx/0001-go-1.27.4.patch ];
  };

  # iOS, option 1 -- LinuxRunner (ARM64 interpreter, no kernel): can import
  # our compressed Btrfs image through its own Btrfs/zstd reader.
  linuxrunner = pkgs.applyPatches {
    name = "linuxrunner-source";
    src = linuxrunner-with-submodules;
    patches = [ ./patches/linuxrunner/0001-import-sixos-btrfs-image.patch ];
  };

  # iOS, option 2 -- Kernarium (User-mode Linux kernel + interpreter): boots a
  # sealed Btrfs image with a zstd-compressed writable layer.
  kernarium = pkgs.applyPatches {
    name = "kernarium-source";
    src = kernarium;
    patches = [ ./patches/kernarium/0001-btrfs-compressed-root.patch ];
  };
}
