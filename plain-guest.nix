{ pkgs }:
{
  # Which launcher this guest is for. Same architecture can still differ
  # (Android, Switch 2 and iOS are all aarch64). Unused by the default guest;
  # your own guestFor may switch on it.
  # Must be a real launcher id from lib.allPlatforms (no shared "default").
  platform ? "switch2",
  # Single interactive user. Defaults to root; set e.g. { name = "nix3a"; }.
  user ? { },
  # Extra knobs from mkTargets platformOptions.${platform}.
  options ? { },
  extraPackages ? [ ],
  # Shell lines run as the guest user after first-start (e.g. home-manager).
  # Keep them idempotent.
  extraProfileSetup ? "",
}:
# The guest without sixos: no s6, no service graph, no supervisor. The same
# userland and /etc as the sixos guest; a shell is all that runs. Programs are
# started by hand (or from /etc/profile.d and your own init script).
let
  base = import ./guest-base.nix { inherit pkgs; };
  user' = base.mkUser user;
  setup = base.mkSetupScript "plain-guest-setup" user;
  software = base.mkSoftware "plain-guest-software" (
    base.basePackages ++ [ (import ./guest-update.nix { inherit pkgs; }) ] ++ extraPackages
  );
  etc = base.mkEtc "plain-guest-etc" {
    user = user';
    rootSetup = ''
      ${setup} || printf '%s\n' 'Guest setup failed.' >&2
    '';
    userSetup = extraProfileSetup;
  };
in
{
  flavor = "plain";
  inherit platform options;
  user = user';
  # PID 1 on hosts that boot a kernel.
  init = ./guest-init-plain.sh;
  inherit etc setup software;
}
