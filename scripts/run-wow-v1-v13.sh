#!/usr/bin/env bash
set -euo pipefail

ROOT=${ROOT:-/mnt/data}
WOW_MEDIA=${WOW_MEDIA:?WOW_MEDIA must point to repaired installer media}
WINEPREFIX=${WINEPREFIX:?WINEPREFIX must point to durable mutable prefix}
WOW_INSTALL_EVIDENCE=${WOW_INSTALL_EVIDENCE:-$ROOT/wow-v1-install-state/evidence}
V13_HARNESS=${WOW_V13_HARNESS:-$ROOT/ia32-kernel-handoff/run-tcg-wow-installer-start-v13.sh}

mkdir -p "$WOW_INSTALL_EVIDENCE"
log(){ printf '[wow-v1-v13] %s\n' "$*" | tee -a "$WOW_INSTALL_EVIDENCE/v13-runner.log"; }

[[ -f "$WOW_MEDIA/Installer.exe" ]] || { log "missing Installer.exe in WOW_MEDIA=$WOW_MEDIA"; exit 40; }
[[ -f "$WOW_MEDIA/Installer Tome 3.mpq" ]] || { log "missing repaired Tome 3 in WOW_MEDIA=$WOW_MEDIA"; exit 41; }
[[ -x "$V13_HARNESS" ]] || {
  log "BLOCKED: proven v13 harness source is not present at $V13_HARNESS"
  log "Recreate it only if it passes the documented v13 runner contract before use."
  exit 42
}

# No-overclock invariant: this wrapper never invokes CPU clock, voltage, P-state,
# multiplier/BCLK, turbo-limit, or MSR tuning utilities.
export WOW_MEDIA WINEPREFIX WOW_INSTALL_EVIDENCE
log "delegating to proven v13 harness=$V13_HARNESS"
exec "$V13_HARNESS"
