# Termux:API and Termux:GUI integration

The prefixed Nix store holds its own programs. The Termux add-ons hold their
programs in the Termux prefix `/data/data/com.termux/files/usr`. The two sides
meet over normal processes, Android `am` broadcasts, and local sockets. Nix does
not and cannot rebuild the add-ons, because the Android app is not a Nix
package and it must keep the Termux signing key.

## What the module does

`home-manager/termux.nix` also manages Termux apt packages via `termux.packages`
(see [`architecture.md`](architecture.md)), like nix-darwin's `homebrew.brews`.

`home-manager/termux.nix` adds the `termux.api` and `termux.gui` options. Both
are true by default.

When on, the module:

- keeps `${TERMUX_PREFIX}/usr/bin` on the session PATH, so `termux-am`,
  `termux-battery-status`, and the other commands are found inside managed
  shells and inside programs that inherit that PATH;
- sets `PREFIX=/data/data/com.termux/files/usr` for shells that start without
  the Termux login environment;
- installs `termux-api-doctor` and `termux-gui-doctor`;
- installs `termux-gui-hello`, one small window for a quick check.

The module does not install the Android apps and does not run `pkg install`.

## Termux:API

Needs:

1. The Termux:API app, from the same source as Termux.
2. The `termux-api` Termux package: `pkg install termux-api`.

The package puts shell scripts in `$PREFIX/bin`. Each script runs
`$PREFIX/libexec/termux-api`, which sends an `am broadcast` to the app and
passes the result back over a local socket. The app holds the Android
permissions.

`termux-api-doctor` checks the package, the helper, `am`, and then calls
`termux-battery-status` with a 20 second limit. Use `--offline` to skip the
call.

### Shims for Nix wrappers

A Nix-built program often has a narrow PATH. `config.termux.api.shims` is a
package with one shim per Termux:API command. Each shim runs
`$PREFIX/bin/<command>` and prints the install steps when the command is
missing. Add the directory to the wrapper PATH:

```nix
wrapProgram $out/bin/my-tool --suffix PATH : ${config.termux.api.shims}/bin
```

The full list of command names is in
[`home-manager/termux-integration.nix`](../home-manager/termux-integration.nix).

## Termux:GUI

Needs:

1. The Termux:GUI app, from the same source as Termux.
2. A binding. The Python binding is the usual one:

   ```sh
   pkg install python
   pip install termuxgui
   ```

   The bash binding is `pkg install termux-gui-bash`.

The binding opens two local sockets and sends their names to the app with
`termux-am broadcast`. The app connects back. The Python binding needs
`termux-am` on PATH, so a Nix-wrapped Python program needs either the Termux
`bin` directory or the shim package `config.termux.gui.shims`.

`termux-gui-doctor` checks `termux-am`, the `termuxgui` module, and `tgui-bash`.
It checks the connection only with `--test`, because that call opens the app.

Set `termux.gui.pythonPackage` when the `termuxgui` module lives in a specific
interpreter, for example a Python from the Nix store. Leave it empty to use
`python3` from PATH.

### Python example

```python
import time
import termuxgui as tg

with tg.Connection() as c:
    activity = tg.Activity(c)
    tg.TextView(activity, "Hello from Nix")
    time.sleep(5)
```

`termux-gui-hello` runs this same program.

## Limits

- The add-on apps hold the Android permissions. The Nix side cannot grant them.
  The first protected call opens a permission prompt.
- Mixed app sources fail. Install Termux, Termux:API, and Termux:GUI from one
  source.
- A connection can fail while the app is not visible. Android delays or drops
  calls that need a visible activity.
- Termux:API does not work through `proot` without a bridge to the Termux app.
  The prefixed Nix store does not use `proot`.

See the runnable configuration in
[`examples/termux-api-gui`](../examples/termux-api-gui/README.md).
