#!/usr/bin/env bash
set -euo pipefail

ARCH="${1:-aarch64}"
OUT_DIR="${2:-$PWD/public}"
TARBALL="${3:?usage: export-pages-cache.sh ARCH OUT_DIR TARBALL}"
NIX_PREFIX="/data/data/com.termux/files/nix"
STORE_DIR="${NIX_PREFIX}/store"
STATE_DIR="${NIX_PREFIX}/var/nix"
LOG_DIR="${NIX_PREFIX}/var/log/nix"
KEY_FILE="${KEY_FILE:?KEY_FILE must point to the cache signing key}"
PUB_KEY="${PUB_KEY:?PUB_KEY must contain the cache public key}"

[ -f "$TARBALL" ] || { echo "Missing Stage-2 tarball: $TARBALL" >&2; exit 1; }
mkdir -p "$OUT_DIR" "$STORE_DIR" "$STATE_DIR" "$LOG_DIR"
UNPACK_DIR="$(mktemp -d)"
trap 'rm -rf "$UNPACK_DIR"' EXIT

tar -xzf "$TARBALL" -C "$UNPACK_DIR"
rm -f "$TARBALL"
mv "$UNPACK_DIR/tarball/store/"* "$STORE_DIR/"

SRC_STORE="local?store=${STORE_DIR}&state=${STATE_DIR}&log=${LOG_DIR}"
nix-store --store "$SRC_STORE" --load-db < "$UNPACK_DIR/tarball/registration"
mapfile -t STORE_PATHS < <(
  awk -v prefix="${STORE_DIR}/" 'index($0, prefix) == 1 { print }' \
    "$UNPACK_DIR/tarball/registration" | sort -u
)
[ "${#STORE_PATHS[@]}" -gt 0 ] || { echo "No paths for $STORE_DIR in registration" >&2; exit 1; }

echo "Exporting ${#STORE_PATHS[@]} Stage-2 Bionic paths to a signed static cache"
nix copy \
  --from "$SRC_STORE" \
  --to "file://${OUT_DIR}?compression=zstd&secret-key=${KEY_FILE}" \
  "${STORE_PATHS[@]}"

cat > "$OUT_DIR/nix-cache-info" <<EOF_INFO
StoreDir: ${STORE_DIR}
WantMassQuery: 1
Priority: 40
EOF_INFO

touch "$OUT_DIR/.nojekyll"
printf '%s\n' "$PUB_KEY" > "$OUT_DIR/public-key.txt"
CACHE_URL="https://${GITHUB_REPOSITORY_OWNER}.github.io/${GITHUB_REPOSITORY#*/}"
cat > "$OUT_DIR/index.html" <<EOF_HTML
<!doctype html>
<html lang="en">
<head><meta charset="utf-8"><title>nix-prefix Termux Bionic Binary Cache</title></head>
<body style="font-family:monospace;max-width:52rem;margin:2rem auto;padding:0 1rem;">
  <h1>nix-prefix Termux Bionic Binary Cache</h1>
  <p>Signed static Nix HTTP substituter for <code>${STORE_DIR}</code> (${ARCH}, Android Bionic, fixed ISA).</p>
  <h2>nix.conf</h2>
  <pre>extra-substituters = ${CACHE_URL}
extra-trusted-public-keys = ${PUB_KEY}</pre>
  <ul>
    <li><a href="./nix-cache-info">nix-cache-info</a></li>
    <li><a href="./public-key.txt">public-key.txt</a></li>
  </ul>
</body>
</html>
EOF_HTML

echo "narinfo count: $(find "$OUT_DIR" -maxdepth 1 -name '*.narinfo' | wc -l)"
du -sh "$OUT_DIR"
