#!/usr/bin/env bash
set -euo pipefail
[[ $# -eq 2 ]] || { echo "usage: $0 ISO OUTDIR" >&2; exit 64; }
ISO=$1
OUT=$2
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
EXTRACTOR=${EXTRACTOR:-$SCRIPT_DIR/extract-iso9660.py}
[[ -f "$ISO" ]] || { echo "ISO not found: $ISO" >&2; exit 66; }
[[ -f "$EXTRACTOR" ]] || { echo "extractor not found: $EXTRACTOR" >&2; exit 69; }
mkdir -p "$OUT"
[[ -z "$(find "$OUT" -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null)" ]] || {
  echo "refusing non-empty extraction directory: $OUT" >&2; exit 73;
}
python3 "$EXTRACTOR" "$ISO" "$OUT"
[[ -f "$OUT/Installer.exe" ]] || { echo "Installer.exe missing after extraction" >&2; exit 74; }
[[ -f "$OUT/Installer Tome 3.mpq" ]] || { echo "Installer Tome 3.mpq missing after extraction" >&2; exit 74; }
printf 'extracted=%s\n' "$OUT"
