{ pkgs, mkGuest }:
let
  guest = mkGuest pkgs {
    earlySetup = pkgs.writeShellScript "test-early-setup" ''
      set -eu
      printf 'early\n' >> "$SIX_GUEST_RUNTIME/order"
    '';
    registerStore = pkgs.writeShellScript "test-store-registration" ''
      set -eu
      test "$(cat "$SIX_GUEST_RUNTIME/order")" = early
      if [ -e "$SIX_GUEST_RUNTIME/fail-once" ]; then
        rm "$SIX_GUEST_RUNTIME/fail-once"
        exit 1
      fi
      printf 'registered\n' >> "$SIX_GUEST_RUNTIME/order"
    '';
    extraServices =
      { mkLongrun, register, ... }:
      [
        (mkLongrun "worker" {
          after = [ register ];
          run = pkgs.writeShellScript "test-worker" ''
            set -eu
            test "$(tail -n1 "$SIX_GUEST_RUNTIME/order")" = registered
            touch "$SIX_GUEST_RUNTIME/worker-started"
            exec sleep 600
          '';
        })
      ];
  };
in
{
  check = pkgs.runCommand "six-guest-service-check" { nativeBuildInputs = [ pkgs.s6-rc ]; } ''
    db() { s6-rc-db -c ${guest.database} "$@"; }
    db check
    test "$(db type guest-runtime)" = oneshot
    test "$(db type nix-register)" = oneshot
    test "$(db type worker)" = longrun
    db dependencies nix-register | grep -Fx guest-runtime
    db dependencies worker | grep -Fx nix-register
    touch "$out"
  '';

  # s6 creates setgid event directories, which Nix's build sandbox may
  # reject. Run the lifecycle test as a normal user outside that sandbox.
  smoke = pkgs.writeShellApplication {
    name = "six-guest-smoke-test";
    runtimeInputs = [
      guest.supervisor
    ]
    ++ (with pkgs; [
      coreutils
      gnugrep
    ]);
    text = ''
      SIX_GUEST_RUNTIME=$(mktemp -d)
      export SIX_GUEST_RUNTIME
      cleanup() {
        ret=$?
        if [ "$ret" -ne 0 ]; then cat "$SIX_GUEST_RUNTIME/services.log" || true; fi
        six-guest stop && rm -rf -- "$SIX_GUEST_RUNTIME"
      }
      trap cleanup EXIT

      touch "$SIX_GUEST_RUNTIME/fail-once"
      if six-guest start; then
        printf '%s\n' 'Expected a one-time registration failure' >&2
        exit 1
      fi
      for _cycle in 1 2; do
        six-guest start
        six-guest start
        test "$(cat "$SIX_GUEST_RUNTIME/order")" = "$(printf 'early\nregistered')"
        for ((i=0; i<100; i++)); do
          if [ -e "$SIX_GUEST_RUNTIME/worker-started" ]; then break; fi
          sleep 0.1
        done
        test -e "$SIX_GUEST_RUNTIME/worker-started"
        six-guest status > "$SIX_GUEST_RUNTIME/status"
        for service in guest-runtime nix-register worker; do
          grep -Fx "$service" "$SIX_GUEST_RUNTIME/status"
        done
        six-guest stop
        if six-guest status; then exit 1; fi
        rm "$SIX_GUEST_RUNTIME"/{order,worker-started}
      done
    '';
  };
}
