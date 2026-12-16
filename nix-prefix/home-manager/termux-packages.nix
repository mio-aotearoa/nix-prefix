# Declarative Termux apt/pkg packages for Home Manager.
#
# Mirrors nix-darwin's homebrew.brews + onActivation.cleanup, with Termux-aware
# distinctions (bootstrap tarball packages are all marked "manual" by apt):
#
#   bootstrap  — shipped in the Termux zip (see termux-bootstrap-packages.nix);
#                never removed
#   auto       — `apt-mark showauto`: dependencies of something else; removed
#                only via optional autoremove after managed uninstalls
#   managed    — listed in termux.packages / tracked in XDG state; install and
#                uninstall follow this module
#   foreign    — manually installed by the user (showmanual minus bootstrap
#                minus managed); never removed
#
#   termux.packages = [ "git" "openssh" ];
#   termux.onActivation.cleanup = "uninstall";
#   termux.onActivation.autoremove = true;
#
# Import via nix-prefix.homeManagerModules.termux (includes this) or
# nix-prefix.homeManagerModules.termuxPackages alone.

{
  config,
  lib,
  ...
}:

let
  inherit (lib)
    concatMapStringsSep
    escapeShellArg
    mkIf
    mkOption
    optionalString
    types
    unique
    ;

  # dpkg-query format; keep ${Package} for the shell, not Nix.
  dpkgQueryFmt = escapeShellArg "\${Package}\n";

  cfg = config.termux;
  packages = unique cfg.packages;
  protected = unique (cfg.bootstrapPackages ++ cfg.protectedPackages);
  usrPrefix = "${cfg.prefix}/usr";
  stateRel = "termux-packages";
in
{
  options.termux = {
    prefix = mkOption {
      type = types.str;
      default = "/data/data/com.termux/files";
      example = "/data/data/com.termux/files";
      description = ''
        Termux application files root (`$TERMUX_APP__DATA_DIR` / the path that
        contains `usr` and `home`). Stock Termux uses
        `/data/data/com.termux/files`. Own-app forks use their application id
        (for example `/data/data/nix3a.prefix/files`).
      '';
    };

    bootstrapPackages = mkOption {
      type = types.listOf types.str;
      default = import ./termux-bootstrap-packages.nix;
      defaultText = "import ./termux-bootstrap-packages.nix";
      description = ''
        Packages from the stock Termux bootstrap tarball (full dpkg closure).
        Always treated as protected: cleanup never uninstalls them.

        Termux writes these into dpkg without apt extended states, so they all
        show up in {command}`apt-mark showmanual`. That is why this explicit
        list (or a first-run baseline snapshot) is required.
      '';
    };

    protectedPackages = mkOption {
      type = types.listOf types.str;
      default = [ ];
      example = [ "termux-api" ];
      description = ''
        Extra package names that cleanup must never remove, in addition to
        {option}`termux.bootstrapPackages` and the first-run baseline snapshot.
      '';
    };

    packages = mkOption {
      type = types.listOf types.str;
      default = [ ];
      example = [
        "git"
        "openssh"
        "curl"
      ];
      description = ''
        Termux apt packages managed by this module (like nix-darwin
        {option}`homebrew.brews`). Installed with {command}`pkg install` during
        Home Manager activation and recorded in XDG state so cleanup can tell
        them apart from bootstrap packages and packages you installed by hand.
      '';
    };

    onActivation = {
      cleanup = mkOption {
        type = types.enum [
          "none"
          "check"
          "uninstall"
        ];
        default = "none";
        example = "uninstall";
        description = ''
          What to do with packages this module previously installed that are no
          longer in {option}`termux.packages`.

          `"none"` leaves them installed.

          `"check"` fails activation if any previously managed package is
          missing from {option}`termux.packages`.

          `"uninstall"` removes those previously managed packages only. It never
          removes bootstrap packages, the first-run baseline snapshot, or
          packages you installed with {command}`pkg` by hand. Dependency
          packages marked automatic are left to
          {option}`termux.onActivation.autoremove`.
        '';
      };

      autoremove = mkOption {
        type = types.bool;
        default = false;
        description = ''
          After uninstalling managed packages, run {command}`apt autoremove` to
          drop unused automatic dependencies. Safe for bootstrap packages
          (they are not auto-marked). Default is `false` so activation stays
          conservative.
        '';
      };

      snapshotBaseline = mkOption {
        type = types.bool;
        default = true;
        description = ''
          On the first activation that creates module state, snapshot every
          currently installed package into a baseline file. Cleanup treats that
          baseline as protected so packages that were already present (bootstrap
          plus anything you installed before enabling this module) are never
          removed. Set to `false` only if you rely solely on
          {option}`termux.bootstrapPackages` / {option}`termux.protectedPackages`.
        '';
      };

      update = mkOption {
        type = types.bool;
        default = false;
        description = ''
          Whether to run {command}`pkg update` before installing during
          activation. Default is `false` so repeated switches stay idempotent.
        '';
      };

      upgrade = mkOption {
        type = types.bool;
        default = false;
        description = ''
          Whether to upgrade listed packages during activation. Default is
          `false` so repeated switches stay idempotent.
        '';
      };
    };
  };

  config = mkIf (packages != [ ] || cfg.onActivation.cleanup != "none") {
    home.activation.termuxPackages = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      termux_usr=${escapeShellArg usrPrefix}
      state_dir="''${XDG_STATE_HOME:-$HOME/.local/state}/${stateRel}"
      state_file="$state_dir/managed"
      baseline_file="$state_dir/baseline"
      mkdir -p "$state_dir"

      export PREFIX="$termux_usr"
      export PATH="$termux_usr/bin:$PATH"
      export DEBIAN_FRONTEND=noninteractive

      if [ -x "$termux_usr/bin/pkg" ]; then
        termux_install() { "$termux_usr/bin/pkg" install -y "$@"; }
        termux_uninstall() { "$termux_usr/bin/pkg" uninstall -y "$@"; }
        termux_update() { "$termux_usr/bin/pkg" update; }
        termux_upgrade() {
          if [ -x "$termux_usr/bin/apt" ]; then
            "$termux_usr/bin/apt" install --only-upgrade -y "$@"
          else
            "$termux_usr/bin/pkg" install -y "$@"
          fi
        }
        termux_autoremove() {
          if [ -x "$termux_usr/bin/apt" ]; then
            "$termux_usr/bin/apt" autoremove -y
          else
            "$termux_usr/bin/pkg" autoremove -y
          fi
        }
      elif [ -x "$termux_usr/bin/apt" ]; then
        termux_install() { "$termux_usr/bin/apt" install -y "$@"; }
        termux_uninstall() { "$termux_usr/bin/apt" remove -y "$@"; }
        termux_update() { "$termux_usr/bin/apt" update; }
        termux_upgrade() { "$termux_usr/bin/apt" install --only-upgrade -y "$@"; }
        termux_autoremove() { "$termux_usr/bin/apt" autoremove -y; }
      else
        echo "termux.packages: neither $termux_usr/bin/pkg nor apt found; skip" >&2
        exit 0
      fi

      list_installed() {
        if [ -x "$termux_usr/bin/dpkg-query" ]; then
          "$termux_usr/bin/dpkg-query" -W -f ${dpkgQueryFmt} 2>/dev/null || true
        elif [ -x "$termux_usr/bin/dpkg" ]; then
          "$termux_usr/bin/dpkg" --get-selections 2>/dev/null | awk '/\sinstall$/{print $1}' || true
        fi
      }

      mark_manual() {
        if [ -x "$termux_usr/bin/apt-mark" ] && [ "$#" -gt 0 ]; then
          "$termux_usr/bin/apt-mark" manual "$@" >/dev/null 2>&1 || true
        fi
      }

      desired=$(mktemp)
      prev=$(mktemp)
      extras=$(mktemp)
      protect=$(mktemp)
      remove=$(mktemp)
      trap 'rm -f "$desired" "$prev" "$extras" "$protect" "$remove"' EXIT

      : > "$desired"
      ${concatMapStringsSep "\n" (p: ''printf '%s\n' ${escapeShellArg p} >> "$desired"'') packages}
      sort -u "$desired" -o "$desired"

      : > "$protect"
      ${concatMapStringsSep "\n" (p: ''printf '%s\n' ${escapeShellArg p} >> "$protect"'') protected}
      sort -u "$protect" -o "$protect"

      ${optionalString cfg.onActivation.snapshotBaseline ''
        if [ ! -f "$baseline_file" ]; then
          echo "termux.packages: writing first-run baseline of installed packages"
          list_installed | sort -u > "$baseline_file"
        fi
        if [ -f "$baseline_file" ]; then
          sort -u "$baseline_file" "$protect" -o "$protect"
        fi
      ''}

      if [ -f "$state_file" ]; then
        sort -u "$state_file" -o "$prev"
      else
        : > "$prev"
      fi

      # Previously managed leaves no longer requested.
      comm -23 "$prev" "$desired" > "$extras"
      # Never uninstall bootstrap / baseline / extra protected packages.
      comm -23 "$extras" "$protect" > "$remove"

      ${optionalString (cfg.onActivation.cleanup == "check") ''
        if [ -s "$remove" ]; then
          echo "termux.packages: managed packages not in termux.packages (onActivation.cleanup = check):" >&2
          cat "$remove" >&2
          exit 1
        fi
      ''}

      ${optionalString (cfg.onActivation.cleanup == "uninstall") ''
        if [ -s "$remove" ]; then
          echo "termux.packages: uninstalling removed managed packages..."
          # shellcheck disable=SC2046
          termux_uninstall $(cat "$remove") || true
          ${optionalString cfg.onActivation.autoremove ''
            echo "termux.packages: apt autoremove (unused automatic deps)..."
            termux_autoremove || true
          ''}
        fi
        skipped=$(comm -12 "$extras" "$protect" || true)
        if [ -n "$skipped" ]; then
          echo "termux.packages: not removing protected/bootstrap packages:" >&2
          printf '%s\n' "$skipped" >&2
        fi
      ''}

      ${optionalString cfg.onActivation.update ''
        echo "termux.packages: pkg update..."
        termux_update || true
      ''}

      if [ -s "$desired" ]; then
        echo "termux.packages: installing $(tr '\n' ' ' < "$desired")"
        # shellcheck disable=SC2046
        termux_install $(cat "$desired")
        # Ensure leaves stay "manual" so autoremove does not drop them; their
        # dependencies remain "auto" as apt installed them.
        # shellcheck disable=SC2046
        mark_manual $(cat "$desired")
        ${optionalString cfg.onActivation.upgrade ''
          echo "termux.packages: upgrading listed packages..."
          # shellcheck disable=SC2046
          termux_upgrade $(cat "$desired") || true
        ''}
      fi

      cp "$desired" "$state_file"
    '';
  };
}
