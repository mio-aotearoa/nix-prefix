{
  pkgs,
  nixpkgs,
  mkGuest,
  bridgePackages,
  termuxGvxSource,
  termuxRootlessSource,
  termuxPrefixSource,
  homeAndroidNix,
  homePrefixNix,
  termuxHmModule,
  termuxPackagesNix,
  termuxBootstrapPackagesNix,
  termuxServicesNix,
  allPlatforms,
  cachePlatforms,
  rebuildPlatforms,
  expandPlatforms,
}:
# Unit checks for every lib.allPlatforms entry and Android own-app invariants.
let
  inherit (pkgs) lib;
  aarch64 = nixpkgs.legacyPackages.aarch64-linux;
  x86_64 = nixpkgs.legacyPackages.x86_64-linux;

  treeFor =
    {
      platform,
      cpu ? aarch64,
      extraPackages ? [ ],
    }:
    (import ./guest-image.nix {
      inherit pkgs;
      guest = mkGuest cpu {
        inherit platform extraPackages;
      };
    }).tree;

  trees = {
    switch2 = treeFor { platform = "switch2"; };
    android-gvx = treeFor {
      platform = "android-gvx";
      extraPackages = bridgePackages aarch64;
    };
    android-rootless-termux = treeFor { platform = "android-rootless-termux"; };
    android-rootless-app = treeFor { platform = "android-rootless-app"; };
    android-prefix-termux = treeFor { platform = "android-prefix-termux"; };
    android-prefix-app = treeFor { platform = "android-prefix-app"; };
    ios = treeFor { platform = "ios"; };
    ios-prefix = treeFor { platform = "ios-prefix"; };
    windows-amd64 = treeFor {
      platform = "windows";
      cpu = x86_64;
    };
    windows-arm64 = treeFor { platform = "windows"; };
  };

  rootlessHomes = {
    termux = "/data/data/com.termux/files/n";
    app = "/data/data/n.n3a/files/n";
    tooLong = "/data/data/com.termux/files/home/.nix-rootless";
  };

  catalogJson = builtins.toJSON {
    inherit allPlatforms cachePlatforms rebuildPlatforms;
    expand = {
      android = expandPlatforms [ "android" ];
      android-rootless = expandPlatforms [ "android-rootless" ];
      android-prefix = expandPlatforms [ "android-prefix" ];
      prefix = expandPlatforms [ "prefix" ];
    };
  };
in
pkgs.runCommand "platforms-check"
  {
    passAsFile = [ "catalogJson" ];
    inherit catalogJson;
    nativeBuildInputs = [
      pkgs.jq
      pkgs.python3
    ];
  }
  ''
    set -eu
    catalog=$(cat "$catalogJsonPath")

    echo "== catalog: every platform listed exactly once =="
    echo "$catalog" | jq -e '
      (.cachePlatforms + .rebuildPlatforms | sort) == (.allPlatforms | sort)
      and (.allPlatforms | length) == (.allPlatforms | unique | length)
      and (.allPlatforms | length) == 9
    ' >/dev/null

    echo "== expandPlatforms shorthands =="
    echo "$catalog" | jq -e '
      (.expand.android | sort) == (["android-gvx","android-rootless-app","android-rootless-termux"] | sort)
      and (.expand["android-rootless"] | sort) == (["android-rootless-app","android-rootless-termux"] | sort)
      and (.expand["android-prefix"] | sort) == (["android-prefix-app","android-prefix-termux"] | sort)
      and (.expand.prefix | sort) == (["android-prefix-app","android-prefix-termux","ios-prefix"] | sort)
    ' >/dev/null

    echo "== rootless path lengths =="
    python3 - <<'PY'
    # <prefix>/s must be ≤ 42 so <prefix>/s/<id> can replace
    # /nix/store/<32-char-hash> (43 chars).
    homes = {
        "termux": "${rootlessHomes.termux}",
        "app": "${rootlessHomes.app}",
        "tooLong": "${rootlessHomes.tooLong}",
    }
    for name, home in homes.items():
        links = f"{home}/s"
        n = len(links)
        print(f"  {name}: home_len={len(home)} links_len={n} path={home}")
        if name == "tooLong":
            assert n > 42, f"expected too-long Termux default links, got {n}"
        else:
            assert n <= 42, f"{name} links path too long: {n} > 42 ({links})"
    # Documented bad default under Termux home.
    assert homes["tooLong"].endswith("/home/.nix-rootless")
    PY

    echo "== guest trees: bridge only on android-gvx =="
    test -x ${trees.android-gvx}/usr/bin/am
    test -x ${trees.android-gvx}/usr/bin/termux-x11
    for t in \
      ${trees.android-rootless-termux} \
      ${trees.android-rootless-app} \
      ${trees.android-prefix-termux} \
      ${trees.android-prefix-app} \
      ${trees.switch2} \
      ${trees.ios} \
      ${trees.ios-prefix} \
      ${trees.windows-amd64} \
      ${trees.windows-arm64}
    do
      test ! -e "$t/usr/bin/am"
      test ! -e "$t/usr/bin/termux-x11"
    done

    echo "== guest trees: every platform has a shell =="
    for t in \
      ${trees.android-gvx} \
      ${trees.android-rootless-termux} \
      ${trees.android-rootless-app} \
      ${trees.android-prefix-termux} \
      ${trees.android-prefix-app} \
      ${trees.switch2} \
      ${trees.ios} \
      ${trees.ios-prefix} \
      ${trees.windows-amd64} \
      ${trees.windows-arm64}
    do
      test -x "$t/usr/bin/bash"
    done

    echo "== own-app application ids in Termux sources =="
    grep -F 'applicationId "nix3a.gvx"' ${termuxGvxSource}/app/build.gradle
    grep -F 'applicationId "n.n3a"' ${termuxRootlessSource}/app/build.gradle
    grep -F 'applicationId "nix3a.prefix"' ${termuxPrefixSource}/app/build.gradle
    if grep -Fq 'applicationId "n.n3a"' ${termuxGvxSource}/app/build.gradle; then
      echo "gvx source must not use n.n3a" >&2
      exit 1
    fi
    if grep -Fq 'applicationId "nix3a.gvx"' ${termuxRootlessSource}/app/build.gradle; then
      echo "rootless source must not use nix3a.gvx" >&2
      exit 1
    fi
    if grep -Fq 'applicationId "nix3a.gvx"' ${termuxPrefixSource}/app/build.gradle; then
      echo "prefix source must not use nix3a.gvx" >&2
      exit 1
    fi

    echo "== platform tips mention the right stores / APKs =="
    grep -F '/data/data/com.termux/files/n' ${homeAndroidNix}
    grep -F '/data/data/n.n3a/files/n' ${homeAndroidNix}
    grep -F 'nix3a.gvx' ${homeAndroidNix}
    grep -F '/data/data/com.termux/files/nix' ${homePrefixNix}
    grep -F '/data/data/nix3a.prefix/files/nix' ${homePrefixNix}
    grep -F '/var/jb/nix/store' ${homePrefixNix}

    echo "== Termux apt module (homebrew-like termux.packages) =="
    grep -F 'termux.packages' ${homeAndroidNix}
    grep -F 'termux.packages' ${homePrefixNix}
    grep -F 'termux-packages.nix' ${termuxHmModule}
    grep -F 'options.termux' ${termuxPackagesNix}
    grep -F 'onActivation' ${termuxPackagesNix}
    grep -F 'termux_install' ${termuxPackagesNix}
    grep -F 'bootstrapPackages' ${termuxPackagesNix}
    grep -F 'baseline' ${termuxPackagesNix}
    test -f ${termuxBootstrapPackagesNix}
    grep -F '"apt"' ${termuxBootstrapPackagesNix}
    grep -F '"termux-tools"' ${termuxBootstrapPackagesNix}

    echo "== Termux runit services module (termux-services) =="
    grep -F 'termux.services' ${homeAndroidNix}
    grep -F 'termux.services' ${homePrefixNix}
    grep -F 'termux-services.nix' ${termuxHmModule}
    grep -F 'sv-enable' ${termuxServicesNix}
    grep -F 'sv-disable' ${termuxServicesNix}
    grep -F 'service-daemon' ${termuxServicesNix}
    grep -F 'SVDIR' ${termuxServicesNix}
    grep -F 'ensurePackage' ${termuxServicesNix}
    grep -F 'termux-services' ${termuxServicesNix}

    echo "== flake inputs: home-manager follows nixpkgs =="
    grep -F 'home-manager' ${./flake.nix}
    grep -F 'inputs.nixpkgs.follows' ${./flake.nix}
    grep -F 'home-manager' ${./nix-prefix/flake.nix}
    grep -F 'inputs.nixpkgs.follows' ${./nix-prefix/flake.nix}
    grep -F 'home-manager.follows' ${./templates/guest/flake.nix}
    if grep -Fq 'USE_FLAKE=0' ${./nix-prefix/bootstrap.nix}; then
      echo "bootstrap.nix must not offer NIX_PATH/channel mode (USE_FLAKE=0)" >&2
      exit 1
    fi
    grep -F 'home-manager switch --flake' ${./nix-prefix/bootstrap.nix}

    touch "$out"
  ''
