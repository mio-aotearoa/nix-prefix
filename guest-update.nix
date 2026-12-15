{ pkgs }:
pkgs.writeShellApplication {
  name = "nix3a-update";
  text = builtins.readFile ./guest-update.sh;
}
