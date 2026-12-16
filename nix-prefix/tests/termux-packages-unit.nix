# Sandbox unit test for termux.packages activation: fake Termux prefix with
# stub pkg/apt/dpkg-query/apt-mark. Seeds the bootstrap package set so cleanup
# can be checked against protected vs managed vs foreign installs.
#
# Real apt/pkg needs termux/termux-docker (see termux-packages-docker.sh).

{
  pkgs,
  home-managerSrc,
}:

let
  inherit (pkgs) lib;
  bootstrap = import ../home-manager/termux-bootstrap-packages.nix;

  # Placeholder swapped for the real fake prefix at test runtime.
  prefixPlaceholder = "/__TERMUX_PREFIX__";

  mkActivation =
    {
      packages,
      cleanup ? "none",
      autoremove ? false,
      snapshotBaseline ? true,
    }:
    let
      hm = import "${home-managerSrc}/modules" {
        inherit pkgs;
        configuration = {
          imports = [ ../home-manager/termux-packages.nix ];
          home.username = "u0_a100";
          home.homeDirectory = "/data/data/com.termux/files/home";
          home.stateVersion = "25.11";
          home.enableNixpkgsReleaseCheck = false;
          termux.prefix = prefixPlaceholder;
          termux.packages = packages;
          termux.onActivation = {
            inherit
              cleanup
              autoremove
              snapshotBaseline
              ;
          };
        };
      };
    in
    hm.config.home.activation.termuxPackages.data;

  actInstall = pkgs.writeText "act-install.sh" (mkActivation {
    packages = [
      "git"
      "openssh"
    ];
    cleanup = "none";
  });

  actCleanup = pkgs.writeText "act-cleanup.sh" (mkActivation {
    packages = [ "git" ];
    cleanup = "uninstall";
    autoremove = true;
  });

  actProtect = pkgs.writeText "act-protect.sh" (mkActivation {
    # Pretend we used to manage bash (bootstrap) + cowsay; now only cowsay gone.
    packages = [ ];
    cleanup = "uninstall";
  });

  actCheck = pkgs.writeText "act-check.sh" (mkActivation {
    packages = [ "git" ];
    cleanup = "check";
  });

  bootstrapList = pkgs.writeText "bootstrap.txt" (lib.concatStringsSep "\n" bootstrap + "\n");
in
pkgs.runCommand "termux-packages-unit"
  {
    nativeBuildInputs = [
      pkgs.coreutils
      pkgs.bash
      pkgs.gnused
    ];
  }
  ''
    set -eu
    fake=$(mktemp -d)
    export HOME="$fake/home"
    export XDG_STATE_HOME="$fake/state"
    termux_root="$fake/data/data/com.termux/files"
    termux_usr="$termux_root/usr"
    mkdir -p "$HOME" "$termux_usr/bin" "$termux_usr/tmp" "$fake/log"

    rewrite() {
      sed "s|${prefixPlaceholder}|$termux_root|g" "$1" > "$fake/$(basename "$1")"
      chmod +x "$fake/$(basename "$1")"
      echo "$fake/$(basename "$1")"
    }
    act_install=$(rewrite ${actInstall})
    act_cleanup=$(rewrite ${actCleanup})
    act_protect=$(rewrite ${actProtect})
    act_check=$(rewrite ${actCheck})

    installed="$fake/installed"
    log="$fake/log/actions"
    : > "$installed"
    : > "$log"
    cat ${bootstrapList} >> "$installed"
    # Foreign manual package (user installed before the module).
    echo vim >> "$installed"
    sort -u "$installed" -o "$installed"

    # Stub Termux tools (sandbox has no /usr/bin/env).
    shebang='#!${pkgs.runtimeShell}'
    cat > "$termux_usr/bin/pkg" <<EOF
    $shebang
    set -eu
    cmd=\$1; shift || true
    case "\$cmd" in
      install)
        while [ \$# -gt 0 ]; do
          case "\$1" in -y) shift; continue ;; esac
          echo "INSTALL \$1" >> "\$TERMUX_FAKE_LOG"
          grep -qxF "\$1" "\$TERMUX_FAKE_INSTALLED" || echo "\$1" >> "\$TERMUX_FAKE_INSTALLED"
          shift
        done
        sort -u "\$TERMUX_FAKE_INSTALLED" -o "\$TERMUX_FAKE_INSTALLED"
        ;;
      uninstall|remove)
        while [ \$# -gt 0 ]; do
          case "\$1" in -y) shift; continue ;; esac
          echo "UNINSTALL \$1" >> "\$TERMUX_FAKE_LOG"
          grep -vxF "\$1" "\$TERMUX_FAKE_INSTALLED" > "\$TERMUX_FAKE_INSTALLED.tmp" || true
          mv "\$TERMUX_FAKE_INSTALLED.tmp" "\$TERMUX_FAKE_INSTALLED"
          shift
        done
        ;;
      update) echo UPDATE >> "\$TERMUX_FAKE_LOG" ;;
      upgrade) echo UPGRADE "\$@" >> "\$TERMUX_FAKE_LOG" ;;
      autoremove) echo AUTOREMOVE >> "\$TERMUX_FAKE_LOG" ;;
      *) echo "pkg: unknown \$cmd" >&2; exit 1 ;;
    esac
    EOF
    cp "$termux_usr/bin/pkg" "$termux_usr/bin/apt"
    cat > "$termux_usr/bin/dpkg-query" <<EOF
    $shebang
    set -eu
    cat "\$TERMUX_FAKE_INSTALLED"
    EOF
    cat > "$termux_usr/bin/apt-mark" <<EOF
    $shebang
    set -eu
    echo "MARK \$*" >> "\$TERMUX_FAKE_LOG"
    EOF
    cat > "$termux_usr/bin/dpkg" <<EOF
    $shebang
    set -eu
    if [ "\''${1:-}" = "--get-selections" ]; then
      while read -r p; do printf '%s\tinstall\n' "\$p"; done < "\$TERMUX_FAKE_INSTALLED"
    fi
    EOF
    chmod +x "$termux_usr/bin/"*

    export TERMUX_FAKE_INSTALLED="$installed"
    export TERMUX_FAKE_LOG="$log"
    export PATH="$termux_usr/bin:$PATH"
    export PREFIX="$termux_usr"

    echo "== 1) install managed packages + baseline =="
    bash "$act_install"
    grep -qxF git "$installed"
    grep -qxF openssh "$installed"
    grep -qxF vim "$installed"
    grep -qxF bash "$installed"
    test -f "$XDG_STATE_HOME/termux-packages/baseline"
    grep -qxF vim "$XDG_STATE_HOME/termux-packages/baseline"
    grep -qxF bash "$XDG_STATE_HOME/termux-packages/baseline"
    grep -qxF git "$XDG_STATE_HOME/termux-packages/managed"
    grep -qxF openssh "$XDG_STATE_HOME/termux-packages/managed"
    grep -q 'INSTALL git' "$log"
    grep -q 'MARK manual' "$log"

    echo "== 2) cleanup uninstall: drop openssh, keep git, autoremove =="
    : > "$log"
    # Simulate previous managed state already written by step 1.
    bash "$act_cleanup"
    grep -qxF git "$installed"
    if grep -qxF openssh "$installed"; then
      echo "openssh should have been uninstalled" >&2
      exit 1
    fi
    grep -qxF vim "$installed"
    grep -qxF bash "$installed"
    grep -q 'UNINSTALL openssh' "$log"
    grep -q AUTOREMOVE "$log"
    if grep -q 'UNINSTALL vim' "$log"; then
      echo "must not uninstall foreign vim" >&2
      exit 1
    fi
    if grep -q 'UNINSTALL bash' "$log"; then
      echo "must not uninstall bootstrap bash" >&2
      exit 1
    fi

    echo "== 3) managed bash in prev state is protected by bootstrap list =="
    printf '%s\n' bash cowsay | sort > "$XDG_STATE_HOME/termux-packages/managed"
    echo cowsay >> "$installed"
    sort -u "$installed" -o "$installed"
    : > "$log"
    bash "$act_protect"
    grep -qxF bash "$installed"
    if grep -qxF cowsay "$installed"; then
      echo "cowsay should have been uninstalled" >&2
      exit 1
    fi
    grep -q 'UNINSTALL cowsay' "$log"
    if grep -q 'UNINSTALL bash' "$log"; then
      echo "must not uninstall bootstrap bash even if it was in managed state" >&2
      exit 1
    fi

    echo "== 4) cleanup=check exits when managed extras remain =="
    printf '%s\n' git openssh | sort > "$XDG_STATE_HOME/termux-packages/managed"
    echo openssh >> "$installed"
    sort -u "$installed" -o "$installed"
    : > "$log"
    if bash "$act_check"; then
      echo "cleanup=check should have failed with openssh still managed" >&2
      exit 1
    fi
    grep -qxF openssh "$installed"
    if grep -q 'UNINSTALL openssh' "$log"; then
      echo "cleanup=check must not uninstall" >&2
      exit 1
    fi

    echo "TERMUX_PACKAGES_UNIT_OK"
    mkdir -p "$out"
    cp "$log" "$out/last-log.txt"
    echo TERMUX_PACKAGES_UNIT_OK > "$out/result"
  ''
