# The guest with sixos: s6 supervises the services below. Start them with
# `six-guest start` (a login as root does), look at them with `six-guest status`.
#
# nix3a calls this once per platform with:
#   platform       a real id from nix3a.lib.allPlatforms (no shared "default")
#   extraPackages  platform extras from nix3a (e.g. Android bridge on android-gvx)
#   options        platformOptions.<platform> from mkPackages
#   user           { name, uid?, gid?, group?, home? } — defaults to root
# Same CPU can still differ: Android, Switch 2 and iOS are all aarch64.
# Shorthands: android, android-rootless, android-prefix, prefix.
#
# Home-manager is standalone (no NixOS module): see home.nix / home-android.nix /
# home-switch2.nix / home-prefix.nix.
{ nix3a, home-manager }:
pkgs:
{
  platform,
  extraPackages ? [ ],
  options ? { },
  user ? { },
}:
let
  inherit (pkgs) lib;
  # Non-root: user = { name = "n3a"; } or options.user (uid 1000, /home/n3a).
  # android-rootless-app: short home under n.n3a; android-prefix-app: under nix3a.prefix.
  user' = user // (options.user or { });
  # Stock Termux apt + runit services: rootless-termux + prefix-termux.
  termuxHostPlatforms = [
    "android-rootless-termux"
    "android-prefix-termux"
  ];
  home =
    import ./mk-home.nix
      {
        inherit home-manager;
        extraModules = lib.optionals (lib.elem platform termuxHostPlatforms) [
          nix3a.homeManagerModules.termuxPackages
          nix3a.homeManagerModules.termuxServices
        ];
      }
      pkgs
      {
        inherit platform;
        user = user';
      };
  activateHome = pkgs.writeShellScript "activate-home-manager" ''
    set -eu
    export HOME=${home.config.home.homeDirectory}
    export USER=${home.config.home.username}
    export LOGNAME=$USER
    export TMPDIR=/tmp TEMP=/tmp TMP=/tmp
    unset NIX_BUILD_TOP NIX_BUILD_TOP_ORIG || true
    # Idempotent; home-manager skips work that is already done.
    ${home.activationPackage}/activate
  '';

  commonPackages = [
    pkgs.htop
    pkgs.ripgrep
    pkgs.home-manager
  ];

  platformPackages = lib.optionals (
    platform == "android-gvx"
    || platform == "android-rootless-termux"
    || platform == "android-rootless-app"
    || platform == "android-prefix-termux"
    || platform == "android-prefix-app"
    || platform == "ios-prefix"
    || platform == "switch2"
  ) [ pkgs.tree ];
in
nix3a.lib.mkGuest pkgs {
  inherit platform;
  user = user';

  extraPackages = extraPackages ++ commonPackages ++ platformPackages;

  # `register` registers the baked-in Nix store; start services that need Nix
  # after it. `mkOneshot` / `mkLongrun` as usual.
  extraServices =
    {
      pkgs,
      mkOneshot,
      mkLongrun,
      register,
      ...
    }:
    [
      (mkOneshot "home-manager" {
        after = [ register ];
        up = [ activateHome ];
      })
      (mkLongrun "clock" {
        after = [ register ];
        run = pkgs.writeShellScript "clock" ''
          while :; do
            ${pkgs.coreutils}/bin/date > /run/clock
            ${pkgs.coreutils}/bin/sleep 5
          done
        '';
      })
    ]
    ++ lib.optionals (platform == "android-gvx") [
      # Remind that Termux:X11 needs one start; harmless if DISPLAY is unset.
      (mkOneshot "android-display" {
        after = [ register ];
        up = [
          (pkgs.writeShellScript "android-display" ''
            set -eu
            printf 'DISPLAY=%s\n' "''${DISPLAY:-:0}" > /run/nix3a-android-display
            printf 'bridge=%s:%s\n' "''${GUEST_BRIDGE_HOST:-}" "''${GUEST_BRIDGE_PORT:-}" \
              >> /run/nix3a-android-display
          '')
        ];
      })
    ]
    ++ lib.optionals (platform == "switch2") [
      (mkOneshot "switch2-layout" {
        after = [ register ];
        up = [
          (pkgs.writeShellScript "switch2-layout" ''
            set -eu
            printf '%s\n' \
              'platform=switch2' \
              'disk=switch/NX2Linux/disk/root.NNN' \
              'default=switch2-sd-card (btrfs compress=zstd:3)' \
              'optional=switch2-sd-card-ext4' \
              > /run/nix3a-switch2
          '')
        ];
      })
    ];
}
