# Native Bionic X11 apps with Termux:X11

This example installs small graphical X11 clients with Home Manager. The clients
are built for Android Bionic using `nix-prefix`'s aarch64 platform helper; they
run directly in Termux and connect to the Termux:X11 server.

## Install and activate

1. Install the Termux:X11 Android app and its matching Termux package. The
   [upstream instructions](https://github.com/termux/termux-x11) require Android
   7+, the Android app, and the companion Termux package from the nightly
   channel:

   ```sh
   pkg install x11-repo
   pkg install termux-x11-nightly
   ```

   Install the `termux-x11` Android app from the matching upstream nightly
   release. The upstream also documents a shared UID APK variant that can avoid
   Android reducing Termux's CPU time while the X11 app is foregrounded; it
   requires the GitHub-signed Termux app.
2. In Termux, install this configuration's inputs and activate Home Manager:

   ```sh
   cd ~/nix-prefix/examples/termux-x11
   # Replace YOUR_TERMUX_USERNAME in home.nix with: id -un
   nix flake lock
   home-manager switch --flake .#termux
   ```

   The `nix-prefix` input uses `path:../..`, so keep the example in its current
   location inside a checkout. It follows the nixpkgs input locked by the root
   project flake.

3. Start the X server from a Termux shell:

   ```sh
   termux-x11 :1 -xstartup 'xterm'
   ```

   This starts the server and an xterm client. In that xterm, run `xclock`,
   `xeyes`, or `feh /path/to/image.png`. The display number is `:1`; use the
   same value in `DISPLAY` when launching clients from another shell.

## Android GPU boundary

Termux:X11 provides the X server and Android window surface. This example
checks ordinary X11 window rendering; it does not promise that Nix-built apps
use the phone's GPU. Hardware acceleration depends on the client graphics API,
the Android vendor driver, and the graphics libraries visible to that process.

The first integration step should be to compare `glxinfo -B` and `eglinfo` from
Termux against the Nix environment, then check whether the Nix client reports
the device renderer. Only add targeted library or Mesa configuration after that
comparison: globally adding `$PREFIX/lib` to `LD_LIBRARY_PATH` can override
libraries from the Nix closure and break unrelated applications. Keep the
initial X11 client path independent of 3D acceleration; add Vulkan/OpenGL
examples once the driver-loading route is confirmed on a real device.
