#!/usr/bin/env bash
set -euo pipefail
PID=${1:?usage: $0 QEMU_PID INSTALL_ROOT [INTERVAL]}
ROOT=${2:?usage: $0 QEMU_PID INSTALL_ROOT [INTERVAL]}
INTERVAL=${3:-20}
while kill -0 "$PID" 2>/dev/null; do
  bytes=$(du -sb "$ROOT" 2>/dev/null | awk '{print $1}' || true)
  files=$(find "$ROOT" -type f 2>/dev/null | wc -l | tr -d ' ')
  newest=$(find "$ROOT/Data" -maxdepth 1 -type f -printf '%T@ %f %s\n' 2>/dev/null | sort -nr | head -n1 | cut -d' ' -f2- || true)
  cpu=$(ps -p "$PID" -o %cpu= 2>/dev/null | xargs || true)
  printf '%s pid=%s cpu=%s bytes=%s files=%s newest=%s\n' "$(date -u +%FT%TZ)" "$PID" "${cpu:-?}" "${bytes:-0}" "$files" "${newest:-none}"
  sleep "$INTERVAL"
done
printf '%s PID_EXITED pid=%s\n' "$(date -u +%FT%TZ)" "$PID"
