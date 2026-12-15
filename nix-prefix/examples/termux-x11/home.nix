{ pkgs, ... }:
{
  home.username = "YOUR_TERMUX_USERNAME";
  home.homeDirectory = "/data/data/com.termux/files/home";
  home.stateVersion = "26.05";

  programs.home-manager.enable = true;
  programs.bash.enable = true;

  # Small X11 clients are useful for checking the Termux:X11 display path.
  # They use the device's Bionic ABI and connect to the X server over DISPLAY.
  home.packages = with pkgs; [
    xterm
    xclock
    xeyes
    feh
  ];
}
