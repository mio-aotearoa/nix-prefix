# Reusable Home Manager module for prefixed Nix on Termux (Android)
#
# Import this module in your home.nix or flake homeConfiguration:
#   imports = [ /data/data/com.termux/files/nix/etc/nix/home-manager-termux.nix ];
# or via flake input:
#   imports = [ nix-prefix.homeManagerModules.termux ];
#
# The module also connects the prefixed Nix environment to the Termux
# add-ons. See docs/termux-api-and-gui.md.
#
# Declarative apt packages (like nix-darwin homebrew.brews):
#   termux.packages = [ "git" "openssh" ];
#   termux.onActivation.cleanup = "uninstall";
#
# Termux runit services (termux-services):
#   termux.services.enable = true;
#   termux.services.services.sshd.enable = true;

{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.termux;
  termuxPrefix = cfg.prefix;
  termuxUsrPrefix = "${termuxPrefix}/usr";
  nixPrefix = "${termuxPrefix}/nix";
  nixStoreDir = "${nixPrefix}/store";
  nixStateDir = "${nixPrefix}/var/nix";
  nixConfDir = "${nixPrefix}/etc/nix";
  nixLogDir = "${nixPrefix}/var/log/nix";
  termuxTmpDir = "${termuxUsrPrefix}/tmp";
  nixEnvScript = "${nixConfDir}/termux-nix-env.sh";

  integration = import ./termux-integration.nix {
    inherit lib;
    termuxPrefix = cfg.prefix;
  };
  apiTools = integration.mkTermuxApiTools pkgs;
  guiTools = integration.mkTermuxGuiTools pkgs { python = cfg.gui.pythonPackage; };

  shellEnvSnippet = ''
    if [ -f "${nixEnvScript}" ]; then
      . "${nixEnvScript}"
    fi
  '';
in
{
  imports = [
    ./termux-packages.nix
    ./termux-services.nix
  ];

  options.termux = {
    api = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = ''
          Keep the Termux:API commands usable from managed shells and install
          `termux-api-doctor`. This does not install the Termux:API Android app
          or the `termux-api` Termux package.
        '';
      };

      shims = lib.mkOption {
        type = lib.types.package;
        default = apiTools.shims;
        defaultText = lib.literalExpression "termux-api shim package";
        description = ''
          Package with one shim per Termux:API command. Add its `bin` directory
          to the PATH of a wrapper when a Nix-built program must call the
          commands.
        '';
      };
    };

    gui = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = ''
          Install `termux-gui-doctor` and `termux-gui-hello`, and keep the
          `termux-am` command reachable for the Termux:GUI bindings.
        '';
      };

      pythonPackage = lib.mkOption {
        type = lib.types.nullOr lib.types.package;
        default = null;
        description = ''
          Python interpreter that has the `termuxgui` module. Leave it as null
          to use the `python3` found on PATH (the Termux `python` package after
          `pip install termuxgui`).
        '';
      };

      shims = lib.mkOption {
        type = lib.types.package;
        default = guiTools.shims;
        defaultText = lib.literalExpression "termux-am shim package";
        description = ''
          Package with a `termux-am` shim. Add its `bin` directory to the PATH
          of a wrapper when a Nix-built program must reach the Termux:GUI app.
        '';
      };
    };
  };

  config = lib.mkMerge [
    {
      home.homeDirectory = lib.mkDefault "${termuxPrefix}/home";

      # Android/Termux has no systemd, no desktop MIME database, and building
      # manpage docs/man-db caches pulls in heavy docbook/groff toolchains.
      manual.manpages.enable = lib.mkDefault false;
      manual.html.enable = lib.mkDefault false;
      manual.json.enable = lib.mkDefault false;
      programs.man.enable = lib.mkDefault false;
      xdg.mime.enable = lib.mkDefault false;
      systemd.user.startServices = lib.mkDefault false;
      systemd.user.systemctlPath = lib.mkDefault "/bin/false";
      news.display = lib.mkDefault "silent";

      # On Android Bionic (!isGnu), Home Manager's i18n.glibcLocales module still
      # evaluates on isLinux; provide an empty non-glibc stub so Bionic doesn't pull glibc.
      i18n.glibcLocales = lib.mkIf (!pkgs.stdenv.hostPlatform.isGnu) (
        lib.mkDefault (pkgs.runCommand "bionic-no-glibc-locales" { } "mkdir -p $out" // { version = "0"; })
      );

      # Do not let Home Manager overwrite the prefixed nix.conf by default
      nix.enable = lib.mkDefault false;

      # Preserve prefixed Nix environment and Android TMPDIR across shells.
      # PREFIX is the standard Termux variable for …/files/usr;
      # the add-on scripts and `termux-am` lookups use it.
      home.sessionVariables = {
        NIX_PREFIX = lib.mkDefault nixPrefix;
        NIX_STORE_DIR = lib.mkDefault nixStoreDir;
        NIX_STATE_DIR = lib.mkDefault nixStateDir;
        NIX_CONF_DIR = lib.mkDefault nixConfDir;
        NIX_LOG_DIR = lib.mkDefault nixLogDir;
        TMPDIR = lib.mkDefault termuxTmpDir;
        PREFIX = lib.mkDefault termuxUsrPrefix;
      };

      # Keep default Nix profile and Termux tools accessible
      home.sessionPath = lib.mkAfter [
        "${nixStateDir}/profiles/default/bin"
        "${termuxUsrPrefix}/bin"
      ];

      # Automatically load the prefixed Nix env in HM-managed shells
      programs.bash.initExtra = lib.mkIf config.programs.bash.enable (lib.mkBefore shellEnvSnippet);
      programs.zsh.initExtra = lib.mkIf config.programs.zsh.enable (lib.mkBefore shellEnvSnippet);
    }

    (lib.mkIf cfg.api.enable {
      home.packages = [ apiTools.doctor ];
    })

    (lib.mkIf cfg.gui.enable {
      home.packages = [
        guiTools.doctor
        guiTools.helloBin
      ];
    })
  ];
}
