{
  pkgs,
  androidPkgs,
  source,
  pname,
  # Recorded Gradle deps for this host APK (no plugin merge).
  depsJson,
}:
# Stock-style Termux host shell (bootstrap kept, no gvx guest). Used for
# android-prefix-app (nix3a.prefix) and android-rootless-app (n.n3a).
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
  inherit pname;
  version = "0.118.0";

  src = source;

  nativeBuildInputs = [
    gradle
    pkgs.zip
  ];

  mitmCache = gradle.fetchDeps {
    pkg = finalAttrs.finalPackage;
    data = depsJson;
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
