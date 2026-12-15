{ pkgs }:
let
  # The two SDK layers used by NX2Linux 0.5.1's installer. This fetches
  # just the SDK, without an unpinned container base or a Docker daemon.
  fetchLayer =
    digest:
    pkgs.runCommand "devkita64-${builtins.substring 0 12 digest}.tar.gz"
      {
        nativeBuildInputs = with pkgs; [
          curl
          jq
        ];
        SSL_CERT_FILE = "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
        impureEnvVars = pkgs.lib.fetchers.proxyImpureEnvVars;
        outputHash = digest;
        outputHashAlgo = "sha256";
        outputHashMode = "flat";
      }
      ''
        token=$(curl --fail --silent --show-error --retry 2 \
          'https://auth.docker.io/token?service=registry.docker.io&scope=repository:devkitpro/devkita64:pull' \
          | jq -er .token)
        printf 'Authorization: Bearer %s\n' "$token" \
          | curl --fail --silent --show-error --location --retry 2 --proto '=https' \
              --header @- --output "$out" \
              'https://registry-1.docker.io/v2/devkitpro/devkita64/blobs/sha256:${digest}'
      '';
  layers = map fetchLayer [
    "ea5d3216df1fb580c54c016ee13ff58eb965c0a0b0ef08afd8dfd5a1c03e95a8"
    "da5be4661c9ac4e389f9e5f939e58bff7d32bc60569fa7c14e849d5246881691"
  ];
  libounce = pkgs.fetchurl {
    url = "https://github.com/ouncebrew/libounce/releases/download/20261127/libounce-20261127-1-any.pkg.tar.zst";
    hash = "sha256-WAGzm62teqBESvMkncQ/hGecSsYenancyav/qtWzXYE=";
  };
in
pkgs.stdenv.mkDerivation {
  pname = "nx2linux-switch2-sdk";
  version = "20261127";

  dontUnpack = true;
  dontConfigure = true;
  dontBuild = true;
  dontStrip = true;

  nativeBuildInputs = with pkgs; [
    autoPatchelfHook
    libarchive
  ];
  buildInputs = with pkgs; [
    stdenv.cc.cc.lib
    lz4
    ncurses
    zlib
    zstd
  ];

  installPhase = ''
    runHook preInstall
    # bsdtar refuses non-ASCII member names (docs in the SDK) in the C locale.
    export LC_ALL=C.UTF-8
    for layer in ${pkgs.lib.escapeShellArgs layers}; do
      bsdtar -xf "$layer" opt/devkitpro
    done
    bsdtar -xf ${libounce} opt/devkitpro/libounce
    chmod -R u+rwX opt/devkitpro
    # Apply the layers' whiteouts: ".wh.NAME" deletes NAME from a lower layer.
    find opt/devkitpro -name '.wh.*' -print0 | while IFS= read -r -d "" wh; do
      rm -rf "$(dirname "$wh")/$(basename "$wh" | sed 's/^\.wh\.//')" "$wh"
    done
    # The image also carries other consoles' toolchains and the package manager.
    rm -rf opt/devkitpro/devkitARM opt/devkitpro/devkitPPC opt/devkitpro/pacman
    mv opt/devkitpro "$out"
    mkdir -p "$out/portlibs/switch2/bin"
    ln -s ../../switch/bin/aarch64-none-elf-pkg-config "$out/portlibs/switch2/bin/"
    runHook postInstall
  '';
}
