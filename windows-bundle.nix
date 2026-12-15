{
  pkgs,
  rungvx,
  guestArchive,
  arch, # "amd64" | "arm64": the guest and the Windows host share it
}:
# A self-contained Windows folder (and zip): rungvx.exe, the guest as an OCI
# archive with zstd layers, and PowerShell scripts to import and start it.
# gvx runs the guest on the host CPU through WHPX (or systrap), so the guest
# architecture must equal the Windows architecture.
pkgs.runCommand "nix3a-windows-${arch}"
  {
    nativeBuildInputs = [ pkgs.zip ];
  }
  ''
    name=nix3a-windows-${arch}
    mkdir -p "$out/$name"
    cp ${rungvx}/bin/rungvx.exe "$out/$name/"
    cp ${guestArchive} "$out/$name/guest.tar"
    cp ${./windows/install.ps1} "$out/$name/install.ps1"
    cp ${./windows/start.ps1} "$out/$name/start.ps1"
    cp ${./windows/README.txt} "$out/$name/README.txt"
    echo ${arch} > "$out/$name/ARCH"
    (cd "$out" && zip -qr -9 "$name.zip" "$name")
  ''
