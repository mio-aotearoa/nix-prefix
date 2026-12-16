{
  pkgs,
  androidPkgs,
  source,
}:
# Rebuild-the-world own-app host (application id nix3a.prefix).
# Refresh deps: nix build 'path:.#nix-prefix-apk.mitmCache.updateScript' && ./result
import ./termux-host-apk.nix {
  inherit pkgs androidPkgs source;
  pname = "nix-prefix-apk";
  depsJson = ./termux-prefix-deps.json;
}
