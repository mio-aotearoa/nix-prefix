{
  pkgs,
  src,
  goos,
  goarch,
  # Microarchitecture level; the values follow gvx's own release matrix
  # (.github/workflows/release.yml).
  goamd64 ? "v2",
  goarm64 ? if goos == "windows" then "v8.1" else "v8.0",
  # Name of the produced binary. Android needs librungvx.so so PackageManager
  # extracts it into the executable native library directory
  # (gvx docs/components/android.md).
  exe ? "rungvx",
  vendorHash ? "sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=",
}:
# rungvx cross-built for one host OS/architecture. buildGoModule only vendors
# the modules; the cross build is explicit because it always pins GOOS to the
# build host.
pkgs.buildGoModule {
  pname = "rungvx-${goos}-${goarch}";
  version = "0-unstable";
  inherit src vendorHash;
  subPackages = [ "cmd/rungvx" ];
  doCheck = false;

  buildPhase = ''
    runHook preBuild
    mkdir -p "$out/bin"
    GOOS=${goos} GOARCH=${goarch} GOAMD64=${goamd64} GOARM64=${goarm64} CGO_ENABLED=0 \
      go build -pgo=off -trimpath -ldflags='-s -w -buildid=' \
        -o "$out/bin/${exe}" ./cmd/rungvx
    runHook postBuild
  '';
  # buildGoModule's install phase would copy $GOPATH/bin; we wrote $out directly.
  installPhase = ''
    runHook preInstall
    runHook postInstall
  '';

  # Static Go binaries: nothing to patch or strip.
  dontFixup = true;
}
