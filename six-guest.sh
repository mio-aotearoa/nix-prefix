# Included in the six-guest wrapper (bash, with errexit and pipefail).
run=${SIX_GUEST_RUNTIME:-/run/six-guest}
case $run in
  /*) ;;
  *) printf '%s\n' 'SIX_GUEST_RUNTIME must be an absolute path' >&2; exit 2 ;;
esac
session=$run/session
scan=$session/scan
live=$session/live
log=$run/services.log

scan_alive() {
  s6-svscanctl -a "$scan" 2>/dev/null
}

case ${1:-} in
  start|stop|status) ;;
  *) printf '%s\n' 'usage: six-guest {start|stop|status}' >&2; exit 2 ;;
esac

(umask 077; mkdir -p "$run")
# Serialize logins and manual restarts. Don't inherit the lock in s6.
exec 9>"$run/lock"
flock -w 30 9

case $1 in
  start)
    if ! scan_alive; then
      rm -rf -- "$session"
      mkdir -p "$scan"
      setsid -f s6-svscan -d 3 "$scan" 3>"$session/ready" 9>&- </dev/null >>"$log" 2>&1
      for ((i=0; i<100; i++)); do
        if [[ -s $session/ready ]] && scan_alive; then break; fi
        sleep 0.1
      done
      if ! scan_alive; then
        printf 's6-svscan did not start; see %s\n' "$log" >&2
        exit 1
      fi
    fi
    if [[ ! -d $live ]]; then
      # s6-rc-init copies the service directory modes. Nix store directories
      # are read-only, but s6 needs to create its control files in each copy.
      rm -rf -- "$session/compiled"
      cp -a "$SIX_GUEST_DATABASE" "$session/compiled"
      chmod -R u+w "$session/compiled"
      if ! s6-rc-init -t 10000 -c "$session/compiled" -l "$live" "$scan" >>"$log" 2>&1; then
        s6-svscanctl -t "$scan" || true
        printf 's6-rc-init failed; see %s\n' "$log" >&2
        exit 1
      fi
    fi
    if ! s6-rc -l "$live" -up change default >>"$log" 2>&1; then
      printf 'Starting guest services failed; see %s\n' "$log" >&2
      exit 1
    fi
    ;;
  stop)
    if scan_alive; then
      if [[ -d $live ]]; then
        s6-rc -l "$live" -da change >>"$log" 2>&1
      fi
      s6-svscanctl -t "$scan"
      for ((i=0; i<100; i++)); do
        if ! scan_alive; then exit 0; fi
        sleep 0.1
      done
      printf 's6-svscan did not stop; see %s\n' "$log" >&2
      exit 1
    fi
    ;;
  status)
    printf 'Service log: %s\n' "$log"
    if ! scan_alive || [[ ! -d $live ]]; then
      printf '%s\n' 'Guest services are not running.'
      exit 1
    fi
    s6-rc -l "$live" -a list
    ;;
esac
