# Sandbox unit test for termux.services activation (stub sv-enable/sv-disable).
# Covers: custom run scripts, sv-enable, cleanup disable vs none, ensureStarted,
# foreign (never-managed) services left alone, ensurePackage → termux.packages,
# and SVDIR/LOGDIR session variables.

{
  pkgs,
  home-managerSrc,
}:

let
  inherit (pkgs) lib;
  prefixPlaceholder = "/__TERMUX_PREFIX__";

  mkHm =
    {
      services,
      cleanup ? "none",
      ensurePackage ? false,
    }:
    import "${home-managerSrc}/modules" {
      inherit pkgs;
      configuration = {
        imports = [ ../home-manager/termux-services.nix ];
        home.username = "u0_a100";
        home.homeDirectory = "/data/data/com.termux/files/home";
        home.stateVersion = "25.11";
        home.enableNixpkgsReleaseCheck = false;
        news.display = "silent";
        termux.prefix = prefixPlaceholder;
        termux.services.ensurePackage = ensurePackage;
        termux.services.enable = true;
        termux.services.services = services;
        termux.services.onActivation.cleanup = cleanup;
      };
    };

  mkActivation = args: (mkHm args).config.home.activation.termuxServices.data;

  # ensurePackage=true must pull termux-services into termux.packages.
  hmEnsurePkg = mkHm {
    services = {
      sshd.enable = true;
    };
    ensurePackage = true;
  };
  ensurePkgOk =
    assert lib.elem "termux-services" hmEnsurePkg.config.termux.packages;
    assert hmEnsurePkg.config.home.sessionVariables.SVDIR == "${prefixPlaceholder}/usr/var/service";
    assert hmEnsurePkg.config.home.sessionVariables.LOGDIR == "${prefixPlaceholder}/usr/var/log";
    true;

  actEnable = pkgs.writeText "act-sv-enable.sh" (mkActivation {
    services = {
      sshd.enable = true;
      hello = {
        enable = true;
        run = ''
          #!/bin/sh
          exec sleep infinity
        '';
      };
    };
  });

  actCleanupDisable = pkgs.writeText "act-sv-cleanup-disable.sh" (mkActivation {
    services = {
      hello.enable = true;
    };
    cleanup = "disable";
  });

  actCleanupNone = pkgs.writeText "act-sv-cleanup-none.sh" (mkActivation {
    services = {
      hello.enable = true;
    };
    cleanup = "none";
  });

  actEnsureStartedFalse = pkgs.writeText "act-sv-ensure-started-false.sh" (mkActivation {
    services = {
      crond = {
        enable = true;
        ensureStarted = false;
      };
    };
  });
in
assert ensurePkgOk;
pkgs.runCommand "termux-services-unit"
  {
    nativeBuildInputs = [
      pkgs.coreutils
      pkgs.bash
      pkgs.gnused
      pkgs.gnugrep
    ];
  }
  ''
    set -eu
    fake=$(mktemp -d)
    export HOME="$fake/home"
    export XDG_STATE_HOME="$fake/state"
    termux_root="$fake/data/data/com.termux/files"
    termux_usr="$termux_root/usr"
    mkdir -p \
      "$HOME" \
      "$termux_usr/bin" \
      "$termux_usr/var/service/sshd" \
      "$termux_usr/var/service/crond" \
      "$termux_usr/var/service/foreign" \
      "$fake/log"

    # Pretend openssh / cron already shipped run scripts.
    for svc in sshd crond; do
      cat > "$termux_usr/var/service/$svc/run" <<EOF
    #!${pkgs.runtimeShell}
    exec sleep infinity
    EOF
      chmod +x "$termux_usr/var/service/$svc/run"
      touch "$termux_usr/var/service/$svc/down"
    done

    # Hand-enabled foreign service (never in managed state): must stay up.
    cat > "$termux_usr/var/service/foreign/run" <<EOF
    #!${pkgs.runtimeShell}
    exec sleep infinity
    EOF
    chmod +x "$termux_usr/var/service/foreign/run"
    # no down file → running

    shebang='#!${pkgs.runtimeShell}'
    cat > "$termux_usr/bin/sv-enable" <<EOF
    $shebang
    set -eu
    echo "SV_ENABLE \$1" >> "$fake/log/actions"
    rm -f "$termux_usr/var/service/\$1/down"
    EOF
    cat > "$termux_usr/bin/sv-disable" <<EOF
    $shebang
    set -eu
    echo "SV_DISABLE \$1" >> "$fake/log/actions"
    mkdir -p "$termux_usr/var/service/\$1"
    touch "$termux_usr/var/service/\$1/down"
    EOF
    cat > "$termux_usr/bin/sv" <<EOF
    $shebang
    set -eu
    echo "SV \$*" >> "$fake/log/actions"
    EOF
    cat > "$termux_usr/bin/service-daemon" <<EOF
    $shebang
    set -eu
    echo "DAEMON \$*" >> "$fake/log/actions"
    EOF
    chmod +x "$termux_usr/bin/"*
    : > "$fake/log/actions"

    rewrite() {
      sed "s|${prefixPlaceholder}|$termux_root|g" "$1" > "$fake/$(basename "$1")"
      echo "$fake/$(basename "$1")"
    }
    act_enable=$(rewrite ${actEnable})
    act_cleanup_disable=$(rewrite ${actCleanupDisable})
    act_cleanup_none=$(rewrite ${actCleanupNone})
    act_ensure_false=$(rewrite ${actEnsureStartedFalse})

    echo "== 1) enable sshd + custom hello; start service-daemon =="
    bash "$act_enable"
    test ! -e "$termux_usr/var/service/sshd/down"
    test -x "$termux_usr/var/service/hello/run"
    grep -q 'exec sleep infinity' "$termux_usr/var/service/hello/run"
    grep -q 'SV_ENABLE sshd' "$fake/log/actions"
    grep -q 'SV_ENABLE hello' "$fake/log/actions"
    grep -q 'DAEMON start' "$fake/log/actions"
    grep -qxF sshd "$XDG_STATE_HOME/termux-services/enabled"
    grep -qxF hello "$XDG_STATE_HOME/termux-services/enabled"
    # Foreign never managed → not in state, still no down file.
    if grep -qxF foreign "$XDG_STATE_HOME/termux-services/enabled"; then
      echo "foreign must not appear in managed enabled state" >&2
      exit 1
    fi
    test ! -e "$termux_usr/var/service/foreign/down"

    echo "== 2) cleanup=disable: drop sshd, keep hello, leave foreign =="
    : > "$fake/log/actions"
    bash "$act_cleanup_disable"
    grep -q 'SV_DISABLE sshd' "$fake/log/actions"
    test -e "$termux_usr/var/service/sshd/down"
    test ! -e "$termux_usr/var/service/hello/down"
    grep -qxF hello "$XDG_STATE_HOME/termux-services/enabled"
    if grep -qxF sshd "$XDG_STATE_HOME/termux-services/enabled"; then
      echo "sshd should no longer be managed-enabled" >&2
      exit 1
    fi
    if grep -q 'SV_DISABLE foreign' "$fake/log/actions"; then
      echo "must not sv-disable foreign (never managed)" >&2
      exit 1
    fi
    test ! -e "$termux_usr/var/service/foreign/down"

    echo "== 3) cleanup=none: removed managed service stays enabled =="
    # Re-enable sshd in state as if previous activation managed it.
    printf '%s\n' hello sshd | sort > "$XDG_STATE_HOME/termux-services/enabled"
    rm -f "$termux_usr/var/service/sshd/down"
    : > "$fake/log/actions"
    bash "$act_cleanup_none"
    if grep -q 'SV_DISABLE' "$fake/log/actions"; then
      echo "cleanup=none must not sv-disable anything" >&2
      exit 1
    fi
    test ! -e "$termux_usr/var/service/sshd/down"
    # State rewritten to desired only (hello).
    grep -qxF hello "$XDG_STATE_HOME/termux-services/enabled"
    if grep -qxF sshd "$XDG_STATE_HOME/termux-services/enabled"; then
      echo "state should drop sshd even when cleanup=none" >&2
      exit 1
    fi

    echo "== 4) ensureStarted=false: clear down without sv-enable =="
    : > "$fake/log/actions"
    bash "$act_ensure_false"
    test ! -e "$termux_usr/var/service/crond/down"
    if grep -q 'SV_ENABLE crond' "$fake/log/actions"; then
      echo "ensureStarted=false must not call sv-enable" >&2
      exit 1
    fi
    grep -qxF crond "$XDG_STATE_HOME/termux-services/enabled"

    echo "TERMUX_SERVICES_UNIT_OK"
    mkdir -p "$out"
    echo TERMUX_SERVICES_UNIT_OK > "$out/result"
  ''
