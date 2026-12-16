{
  pkgs,
  androidPkgs,
  source,
}:
# nix-rootless own-app host (application id n.n3a — short for path patching).
# Refresh deps: nix build 'path:.#nix-rootless-apk.mitmCache.updateScript' && ./result
# Reuses the prefix host deps set (same base Termux modules, no plugins).
import ./termux-host-apk.nix {
  inherit pkgs androidPkgs source;
  pname = "nix-rootless-apk";
  depsJson = ./termux-prefix-deps.json;
}
