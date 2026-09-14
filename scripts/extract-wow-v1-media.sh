#!/usr/bin/env bash
set -euo pipefail
[[ $# -eq 2 ]] || { echo "usage: $0 ISO OUTDIR" >&2; exit 64; }
ISO=$1
OUT=$2
[[ -f "$ISO" ]] || { echo "ISO not found: $ISO" >&2; exit 66; }
mkdir -p "$OUT"
[[ -z "$(find "$OUT" -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null)" ]] || {
  echo "refusing non-empty extraction directory: $OUT" >&2; exit 73;
}
if command -v 7z >/dev/null 2>&1; then
  7z x -y -o"$OUT" "$ISO" >/dev/null
elif command -v bsdtar >/dev/null 2>&1; then
  bsdtar -xf "$ISO" -C "$OUT"
else
  echo "need 7z or bsdtar to extract ISO" >&2
  exit 69
fi
[[ -f "$OUT/Installer.exe" ]] || { echo "Installer.exe missing after extraction" >&2; exit 74; }
[[ -f "$OUT/Installer Tome 3.mpq" ]] || { echo "Installer Tome 3.mpq missing after extraction" >&2; exit 74; }
printf 'extracted=%s\n' "$OUT"
