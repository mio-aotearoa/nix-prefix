{
  pkgs,
  linuxrunner,
  kernarium,
  btrfsImage,
  tar,
}:
# One bundle for iOS with every backend and the guest in each form the
# backends take. iOS apps need Xcode, so this holds what you open there; the
# apps are not built here and the two backends stay two apps.
#   guest.btrfs        Kernarium boots it; LinuxRunner imports it from Files
#   guest.tar          the folder layout, for LinuxRunner's tar import
#   LinuxRunner/       patched source (iSH.xcodeproj): no kernel, interpreter only
#   Kernarium/         patched source (Kernarium/Kernarium.xcodeproj): UML kernel
pkgs.runCommand "nix3a-ios" { } ''
  mkdir -p $out
  ln -s ${btrfsImage} $out/guest.btrfs
  ln -s ${tar} $out/guest.tar
  ln -s ${linuxrunner} $out/LinuxRunner
  ln -s ${kernarium} $out/Kernarium
  cat > $out/README.txt <<'EOF2'
  nix3a for iOS: both backends and the guest.

  Backends (build each in Xcode and sideload it):
    LinuxRunner/iSH.xcodeproj
    Kernarium/Kernarium/Kernarium.xcodeproj  (see Kernarium/README.md; needs its kernel build)

  Guest (copy with `cp -L`; these are links into the Nix store):
    guest.btrfs  Kernarium: choose it as the root image. LinuxRunner: import it
                 from Files ("Btrfs image").
    guest.tar    LinuxRunner: import as a root folder archive.
  EOF2
''
