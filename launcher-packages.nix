{
  pkgs,
  inputs,
  # Guests that mkTargets instantiated (only enabled platforms).
  guests,
  enablePlatforms ? [
    "android-gvx"
    "android-rootless-termux"
    "android-rootless-app"
    "android-prefix-termux"
    "android-prefix-app"
    "switch2"
    "ios"
    "ios-prefix"
    "windows"
  ],
}:
let
  inherit (pkgs) lib;
  # Shorthands match flake expandPlatforms.
  platforms = lib.unique (
    lib.concatMap (
      p:
      if p == "android" then
        [
          "android-gvx"
          "android-rootless-termux"
          "android-rootless-app"
        ]
      else if p == "android-rootless" then
        [
          "android-rootless-termux"
          "android-rootless-app"
        ]
      else if p == "android-prefix" then
        [
          "android-prefix-termux"
          "android-prefix-app"
        ]
      else if p == "prefix" then
        [
          "android-prefix-termux"
          "android-prefix-app"
          "ios-prefix"
        ]
      else
        [ p ]
    ) enablePlatforms
  );
  want = p: builtins.elem p platforms;
  packagesFor = guest: import ./guest-packages.nix { inherit pkgs guest; };
  switch2Packages = lib.optionalAttrs (guests ? switch2) (packagesFor guests.switch2);
  iosPackages = lib.optionalAttrs (guests ? ios) (packagesFor guests.ios);
  androidGvxPackages = lib.optionalAttrs (guests ? "android-gvx") (packagesFor guests."android-gvx");
  windowsAmd64Packages = lib.optionalAttrs (guests ? windows-amd64) (
    packagesFor guests.windows-amd64
  );
  windowsArm64Packages = lib.optionalAttrs (guests ? windows-arm64) (
    packagesFor guests.windows-arm64
  );
  sources = import ./sources.nix {
    inherit pkgs;
    linuxrunnerSubmodules = {
      glslang = inputs.linuxrunner-glslang;
      libapps = inputs.linuxrunner-libapps;
      libarchive = inputs.linuxrunner-libarchive;
      linux = inputs.linuxrunner-linux;
      "spirv-cross" = inputs.linuxrunner-spirv-cross;
    };
    inherit (inputs)
      nx2linux
      termux-app
      termux-api
      termux-gui
      termux-x11
      gvx
      linuxrunner
      kernarium
      ;
  };

  # ---- gVisor Everywhere (Android, Windows) ----
  gvxVendorHash = "sha256-zucuslBOGIwKKTqIi8Y1Y4cfT+D9LbmlCoR85Wr1reg=";
  rungvxFor =
    args:
    import ./gvx-rungvx.nix (
      {
        inherit pkgs;
        src = sources.gvx;
        vendorHash = gvxVendorHash;
      }
      // args
    );

  # ---- Android (gvx) ----
  rungvx = rungvxFor {
    goos = "android";
    goarch = "arm64";
    exe = "librungvx.so";
  };

  # ---- Windows ----
  rungvxWindows = {
    amd64 = rungvxFor {
      goos = "windows";
      goarch = "amd64";
      exe = "rungvx.exe";
    };
    arm64 = rungvxFor {
      goos = "windows";
      goarch = "arm64";
      exe = "rungvx.exe";
    };
  };
  # zstd layers keep the download small. The x86-64 guest comes from
  # nixpkgs' x86-64 binaries, the arm64 one from its aarch64 binaries.
  guestOci = lib.optionalAttrs (want "windows") {
    amd64 = import ./guest-oci.nix {
      inherit pkgs;
      tree = windowsAmd64Packages.root-tree;
      architecture = "amd64";
      compressor = "zstd";
    };
    arm64 = import ./guest-oci.nix {
      inherit pkgs;
      tree = windowsArm64Packages.root-tree;
      architecture = "arm64";
      compressor = "zstd";
    };
  };
  windows = lib.optionalAttrs (want "windows") (
    lib.mapAttrs' (
      arch: exe:
      lib.nameValuePair "windows-${arch}" (
        import ./windows-bundle.nix {
          inherit pkgs arch;
          rungvx = exe;
          guestArchive = guestOci.${arch};
        }
      )
    ) rungvxWindows
  );

  # The Android SDK is unfree; building the APK means accepting its license
  # (https://developer.android.com/studio/terms).
  androidPkgs = import inputs.nixpkgs {
    inherit (pkgs.stdenv.hostPlatform) system;
    config = {
      allowUnfree = true;
      android_sdk.accept_license = true;
    };
  };
  # The gvx Android guest has the bridge to the app's plugins; the same image
  # layout as rootfs-oci.
  guestOciAndroid = lib.optionalAttrs (want "android-gvx") (
    import ./guest-oci.nix {
      inherit pkgs;
      tree = androidGvxPackages.root-tree;
    }
  );
  nixGvxApk = lib.optionalAttrs (want "android-gvx") (
    import ./termux-apk.nix {
      inherit pkgs androidPkgs rungvx;
      source = sources.termux;
      guestArchive = "${guestOciAndroid}";
    }
  );
  # Prefixed-store own-app shell (nix3a.prefix); not the gvx guest terminal.
  nixPrefixApk = lib.optionalAttrs (want "android-prefix-app") (
    import ./termux-prefix-apk.nix {
      inherit pkgs androidPkgs;
      source = sources.termux-prefix;
    }
  );
  # nix-rootless own-app shell (n.n3a); short id for path patching.
  nixRootlessApk = lib.optionalAttrs (want "android-rootless-app") (
    import ./termux-rootless-apk.nix {
      inherit pkgs androidPkgs;
      source = sources.termux-rootless;
    }
  );

  # ---- Switch 2 ----
  # devkitPro's SDK images are x86-64 only.
  switch2 =
    let
      sdk = import ./switch2-sdk.nix { inherit pkgs; };
      lkl = import ./lkl-nx2.nix {
        inherit pkgs;
        inherit (inputs) lkl;
        nx2linux = sources.nx2linux;
      };
      nro = import ./nx2linux.nix {
        inherit pkgs sdk lkl;
        source = sources.nx2linux;
      };
      sdCard =
        segments:
        pkgs.runCommand "nx2linux-sd-card" { } ''
          mkdir -p $out/switch/NX2Linux/disk
          cp ${nro}/switch/NX2Linux/NX2Linux.nro $out/switch/NX2Linux/
          for seg in ${segments}/root.*; do
            ln -s "$seg" $out/switch/NX2Linux/disk/
          done
        '';
    in
    {
      shared = {
        switch2-sdk = sdk;
        lkl-nx2linux = lkl;
        nx2linux-nro = nro;
      };
      # Copy the contents to the root of the SD card (FAT32).
      # Default: compressed Btrfs (zstd:3) segments. Ext4 is optional fallback.
      perGuest = lib.optionalAttrs (want "switch2") {
        switch2-sd-card = sdCard switch2Packages.rootfs-btrfs;
        switch2-sd-card-ext4 = sdCard switch2Packages.rootfs-ext4;
      };
    };
in
{
  # Same for every guest: tools, SDKs and patched upstream trees.
  shared = {
    # Patched upstream trees, handy for `nix build` + inspection and for
    # regenerating patches.
    nx2linux-source = sources.nx2linux;
    termux-source = sources.termux;
    termux-merged-source = sources.termux-merged;
    termux-prefix-source = sources.termux-prefix;
    termux-rootless-source = sources.termux-rootless;
    gvx-source = sources.gvx;
    linuxrunner-source = sources.linuxrunner;
    kernarium-source = sources.kernarium;
    rungvx-android = rungvx;
    # For trying the guest in gvx on a Linux host (`rungvx load`, `rungvx run`).
    rungvx-linux = rungvxFor {
      goos = "linux";
      goarch = if pkgs.stdenv.hostPlatform.isAarch64 then "arm64" else "amd64";
    };
    rungvx-windows-amd64 = rungvxWindows.amd64;
    rungvx-windows-arm64 = rungvxWindows.arm64;
  }
  // lib.optionalAttrs pkgs.stdenv.hostPlatform.isx86_64 switch2.shared;

  # Built from the guest: one set per enabled platform.
  perGuest =
    lib.optionalAttrs (want "ios") {
      # Every iOS backend (LinuxRunner, Kernarium) and the guest.
      nix3a-ios = import ./ios-bundle.nix {
        inherit pkgs;
        inherit (sources) linuxrunner kernarium;
        btrfsImage = iosPackages.rootfs-btrfs-image;
        tar = iosPackages.rootfs-tar;
      };
      linuxrunner-btrfs-reader-test = import ./linuxrunner-reader-test.nix {
        inherit pkgs;
        source = sources.linuxrunner;
        image = iosPackages.rootfs-btrfs-image;
      };
    }
    // lib.optionalAttrs (want "switch2") {
      lkl-btrfs-image-test = import ./lkl-btrfs-test.nix {
        inherit pkgs;
        inherit (inputs) lkl;
        image = switch2Packages.rootfs-btrfs-image;
      };
    }
    // windows
    // lib.optionalAttrs (pkgs.stdenv.hostPlatform.isx86_64 && want "switch2") switch2.perGuest
    // lib.optionalAttrs (pkgs.stdenv.hostPlatform.isx86_64 && want "android-gvx") {
      # gvx guest terminal (id nix3a.gvx).
      nix-gvx-apk = nixGvxApk;
      # Alias kept for CI / older docs.
      termux-apk = nixGvxApk;
    }
    // lib.optionalAttrs (pkgs.stdenv.hostPlatform.isx86_64 && want "android-prefix-app") {
      # Rebuild-the-world host shell (id nix3a.prefix).
      nix-prefix-apk = nixPrefixApk;
    }
    // lib.optionalAttrs (pkgs.stdenv.hostPlatform.isx86_64 && want "android-rootless-app") {
      # nix-rootless host shell (id n.n3a); then run nix-rootless-app-installer.
      nix-rootless-apk = nixRootlessApk;
    }
    //
      # aarch64-only: wraps nix-rootless's aarch64 installer (Termux/Android arm64).
      # Build on ubuntu-24.04-arm; do not cross from x86_64.
      lib.optionalAttrs
        (
          pkgs.stdenv.hostPlatform.isAarch64
          && (want "android-rootless-termux" || want "android-rootless-app")
        )
        (
          let
            upstreamInstaller = inputs.nix-rootless.packages.aarch64-linux.rootless-installer;
            androidRootless = import ./nix-rootless-android.nix {
              inherit pkgs upstreamInstaller;
            };
          in
          {
            # Raw upstream self-extracting installer (set NIX_ROOTLESS_HOME yourself).
            # Path-patches /nix/store → <prefix>/s/…; <prefix>/s/<id> ≤ 43 chars.
            nix-rootless-installer = upstreamInstaller;
            nix-rootless-bundle = inputs.nix-rootless.packages.aarch64-linux.rootless-bundle;
          }
          // lib.optionalAttrs (want "android-rootless-termux") {
            # Stock Termux: bakes NIX_ROOTLESS_HOME=/data/data/com.termux/files/n
            nix-rootless-termux-installer = androidRootless.termux;
          }
          // lib.optionalAttrs (want "android-rootless-app") {
            # Own app n.n3a: bakes NIX_ROOTLESS_HOME=/data/data/n.n3a/files/n
            nix-rootless-app-installer = androidRootless.app;
          }
        )
    # nix-prefix: rebuild-the-world prefixed stores (not cache.nixos.org).
    //
      lib.optionalAttrs
        ((want "android-prefix-termux" || want "android-prefix-app") && pkgs.stdenv.hostPlatform.isLinux)
        (
          let
            np = inputs.nix-prefix.packages.${pkgs.stdenv.hostPlatform.system};
          in
          {
            nix-prefix-stage1 = np.nix-stage1;
            nix-prefix-bionic-hello = np.bionic-hello-aarch64;
          }
          # Stage-2 only exists when evaluating with the Termux storeDir
          # (nix-prefix ./build.sh). Omit from normal flake check / host builds.
          //
            lib.optionalAttrs
              (want "android-prefix-termux" && builtins.storeDir == "/data/data/com.termux/files/nix/store")
              {
                nix-prefix-termux-installer = np.termux-installer-aarch64;
              }
        )
    // lib.optionalAttrs (want "ios-prefix") {
      # Rootless iOS toolkit (/var/jb/nix). Native Mach-O closure still blocked;
      # installer + validators are what we can ship from Linux/Darwin hosts.
      nix-prefix-ios-toolkit = inputs.nix-prefix.packages.${pkgs.stdenv.hostPlatform.system}.ios-toolkit;
    };
}
