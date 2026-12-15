# Termux:API and Termux:GUI with prefixed Nix

This example connects a Home Manager configuration on Termux to two Android
add-ons:

- **Termux:API** gives shell commands for phone functions: battery, clipboard,
  notification, toast, camera, location, SMS, and more.
- **Termux:GUI** lets a program open native Android windows, without an X
  server.

Both add-ons are made of two parts:

1. An Android app. Install it from the same source as the Termux app (F-Droid
   or GitHub). The signing keys must match.
2. A Termux side that lives in `/data/data/com.termux/files/usr`, not in the
   Nix store.

The Home Manager module does not install either part. It makes the prefixed Nix
environment call them correctly: it keeps `$PREFIX/bin` on the session PATH, it
sets `PREFIX`, and it installs check and shim commands.

## Install the Android parts

```sh
# Termux:API command package
pkg install termux-api

# Termux:GUI needs Python and the bindings
pkg install python
pip install termuxgui

# Optional: the bash binding for Termux:GUI
pkg install termux-gui-bash
```

Then install the **Termux:API** app and the **Termux:GUI** app.

## Activate the configuration

```sh
cd ~/nix-prefix/examples/termux-api-gui
# Replace YOUR_TERMUX_USERNAME in home.nix with: id -un
nix flake lock
home-manager switch --flake .#termux
```

The `nix-prefix` input uses `path:../..`, so keep this example in a checkout.

## Check the result

```sh
termux-api-doctor            # package, app, and a battery status call
termux-gui-doctor --test     # python module, termux-am, and a connection
termux-gui-hello             # a window that stays for 5 seconds
phone-battery                # the example's own Nix-built command
```

Each check exits non-zero and prints the failing step.

## What the module adds

| Output | Purpose |
|---|---|
| `termux-api-doctor` | Checks the `termux-api` package, `am`, the helper, and the app. |
| `termux-gui-doctor` | Checks `termux-am`, the `termuxgui` module, and `tgui-bash`. |
| `termux-gui-hello` | Opens and closes one Termux:GUI window. |
| `config.termux.api.shims` | Package with one shim per Termux:API command. |
| `config.termux.gui.pythonPackage` | Optional interpreter with the `termuxgui` module. |

A Nix-built program can need the Termux:API commands but keep its own PATH. Add
the shim directory to that PATH in the wrapper:

```nix
postInstall = ''
  wrapProgram $out/bin/my-tool \
    --suffix PATH : ${config.termux.api.shims}/bin
'';
```

The shims run the real command from `$PREFIX/bin` and name the install steps
when the command is missing.

## Limits

- The Android app holds the permissions. A Nix store closure cannot ask for
  them. The first call to a protected API opens a permission prompt in the
  Termux:API app.
- Termux:API and Termux:GUI talk to the app through Android `am` broadcasts and
  local sockets. They do not listen on the network.
- The Termux app, the add-on apps, and the Termux packages must come from one
  source. Mixed sources fail the signature check.
- For X11 clients that need a display, use the
  [Termux:X11 example](../termux-x11/README.md) instead.
