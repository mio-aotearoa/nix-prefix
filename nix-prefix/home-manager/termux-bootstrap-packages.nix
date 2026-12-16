# Packages present in the stock Termux bootstrap tarball (full dpkg closure).
#
# Source: bootstrap-aarch64.zip from termux-packages release
#   bootstrap-2026.02.12-r1+apt.android-7
# (same pin as termux-host-apk.nix). Extracted from var/lib/dpkg/status.
#
# Seed packages requested by scripts/generate-bootstraps.sh `pull_package`
# (apt path); the list below is that seed plus every transitive Depends:
#   apt bash bzip2 command-not-found coreutils curl dash diffutils findutils
#   gawk grep gzip less procps psmisc sed tar termux-core termux-exec
#   termux-keyring termux-tools util-linux xz-utils ed debianutils dos2unix
#   inetutils lsof nano net-tools patch unzip
#
# Important: bootstrap generation writes dpkg status without apt extended
# states, so every bootstrap package appears as *manually* installed
# (`apt-mark showmanual`). There is no `termux-bootstrap` metapackage yet
# (termux/termux-packages#22127). Do not use showmanual alone to decide what
# is safe to uninstall.
#
# Regenerate (after bumping the bootstrap zip pin):
#   unzip -p bootstrap-aarch64.zip var/lib/dpkg/status \
#     | awk '/^Package:/{print $2}' | sort -u

[
  "apt"
  "attr"
  "bash"
  "bzip2"
  "ca-certificates"
  "command-not-found"
  "coreutils"
  "curl"
  "dash"
  "debianutils"
  "dialog"
  "diffutils"
  "dos2unix"
  "dpkg"
  "ed"
  "findutils"
  "gawk"
  "gpgv"
  "grep"
  "gzip"
  "inetutils"
  "less"
  "libacl"
  "libandroid-glob"
  "libandroid-posix-semaphore"
  "libandroid-selinux"
  "libandroid-support"
  "libassuan"
  "libbz2"
  "libc++"
  "libcap-ng"
  "libcurl"
  "libevent"
  "libgcrypt"
  "libgmp"
  "libgnutls"
  "libgpg-error"
  "libiconv"
  "libidn2"
  "liblz4"
  "liblzma"
  "libmd"
  "libmpfr"
  "libnettle"
  "libnghttp2"
  "libnghttp3"
  "libngtcp2"
  "libnpth"
  "libsmartcols"
  "libssh2"
  "libtirpc"
  "libunbound"
  "libunistring"
  "lsof"
  "nano"
  "ncurses"
  "net-tools"
  "openssl"
  "patch"
  "pcre2"
  "procps"
  "psmisc"
  "readline"
  "resolv-conf"
  "sed"
  "tar"
  "termux-am"
  "termux-am-socket"
  "termux-core"
  "termux-exec"
  "termux-keyring"
  "termux-licenses"
  "termux-tools"
  "unzip"
  "util-linux"
  "xxhash"
  "xz-utils"
  "zlib"
  "zstd"
]
