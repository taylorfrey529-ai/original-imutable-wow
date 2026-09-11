#!/usr/bin/env bash
set -euo pipefail

CACHE=${1:-development/offline-deps}
DEBS="$CACHE/debs"
SUMS="$CACHE/SHA256SUMS"

[[ $(id -u) -eq 0 ]] || {
  echo 'Run as root.' >&2
  exit 2
}

[[ -d "$DEBS" && -f "$SUMS" ]] || {
  echo "Offline dependency cache is incomplete: $CACHE" >&2
  exit 3
}

. /etc/os-release
[[ ${ID:-} == debian && ${VERSION_CODENAME:-} == trixie ]] || {
  echo "This cache is locked to Debian Trixie; found ${PRETTY_NAME:-unknown}." >&2
  exit 4
}

[[ $(dpkg --print-architecture) == amd64 ]] || {
  echo "This cache is locked to amd64; found $(dpkg --print-architecture)." >&2
  exit 5
}

(
  cd "$DEBS"
  sed 's#  #  #' ../SHA256SUMS | sha256sum -c -
)

for deb in "$DEBS"/*.deb; do
  pkg=$(dpkg-deb -f "$deb" Package)
  ver=$(dpkg-deb -f "$deb" Version)
  arch=$(dpkg-deb -f "$deb" Architecture)
  [[ $arch == amd64 ]] || {
    echo "Unexpected architecture in $(basename "$deb"): $arch" >&2
    exit 6
  }
  case "$pkg" in
    libboost-*) [[ $ver == 1.83.0-4.2 ]] || exit 7 ;;
    libncurses-dev) [[ $ver == 6.5+20250216-2 ]] || exit 7 ;;
    libreadline-dev) [[ $ver == 8.2-6 ]] || exit 7 ;;
    *) echo "Unexpected package in locked cache: $pkg" >&2; exit 8 ;;
  esac
done

dpkg -i "$DEBS"/*.deb
ldconfig

failed=0
for lib in filesystem locale program_options regex thread; do
  if [[ -e "/usr/lib/x86_64-linux-gnu/libboost_${lib}.so" ]]; then
    echo "PASS libboost_${lib}.so"
  else
    echo "FAIL libboost_${lib}.so"
    failed=1
  fi
done

if [[ -f /usr/include/readline/readline.h && -f /usr/include/readline/history.h ]]; then
  echo 'PASS libreadline-dev headers'
else
  echo 'FAIL libreadline-dev headers'
  failed=1
fi

exit "$failed"
