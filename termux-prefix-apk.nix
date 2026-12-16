{
  pkgs,
  androidPkgs,
  source,
}:
# Termux fork for the rebuild-the-world (nix-prefix) own-app track.
# Application id nix3a.prefix — distinct from gvx/rootless n.n3a and from stock
# com.termux. No gvx guest: normal Termux sessions + Bionic bootstrap, then
# install nix-prefix under /data/data/nix3a.prefix/files/nix.
# Gradle deps: termux-prefix-deps.json (refresh with
#   nix build 'path:.#nix-prefix-apk.mitmCache.updateScript' && ./result).
let
  androidComposition = androidPkgs.androidenv.composeAndroidPackages {
    platformVersions = [ "36" ];
    buildToolsVersions = [
      "36.0.0"
      "35.0.0"
    ];
    ndkVersions = [ "29.0.14206865" ];
    includeNDK = true;
    includeEmulator = false;
    includeSystemImages = false;
  };
  sdk = "${androidComposition.androidsdk}/libexec/android-sdk";
  gradle = pkgs.gradle_8;
  # Matches patches/termux-prefix/0002-bootstrap-aarch64-only.patch (apt-android-7).
  bootstrapAarch64 = pkgs.fetchurl {
    url = "https://github.com/termux/termux-packages/releases/download/bootstrap-2026.02.12-r1%2Bapt.android-7/bootstrap-aarch64.zip";
    sha256 = "ea2aeba8819e517db711f8c32369e89e7c52cee73e07930ff91185e1ab93f4f3";
  };
in
pkgs.stdenv.mkDerivation (finalAttrs: {
  pname = "nix-prefix-apk";
  version = "0.118.0";

  src = source;

  nativeBuildInputs = [
    gradle
    pkgs.zip
  ];

  # Same recorded deps as the gvx Termux tree cover the base app modules.
  mitmCache = gradle.fetchDeps {
    pkg = finalAttrs.finalPackage;
    data = ./termux-prefix-deps.json;
  };

  __darwinAllowLocalNetworking = true;

  env = {
    ANDROID_HOME = sdk;
    ANDROID_SDK_ROOT = sdk;
    TERMUX_SPLIT_APKS_FOR_DEBUG_BUILDS = "0";
  };

  gradleFlags = [
    "-Pandroid.aapt2FromMavenOverride=${sdk}/build-tools/36.0.0/aapt2"
    "-Dorg.gradle.jvmargs=-Xmx6g"
  ];
  gradleBuildTask = ":app:assembleDebug";
  gradleUpdateTask = ":app:assembleDebug";

  preBuild = ''
    export ANDROID_USER_HOME=$TMPDIR/android-home
    mkdir -p app/src/main/cpp
    # Prefetch so downloadBootstraps does not hit the network in the sandbox.
    cp ${bootstrapAarch64} app/src/main/cpp/bootstrap-aarch64.zip
  '';

  installPhase = ''
    runHook preInstall
    install -Dm644 app/build/outputs/apk/debug/*.apk -t $out
    runHook postInstall
  '';
})
