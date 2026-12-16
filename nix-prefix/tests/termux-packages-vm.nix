# QEMU/KVM VM test for termux.packages: real Home Manager activation as
# unprivileged Termux user u0_a100 under /data/data/com.termux/files, with
# stub pkg/apt seeded from the bootstrap package list.
#
#   nix build .#checks.x86_64-linux.termux-packages-vm -L
#
# Live Termux apt (Bionic) still needs termux/termux-docker; this VM covers the
# activation path, baseline/managed state, and cleanup rules without Docker.

{
  pkgs,
  home-managerSrc ? pkgs.home-manager.src,
}:

let
  inherit (pkgs) lib;
  bootstrap = import ../home-manager/termux-bootstrap-packages.nix;
  bootstrapText = lib.concatStringsSep "\n" bootstrap + "\n";

  mkHm =
    {
      packages,
      cleanup ? "none",
      autoremove ? false,
    }:
    (import "${home-managerSrc}/modules" {
      inherit pkgs;
      configuration = {
        imports = [ ../home-manager/termux-packages.nix ];
        home.username = "u0_a100";
        home.homeDirectory = "/data/data/com.termux/files/home";
        home.stateVersion = "25.11";
        home.enableNixpkgsReleaseCheck = false;
        news.display = "silent";
        # Avoid pulling Termux API/GUI helpers; this test is apt-only.
        termux.packages = packages;
        termux.onActivation = {
          inherit cleanup autoremove;
          snapshotBaseline = true;
        };
      };
    }).activationPackage;

  hmInstall = mkHm {
    packages = [
      "git"
      "openssh"
    ];
    cleanup = "none";
  };
  hmCleanup = mkHm {
    packages = [ "git" ];
    cleanup = "uninstall";
    autoremove = true;
  };
  hmEmpty = mkHm {
    packages = [ ];
    cleanup = "uninstall";
  };
in
pkgs.testers.runNixOSTest {
  name = "termux-packages-vm";

  nodes.machine =
    { pkgs, ... }:
    {
      virtualisation = {
        memorySize = 2048;
        diskSize = 4096;
        cores = 2;
        writableStore = true;
        additionalPaths = [
          hmInstall
          hmCleanup
          hmEmpty
        ];
      };
      nix = {
        enable = true;
        settings = {
          experimental-features = [
            "nix-command"
            "flakes"
          ];
          trusted-users = [
            "root"
            "u0_a100"
          ];
        };
      };
      environment.systemPackages = [
        pkgs.coreutils
        pkgs.gnugrep
        pkgs.gnused
        pkgs.bash
        pkgs.nix
      ];
      users.groups.u0_a100.gid = 10100;
      users.users.u0_a100 = {
        isNormalUser = true;
        uid = 10100;
        group = "u0_a100";
        home = "/data/data/com.termux/files/home";
        createHome = false;
      };
    };

  testScript = ''
    import shlex

    machine.start()
    machine.wait_for_unit("multi-user.target")
    machine.wait_for_unit("nix-daemon.socket")

    machine.succeed("""
      set -euo pipefail
      TERMUX=/data/data/com.termux/files
      mkdir -p "$TERMUX/home" "$TERMUX/usr/bin" "$TERMUX/usr/tmp" /var/lib/termux-fake
      cat > /var/lib/termux-fake/bootstrap.txt << 'EOF'
    ${bootstrapText}EOF
      cat /var/lib/termux-fake/bootstrap.txt > /var/lib/termux-fake/installed
      echo vim >> /var/lib/termux-fake/installed
      sort -u /var/lib/termux-fake/installed -o /var/lib/termux-fake/installed
      : > /var/lib/termux-fake/log

      shebang='#!${pkgs.runtimeShell}'
      cat > "$TERMUX/usr/bin/pkg" <<EOF
    $shebang
    set -eu
    cmd=\$1; shift || true
    case "\$cmd" in
      install)
        while [ \$# -gt 0 ]; do
          case "\$1" in -y) shift; continue ;; esac
          echo "INSTALL \$1" >> /var/lib/termux-fake/log
          grep -qxF "\$1" /var/lib/termux-fake/installed || echo "\$1" >> /var/lib/termux-fake/installed
          shift
        done
        sort -u /var/lib/termux-fake/installed -o /var/lib/termux-fake/installed
        ;;
      uninstall|remove)
        while [ \$# -gt 0 ]; do
          case "\$1" in -y) shift; continue ;; esac
          echo "UNINSTALL \$1" >> /var/lib/termux-fake/log
          grep -vxF "\$1" /var/lib/termux-fake/installed > /var/lib/termux-fake/installed.tmp || true
          mv /var/lib/termux-fake/installed.tmp /var/lib/termux-fake/installed
          shift
        done
        ;;
      update) echo UPDATE >> /var/lib/termux-fake/log ;;
      upgrade) echo UPGRADE "\$@" >> /var/lib/termux-fake/log ;;
      autoremove) echo AUTOREMOVE >> /var/lib/termux-fake/log ;;
      *) echo "pkg: unknown \$cmd" >&2; exit 1 ;;
    esac
    EOF
      cp "$TERMUX/usr/bin/pkg" "$TERMUX/usr/bin/apt"
      cat > "$TERMUX/usr/bin/dpkg-query" <<EOF
    $shebang
    set -eu
    cat /var/lib/termux-fake/installed
    EOF
      cat > "$TERMUX/usr/bin/apt-mark" <<EOF
    $shebang
    set -eu
    echo "MARK \$*" >> /var/lib/termux-fake/log
    EOF
      chmod +x "$TERMUX/usr/bin/"*
      chown -R 10100:10100 "$TERMUX"
      # Fake db readable/writable by Termux user (log + installed list).
      chown -R 10100:10100 /var/lib/termux-fake
    """)

    def run_as_termux(script: str) -> str:
        cmd = (
            "su -s ${pkgs.bash}/bin/bash u0_a100 -c "
            + shlex.quote(
                "export HOME=/data/data/com.termux/files/home "
                "USER=u0_a100 "
                "PREFIX=/data/data/com.termux/files/usr "
                "TMPDIR=/data/data/com.termux/files/usr/tmp "
                "NIX_REMOTE=unix:///nix/var/nix/daemon-socket/socket "
                "NIX_STORE_DIR=/nix/store "
                "PATH=${pkgs.nix}/bin:/data/data/com.termux/files/usr/bin:${pkgs.coreutils}/bin:${pkgs.gnugrep}/bin:${pkgs.gnused}/bin:${pkgs.findutils}/bin:${pkgs.bash}/bin; "
                "set -euo pipefail; "
                + script
            )
        )
        return machine.succeed(cmd)

    out = run_as_termux("""
      mkdir -p "$HOME/.local/state/home-manager/gcroots"
      echo "== HM activate: install git + openssh =="
      VERBOSE=1 ${hmInstall}/activate
      grep -qxF git /var/lib/termux-fake/installed
      grep -qxF openssh /var/lib/termux-fake/installed
      grep -qxF vim /var/lib/termux-fake/installed
      grep -qxF bash /var/lib/termux-fake/installed
      test -f "$HOME/.local/state/termux-packages/baseline"
      grep -qxF vim "$HOME/.local/state/termux-packages/baseline"
      grep -qxF git "$HOME/.local/state/termux-packages/managed"
      grep -qxF openssh "$HOME/.local/state/termux-packages/managed"
      grep -q 'INSTALL git' /var/lib/termux-fake/log
      grep -q 'MARK manual' /var/lib/termux-fake/log

      echo "== HM activate: cleanup uninstall openssh + autoremove =="
      : > /var/lib/termux-fake/log
      VERBOSE=1 ${hmCleanup}/activate
      grep -qxF git /var/lib/termux-fake/installed
      if grep -qxF openssh /var/lib/termux-fake/installed; then
        echo "openssh still installed" >&2
        exit 1
      fi
      grep -qxF vim /var/lib/termux-fake/installed
      grep -qxF bash /var/lib/termux-fake/installed
      grep -q 'UNINSTALL openssh' /var/lib/termux-fake/log
      grep -q AUTOREMOVE /var/lib/termux-fake/log
      if grep -q 'UNINSTALL vim' /var/lib/termux-fake/log; then
        echo "foreign vim removed" >&2
        exit 1
      fi
      if grep -q 'UNINSTALL bash' /var/lib/termux-fake/log; then
        echo "bootstrap bash removed" >&2
        exit 1
      fi

      echo "== HM activate: do not uninstall bootstrap bash from stale managed state =="
      printf '%s\\n' bash cowsay | sort > "$HOME/.local/state/termux-packages/managed"
      echo cowsay >> /var/lib/termux-fake/installed
      sort -u /var/lib/termux-fake/installed -o /var/lib/termux-fake/installed
      : > /var/lib/termux-fake/log
      VERBOSE=1 ${hmEmpty}/activate
      grep -qxF bash /var/lib/termux-fake/installed
      if grep -qxF cowsay /var/lib/termux-fake/installed; then
        echo "cowsay still installed" >&2
        exit 1
      fi
      grep -q 'UNINSTALL cowsay' /var/lib/termux-fake/log
      if grep -q 'UNINSTALL bash' /var/lib/termux-fake/log; then
        echo "bootstrap bash removed via managed state" >&2
        exit 1
      fi

      echo "TERMUX_PACKAGES_VM_OK"
    """)
    print(out)
    assert "TERMUX_PACKAGES_VM_OK" in out, out
  '';
}
