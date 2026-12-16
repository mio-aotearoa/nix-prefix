# Build a standalone home-manager generation for the guest's CPU (`pkgs`),
# `platform` and `user`. Modules see both as module arguments (specialArgs).
{
  home-manager,
  extraModules ? [ ],
}:
pkgs:
{
  platform,
  user ? { },
}:
let
  # Same defaults as nix3a.lib / guest-base.mkUser.
  name = user.name or "root";
  isRoot = name == "root";
  user' = {
    inherit name;
    uid = user.uid or (if isRoot then 0 else 1000);
    gid = user.gid or (if isRoot then 0 else 1000);
    group = user.group or (if isRoot then "root" else name);
    home = user.home or (if isRoot then "/root" else "/home/${name}");
  };
in
home-manager.lib.homeManagerConfiguration {
  inherit pkgs;
  extraSpecialArgs = {
    inherit platform;
    user = user';
  };
  modules = [
    ./home.nix
    ./home-android.nix
    ./home-switch2.nix
    ./home-prefix.nix
  ]
  ++ extraModules;
}
