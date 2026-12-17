#!/usr/bin/bash
# PID 1 of the guest on hosts that boot a kernel (/sbin/init -> usr/bin/init):
# mount the API filesystems, start the s6 service graph, then keep a login
# shell on the console as the configured guest user. Bash reaps orphaned
# children as PID 1.
export PATH=/usr/local/sbin:/usr/local/bin:/usr/bin
# shellcheck disable=SC1091
[ -r /etc/nix3a/user ] && . /etc/nix3a/user
NIX3A_USER=${NIX3A_USER:-root}
NIX3A_UID=${NIX3A_UID:-0}
NIX3A_GID=${NIX3A_GID:-0}
NIX3A_HOME=${NIX3A_HOME:-/root}
export HOME=/root LANG=en_US.UTF-8 USER=root LOGNAME=root

mounted() { mountpoint -q "$1"; }
mounted /proc || mount -t proc proc /proc
mounted /sys || mount -t sysfs sysfs /sys
mounted /dev || mount -t devtmpfs devtmpfs /dev
mkdir -p /dev/pts /dev/shm
mounted /dev/pts || mount -t devpts devpts /dev/pts
mounted /dev/shm || mount -t tmpfs -o mode=1777 tmpfs /dev/shm
mounted /run || mount -t tmpfs -o mode=0755 tmpfs /run
mounted /tmp || mount -t tmpfs -o mode=1777 tmpfs /tmp

power_off() {
  six-guest stop || true
  sync
  # Sysrq 'o' powers a UML or VM guest off; a failed write just returns to the loop.
  echo o >/proc/sysrq-trigger
}
trap power_off TERM USR2
trap 'six-guest stop || true; sync; echo b >/proc/sysrq-trigger' INT

# The services' own failures must not stop the console from coming up.
six-guest start || echo "init: guest services failed to start; see /run/six-guest/services.log" >&2

login=(/usr/bin/bash -l)
if [ "$NIX3A_USER" != root ]; then
  login=(setpriv --reuid "$NIX3A_UID" --regid "$NIX3A_GID" --init-groups --reset-env "${login[@]}")
fi
cd "$NIX3A_HOME" || cd /

while :; do
  started=$SECONDS
  # A fresh session each time, so exiting the shell logs in again. The shell
  # runs in the background and init waits for it: bash only runs a trap
  # (TERM, power off) between commands, never while a foreground one runs.
  setsid -w -c "${login[@]}" <&0 &
  shell=$!
  while kill -0 "$shell" 2>/dev/null; do
    wait "$shell" || true
  done
  # No console, no tty to take: do not spin.
  [ $((SECONDS - started)) -ge 2 ] || sleep 1
done
