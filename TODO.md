# TODO

Work that is not done yet. Items are grouped by area; nothing here is
verified on a device unless it says so. See the README for scope.

## One app on Android: Termux + API + GUI + X11

Own-app APK ids: `nix3a.gvx` (gvx guest), `n.n3a` (rootless; short for path
patching), `nix3a.prefix` (rebuild-the-world).

- [x] Stock Termux rootless installer (`nix-rootless-termux-installer`): short
      prefix `/data/data/com.termux/files/n`, `~/.bashrc` activate hook, HM tips
      for `termuxPackages` / `termuxServices`; CI build + rolling release
      `nightly-rootless-termux`.
- [x] Declarative Termux apt + runit for Termux-hosted platforms (unit + VM
      tests). On-device after `. …/n/activate`.
- [ ] Wire nix-rootless into a first-class session type inside `nix-rootless-apk`
      (installers are packaged as `nix-rootless-*-installer`; today install then
      activate from a normal Termux session).
- [ ] Confirm nix-rootless activate under `/data/data/n.n3a/files/n` on device.
- [ ] Confirm stock Termux installer + HM apt/services on a real device.


The gvx Termux fork (`nix3a.gvx` / `nix-gvx-apk`) has Termux:API, Termux:GUI
and Termux:X11 built into the same APK as library modules
(`patches/termux-plugins`), with no plugin apps and no extra `sharedUserId`.
The guest reaches them through `GuestBridge` (app) and
`guest-bridge/guest-bridge.c` (guest).

Status: the APK builds in the Nix sandbox, including the native X server
(`libXlorie.so`), `libgui.so` and `libhbuffers.so`. The guest-side helper was
tested against a fake host (`am` with the real `termux-api` client, and the X11
relay). None of the Android side has run on a device.

- [ ] Run on a device: `termux-battery-status`, `termux-toast`, a Termux:GUI
      client, and `termux-x11` with an X client (the guest has no X clients
      yet; add a small one such as `xterm` or `xeyes` to the Android guest).
- [ ] Check that the X server started with `app_process` from the app finds its
      broadcast receiver (`LorieApp$Receiver`) and surface; this was ported
      from Termux's own flow, where the server is started by another app.
- [ ] Stop the X server when the app's last session ends.
- [ ] Termux:GUI hardware buffers need fd passing, which the TCP relay cannot
      do (see limits).
- [ ] A Java unit test for `GuestBridge`'s `am` parsing (allow-list, extras).
- [x] CI: build `nix-gvx-apk` on push / workflow_dispatch (guest-bridge is a flake check).

Known limits:

- Termux:GUI buffer sharing needs fd passing, which the TCP relay cannot do.
- Notification actions and job-scheduler scripts run on the host, where there
  is no Termux prefix, not in the guest.
- Nothing has run on a device.

## Verification gaps (from earlier work)

- [ ] Boot the Switch 2 launcher on the Btrfs segments (the kernel build and
      an LKL read of the image pass; the Switch itself has not run it).

- [ ] Run the APK, the Windows bundle, the NX2Linux NRO and both iOS apps on
      real devices.
- [ ] Compile the LinuxRunner and Kernarium patches with Xcode.
- [ ] Boot Kernarium's UML kernel on the Btrfs image and run `guest-init.sh`.
- [ ] Test `compact /exe:lzx` on the gvx layer cache on Windows.
- [ ] Add Btrfs import to gvx (Go) so Windows can use the same compressed
      image instead of zstd layers.
- [ ] Persist Kernarium's writable layer across launches.
- [ ] Boot both init scripts on a real kernel (Kernarium, a VM). `test-init`
      runs them as PID 1 in a container with a pty console; that has no sysrq
      and cannot mount sysfs, devtmpfs or tmpfs, so the mounts and the real
      power-off are not exercised.
- [ ] One iOS binary with both backends (`nix3a-ios` bundles both sources and
      the guest, but they are still two Xcode projects; needs Xcode).
- [ ] Run LinuxRunner's tar import on `guest.tar` (the folder layout); the
      patch only knows the Btrfs image.
- [ ] Folder layout (`rootfs-dir`) for Switch 2 or gvx would need launcher
      support for a root directory; today they take an image or an OCI archive.

## Repository

- [x] CI: `.github/workflows/ci.yml` runs `nixfmt`, `nix flake check path:.`
      (services, guest-bridge, plain-guest, every `*-source`) and `test-init`
      on `ubuntu-latest` (x86_64) and `ubuntu-24.04-arm` (aarch64), with the
      nix3a Cachix cache. Heavier x86 builds and `nix-gvx-apk` follow on push /
      workflow_dispatch. Checkout uses `actions/checkout@v6` (repo is SHA-1;
      do not set `GIT_DEFAULT_HASH=sha256`).
