{
  pkgs,
  termuxApiPackage,
}:
# What the guest needs to use Termux:API, Termux:GUI and Termux:X11 in the app:
# `am` and `termux-x11` (guest-bridge/guest-bridge.c), and the termux-*
# commands of termux-api-package, which call that `am`.
let
  inherit (pkgs) lib;
  guest-bridge = pkgs.stdenv.mkDerivation {
    pname = "guest-bridge";
    version = "1";
    src = ./guest-bridge;
    buildPhase = ''
      runHook preBuild
      $CC -O2 -Wall -Wextra -o guest-bridge guest-bridge.c -lpthread
      runHook postBuild
    '';
    installPhase = ''
      runHook preInstall
      install -Dm755 guest-bridge $out/libexec/guest-bridge
      mkdir -p $out/bin
      ln -s ../libexec/guest-bridge $out/bin/am
      ln -s ../libexec/guest-bridge $out/bin/termux-x11
      runHook postInstall
    '';
    meta.mainProgram = "termux-x11";
  };
  # The scripts and the client library of termux-api-package, built with the
  # guest's own prefix: termux-api runs "$PREFIX/bin/am", which is ours.
  termux-api = pkgs.stdenv.mkDerivation {
    pname = "termux-api";
    version = "0.60.1";
    src = termuxApiPackage;
    nativeBuildInputs = [ pkgs.cmake ];
    # The project asks for CMake 3.0, which CMake 4 no longer supports.
    cmakeFlags = [ "-DCMAKE_POLICY_VERSION_MINIMUM=3.5" ];
    preConfigure = ''
      export NIX_CFLAGS_COMPILE="$NIX_CFLAGS_COMPILE -DPREFIX=\"$out\""
    '';
    postInstall = ''
      # `am` and the scripts' shell come from the store, not from $PREFIX/bin.
      ln -s ${guest-bridge}/bin/am $out/bin/am
      for script in $out/bin/termux-* $out/libexec/termux-callback; do
        [ -f "$script" ] && [ ! -L "$script" ] || continue
        sed -i -E '1s|^#!.*/(ba)?sh$|#!${pkgs.bash}/bin/\1sh|' "$script"
      done
    '';
  };
  # `am` and `termux-x11` against a fake app, with the real termux-api client.
  test = pkgs.runCommand "guest-bridge-test" {
    nativeBuildInputs = [ pkgs.python3 ];
  } "python3 ${./guest-bridge/test.py} ${guest-bridge}/bin ${termux-api}/libexec > $out";
in
{
  inherit guest-bridge termux-api test;
  packages = [
    guest-bridge
    termux-api
  ];
}
