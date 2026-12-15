{
  pkgs,
  source,
  image,
}:
# LinuxRunner has no kernel, so it cannot mount Btrfs. It reads the filesystem
# itself (tools/steamos_image.c: one device, zstd/zlib/plain extents, checksummed
# metadata). This builds that reader on Linux -- only CommonCrypto's SHA-256 is
# shimmed -- and exports our compressed Btrfs guest image the way the patched app
# imports it, then checks the result.
pkgs.runCommand "linuxrunner-btrfs-reader-test"
  {
    nativeBuildInputs = with pkgs; [
      gcc
      pkg-config
    ];
    buildInputs = with pkgs; [
      libarchive
      bzip2
      zlib
      openssl
    ];
  }
  ''
    mkdir shim/CommonCrypto -p
    cat > shim/CommonCrypto/CommonDigest.h <<'H'
    #include <openssl/sha.h>
    typedef SHA256_CTX CC_SHA256_CTX;
    typedef unsigned int CC_LONG;
    #define CC_SHA256_DIGEST_LENGTH SHA256_DIGEST_LENGTH
    #define CC_SHA256_Init SHA256_Init
    #define CC_SHA256_Update SHA256_Update
    #define CC_SHA256_Final SHA256_Final
    H

    src=${source}
    gcc -O1 -Ishim -Wno-deprecated-declarations $(pkg-config --cflags libarchive openssl) \
      $src/tools/steamos-image.c $src/tools/steamos_image.c $src/deps/zstd/lr_zstd_decompress.c \
      -o steamos-image $(pkg-config --libs libarchive openssl) -lbz2 -lz

    ./steamos-image export ${image} guest.tar 2>progress.log
    tar --warning=no-unknown-keyword -tvf guest.tar > list.txt
    entries=$(wc -l < list.txt)
    has() { grep -qE " $1( -> |\$)" list.txt || { echo "missing from export: $1" >&2; exit 1; }; }
    for path in usr/bin/bash usr/bin/mkfs.btrfs usr/bin/init nix-path-registration bin; do has "$path"; done
    mkdir -p $out
    echo "entries: $entries" > $out/summary
    echo "tar bytes: $(stat -c %s guest.tar)" >> $out/summary
    echo "image allocated bytes: $(du -B1 ${image} | cut -f1)" >> $out/summary
  ''
