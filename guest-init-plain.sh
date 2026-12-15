#!/usr/bin/bash
# PID 1 of the plain guest (no sixos) on hosts that boot a kernel
# (/sbin/init -> usr/bin/init): mount the API filesystems, then keep a login
# shell on the console as the configured guest user. Bash reaps orphaned
# children as PID 1.
export PATH=/usr/local/sbin:/usr/local/bin:/usr/bin
# shellcheck disable=SC1091
[ -r /etc/nix3a/user ] && . /etc/nix3a/user
NIX3A_USER=${NIX3A_USER:-root}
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
  sync
  # Sysrq 'o' powers a UML or VM guest off; a failed write just returns to the loop.
  echo o >/proc/sysrq-trigger
}
trap power_off TERM USR2
trap 'sync; echo b >/proc/sysrq-trigger' INT

while :; do
  started=$SECONDS
  # A fresh session each time, so exiting the shell logs in again. The shell
  # runs in the background and init waits for it: bash only runs a trap
  # (TERM, power off) between commands, never while a foreground one runs.
  # Login as root first so /etc/profile can run first-start setup, then
  # (when the guest user is not root) drop via su from the profile.
  setsid -w -c /usr/bin/bash -l <&0 &
  shell=$!
  while kill -0 "$shell" 2>/dev/null; do
    wait "$shell" || true
  done
  # No console, no tty to take: do not spin.
  [ $((SECONDS - started)) -ge 2 ] || sleep 1
done
