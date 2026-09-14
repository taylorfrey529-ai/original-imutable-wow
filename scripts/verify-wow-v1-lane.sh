#!/usr/bin/env bash
set -euo pipefail
ROOT=${ROOT:-/mnt/data}
STATE=${STATE:-$ROOT/wow-v1-install-state}
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
fail=0
check(){ if "$@"; then printf 'PASS %s\n' "$*"; else printf 'FAIL %s\n' "$*"; fail=1; fi; }
check command -v sha256sum
check command -v python3
if command -v 7z >/dev/null 2>&1 || command -v bsdtar >/dev/null 2>&1; then echo 'PASS ISO extractor'; else echo 'FAIL ISO extractor (need 7z or bsdtar)'; fail=1; fi
check test -x "$SCRIPT_DIR/extract-wow-v1-media.sh"
check test -f "$SCRIPT_DIR/repair-wow-v1-tome3.py"
check test -x "$SCRIPT_DIR/run-wow-v1-v13.sh"
check test -x "$SCRIPT_DIR/watch-wow-v1-install.sh"
if [[ -f "$ROOT/ia32-kernel-handoff/run-tcg-wow-installer-start-v13.sh" ]]; then
  echo 'PASS proven v13 harness present'
else
  echo 'BLOCKED proven v13 harness absent'
  fail=1
fi
if [[ -f "$STATE/media-repaired-v1/Installer Tome 3.mpq" ]]; then
  got=$(sha256sum "$STATE/media-repaired-v1/Installer Tome 3.mpq" | awk '{print $1}')
  [[ $got == 0425fb34d51de1388063ad23ec806b7802d7f687effc9cfb85d75de8d6fbf175 ]] && echo 'PASS repaired Tome3 hash' || { echo "FAIL repaired Tome3 hash=$got"; fail=1; }
fi
exit "$fail"
