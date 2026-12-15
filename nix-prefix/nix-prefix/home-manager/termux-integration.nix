# Termux:API and Termux:GUI integration for prefixed Nix on Termux.
#
# Both add-ons are Android apps plus command-line parts in the Termux prefix
# (`/data/data/com.termux/files/usr`), not in the Nix store. These helpers do
# not rebuild them. They make the prefixed Nix environment call them correctly:
#
#   - `termux-api-shims`: one Nix shim per Termux:API command. Put this bin
#     directory on a wrapper PATH when a Nix-built program needs the commands
#     (for example `makeWrapper --suffix PATH : ${shims}/bin`). The shim runs
#     the real command from `$PREFIX/bin` and prints the install steps when it
#     is missing.
#   - `termux-am` shim: the same idea for `termux-am`, which the Termux:GUI
#     Python and Bash bindings call to reach the plugin.
#   - `termux-api-doctor`, `termux-gui-doctor`: check the Android app, the
#     command package and PATH, and run a short device test.
#   - `termux-gui-hello`: a small window that shows the Termux:GUI path works.

{
  lib,
  termuxPrefix ? "/data/data/com.termux/files",
}:

let
  termuxUsrPrefix = "${termuxPrefix}/usr";

  # Commands installed by the Termux `termux-api` package
  # (termux/termux-api-package, scripts/*.in).
  apiCommands = [
    "termux-api-start"
    "termux-api-stop"
    "termux-audio-info"
    "termux-battery-status"
    "termux-brightness"
    "termux-call-log"
    "termux-camera-info"
    "termux-camera-photo"
    "termux-clipboard-get"
    "termux-clipboard-set"
    "termux-contact-list"
    "termux-dialog"
    "termux-download"
    "termux-fingerprint"
    "termux-infrared-frequencies"
    "termux-infrared-transmit"
    "termux-job-scheduler"
    "termux-keystore"
    "termux-location"
    "termux-media-player"
    "termux-media-scan"
    "termux-microphone-record"
    "termux-nfc"
    "termux-notification"
    "termux-notification-channel"
    "termux-notification-list"
    "termux-notification-remove"
    "termux-saf-create"
    "termux-saf-dirs"
    "termux-saf-ls"
    "termux-saf-managedir"
    "termux-saf-mkdir"
    "termux-saf-read"
    "termux-saf-rm"
    "termux-saf-stat"
    "termux-saf-write"
    "termux-sensor"
    "termux-share"
    "termux-sms-inbox"
    "termux-sms-list"
    "termux-sms-send"
    "termux-speech-to-text"
    "termux-storage-get"
    "termux-telephony-call"
    "termux-telephony-cellinfo"
    "termux-telephony-deviceinfo"
    "termux-toast"
    "termux-torch"
    "termux-tts-engines"
    "termux-tts-speak"
    "termux-usb"
    "termux-vibrate"
    "termux-volume"
    "termux-wallpaper"
    "termux-wifi-connectioninfo"
    "termux-wifi-enable"
    "termux-wifi-scaninfo"
  ];

  mkShim =
    pkgs:
    {
      name,
      hint,
    }:
    pkgs.writeShellScriptBin name ''
      set -eu

      name=${lib.escapeShellArg name}
      prefix="''${PREFIX:-${termuxUsrPrefix}}"
      fallback=${lib.escapeShellArg termuxUsrPrefix}

      for candidate in "$prefix/bin/$name" "$fallback/bin/$name"; do
        if [ -x "$candidate" ]; then
          exec "$candidate" "$@"
        fi
      done

      echo "$name: command not found under $prefix/bin." >&2
      ${hint}
      exit 127
    '';

  apiHint = ''
    echo "Install the Termux:API command package:" >&2
    echo "  pkg install termux-api" >&2
    echo "Also install the Termux:API app from the same source (F-Droid or GitHub)" >&2
    echo "as your Termux app, so the signing keys match." >&2
  '';

  guiHint = ''
    echo "termux-am belongs to the Termux bootstrap." >&2
    echo "Open a new Termux session, or run: pkg upgrade" >&2
  '';

in
{
  inherit
    termuxPrefix
    termuxUsrPrefix
    apiCommands
    ;

  # Use the shims inside Nix-built wrappers, for example:
  #   wrapProgram $out/bin/my-tool --suffix PATH : ${apiTools.shims}/bin
  mkTermuxApiTools = pkgs: {
    shims = pkgs.buildEnv {
      name = "termux-api-shims";
      paths = map (
        name:
        mkShim pkgs {
          inherit name;
          hint = apiHint;
        }
      ) apiCommands;
    };

    doctor = pkgs.writeShellScriptBin "termux-api-doctor" ''
      set -u

      usr_prefix="''${PREFIX:-${termuxUsrPrefix}}"
      offline=0

      for arg in "$@"; do
        case "$arg" in
          --offline) offline=1 ;;
          -h|--help)
            cat <<'USAGE'
      Usage: termux-api-doctor [--offline]

      Check that Termux:API works from the prefixed Nix environment.
        --offline  skip the call to the Android app
      USAGE
            exit 0
            ;;
          *)
            echo "termux-api-doctor: unknown option: $arg" >&2
            exit 2
            ;;
        esac
      done

      status=0
      ok() { printf 'ok    %s\n' "$*"; }
      warn() { printf 'warn  %s\n' "$*"; }
      bad() { printf 'FAIL  %s\n' "$*"; status=1; }

      echo "Termux:API check"
      echo "  prefix: $usr_prefix"
      echo ""

      if [ ! -d "$usr_prefix/bin" ]; then
        bad "$usr_prefix/bin is missing; run this check inside Termux"
        exit 1
      fi

      if [ -x "$usr_prefix/bin/termux-battery-status" ]; then
        ok "termux-api command package is installed"
      else
        bad "termux-api command package is not installed"
        echo "      run: pkg install termux-api"
      fi

      if [ -x "$usr_prefix/libexec/termux-api" ]; then
        ok "Termux:API client helper is installed"
      else
        warn "$usr_prefix/libexec/termux-api is missing"
      fi

      if command -v am >/dev/null 2>&1 || [ -x /system/bin/am ]; then
        ok "Android activity manager (am) is available"
      else
        bad "am not found; run: pkg install termux-tools"
      fi

      echo ""
      if [ "$offline" -eq 1 ]; then
        echo "Offline mode: skipped the call to the Android app."
      elif [ "$status" -ne 0 ]; then
        echo "App test skipped until the checks above pass."
      else
        echo "Calling the Termux:API app (up to 20 seconds)..."
        rc=0
        if command -v timeout >/dev/null 2>&1; then
          reply=$(timeout 20 termux-battery-status 2>&1) || rc=$?
        else
          reply=$(termux-battery-status 2>&1) || rc=$?
        fi
        if [ "$rc" -eq 0 ]; then
          case "$reply" in
            *percentage*)
              ok "the app answered: $(printf '%s' "$reply" | tr -d '\n' | cut -c1-100)"
              ;;
            *)
              bad "the app sent an unexpected answer: $(printf '%s' "$reply" | cut -c1-100)"
              ;;
          esac
        else
          bad "the app did not answer (exit code $rc)"
          printf '%s\n' "$reply" | head -n 3 | sed 's/^/      /'
          echo "      Install the Termux:API app from the same source as Termux,"
          echo "      then allow the permissions it asks for."
        fi
      fi

      echo ""
      if [ "$status" -eq 0 ]; then
        echo "Termux:API is ready."
      else
        echo "Termux:API is not ready. Fix the FAIL lines above."
      fi
      exit "$status"
    '';
  };

  # `python` is optional. Give the interpreter that has the `termuxgui`
  # module. When it is null, the doctor looks for python3 on PATH, which is
  # the Termux `python` package after `pip install termuxgui`.
  mkTermuxGuiTools =
    pkgs:
    {
      python ? null,
    }:
    let
      pythonExe = if python == null then "" else (python.interpreter or "${python}/bin/python3");

      probe = pkgs.writeText "termux-gui-probe.py" ''
        import sys

        try:
            from termuxgui import Connection
        except ModuleNotFoundError:
            sys.exit("termuxgui module not found")

        with Connection():
            print("Termux:GUI connection ok")
      '';

      hello = pkgs.writeText "termux-gui-hello.py" ''
        import time

        import termuxgui as tg

        with tg.Connection() as c:
            activity = tg.Activity(c)
            tg.TextView(activity, "Hello from Nix")
            time.sleep(5)
      '';
    in
    {
      inherit hello;

      # `termux-am` shim for wrapper PATHs of Nix-built programs.
      shims = pkgs.buildEnv {
        name = "termux-gui-shims";
        paths = [
          (mkShim pkgs {
            name = "termux-am";
            hint = guiHint;
          })
        ];
      };

      doctor = pkgs.writeShellScriptBin "termux-gui-doctor" ''
        set -u

        usr_prefix="''${PREFIX:-${termuxUsrPrefix}}"
        py_exe=${lib.escapeShellArg pythonExe}
        run_test=0

        for arg in "$@"; do
          case "$arg" in
            --test) run_test=1 ;;
            -h|--help)
              cat <<'USAGE'
        Usage: termux-gui-doctor [--test]

        Check that Termux:GUI works from the prefixed Nix environment.
          --test  open and close a connection to the Termux:GUI app
        USAGE
              exit 0
              ;;
            *)
              echo "termux-gui-doctor: unknown option: $arg" >&2
              exit 2
              ;;
          esac
        done

        status=0
        ok() { printf 'ok    %s\n' "$*"; }
        warn() { printf 'warn  %s\n' "$*"; }
        bad() { printf 'FAIL  %s\n' "$*"; status=1; }

        echo "Termux:GUI check"
        echo "  prefix: $usr_prefix"
        echo ""

        if [ ! -d "$usr_prefix/bin" ]; then
          bad "$usr_prefix/bin is missing; run this check inside Termux"
          exit 1
        fi

        if command -v termux-am >/dev/null 2>&1 || [ -x /system/bin/am ]; then
          ok "termux-am is available"
        else
          bad "termux-am is missing"
          echo "      it belongs to the Termux bootstrap; run: pkg upgrade"
        fi

        if [ -z "$py_exe" ]; then
          for candidate in python3 python; do
            if command -v "$candidate" >/dev/null 2>&1; then
              py_exe=$(command -v "$candidate")
              break
            fi
          done
        fi

        if [ -z "$py_exe" ]; then
          bad "no python3 found; run: pkg install python"
        elif "$py_exe" -c 'import termuxgui' >/dev/null 2>&1; then
          ok "termuxgui python module is installed ($py_exe)"
        else
          bad "termuxgui python module is not installed"
          echo "      run: pkg install python && pip install termuxgui"
        fi

        if command -v tgui-bash >/dev/null 2>&1; then
          ok "tgui-bash is installed"
        else
          warn "tgui-bash is not installed (optional: pkg install termux-gui-bash)"
        fi

        echo ""
        if [ "$run_test" -eq 0 ]; then
          echo "Connection test skipped. Run with --test to open a connection."
        elif [ "$status" -ne 0 ]; then
          echo "Connection test skipped until the checks above pass."
        else
          echo "Connecting to the Termux:GUI app (up to 20 seconds)..."
          rc=0
          if command -v timeout >/dev/null 2>&1; then
            reply=$(timeout 20 "$py_exe" ${probe} 2>&1) || rc=$?
          else
            reply=$("$py_exe" ${probe} 2>&1) || rc=$?
          fi
          if [ "$rc" -eq 0 ]; then
            ok "$reply"
          else
            bad "the connection failed (exit code $rc)"
            printf '%s\n' "$reply" | head -n 3 | sed 's/^/      /'
            echo "      Install the Termux:GUI app from the same source as Termux."
          fi
        fi

        echo ""
        if [ "$status" -eq 0 ]; then
          echo "Termux:GUI is ready."
        else
          echo "Termux:GUI is not ready. Fix the FAIL lines above."
        fi
        exit "$status"
      '';

      helloBin = pkgs.writeShellScriptBin "termux-gui-hello" ''
        set -eu

        py_exe=${lib.escapeShellArg pythonExe}

        if [ -z "$py_exe" ]; then
          for candidate in python3 python; do
            if command -v "$candidate" >/dev/null 2>&1; then
              py_exe=$(command -v "$candidate")
              break
            fi
          done
        fi
        if [ -z "$py_exe" ]; then
          echo "termux-gui-hello: python3 not found; run: pkg install python" >&2
          exit 1
        fi
        if ! "$py_exe" -c 'import termuxgui' >/dev/null 2>&1; then
          echo "termux-gui-hello: the termuxgui module is missing." >&2
          echo "  run: pkg install python && pip install termuxgui" >&2
          exit 1
        fi

        exec "$py_exe" ${hello}
      '';
    };
}
