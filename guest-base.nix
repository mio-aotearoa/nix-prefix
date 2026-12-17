{ pkgs }:
# What both kinds of guest (sixos and plain) share: the userland, and the files
# under /etc. They differ in what runs at startup, which setup hooks and the
# init script carry.
#
# The guest is single-user, but that user need not be root. `mkUser` fills in
# defaults; root stays in passwd for PID 1 and image ownership. Interactive
# sessions drop to the configured user when hosts start a root shell (gvx,
# profile login) or when init opens the console.
let
  inherit (pkgs) lib;

  guestLocale = pkgs.glibcLocales.override {
    allLocales = false;
    locales = [ "en_US.UTF-8/UTF-8" ];
  };

  # Normalize a user attrset. Omit fields to get root, or set e.g.
  #   { name = "nix3a"; uid = 1000; }
  mkUser =
    u:
    let
      name = u.name or "root";
      isRoot = name == "root";
    in
    {
      inherit name;
      uid = u.uid or (if isRoot then 0 else 1000);
      gid = u.gid or (if isRoot then 0 else 1000);
      group = u.group or (if isRoot then "root" else name);
      home = u.home or (if isRoot then "/root" else "/home/${name}");
    };
in
{
  inherit mkUser;

  basePackages = with pkgs; [
    bashInteractive
    coreutils
    util-linux
    procps
    findutils
    gnugrep
    gnused
    gawk
    gnutar
    gzip
    xz
    zstd
    less
    nano
    file
    curl
    iproute2
    git
    btrfs-progs
    dbus
    nix
  ];

  mkSoftware =
    name: paths:
    pkgs.buildEnv {
      inherit name paths;
      pathsToLink = [
        "/bin"
        "/lib"
        "/share"
      ];
    };

  # rootSetup runs as uid 0 (machine-id, nix-register, six-guest start).
  # userSetup runs as the guest user (e.g. home-manager). When the guest user
  # is root, both run in the same interactive root shell.
  mkEtc =
    name:
    {
      user,
      rootSetup,
      userSetup ? "",
    }:
    let
      user' = mkUser user;
      indent =
        text: "        " + lib.replaceStrings [ "\n" ] [ "\n        " ] (lib.removeSuffix "\n" text);
      rootIndented = indent rootSetup;
      userIndented = if userSetup == "" then "" else indent userSetup;
      profile = pkgs.writeText "profile" (
        lib.concatStringsSep "\n" (
          [
            ''
              export PATH="/usr/local/sbin:/usr/local/bin:/usr/bin:$HOME/.nix-profile/bin:/nix/var/nix/profiles/default/bin"
              export LANG="en_US.UTF-8"
              export LOCALE_ARCHIVE="${guestLocale}/lib/locale/locale-archive"
              export SSL_CERT_FILE="${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt"
              export TZDIR="${pkgs.tzdata}/share/zoneinfo"
              export TZ=UTC

              # shellcheck disable=SC1091
              [ -r /etc/nix3a/user ] && . /etc/nix3a/user

              case $- in
                *i*)
                  if [ "$(id -u)" = 0 ]; then
            ''
            rootIndented
            ''
              if [ "''${NIX3A_USER:-root}" != root ]; then
                # Hosts that start a root shell (gvx, many launchers) land
                # in the configured single user.
                cd "$NIX3A_HOME" || cd /
                exec setpriv --reuid "$NIX3A_UID" --regid "$NIX3A_GID" --init-groups --reset-env /usr/bin/bash -l
              fi
            ''
          ]
          ++ lib.optional (user'.name == "root" && userSetup != "") userIndented
          ++ lib.optionals (user'.name != "root" && userSetup != "") [
            ''
              elif [ "$(id -un)" = "''${NIX3A_USER:-root}" ]; then
            ''
            userIndented
          ]
          ++ [
            ''
                  fi
                  ;;
              esac

              for hook in /etc/profile.d/*.sh; do
                # The guest's own early service handles machine-id. There is no pacman.
                [ "$hook" != /etc/profile.d/nx2linux-first-login.sh ] || continue
                [ ! -r "$hook" ] || . "$hook"
              done
              unset hook
            ''
          ]
        )
      );
      passwdFile = pkgs.writeText "passwd" (
        lib.concatStringsSep "\n" (
          [
            "root:x:0:0:root:/root:/usr/bin/bash"
          ]
          ++
            lib.optional (user'.name != "root")
              "${user'.name}:x:${toString user'.uid}:${toString user'.gid}:${user'.name}:${user'.home}:/usr/bin/bash"
          ++ [
            "nobody:x:65534:65534:nobody:/var/empty:/usr/bin/nologin"
            ""
          ]
        )
      );
      groupFile = pkgs.writeText "group" (
        lib.concatStringsSep "\n" (
          [
            "root:x:0:"
          ]
          ++ lib.optional (user'.name != "root") "${user'.group}:x:${toString user'.gid}:"
          ++ [
            "nogroup:x:65534:"
            ""
          ]
        )
      );
      shadowFile = pkgs.writeText "shadow" (
        lib.concatStringsSep "\n" (
          [
            "root:!:1::::::"
          ]
          ++ lib.optional (user'.name != "root") "${user'.name}:!:1::::::"
          ++ [
            "nobody:!:1::::::"
            ""
          ]
        )
      );
      userEnv = pkgs.writeText "nix3a-user" ''
        NIX3A_USER=${user'.name}
        NIX3A_UID=${toString user'.uid}
        NIX3A_GID=${toString user'.gid}
        NIX3A_GROUP=${user'.group}
        NIX3A_HOME=${user'.home}
      '';
    in
    pkgs.runCommand name { } ''
      mkdir -p "$out/nix" "$out/nix3a"
      cp ${profile} "$out/profile"
      cp ${userEnv} "$out/nix3a/user"
      cp ${passwdFile} "$out/passwd"
      cp ${groupFile} "$out/group"
      cp ${shadowFile} "$out/shadow"
      cat > "$out/nsswitch.conf" <<'EOF'
      passwd: files
      group: files
      shadow: files
      hosts: files dns
      EOF
      printf '127.0.0.1 localhost\n::1 localhost\n' > "$out/hosts"
      printf 'LANG=en_US.UTF-8\n' > "$out/locale.conf"
      cat > "$out/nix/nix.conf" <<'EOF'
      experimental-features = nix-command flakes
      build-users-group =
      sandbox = false
      max-jobs = 1
      cores = 1
      EOF
    '';

  # First-start work that does not need a service manager: the runtime
  # directories, /etc/machine-id, the guest user's home, and the registration
  # of the baked-in store. Images keep every inode as root; home ownership is
  # fixed here on first boot.
  mkSetupScript =
    name: user:
    let
      u = mkUser user;
    in
    pkgs.writeShellScript name ''
      set -eu
      mkdir -p /tmp /var/tmp /run/lock
      # Already right in the images; may not be ours to change in a container.
      chmod 1777 /tmp /var/tmp 2>/dev/null || true
      if [ ! -s /etc/machine-id ]; then
        file=$(mktemp /etc/machine-id.XXXXXX)
        trap 'rm -f "$file"' EXIT
        ${pkgs.dbus}/bin/dbus-uuidgen > "$file"
        chmod 0644 "$file"
        mv -f "$file" /etc/machine-id
      fi
      mkdir -p ${lib.escapeShellArg u.home}
      chown ${toString u.uid}:${toString u.gid} ${lib.escapeShellArg u.home} 2>/dev/null || true
      chmod 0700 ${lib.escapeShellArg u.home} 2>/dev/null || true
      mkdir -p /nix/var/nix/profiles/per-user/${u.name} /nix/var/nix/gcroots/per-user/${u.name}
      chown -R ${toString u.uid}:${toString u.gid}         /nix/var/nix/profiles/per-user/${u.name}         /nix/var/nix/gcroots/per-user/${u.name} 2>/dev/null || true
      if [ -s /nix-path-registration ]; then
        ${pkgs.nix}/bin/nix-store --store local --load-db < /nix-path-registration
        rm /nix-path-registration
      fi
    '';
}
