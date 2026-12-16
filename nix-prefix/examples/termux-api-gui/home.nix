{
  config,
  pkgs,
  ...
}:
let
  # A Nix-built command that calls the Termux:API command through the shim
  # package. The shim runs the real command from $PREFIX/bin.
  phoneBattery = pkgs.writeShellScriptBin "phone-battery" ''
    set -eu
    reply=$(${config.termux.api.shims}/bin/termux-battery-status)
    percentage=$(printf '%s' "$reply" | sed -n 's/.*"percentage": *\([0-9][0-9]*\).*/\1/p')
    if [ -z "$percentage" ]; then
      echo "Could not read the battery status:" >&2
      printf '%s\n' "$reply" >&2
      exit 1
    fi
    echo "Battery: $percentage%"
  '';
in
{
  home.username = "YOUR_TERMUX_USERNAME";
  home.homeDirectory = "/data/data/com.termux/files/home";
  home.stateVersion = "26.05";

  programs.home-manager.enable = true;
  programs.bash.enable = true;

  # Both add-ons are on by default; set them here to make the example clear.
  termux.api.enable = true;
  termux.gui.enable = true;

  # Termux apt packages (like nix-darwin homebrew.brews).
  # termux.packages = [ "git" "openssh" ];
  # termux.onActivation.cleanup = "uninstall";

  home.packages = [ phoneBattery ];
}
