#!/usr/bin/env bash
set -euo pipefail

# Deterministic orchestration for the preserved WoW 1.0.0.3980 installer lane.
# This script never modifies immutable source media and never performs CPU tuning.

ROOT=${ROOT:-/mnt/data}
STATE=${STATE:-$ROOT/wow-v1-install-state}
PART_GLOB=${PART_GLOB:-$ROOT/WoW-1.0.0.3980-enUS.iso.part-*}
ISO=${ISO:-$STATE/WoW-1.0.0.3980-enUS.iso}
MEDIA=${MEDIA:-$STATE/media-original}
REPAIRED=${REPAIRED:-$STATE/media-repaired-v1}
PREFIX=${PREFIX:-$STATE/wine-prefix}
EVIDENCE=${EVIDENCE:-$STATE/evidence}
RUNNER=${RUNNER:-$ROOT/ia32-kernel-handoff/run-tcg-wow-installer-start-v13.sh}

ISO_SHA256=4a237e2a3a4eed78024681c48979492e80d230c6bcad0a881dbb552449361e57
ORIGINAL_INSTALLER_SHA256=a68ace8ae65249d3746b95d43d8f11fd497431ba6056b0e57e337601b5c8158b
ORIGINAL_TOME3_SHA256=2f20692c6163ed52d0718ffe4afcc9340570284cd373ee65ebfb50bcb2847c50
REPAIRED_TOME3_SHA256=0425fb34d51de1388063ad23ec806b7802d7f687effc9cfb85d75de8d6fbf175

mkdir -p "$STATE" "$EVIDENCE"
log(){ printf '[wow-v1] %s\n' "$*" | tee -a "$EVIDENCE/install.log"; }
sha(){ sha256sum "$1" | awk '{print $1}'; }
require_hash(){ local f=$1 want=$2 got; got=$(sha "$f"); [[ $got == "$want" ]] || { log "HASH FAIL $f expected=$want got=$got"; exit 20; }; log "HASH PASS $f $got"; }

# Hard safety invariant: do not permit this lane to tune host/guest clocks or voltage.
for cmd in cpupower turbostat wrmsr rdmsr x86_energy_perf_policy; do
  if grep -R -E "(^|[^[:alnum:]_])${cmd}([^[:alnum:]_]|$)" "$ROOT/ia32-kernel-handoff" 2>/dev/null | grep -v NO-OVERCLOCK-POLICY.md >/dev/null; then
    log "Refusing to run: CPU tuning command found in installer harness: $cmd"; exit 21
  fi
done

if [[ ! -f "$ISO" ]]; then
  log "Reconstructing ISO from immutable split parts"
  cat $PART_GLOB > "$ISO"
fi
require_hash "$ISO" "$ISO_SHA256"

# Extraction and the isolated Tome3 repair are delegated to separately reviewable helpers.
# They must be idempotent and must write only under STATE.
EXTRACT_HELPER=${EXTRACT_HELPER:-$ROOT/ia32-kernel-handoff/extract-wow-v1-media.sh}
REPAIR_HELPER=${REPAIR_HELPER:-$ROOT/ia32-kernel-handoff/repair-wow-v1-tome3.py}
[[ -x "$EXTRACT_HELPER" ]] || { log "Missing executable extraction helper: $EXTRACT_HELPER"; exit 22; }
[[ -f "$REPAIR_HELPER" ]] || { log "Missing repair helper: $REPAIR_HELPER"; exit 23; }

if [[ ! -f "$MEDIA/Installer.exe" ]]; then
  "$EXTRACT_HELPER" "$ISO" "$MEDIA"
fi
require_hash "$MEDIA/Installer.exe" "$ORIGINAL_INSTALLER_SHA256"
require_hash "$MEDIA/Installer Tome 3.mpq" "$ORIGINAL_TOME3_SHA256"

if [[ ! -f "$REPAIRED/Installer Tome 3.mpq" ]] || [[ $(sha "$REPAIRED/Installer Tome 3.mpq") != "$REPAIRED_TOME3_SHA256" ]]; then
  rm -rf "$REPAIRED"
  cp -a "$MEDIA" "$REPAIRED"
  python3 "$REPAIR_HELPER" "$REPAIRED/Installer Tome 3.mpq"
fi
require_hash "$REPAIRED/Installer Tome 3.mpq" "$REPAIRED_TOME3_SHA256"

[[ -x "$RUNNER" ]] || { log "Missing v13 runner: $RUNNER"; exit 24; }

export WOW_MEDIA="$REPAIRED"
export WINEPREFIX="$PREFIX"
export WOW_INSTALL_EVIDENCE="$EVIDENCE"
log "Launching v13 installer; repaired media verified and immutable originals untouched"
exec "$RUNNER"
