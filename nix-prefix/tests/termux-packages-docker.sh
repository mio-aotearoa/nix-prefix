#!/usr/bin/env bash
# Integration test against real Termux apt/pkg via termux/termux-docker.
# Not a pure Nix sandbox check (needs Docker + network for pkg).
#
#   ./nix-prefix/tests/termux-packages-docker.sh
#   # or:
#   nix run path:./nix-prefix#termux-packages-docker-test
#
# Images: https://github.com/termux/termux-docker
# Use /entrypoint.sh so pkg runs as the Termux (non-root) user.

set -euo pipefail

ARCH="${TERMUX_DOCKER_ARCH:-}"
if [ -z "$ARCH" ]; then
  case "$(uname -m)" in
    x86_64 | amd64) ARCH=x86_64 ;;
    aarch64 | arm64) ARCH=aarch64 ;;
    armv7l | armv8l | arm) ARCH=arm ;;
    i686 | i386) ARCH=i686 ;;
    *)
      echo "unsupported host arch $(uname -m); set TERMUX_DOCKER_ARCH" >&2
      exit 1
      ;;
  esac
fi

IMAGE="${TERMUX_DOCKER_IMAGE:-termux/termux-docker:${ARCH}}"

if ! command -v docker >/dev/null; then
  echo "docker not found" >&2
  exit 1
fi

echo "== pulling $IMAGE =="
docker pull "$IMAGE"

# Scripts run inside the container as the Termux user via entrypoint.
remote_script=$(mktemp)
trap 'rm -f "$remote_script"' EXIT

cat >"$remote_script" <<'EOS'
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

echo "== termux env =="
echo "PREFIX=$PREFIX"
test -x "$PREFIX/bin/pkg"
test -x "$PREFIX/bin/dpkg-query"
test -d "$HOME"

echo "== bootstrap packages look manual to apt =="
manual=$("$PREFIX/bin/apt-mark" showmanual | sort -u)
# Spot-check seeds from generate-bootstraps.sh / our bootstrap list.
for p in apt bash coreutils curl dash termux-tools; do
  echo "$manual" | grep -qxF "$p"
done

echo "== auto vs manual after installing a leaf =="
# tiny / commonly available; if missing, fall back to a known main-repo pkg.
pkg_to_test=flex
if ! "$PREFIX/bin/pkg" install -y "$pkg_to_test"; then
  pkg_to_test=lftp
  "$PREFIX/bin/pkg" install -y "$pkg_to_test"
fi
"$PREFIX/bin/apt-mark" showmanual | grep -qxF "$pkg_to_test"

# Dependencies of the leaf should be automatic (unlike bootstrap).
auto=$("$PREFIX/bin/apt-mark" showauto | sort -u || true)
echo "(auto count: $(echo "$auto" | grep -c . || true))"

echo "== uninstall leaf + autoremove =="
"$PREFIX/bin/pkg" uninstall -y "$pkg_to_test"
"$PREFIX/bin/apt" autoremove -y || true
if "$PREFIX/bin/dpkg-query" -W -f '${Package}\n' | grep -qxF "$pkg_to_test"; then
  echo "leaf $pkg_to_test still installed" >&2
  exit 1
fi

echo "== bootstrap still present =="
for p in apt bash coreutils termux-tools; do
  "$PREFIX/bin/dpkg-query" -W -f '${Package}\n' | grep -qxF "$p"
done

echo "TERMUX_DOCKER_PKG_OK leaf=$pkg_to_test"
EOS

echo "== running inside termux-docker ($ARCH) =="
# privileged: required by termux-docker (dnsmasq / android-ish setup).
# Mount only the test script; keep the Termux prefix writable in the container.
docker run --rm --privileged \
  -v "$remote_script:/tmp/termux-packages-docker-test.sh:ro" \
  "$IMAGE" \
  /entrypoint.sh bash /tmp/termux-packages-docker-test.sh

echo "TERMUX_DOCKER_TEST_OK"
