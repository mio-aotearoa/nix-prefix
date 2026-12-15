# Starts the guest shell. Root-filesystem writes persist in the "guest-root"
# volume under %LOCALAPPDATA%\gvx\volumes.
#   .\start.ps1 [-Systrap] [-Ephemeral] [command...]
# -Systrap   run without the Windows Hypervisor Platform (trusted guests only)
# -Ephemeral discard all writes when the shell exits
param(
  [switch]$Systrap,
  [switch]$Ephemeral,
  [Parameter(ValueFromRemainingArguments = $true)]
  [string[]]$Command
)
$ErrorActionPreference = 'Stop'

$rungvx = Join-Path $PSScriptRoot 'rungvx.exe'
if (-not $Command) { $Command = @('/usr/bin/bash', '-l') }

$runArgs = @('run', '-t', '-i', '--rm', '-h', 'nix3a')
if (-not $Ephemeral) { $runArgs += @('-rootfs-volume', 'guest-root') }
if ($Systrap) { $runArgs += @('--backend=systrap', '-allow-unconfined-systrap') }

& $rungvx @runArgs 'nix3a/guest:latest' @Command
exit $LASTEXITCODE
