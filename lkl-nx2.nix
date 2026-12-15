{
  pkgs,
  lkl,
  nx2linux,
}:
# The Linux Kernel Library that NX2Linux embeds in its NRO, built for aarch64
# with NX2Linux's patches and config fragment (tools/build-lkl.sh upstream).
# $out/src is the patched tree (NX2Linux compiles parts of tools/lkl from it),
# $out/install holds lib/lkl.o and the headers.
let
  cross = pkgs.pkgsCross.aarch64-multiplatform.stdenv.cc;
  prefix = cross.targetPrefix;
in
pkgs.stdenv.mkDerivation {
  pname = "lkl-nx2linux";
  version = "6.18-642b93a";

  src = lkl;
  dontConfigure = true;
  enableParallelBuilding = true;
  hardeningDisable = [ "all" ];

  nativeBuildInputs = with pkgs; [
    cross
    cross.bintools
    bc
    bison
    flex
    perl
    python3
    openssl
    elfutils
    rsync
    zlib
  ];

  postPatch = ''
    for p in ${nx2linux}/kernel/patches/*.patch; do
      echo "applying $(basename "$p")"
      patch -p1 < "$p"
    done
    patchShebangs scripts tools/lkl arch/lkl/scripts
  '';

  buildPhase = ''
    runHook preBuild
    out_dir=$PWD/../build-lkl
    mkdir -p "$out_dir"
    K=(ARCH=lkl CROSS_COMPILE=${prefix} O="$out_dir")

    make "''${K[@]}" defconfig
    scripts/kconfig/merge_config.sh -m -O "$out_dir" "$out_dir/.config" ${nx2linux}/kernel/nx2linux.config
    make "''${K[@]}" olddefconfig
    make "''${K[@]}" -j"$NIX_BUILD_CORES" KCFLAGS="-fPIE -mcpu=cortex-a78c+crypto"
    make "''${K[@]}" install INSTALL_PATH="$out_dir/install"

    # Fail if the fragment asked for something the kernel did not take.
    status=0
    while IFS= read -r l; do
      case "$l" in CONFIG_*=*)
        k=''${l%%=*}; v=''${l#*=}
        got=$(grep -E "^$k=|^# $k is not set" "$out_dir/.config" || true)
        if [ "$v" = n ]; then
          [[ "$got" == "# $k is not set" || -z "$got" ]] || { echo "NOT APPLIED: $l ($got)"; status=1; }
        else
          [ "$got" = "$k=$v" ] || { echo "NOT APPLIED: $l (''${got:-missing})"; status=1; }
        fi;;
      esac
    done < ${nx2linux}/kernel/nx2linux.config
    [ "$status" = 0 ]
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    mkdir -p "$out"
    cp -r "$PWD/../build-lkl/install" "$out/install"
    cp -r . "$out/src"
    runHook postInstall
  '';

  # Relocatable kernel objects: nothing to strip or patch.
  dontFixup = true;
}
