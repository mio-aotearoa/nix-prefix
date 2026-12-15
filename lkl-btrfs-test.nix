{
  pkgs,
  lkl,
  image,
}:
# Reads the guest's Btrfs image (zstd:3, crc32c) with LKL's own Btrfs driver, on
# the build machine: fs2tar mounts it and writes the tree to a tar. The Switch 2
# kernel is built from the same LKL sources, with Btrfs on, so this shows that
# a Linux 6.18 Btrfs can read our image. (It is not the Switch 2 kernel itself.)
pkgs.stdenv.mkDerivation {
  pname = "lkl-btrfs-image-test";
  version = "1";
  src = lkl;
  dontConfigure = true;
  enableParallelBuilding = true;
  hardeningDisable = [ "all" ];

  nativeBuildInputs = with pkgs; [
    bc
    bison
    flex
    perl
    python3
    openssl
    elfutils
    rsync
    libarchive
    gnutar
  ];
  buildInputs = [ pkgs.libarchive ];

  postPatch = ''
    patchShebangs scripts tools/lkl arch/lkl/scripts
    # fs2tar starts the kernel with 10 MiB, too little to read compressed
    # extents (decompression needs memory and the read spins). The Switch 2
    # launcher starts its kernel with 128 to 256 MiB.
    sed -i 's/mem=10M/mem=128M/' tools/lkl/fs2tar.c
    grep -q mem=128M tools/lkl/fs2tar.c
  '';

  buildPhase = ''
    runHook preBuild
    # The build finds optional libraries by asking the compiler for its include
    # path, which lists C_INCLUDE_PATH but not the wrapper's -isystem flags.
    export C_INCLUDE_PATH=${pkgs.libarchive.dev}/include
    export LIBRARY_PATH=${pkgs.libarchive.lib}/lib
    make -C tools/lkl -j"$NIX_BUILD_CORES" "$PWD/tools/lkl/fs2tar"
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    cp --sparse=always ${image} disk.img
    chmod u+w disk.img
    tools/lkl/fs2tar -t btrfs disk.img root.tar
    tar -tf root.tar > listing
    for path in usr/bin/bash etc/passwd; do
      grep -Eqx "(\./|/)?$path" listing || { echo "missing $path in the image"; exit 1; }
    done
    mkdir -p $out
    wc -l listing | tee $out/summary
    cp listing $out/listing
    runHook postInstall
  '';
}
