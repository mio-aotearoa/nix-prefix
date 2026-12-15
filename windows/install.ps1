# Imports the guest into gvx's image cache and compresses the cache.
#   .\install.ps1 [-NoCompress]
# Needs no administrator rights. Windows 10 2004+ (amd64) or Windows 11 24H2
# build 26100.3915+ (arm64), with the Windows Hypervisor Platform enabled for
# the default backend (see README.txt).
param(
  [switch]$NoCompress
)
$ErrorActionPreference = 'Stop'

$rungvx = Join-Path $PSScriptRoot 'rungvx.exe'
$archive = Join-Path $PSScriptRoot 'guest.tar'
$arch = (Get-Content (Join-Path $PSScriptRoot 'ARCH')).Trim()

Unblock-File $rungvx
& $rungvx load -arch $arch -i $archive
if ($LASTEXITCODE -ne 0) { throw "rungvx load failed ($LASTEXITCODE)" }

if (-not $NoCompress) {
  # gvx compiles each image layer into an immutable EROFS file, which is
  # stored uncompressed. Windows compresses such read-mostly files
  # transparently (WOF/LZX); the guest reads them as before. The persistent
  # root volume is a sparse ext4 file and is left alone. Undo with:
  #   compact /u /s:"$env:LOCALAPPDATA\gvx\cache\layers" /i /exe
  $layers = Join-Path $env:LOCALAPPDATA 'gvx\cache\layers'
  if (Test-Path $layers) {
    & compact.exe /c /exe:lzx /s:$layers /i /q | Out-Null
    if ($LASTEXITCODE -ne 0) { Write-Warning "compact.exe returned $LASTEXITCODE; the cache stays uncompressed." }
  }
}
Write-Host 'Installed. Start the guest with .\start.ps1'
