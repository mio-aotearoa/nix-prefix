{
  pkgs,
  sixos,
  infuse,
}:
{
  # Which launcher this guest is for. Same architecture can still differ
  # (Android, Switch 2 and iOS are all aarch64). Unused by the default guest;
  # your own guestFor may switch on it.
  # Must be a real launcher id from lib.allPlatforms (no shared "default").
  platform ? "switch2",
  # Single interactive user. Defaults to root; set e.g. { name = "nix3a"; }
  # for a non-root account (uid/gid 1000, home /home/<name>). Root remains
  # for PID 1; interactive sessions drop to this user when a host starts a
  # root shell.
  user ? { },
  # Extra knobs from mkTargets platformOptions.${platform}.
  options ? { },
  extraPackages ? [ ],
  extraServices ? _: [ ],
  earlySetup ? null,
  registerStore ? null,
}:
let
  inherit (pkgs) lib;
  inherit (import ./six-services.nix { inherit pkgs sixos infuse; }) mkOneshot mkLongrun compile;
  base = import ./guest-base.nix { inherit pkgs; };
  user' = base.mkUser user;
  early = mkOneshot "guest-runtime" {
    up = [
      (
        if earlySetup != null then
          earlySetup
        else
          pkgs.writeShellScript "six-guest-runtime" ''
            set -eu
            install -d -m 1777 /tmp /var/tmp
            install -d -m 0755 /run/lock
            if [ ! -s /etc/machine-id ]; then
              file=$(mktemp /etc/machine-id.XXXXXX)
              trap 'rm -f "$file"' EXIT
              ${pkgs.dbus}/bin/dbus-uuidgen > "$file"
              chmod 0644 "$file"
              mv -f "$file" /etc/machine-id
            fi
            mkdir -p ${lib.escapeShellArg user'.home}
            chown ${toString user'.uid}:${toString user'.gid} ${lib.escapeShellArg user'.home} 2>/dev/null || true
            chmod 0700 ${lib.escapeShellArg user'.home} 2>/dev/null || true
            mkdir -p /nix/var/nix/profiles/per-user/${user'.name} /nix/var/nix/gcroots/per-user/${user'.name}
            chown -R ${toString user'.uid}:${toString user'.gid}               /nix/var/nix/profiles/per-user/${user'.name}               /nix/var/nix/gcroots/per-user/${user'.name} 2>/dev/null || true
          ''
      )
    ];
  };
  register = mkOneshot "nix-register" {
    up = [
      (
        if registerStore != null then
          registerStore
        else
          pkgs.writeShellScript "six-guest-register" ''
            set -eu
            if [ -s /nix-path-registration ]; then
              ${pkgs.nix}/bin/nix-store --store local --load-db < /nix-path-registration
              rm /nix-path-registration
            fi
          ''
      )
    ];
    after = [ early ];
    timeout-up = 120000;
  };
  database = compile (
    [
      early
      register
    ]
    ++ extraServices {
      inherit
        pkgs
        mkOneshot
        mkLongrun
        early
        register
        ;
      user = user';
    }
  );
  supervisor = pkgs.writeShellApplication {
    name = "six-guest";
    runtimeInputs = with pkgs; [
      coreutils
      util-linux
      s6
      s6-rc
    ];
    text = ''
      export SIX_GUEST_DATABASE=${database}
      ${builtins.readFile ./six-guest.sh}
    '';
  };
  software = base.mkSoftware "six-guest-software" (
    base.basePackages
    ++ (with pkgs; [
      s6
      s6-rc
      execline
    ])
    ++ [ supervisor ]
    ++ [ (import ./guest-update.nix { inherit pkgs; }) ]
    ++ extraPackages
  );
  etc = base.mkEtc "six-guest-etc" {
    user = user';
    rootSetup = ''
      six-guest start || printf '%s\n' 'Guest services failed; see six-guest status.' >&2
    '';
  };
in
{
  flavor = "sixos";
  inherit platform options;
  user = user';
  # PID 1 on hosts that boot a kernel.
  init = ./guest-init.sh;
  inherit
    database
    etc
    software
    supervisor
    ;
}
