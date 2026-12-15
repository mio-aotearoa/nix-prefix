{
  pkgs,
  sixos,
  infuse,
}:
let
  inherit (pkgs) lib;

  # Import the sixos service constructors without its bare-metal host,
  # kernel, or initrd configuration. Use the same pkgs for the compiler
  # and runtime so generated helper paths are valid inside the guest.
  six = {
    mkService =
      args: import (sixos + "/mkConfiguration/mkService.nix") ({ inherit lib pkgs six; } // args);
    util = {
      infuse = ((import infuse) { inherit lib; }).v1.infuse;
      execline = import (sixos + "/util/execline/default.nix") {
        inherit lib pkgs;
        inherit (pkgs) execline;
        toPrettyTry = lib.generators.toPretty;
      };
      depot = import (sixos + "/util/depot/default.nix") {
        inherit lib;
        inherit (pkgs) execline s6-portable-utils writeScript;
        inherit (pkgs.stdenv.hostPlatform) system;
      };
    };
  };
  named =
    name: drv:
    assert builtins.match "[a-z][a-z0-9-]*" name != null;
    drv.overrideAttrs (old: {
      passthru = old.passthru // {
        spath = [ name ];
      };
    });
  mkOneshot =
    name:
    {
      up,
      down ? null,
      after ? [ ],
      timeout-up ? 10000,
    }:
    named name (
      import (sixos + "/mkConfiguration/mkOneshot.nix") {
        inherit
          lib
          six
          up
          down
          timeout-up
          ;
        passthru = { inherit after; };
      }
    );
  mkLongrun =
    name:
    {
      run,
      after ? [ ],
    }:
    named name (
      six.mkService {
        type = "longrun";
        passthru = { inherit after; };
        extraCommands = ''
          ln -s ${lib.escapeShellArg run} "$out/run"
        '';
      }
    );
  compile =
    services:
    let
      bundle = named "default" (
        import (sixos + "/mkConfiguration/mkBundle.nix") {
          inherit lib six;
          passthru.after = services;
        }
      );
      names = map (service: lib.concatStringsSep "." service.spath) (services ++ [ bundle ]);
    in
    assert lib.length names == lib.length (lib.unique names);
    pkgs.runCommand "six-guest-services" { nativeBuildInputs = [ pkgs.s6-rc ]; } ''
      mkdir source
      ${lib.concatMapStringsSep "\n" (service: ''
        cp -a ${service} source/${lib.escapeShellArg (lib.concatStringsSep "." service.spath)}
      '') (services ++ [ bundle ])}
      s6-rc-compile "$out" source
    '';
in
{
  inherit mkOneshot mkLongrun compile;
}
