nix3a guest for Windows (gVisor Everywhere)

  1. Windows 10 2004+ (amd64) or Windows 11 24H2 build 26100.3915+ (arm64).
  2. Enable the Windows Hypervisor Platform once, in an elevated PowerShell,
     then restart:
       Enable-WindowsOptionalFeature -Online -FeatureName HypervisorPlatform -All
     Without it, pass -Systrap to start.ps1 (trusted guests only).
  3. .\install.ps1   imports guest.tar and compresses gvx's layer cache.
  4. .\start.ps1     opens a shell in the guest.

The guest runs as an unprivileged process: no WSL, no VM image, no driver.
Writes persist in the "guest-root" volume (%LOCALAPPDATA%\gvx\volumes).

Compression: guest.tar carries zstd layers, and install.ps1 compresses the
imported layers with NTFS (WOF/LZX). gVisor has no Btrfs driver, so the Btrfs
images used on the other targets are not mounted here.

rungvx.exe is not Authenticode-signed; install.ps1 runs Unblock-File on it.
