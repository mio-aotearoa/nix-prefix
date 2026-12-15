{
  pkgs,
  source,
  lkl,
  sdk,
}:
# NX2Linux's Switch 2 homebrew (NRO), built with devkitA64 and libounce.
pkgs.stdenv.mkDerivation {
  pname = "nx2linux-nro";
  version = "0.5.1";

  src = source;
  dontConfigure = true;
  dontFixup = true;

  nativeBuildInputs = with pkgs; [
    cmake
    ninja
    binutils # strings, for tools/check-release.sh
    (python3.withPackages (ps: [ ps.pyelftools ]))
  ];

  buildPhase = ''
    runHook preBuild
    export DEVKITPRO=${sdk}
    export PATH=$DEVKITPRO/tools/bin:$DEVKITPRO/devkitA64/bin:$PATH

    # The sources look for LKL and the cross tools under the source tree.
    mkdir -p toolchain/src build-lkl toolchain/host/usr/bin
    ln -s ${lkl}/src toolchain/src/lkl
    ln -s ${lkl}/install build-lkl/install
    ln -s $DEVKITPRO/devkitA64/bin/aarch64-none-elf-nm toolchain/host/usr/bin/aarch64-linux-gnu-nm

    cmake -S . -B build -G Ninja \
      -DNX2_TARGET=switch2 -DNX2_PROFILE=release -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_TOOLCHAIN_FILE=$DEVKITPRO/libounce/cmake/Switch2.cmake
    cmake --build build -j"$NIX_BUILD_CORES"
    bash tools/check-release.sh build
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    install -Dm644 build/NX2Linux.nro $out/switch/NX2Linux/NX2Linux.nro
    install -Dm644 build/NX2Linux.elf $out/share/nx2linux/NX2Linux.elf
    runHook postInstall
  '';
}
