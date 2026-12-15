#!/usr/bin/bash
# Rebuild / refresh the guest from the flake that defines it.
# Set NIX3A_FLAKE to your flake ref (path, github:..., etc.), optionally
# NIX3A_ATTR to the package attr (default: the current platform's default).
set -eu
export PATH="/usr/local/sbin:/usr/local/bin:/usr/bin:${HOME:+$HOME/.nix-profile/bin}:/nix/var/nix/profiles/default/bin${PATH:+:$PATH}"

if ! command -v nix >/dev/null; then
  printf '%s\n' 'nix3a-update: nix is not on PATH' >&2
  exit 1
fi

flake=${NIX3A_FLAKE:-}
attr=${NIX3A_ATTR:-}
if [ -z "$flake" ]; then
  if [ -r "$HOME/.config/nix3a/flake" ]; then
    flake=$(cat "$HOME/.config/nix3a/flake")
  elif [ -r /etc/nix3a/flake ]; then
    flake=$(cat /etc/nix3a/flake)
  fi
fi
if [ -z "$flake" ]; then
  cat >&2 <<'MSG'
nix3a-update: set NIX3A_FLAKE to your flake (for example path:/sdcard/my-guest
or github:you/your-guest), or write it to ~/.config/nix3a/flake.

Then re-run. Optional: NIX3A_ATTR=packages.aarch64-linux.rootfs-btrfs
MSG
  exit 2
fi

# Ensure flakes work even if the host profile is thin.
export NIX_CONFIG="${NIX_CONFIG:+$NIX_CONFIG
}experimental-features = nix-command flakes
"

printf 'nix3a-update: building %s%s\n' "$flake" "${attr:+#$attr}"
if [ -n "$attr" ]; then
  out=$(nix build --no-link --print-out-paths "${flake}#${attr}")
else
  out=$(nix build --no-link --print-out-paths "$flake")
fi
printf 'nix3a-update: built %s\n' "$out"
printf '%s\n' 'Copy or switch to that result on the host that packs the guest image;'
printf '%s\n' "in-guest nix can also \`nix profile install\` packages into ~/.nix-profile."
