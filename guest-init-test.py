"""Run a guest's /usr/bin/init as PID 1 of a bubblewrap container, with a pty
as its console, and check what a booted guest must do:

- a login shell comes up on the console, with a controlling tty;
- SIGTERM to init runs its power-off handler at once, while the shell is
  still running (the handler's write to /proc/sysrq-trigger is refused here:
  a container has no sysrq, so the refusal is how we see it ran);
- init starts a new login shell when the old one exits.

usage: guest-init-test.py ROOT_DIR BWRAP
"""

import os
import select
import subprocess
import sys
import time

root, bwrap = sys.argv[1], sys.argv[2]
master, slave = os.openpty()


def read(seconds, until=None):
    out, end = b"", time.time() + seconds
    while time.time() < end:
        ready, _, _ = select.select([master], [], [], 0.2)
        if ready:
            try:
                data = os.read(master, 4096)
            except OSError:
                break
            out += data
            if until and until.encode() in out:
                break
    return out.decode(errors="replace")


try:
    proc = subprocess.Popen(
        [
            bwrap,
            "--bind",
            root,
            "/",
            "--proc",
            "/proc",
            "--dev",
            "/dev",
            "--tmpfs",
            "/run",
            "--tmpfs",
            "/tmp",
            "--unshare-user",
            "--uid",
            "0",
            "--gid",
            "0",
            "--unshare-pid",
            "--unshare-ipc",
            "--unshare-uts",
            "--die-with-parent",
            "--setenv",
            "TERM",
            "dumb",
            "--",
            "/usr/bin/init",
        ],
        stdin=slave,
        stdout=slave,
        stderr=slave,
        start_new_session=True,
    )
except OSError as e:
    os.close(slave)
    sys.exit(f"bwrap failed to start: {e}")
os.close(slave)

# If userns are blocked, bwrap exits at once with nothing on the pty.
time.sleep(0.5)
if proc.poll() is not None:
    leftover = read(1)
    sys.exit(
        f"bwrap exited {proc.returncode} before a login shell appeared"
        + (f":\n{leftover}" if leftover.strip() else "")
        + "\n(need unprivileged user namespaces; on Ubuntu 24.04 set "
        "kernel.apparmor_restrict_unprivileged_userns=0)"
    )

failures = []


def check(name, ok, output):
    print(("ok   " if ok else "FAIL ") + name)
    if not ok:
        failures.append(name)
        print("---- output ----\n" + output + "\n----------------")


def send(text):
    os.write(master, text.encode())


try:
    read(60, until="# ")
    # $((6*7)) shows only in the output, not in the echoed command line.
    send("echo TTY=$(tty) DONE$((6*7))\n")
    out = read(10, until="DONE42")
    check("login shell with a controlling tty", "TTY=/dev/" in out, out)

    # bwrap is PID 1 of its namespace; init is the shell's parent.
    send("kill -TERM $PPID 2>&1; echo sent\n")
    out = read(10, until="sysrq-trigger")
    check(
        "SIGTERM runs the power-off handler while the shell runs",
        "sysrq-trigger" in out,
        out,
    )

    send("exit\n")
    read(5, until="logout")
    time.sleep(1.5)
    send("echo SESSION$((6*7))\n")
    out = read(10, until="SESSION42")
    check(
        "a new login shell after exit",
        "SESSION42" in out and proc.poll() is None,
        out,
    )
finally:
    proc.kill()

sys.exit(1 if failures else 0)
