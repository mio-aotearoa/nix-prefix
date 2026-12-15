{
  pkgs,
  androidPkgs,
  source,
  rungvx,
  guestArchive,
}:
# The patched Termux app (see patches/termux and termux-plugins, with
# Termux:API, Termux:GUI and Termux:X11 merged in) with rungvx and the guest
# image bundled. Gradle dependencies come from termux-deps.json; refresh it
# with:  nix build 'path:.#termux-apk.mitmCache.updateScript' && ./result
let
  androidComposition = androidPkgs.androidenv.composeAndroidPackages {
    platformVersions = [ "36" ];
    buildToolsVersions = [
      "36.0.0"
      "35.0.0" # AGP's androidJdkImage transform wants it
    ];
    ndkVersions = [ "29.0.14206865" ];
    # Termux:X11's X server builds with the CMake that AGP picks by default.
    cmakeVersions = [ "3.22.1" ];
    includeNDK = true;
    includeEmulator = false;
    includeSystemImages = false;
  };
  sdk = "${androidComposition.androidsdk}/libexec/android-sdk";
  gradle = pkgs.gradle_8; # AGP 8.13 breaks on Gradle >= 9.6
in
pkgs.stdenv.mkDerivation (finalAttrs: {
  pname = "guest-terminal";
  version = "0.118.0";

  src = source;

  nativeBuildInputs = [
    gradle
    # Termux:X11's native build runs these.
    pkgs.bison
    pkgs.gnupatch
    pkgs.python3
    pkgs.zip
  ];

  mitmCache = gradle.fetchDeps {
    pkg = finalAttrs.finalPackage;
    data = ./termux-deps.json;
  };

  __darwinAllowLocalNetworking = true;

  env = {
    ANDROID_HOME = sdk;
    ANDROID_SDK_ROOT = sdk;
    # One universal APK instead of per-ABI splits.
    TERMUX_SPLIT_APKS_FOR_DEBUG_BUILDS = "0";
  };

  gradleFlags = [
    # The aapt2 that AGP downloads from Maven is a generic-Linux binary.
    "-Pandroid.aapt2FromMavenOverride=${sdk}/build-tools/36.0.0/aapt2"
    # The guest archive is packed into the APK as an asset.
    "-Dorg.gradle.jvmargs=-Xmx6g"
  ];
  gradleBuildTask = ":app:assembleDebug";
  # nixDownloadDeps resolves every configuration, including Android-test ones
  # that cannot resolve across projects; record what the real build fetches.
  gradleUpdateTask = ":app:assembleDebug";

  preBuild = ''
    export ANDROID_USER_HOME=$TMPDIR/android-home
    mkdir -p app/src/main/jniLibs/arm64-v8a app/src/main/assets
    cp ${rungvx}/bin/librungvx.so app/src/main/jniLibs/arm64-v8a/librungvx.so
    cp ${guestArchive} app/src/main/assets/guest.tar
    # The keyboard layouts of Termux:X11's X server (GuestBridge unpacks them).
    xkb="$PWD/app/src/main/assets/xkb.zip"
    (cd ${pkgs.xkeyboard_config}/share/X11/xkb && zip -qr -X "$xkb" .)
  '';

  installPhase = ''
    runHook preInstall
    install -Dm644 app/build/outputs/apk/debug/*.apk -t $out
    runHook postInstall
  '';
})
