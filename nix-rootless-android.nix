{
  pkgs,
  # Upstream self-extracting aarch64 installer from the nix-rootless flake.
  upstreamInstaller,
}:
# Thin Android wrappers around nix-rootless's self-extracting installer.
# Upstream defaults to $HOME/.nix-rootless, which is too long under Termux
# (…/files/home/.nix-rootless = 46; <prefix>/s/<id> must fit in 43 chars).
# Each wrapper bakes a short NIX_ROOTLESS_HOME and ships as one script.
let
  mkInstaller =
    {
      pname,
      home,
      label,
      # Directory that must exist before install (app/Termux files root).
      requireDir,
      # Extra shell lines after a successful upstream install (before exit).
      postInstall ? "",
    }:
    let
      header = pkgs.writeText "${pname}-header" ''
        #!/bin/sh
        set -eu
        # nix3a Android rootless: ${label}
        # Store is path-patched under $NIX_ROOTLESS_HOME/s/…
        export NIX_ROOTLESS_HOME='${home}'
        case "$#:$*" in
          0:|1:--upgrade) ;;
          *)
            echo "Usage: sh $0 [--upgrade]" >&2
            echo "Installs nix-rootless for ${label} at ${home}" >&2
            exit 1
            ;;
        esac
        if [ ! -d '${requireDir}' ]; then
          echo "Missing ${requireDir}." >&2
          echo "Run this inside ${label} on the device." >&2
          exit 1
        fi
        # <prefix>/s/<id> must be ≤ 43 chars (/nix/store/ + 32-char hash).
        links="$NIX_ROOTLESS_HOME/s"
        if [ "''${#links}" -gt 42 ]; then
          echo "NIX_ROOTLESS_HOME is too long for path patching: $NIX_ROOTLESS_HOME" >&2
          exit 1
        fi
        work=$(mktemp -d "''${TMPDIR:-/tmp}/nix3a-rootless.XXXXXXXX")
        cleanup() { rm -rf "$work"; }
        trap cleanup EXIT
        trap 'exit 129' HUP
        trap 'exit 130' INT
        trap 'exit 143' TERM
        # Embedded upstream installer starts immediately after this header.
        tail -n +@payload-line@ "$0" > "$work/nix-rootless-install.sh"
        chmod +x "$work/nix-rootless-install.sh"
        echo "Installing nix-rootless for ${label} → $NIX_ROOTLESS_HOME"
        sh "$work/nix-rootless-install.sh" "$@"
        activate="$NIX_ROOTLESS_HOME/activate"
        echo "Then: . $activate"
        # Idempotent shell hook so new Termux/app sessions get nix on PATH.
        if [ -n "''${HOME:-}" ] && [ -d "$HOME" ] && [ -w "$HOME" ]; then
          rc="$HOME/.bashrc"
          if [ ! -f "$rc" ] || ! grep -Fq "$activate" "$rc" 2>/dev/null; then
            printf '\n# nix3a nix-rootless (%s)\n. %s\n' "$NIX_ROOTLESS_HOME" "$activate" >> "$rc"
            echo "Appended activate to $rc"
          fi
        fi
        ${postInstall}
        exit 0
      '';
    in
    pkgs.runCommand pname { } ''
      payload_line=$(($(wc -l < ${header}) + 1))
      substitute ${header} "$out" --subst-var-by payload-line "$payload_line"
      cat ${upstreamInstaller} >> "$out"
      chmod +x "$out"
    '';

  termuxPostInstall = ''
    echo "Termux apt + runit (on-device Home Manager, after activate):"
    echo "  imports = ["
    echo "    nix3a.homeManagerModules.termuxPackages"
    echo "    nix3a.homeManagerModules.termuxServices"
    echo "  ];"
    echo "  termux.packages = [ \"git\" \"openssh\" ];"
    echo "  termux.services.enable = true;"
    echo "  termux.services.services.sshd.enable = true;"
  '';
in
{
  inherit mkInstaller;

  termux = mkInstaller {
    pname = "nix-rootless-termux-install.sh";
    home = "/data/data/com.termux/files/n";
    label = "stock Termux (com.termux)";
    requireDir = "/data/data/com.termux/files";
    postInstall = termuxPostInstall;
  };

  app = mkInstaller {
    pname = "nix-rootless-app-install.sh";
    home = "/data/data/n.n3a/files/n";
    label = "nix-rootless app (n.n3a)";
    requireDir = "/data/data/n.n3a/files";
  };
}
