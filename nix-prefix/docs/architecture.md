# Architecture & Pure dramforever Stage 1 → Stage 2 Bootstrap

Based directly on [dramforever's *Bootstrapping Nix*](https://dram.page/p/bootstrapping-nix/), with **zero `patchelf` / path-replacing hacks**.

## Directory Layout

All Nix compile-time Meson options (`store-dir`, `localstatedir`, `log-dir`, `sysconfdir`) on both `nix-store` and `nix` (CLI) match runtime environment variables:

```text
NIX_PREFIX    = /data/data/com.termux/files/nix
NIX_STORE_DIR = /data/data/com.termux/files/nix/store
NIX_STATE_DIR = /data/data/com.termux/files/nix/var/nix       # localstatedir (/var) + /nix
NIX_LOG_DIR   = /data/data/com.termux/files/nix/var/log/nix   # log-dir
NIX_CONF_DIR  = /data/data/com.termux/files/nix/etc/nix       # sysconfdir (/etc) + /nix
TMPDIR        = /data/data/com.termux/files/usr/tmp           # Android has no global /tmp
```

> **Important:** Meson appends `/nix` to `localstatedir` and `sysconfdir`, whereas `NIX_STATE_DIR` and `NIX_CONF_DIR` expect the suffixed paths (`.../var/nix` and `.../etc/nix`). `log-dir` is absolute and not suffixed.

## Pure dramforever 3-Flavor Bootstrap (Zero Path-Replacing Hacks)

Why we **do not** use `patchelf` / text path-replacement to rewrite `/nix/store` binaries into `/data/data/com.termux/files/nix/store`:
- Store path hashes in Nix depend on `builtins.storeDir`. Rewriting `/nix/store/<old-hash>-*` into `/data/data/com.termux/files/nix/store/<old-hash>-*` produces hashes that **never match** derivations evaluated for `/data/data/com.termux/files/nix/store`, and breaks embedded `.rodata` paths inside ELF binaries.
- Instead, `bootstrap.nix` follows dramforever's exact pure multi-stage bootstrap:

1. **Flavor 0 (Normal host Nix):** lives in `/nix/store`, operates on `/nix/store`.
2. **Flavor 1 (`nixStage1` — `.#nix-stage1`):** built by host Nix, lives in `/nix/store`, configured with `store-dir = /data/data/com.termux/files/nix/store`, `localstatedir = /data/data/com.termux/files/nix/var`, `log-dir = /data/data/com.termux/files/nix/var/log/nix`, and `sysconfdir = /data/data/com.termux/files/nix/etc`. Modern Nix also supports `--store 'local?root=<stage>&store=/data/data/com.termux/files/nix/store'` directly (saving the separate Stage-1 build step, as dramforever noted in his post's edit).
3. **Flavor 2 (`installer.*` — Stage 2 Pure Nix):** built *by* Stage 1 Nix with `builtins.storeDir == "/data/data/com.termux/files/nix/store"` (enforced via `assert` in [`bootstrap.nix`](../bootstrap.nix)!).
   - Every binary, shared library, script, `nix`, `home-manager`, and `stdenv` stage genuinely lives in `/data/data/com.termux/files/nix/store` with true custom-prefix hashes.
   - `closureInfo` produces `store-paths` and `registration` directly usable by `nix-store --load-db` with zero post-processing.

### Including All `stdenv` Bootstrap Stages (`allStdenvStages`)

Following dramforever's *"Extra: Packaging with stdenv"*, `bootstrap.nix` walks `targetPkgs.stdenv.__bootPackages.stdenv` recursively until `__raw == true`:

```nix
collectStdenvStages =
  curStage:
  [ curStage ]
  ++ (
    if (curStage ? __bootPackages) && !(curStage.__bootPackages.__raw or false) then
      collectStdenvStages curStage.__bootPackages.stdenv
    else
      [ ]
  );
```

Because these are genuine Stage-2 `/data/data/com.termux/files/nix/store` paths, their hashes match nixpkgs directly on Termux and avoid rebuilding the entire compiler/Bionic bootstrap chain when users build additional packages.

## Home Manager Integration for Termux

- **Termux-patched `home-manager` + wrapped `inetutils` (`hostname`):** Android/Termux lacks `/etc/hosts` or reverse DNS, causing `hostname -f` to exit non-zero and crash `home-manager` under `set -euo pipefail`. Both `home-manager` and `hostname` fall back safely to `localhost`.
- **Reusable module ([`home-manager/termux.nix`](../home-manager/termux.nix)):** Sets Termux-safe defaults (`home.homeDirectory`, disables `systemd.user.startServices`, desktop `xdg.mime`, and `manual.manpages`, provides a non-glibc stub for `i18n.glibcLocales` on Bionic, preserves prefixed `NIX_*` and `TMPDIR` session variables, and sources `termux-nix-env.sh` from managed shells). Paths are keyed off `termux.prefix` (default `/data/data/com.termux/files`).
- **Termux runit ([`home-manager/termux-services.nix`](../home-manager/termux-services.nix)):** Interfaces with [`termux-services`](https://github.com/termux/termux-services) (`SVDIR=$PREFIX/var/service`, `sv-enable` / `sv-disable`, `service-daemon`). Example: `termux.services.enable = true;` and `termux.services.services.sshd.enable = true;`. Optionally adds `termux-services` to `termux.packages`. Custom `run` scripts can be installed under `$SVDIR/<name>/run`.
- **Declarative apt ([`home-manager/termux-packages.nix`](../home-manager/termux-packages.nix)):** Like nix-darwin `homebrew.brews`: set `termux.packages = [ "git" "openssh" ];` and optional `termux.onActivation.cleanup` (`none` / `check` / `uninstall`). Activation runs Termux `pkg` (or `apt`). Cleanup categories:
  - **bootstrap** — full dpkg closure from the Termux zip ([`termux-bootstrap-packages.nix`](../home-manager/termux-bootstrap-packages.nix)); never removed. All of these show as `apt-mark showmanual` because the zip has no apt extended states.
  - **auto** — `apt-mark showauto` deps of post-bootstrap installs; optional `onActivation.autoremove` after managed uninstalls.
  - **managed** — `termux.packages` / XDG `…/termux-packages/managed`; install/uninstall follow the module (`apt-mark manual` on leaves).
  - **foreign** — user `pkg install`s; never removed (also covered by first-run `baseline` snapshot when `snapshotBaseline` is on).
  Exported alone as `homeManagerModules.termuxPackages`.
- **Termux:API and Termux:GUI:** The same module adds the `termux.api` and `termux.gui` options (on by default). It keeps `$PREFIX/bin` on the session PATH, sets `PREFIX`, and installs `termux-api-doctor`, `termux-gui-doctor`, and `termux-gui-hello`. The add-on apps and their Termux packages stay outside the Nix store. See [`termux-api-and-gui.md`](termux-api-and-gui.md).
- **`termux-home-manager-init`:** Always writes a flake-based `~/.config/home-manager/` (`home.nix` + `flake.nix` with `nixpkgs` / `home-manager` inputs) for the current Termux user and the project's single fixed `aarch64` ISA (`armv8.2-a`). No NIX_PATH / channel mode.
