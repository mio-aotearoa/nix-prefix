# Shared home-manager config for every platform. Platform-specific pieces live
# in home-android.nix (and you can add home-switch2.nix etc. the same way).
#
# Packages land in ~/.nix-profile/bin, which the guest's /etc/profile already
# puts on PATH. Activation: sixos oneshot after nix-register, or plain guest
# login profile (see sixos.nix and plain.nix).
{
  pkgs,
  platform,
  user,
  ...
}:
{
  home.username = user.name;
  home.homeDirectory = user.home;
  # Bump when you change home-manager's release; see its release notes.
  home.stateVersion = "25.11";

  home.packages = [
    pkgs.hello
    pkgs.jq
  ];

  programs.bash = {
    enable = true;
    historyControl = [
      "ignoredups"
      "ignorespace"
    ];
  };

  home.file.".config/nix3a/README".text = ''
    This file comes from home-manager (templates/guest/home.nix).
    platform=${platform}
    user=${user.name}
  '';

  # The guest already has Nix; tell home-manager to use the same package.
  nix.package = pkgs.nix;
}
