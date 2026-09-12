#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage:
  trinity-wow335-client-data.sh <client-root> <tools-dir> <output-dir>

Arguments:
  client-root  User-supplied World of Warcraft 3.3.5a (build 12340) client root.
  tools-dir    Directory containing mapextractor, vmap4extractor, vmap4assembler,
               and mmaps_generator built from the locked TrinityCore source.
  output-dir   Empty/new directory that will receive admitted server data and evidence.
EOF
}

if [[ $# -ne 3 ]]; then
  usage >&2
  exit 64
fi

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"
LOCK="$REPO_ROOT/CLIENT-DATA-TARGET.lock"
[[ -r "$LOCK" ]] || { echo "Missing target lock: $LOCK" >&2; exit 1; }
# shellcheck disable=SC1090
source "$LOCK"

CLIENT_DIR="$(readlink -f -- "$1")"
TOOLS_DIR="$(readlink -f -- "$2")"
OUTPUT_DIR="$(readlink -m -- "$3")"

[[ -d "$CLIENT_DIR/Data" ]] || { echo "Client root has no Data directory: $CLIENT_DIR" >&2; exit 1; }
[[ "$CLIENT_DATA_POLICY" == "user-supplied-client-only" ]]
[[ "$CLIENT_BUILD" == "12340" ]]
[[ "$CORE_COMMIT" == "f5f9bac4fa74da42e2dce419309362aede578e9d" ]]
[[ "$CORE_TREE" == "39b1b4e92c9efc254a239645d1a6478360c8df54" ]]

MAPEXTRACTOR="$TOOLS_DIR/mapextractor"
VMAP4EXTRACTOR="$TOOLS_DIR/vmap4extractor"
VMAP4ASSEMBLER="$TOOLS_DIR/vmap4assembler"
MMAPS_GENERATOR="$TOOLS_DIR/mmaps_generator"
for tool in "$MAPEXTRACTOR" "$VMAP4EXTRACTOR" "$VMAP4ASSEMBLER" "$MMAPS_GENERATOR"; do
  [[ -x "$tool" ]] || { echo "Missing executable extractor: $tool" >&2; exit 1; }
done

WOW_EXE="$(find "$CLIENT_DIR" -maxdepth 1 -type f -iname 'wow.exe' -print -quit)"
[[ -n "$WOW_EXE" ]] || { echo "Cannot find Wow.exe in client root: $CLIENT_DIR" >&2; exit 1; }

# The pinned upstream extractor writes these directories into the client root.
# Refuse to overwrite pre-existing output.
for generated in Buildings Cameras dbc maps mmaps vmaps; do
  if [[ -e "$CLIENT_DIR/$generated" ]]; then
    echo "Refusing to overwrite existing client extraction path: $CLIENT_DIR/$generated" >&2
    exit 1
  fi
done

if [[ -e "$OUTPUT_DIR" ]] && find "$OUTPUT_DIR" -mindepth 1 -print -quit | grep -q .; then
  echo "Output directory must be empty or absent: $OUTPUT_DIR" >&2
  exit 1
fi
mkdir -p "$OUTPUT_DIR/logs" "$OUTPUT_DIR/data"

sha256sum "$MAPEXTRACTOR" "$VMAP4EXTRACTOR" "$VMAP4ASSEMBLER" "$MMAPS_GENERATOR" \
  > "$OUTPUT_DIR/toolchain.sha256"
sha256sum "$WOW_EXE" > "$OUTPUT_DIR/client-executable.sha256"

run_logged() {
  local name="$1"
  shift
  (
    cd "$CLIENT_DIR"
    "$@"
  ) 2>&1 | tee "$OUTPUT_DIR/logs/$name.log"
}

run_logged mapextractor "$MAPEXTRACTOR"
for required in dbc maps; do
  [[ -d "$CLIENT_DIR/$required" ]]
  find "$CLIENT_DIR/$required" -type f -print -quit | grep -q .
done

run_logged vmap4extractor "$VMAP4EXTRACTOR"
[[ -d "$CLIENT_DIR/Buildings" ]]
mkdir "$CLIENT_DIR/vmaps"
run_logged vmap4assembler "$VMAP4ASSEMBLER" Buildings vmaps
find "$CLIENT_DIR/vmaps" -type f -print -quit | grep -q .

mkdir "$CLIENT_DIR/mmaps"
run_logged mmaps_generator "$MMAPS_GENERATOR"
find "$CLIENT_DIR/mmaps" -type f -print -quit | grep -q .

for required in $REQUIRED_DATA_DIRS; do
  cp -a "$CLIENT_DIR/$required" "$OUTPUT_DIR/data/"
done
if [[ -d "$CLIENT_DIR/Cameras" ]]; then
  cp -a "$CLIENT_DIR/Cameras" "$OUTPUT_DIR/data/"
fi

for required in $REQUIRED_DATA_DIRS; do
  [[ -d "$OUTPUT_DIR/data/$required" ]]
  find "$OUTPUT_DIR/data/$required" -type f -print -quit | grep -q .
done
if find "$OUTPUT_DIR/data" -type l -print -quit | grep -q .; then
  echo "Symlink found in admitted client-data tree; refusing non-self-contained output." >&2
  exit 1
fi

(
  cd "$OUTPUT_DIR/data"
  find dbc maps vmaps mmaps -type f -print0 \
    | LC_ALL=C sort -z \
    | xargs -0 -r sha256sum
) > "$OUTPUT_DIR/SHA256SUMS"
[[ -s "$OUTPUT_DIR/SHA256SUMS" ]]

DATASET_MANIFEST_SHA256="$(sha256sum "$OUTPUT_DIR/SHA256SUMS" | awk '{print $1}')"
CLIENT_EXE_SHA256="$(awk '{print $1}' "$OUTPUT_DIR/client-executable.sha256")"
FILE_COUNT="$(find "$OUTPUT_DIR/data" -type f | wc -l | tr -d ' ')"
TOTAL_BYTES="$(find "$OUTPUT_DIR/data" -type f -printf '%s\n' | awk '{s += $1} END {print s + 0}')"
GENERATED_UTC="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

cat > "$OUTPUT_DIR/ADMISSION.env" <<EOF
result=PASS
client_product=$CLIENT_PRODUCT
client_version=$CLIENT_VERSION
client_build=$CLIENT_BUILD
client_executable_sha256=$CLIENT_EXE_SHA256
core_commit=$CORE_COMMIT
core_tree=$CORE_TREE
upstream_extractor_blob_sha=$UPSTREAM_EXTRACTOR_BLOB_SHA
required_data_dirs=$REQUIRED_DATA_DIRS
dataset_manifest_sha256=$DATASET_MANIFEST_SHA256
file_count=$FILE_COUNT
total_bytes=$TOTAL_BYTES
client_data_policy=$CLIENT_DATA_POLICY
generated_utc=$GENERATED_UTC
EOF

cat <<EOF
CLIENT_DATA_ADMISSION=PASS
Output: $OUTPUT_DIR
Manifest SHA256: $DATASET_MANIFEST_SHA256
Files: $FILE_COUNT
Bytes: $TOTAL_BYTES

Generated extractor directories remain in the client root by design. They were not deleted automatically.
Verify the admitted copy with:
  (cd "$OUTPUT_DIR/data" && sha256sum -c ../SHA256SUMS)
EOF
