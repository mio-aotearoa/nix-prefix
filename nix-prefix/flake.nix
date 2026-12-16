{
  description = "Prefixed Nix stores + Home Manager for Termux (pure dramforever Stage 1 -> Stage 2, Android Bionic + fixed armv8.2-a) and rootless iOS (/var/jb)";

  nixConfig = {
    extra-substituters = [ "https://prefix.cachix.org" ];
    extra-trusted-public-keys = [ "prefix.cachix.org-1:kxW9psUOK2149rGlsQCQ3uD/17460lMtjZxMfOhV9o4=" ];
  };

  inputs = {
    # Package-only unstable channel (faster than nixos-unstable; best for project flakes).
    nixpkgs.url = "https://channels.nixos.org/nixpkgs-unstable/nixexprs.tar.zst";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      home-manager,
    }:
    let
      lib = nixpkgs.lib;
      home-managerSrc = home-manager.outPath;
      platforms = import ./platforms.nix { inherit lib; };
      forSystems = lib.genAttrs [
        "aarch64-darwin"
        "aarch64-linux"
        "x86_64-linux"
        "x86_64-darwin"
      ];
      linuxSystems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
    in
    {
      # Reusable library helpers for Bionic + fixed Android aarch64 ISA (armv8.2-a)
      lib = {
        inherit (platforms)
          androidAarch64GccArch
          supportedArchs
          mkTargetSystem
          mkTermuxPkgs
          ;

        # Termux:API / Termux:GUI helpers (shims + doctor scripts).
        # Usage: nix-prefix.lib.termuxIntegration.mkTermuxApiTools pkgs
        termuxIntegration = import ./home-manager/termux-integration.nix { inherit lib; };
      };

      # Reusable Home Manager modules for Termux
      homeManagerModules = {
        # Prefixed Nix env + API/GUI helpers + apt + runit services.
        termux = import ./home-manager/termux.nix;
        # Apt/pkg management only (also included by `termux`).
        termuxPackages = import ./home-manager/termux-packages.nix;
        # Termux runit (termux-services); imports termuxPackages.
        termuxServices = import ./home-manager/termux-services.nix;
        default = self.homeManagerModules.termux;
      };

      packages = forSystems (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          isLinux = pkgs.stdenv.hostPlatform.isLinux;
          termuxBootstrap = import ./bootstrap.nix { inherit pkgs; };
          iosToolkit = import ./ios/toolkit.nix { inherit pkgs; };
          bionicAarch64Pkgs = platforms.mkTermuxPkgs {
            nixpkgs = nixpkgs.outPath;
            localSystem = system;
            arch = "aarch64";
          };
        in
        {
          # Device installer scripts and configuration, without a Nix closure.
          ios-toolkit = iosToolkit;
        }
        // lib.optionalAttrs (system == "aarch64-darwin") (
          let
            iosBootstrap = import ./ios/bootstrap.nix { inherit pkgs; };
          in
          {
            # Rootless iOS bootstrap research outputs; host is Apple Silicon macOS.
            ios-nix-stage1 = iosBootstrap.nixStage1;
            ios-installer = iosBootstrap.installer;
          }
        )
        // lib.optionalAttrs isLinux {
          # Flavor 1 (dramforever Stage 1): host Nix compiled for /data/data/com.termux/files/nix/store
          nix-stage1 = termuxBootstrap.nixStage1;

          # Smoke-test Bionic aarch64 armv8.2-a package (verifies Android NDK r27 Clang + Bionic linker64)
          bionic-hello-aarch64 = bionicAarch64Pkgs.hello;
        }
        # Flavor 2 (dramforever Stage 2): pure prefixed Bionic installers (fixed ISA per arch).
        # Only exposed when builtins.storeDir is the Termux store — otherwise flake
        # check / normal `nix build` would throw. Use `./build.sh` or
        # `./scripts/build-stage2.sh` (prefixed --store).
        // lib.optionalAttrs (
          isLinux && builtins.storeDir == "/data/data/com.termux/files/nix/store"
        ) {
          termux-installer = termuxBootstrap.default;
          termux-installer-aarch64 = termuxBootstrap.installer.aarch64;
          termux-installer-armv7l = termuxBootstrap.installer.armv7l;
          termux-installer-x86_64 = termuxBootstrap.installer.x86_64;
          termux-installer-i686 = termuxBootstrap.installer.i686;
        }
        // {
          default =
            if system == "aarch64-darwin" then
              self.packages.${system}.ios-nix-stage1
            else if isLinux then
              self.packages.${system}.nix-stage1
            else
              pkgs.hello;
        }
      );

      checks = lib.genAttrs linuxSystems (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          termuxBootstrap = import ./bootstrap.nix { inherit pkgs; };
          bionicAarch64Pkgs = platforms.mkTermuxPkgs {
            nixpkgs = nixpkgs.outPath;
            localSystem = system;
            arch = "aarch64";
          };
          bionicAarch64Probe = bionicAarch64Pkgs.stdenv.mkDerivation {
            name = "bionic-aarch64-armv82-probe";
            dontUnpack = true;
            buildPhase = ''
              cat > probe.c << 'EOF'
              #include <stdio.h>
              #include <stdatomic.h>
              #include <sys/utsname.h>
              #ifndef __BIONIC__
              #error "Expected Android Bionic (__BIONIC__ not defined)!"
              #endif
              #ifndef __ARM_FEATURE_ATOMICS
              #error "Expected ARMv8.1/v8.2-A LSE atomics (__ARM_FEATURE_ATOMICS not defined)!"
              #endif
              int main(void) {
                _Atomic int counter = 41;
                int prev = atomic_fetch_add(&counter, 1);
                struct utsname u;
                uname(&u);
                printf("BIONIC_AARCH64_ARMV82_RUN_OK api=%d counter=%d->%d machine=%s\n",
                       __ANDROID_API__, prev, atomic_load(&counter), u.machine);
                return 0;
              }
              EOF
              $CC -O2 -static -no-pie probe.c -o probe
            '';
            installPhase = ''
              mkdir -p $out/bin
              cp probe $out/bin/probe
            '';
          };
          iosToolkit = import ./ios/toolkit.nix { inherit pkgs; };
        in
        {
          ios-toolkit = iosToolkit;

          # Stub pkg/apt: bootstrap vs managed vs foreign cleanup (no Docker).
          termux-packages-unit = import ./tests/termux-packages-unit.nix {
            inherit pkgs home-managerSrc;
          };

          # Same rules via real HM activation as u0_a100 in a QEMU/KVM VM.
          termux-packages-vm = import ./tests/termux-packages-vm.nix {
            inherit pkgs home-managerSrc;
          };

          # Stub sv-enable/sv-disable for termux.services.
          termux-services-unit = import ./tests/termux-services-unit.nix {
            inherit pkgs home-managerSrc;
          };

          vm-test = import ./tests/vm-test.nix {
            inherit pkgs home-managerSrc;
            nixStage1 = termuxBootstrap.nixStage1;
            bionicHelloAarch64 = bionicAarch64Pkgs.hello;
            inherit bionicAarch64Probe;
            termuxBootstrap = termuxBootstrap;
            nixpkgsSrc = nixpkgs.outPath;
            repoSrc = self;
          };
        }
      );

      # Real Termux apt via termux/termux-docker (needs Docker daemon + network).
      apps = forSystems (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          dockerTest = pkgs.writeShellApplication {
            name = "termux-packages-docker-test";
            runtimeInputs = [
              pkgs.coreutils
              pkgs.docker
            ];
            text = builtins.readFile ./tests/termux-packages-docker.sh;
          };
        in
        {
          termux-packages-docker-test = {
            type = "app";
            program = "${dockerTest}/bin/termux-packages-docker-test";
          };
        }
      );

      # Expose locked nixpkgs for `nix flake update` / local import.
      legacyPackages = forSystems (system: nixpkgs.legacyPackages.${system});
    };
}
