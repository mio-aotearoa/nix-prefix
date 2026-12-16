# Declarative Termux runit services (termux-services) for Home Manager.
#
# Termux uses runit via the `termux-services` package: `$PREFIX/var/service`
# (`SVDIR`), `sv-enable` / `sv-disable`, and `service-daemon` (`runsvdir`).
# See https://github.com/termux/termux-services
#
#   termux.packages = [ "openssh" ];
#   termux.services.enable = true;
#   termux.services.services.sshd.enable = true;
#
# Custom longruns:
#   termux.services.services.hello = {
#     enable = true;
#     run = ''
#       #!/data/data/com.termux/files/usr/bin/sh
#       exec sleep infinity
#     '';
#   };
#
# Import via nix-prefix.homeManagerModules.termux (includes this) or
# nix-prefix.homeManagerModules.termuxServices alone.

{
  config,
  lib,
  ...
}:

let
  inherit (lib)
    concatMapStringsSep
    concatStringsSep
    escapeShellArg
    filterAttrs
    mapAttrsToList
    mkIf
    mkMerge
    mkOption
    optionalString
    types
    ;

  cfg = config.termux;
  svc = cfg.services;
  usrPrefix = "${cfg.prefix}/usr";
  svDir = "${usrPrefix}/var/service";
  logDir = "${usrPrefix}/var/log";
  stateRel = "termux-services";

  enabledServices = filterAttrs (_: s: s.enable) svc.services;
  enabledNames = builtins.attrNames enabledServices;

  serviceType = types.submodule (
    { name, ... }:
    {
      options = {
        enable = mkOption {
          type = types.bool;
          default = false;
          description = ''
            Whether to enable this Termux service (`sv-enable`): remove
            `$SVDIR/${name}/down` and start it with {command}`sv up`.
          '';
        };

        run = mkOption {
          type = types.nullOr types.lines;
          default = null;
          description = ''
            Optional custom `run` script written to `$SVDIR/${name}/run`.
            Leave null to use a service directory already provided by a Termux
            package (for example `sshd` from `openssh`).
          '';
        };

        ensureStarted = mkOption {
          type = types.bool;
          default = true;
          description = ''
            After enabling, run {command}`sv up` (same as `sv-enable`). Set
            false to only clear the `down` file so the next `runsvdir` start
            picks it up.
          '';
        };
      };
    }
  );

  enableOne =
    name: s:
    let
      dir = "${svDir}/${name}";
    in
    ''
      mkdir -p ${escapeShellArg dir}
      ${optionalString (s.run != null) ''
        cat > ${escapeShellArg "${dir}/run"} <<'TERMUX_SV_RUN'
        ${s.run}
        TERMUX_SV_RUN
        chmod +x ${escapeShellArg "${dir}/run"}
      ''}
      if [ ! -e ${escapeShellArg "${dir}/run"} ]; then
        echo "termux.services: ${name}: no run script (install the Termux package that provides it?)" >&2
      else
        ${
          if s.ensureStarted then
            ''"$termux_usr/bin/sv-enable" ${escapeShellArg name} || true''
          else
            "rm -f ${escapeShellArg "${dir}/down"}"
        }
      fi
    '';
in
{
  # Needs termux.prefix / termux.packages from the apt module.
  imports = [ ./termux-packages.nix ];

  options.termux.services = {
    enable = mkOption {
      type = types.bool;
      default = false;
      description = ''
        Manage Termux runit services through Home Manager. Sets `SVDIR` /
        `LOGDIR`, optionally installs the `termux-services` apt package, and
        runs `sv-enable` / `sv-disable` on activation.
      '';
    };

    ensurePackage = mkOption {
      type = types.bool;
      default = true;
      description = ''
        When {option}`termux.services.enable` is true, add `termux-services`
        to {option}`termux.packages` so `pkg` installs the runit helpers.
      '';
    };

    services = mkOption {
      type = types.attrsOf serviceType;
      default = { };
      example = {
        sshd.enable = true;
        crond.enable = true;
      };
      description = ''
        Termux services under `$PREFIX/var/service`. Keys are service names
        (`sv-enable <name>`). Package-shipped services only need `enable`;
        set {option}`run` to install a custom run script.
      '';
    };

    onActivation.cleanup = mkOption {
      type = types.enum [
        "none"
        "disable"
      ];
      default = "none";
      example = "disable";
      description = ''
        What to do with services this module previously enabled that are no
        longer in {option}`termux.services.services` with `enable = true`.

        `"none"` leaves them enabled.

        `"disable"` runs {command}`sv-disable` for those names only (creates
        `down` and `sv down`). Services you enabled by hand are never touched.
      '';
    };
  };

  config = mkIf svc.enable (mkMerge [
    {
      home.sessionVariables = {
        SVDIR = lib.mkDefault svDir;
        LOGDIR = lib.mkDefault logDir;
      };

      # Match termux-services profile.d: start runsvdir in the background.
      programs.bash.initExtra = lib.mkIf config.programs.bash.enable (
        lib.mkAfter ''
          if [ -n "''${PREFIX:-}" ] && [ -x "$PREFIX/bin/service-daemon" ]; then
            export SVDIR="''${SVDIR:-$PREFIX/var/service}"
            export LOGDIR="''${LOGDIR:-$PREFIX/var/log}"
            "$PREFIX/bin/service-daemon" start >/dev/null 2>&1 || true
          fi
        ''
      );

      home.activation.termuxServices = lib.hm.dag.entryAfter [ "termuxPackages" "writeBoundary" ] ''
        termux_usr=${escapeShellArg usrPrefix}
        sv_dir=${escapeShellArg svDir}
        state_dir="''${XDG_STATE_HOME:-$HOME/.local/state}/${stateRel}"
        state_file="$state_dir/enabled"
        mkdir -p "$state_dir" "$sv_dir"

        export PREFIX="$termux_usr"
        export SVDIR="$sv_dir"
        export LOGDIR=${escapeShellArg logDir}
        export PATH="$termux_usr/bin:$PATH"

        if [ ! -x "$termux_usr/bin/sv-enable" ] || [ ! -x "$termux_usr/bin/sv" ]; then
          echo "termux.services: sv-enable/sv missing; install termux-services (pkg) first" >&2
          exit 0
        fi

        # Best-effort start of runsvdir (same as profile.d/start-services.sh).
        if [ -x "$termux_usr/bin/service-daemon" ]; then
          "$termux_usr/bin/service-daemon" start >/dev/null 2>&1 || true
        fi

        desired=$(mktemp)
        prev=$(mktemp)
        extras=$(mktemp)
        trap 'rm -f "$desired" "$prev" "$extras"' EXIT
        : > "$desired"
        ${concatMapStringsSep "\n" (n: ''printf '%s\n' ${escapeShellArg n} >> "$desired"'') enabledNames}
        sort -u "$desired" -o "$desired"

        if [ -f "$state_file" ]; then
          sort -u "$state_file" -o "$prev"
        else
          : > "$prev"
        fi
        comm -23 "$prev" "$desired" > "$extras"

        ${optionalString (svc.onActivation.cleanup == "disable") ''
          if [ -s "$extras" ]; then
            echo "termux.services: disabling removed managed services..."
            while read -r name; do
              [ -n "$name" ] || continue
              "$termux_usr/bin/sv-disable" "$name" || true
            done < "$extras"
          fi
        ''}

        ${concatStringsSep "\n" (mapAttrsToList enableOne enabledServices)}

        cp "$desired" "$state_file"
      '';
    }

    (mkIf svc.ensurePackage {
      termux.packages = [ "termux-services" ];
    })
  ]);
}
