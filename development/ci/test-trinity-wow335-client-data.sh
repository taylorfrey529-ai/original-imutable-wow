#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
UNDER_TEST="$REPO_ROOT/development/ci/trinity-wow335-client-data.sh"

bash -n "$UNDER_TEST"
# shellcheck disable=SC1091
source "$REPO_ROOT/CLIENT-DATA-TARGET.lock"
[[ "$CLIENT_VERSION" == "3.3.5a" ]]
[[ "$CLIENT_BUILD" == "12340" ]]
[[ "$CORE_COMMIT" == "f5f9bac4fa74da42e2dce419309362aede578e9d" ]]
[[ "$CORE_TREE" == "39b1b4e92c9efc254a239645d1a6478360c8df54" ]]
[[ "$UPSTREAM_EXTRACTOR_BLOB_SHA" == "58c3d690eba28363d500507ab1f4fe08c4d601a3" ]]
[[ "$REQUIRED_DATA_DIRS" == "dbc maps vmaps mmaps" ]]
[[ "$CLIENT_DATA_POLICY" == "user-supplied-client-only" ]]

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
CLIENT="$TMP/client"
TOOLS="$TMP/tools"
OUTPUT="$TMP/output"
mkdir -p "$CLIENT/Data" "$TOOLS"
printf 'fixture-wow-exe\n' > "$CLIENT/Wow.exe"

cat > "$TOOLS/mapextractor" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
mkdir -p dbc maps Cameras
printf 'dbc-fixture\n' > dbc/fixture.dbc
printf 'map-fixture\n' > maps/fixture.map
printf 'camera-fixture\n' > Cameras/fixture.cam
EOF

cat > "$TOOLS/vmap4extractor" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
mkdir -p Buildings
printf 'building-fixture\n' > Buildings/fixture.bin
EOF

cat > "$TOOLS/vmap4assembler" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
[[ $# -eq 2 ]]
[[ "$1" == "Buildings" ]]
mkdir -p "$2"
printf 'vmap-fixture\n' > "$2/fixture.vmap"
EOF

cat > "$TOOLS/mmaps_generator" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
mkdir -p mmaps
printf 'mmap-fixture\n' > mmaps/fixture.mmap
EOF
chmod +x "$TOOLS"/*

bash "$UNDER_TEST" "$CLIENT" "$TOOLS" "$OUTPUT"

grep -Fx 'result=PASS' "$OUTPUT/ADMISSION.env"
grep -Fx 'client_build=12340' "$OUTPUT/ADMISSION.env"
grep -Fx "core_commit=$CORE_COMMIT" "$OUTPUT/ADMISSION.env"
grep -Fx "core_tree=$CORE_TREE" "$OUTPUT/ADMISSION.env"
grep -Fx "upstream_extractor_blob_sha=$UPSTREAM_EXTRACTOR_BLOB_SHA" "$OUTPUT/ADMISSION.env"
grep -Fx 'required_data_dirs=dbc maps vmaps mmaps' "$OUTPUT/ADMISSION.env"
grep -Fx 'client_data_policy=user-supplied-client-only' "$OUTPUT/ADMISSION.env"

for dir in dbc maps vmaps mmaps; do
  [[ -d "$OUTPUT/data/$dir" ]]
  find "$OUTPUT/data/$dir" -type f -print -quit | grep -q .
done
[[ -f "$OUTPUT/data/Cameras/fixture.cam" ]]
[[ ! -L "$OUTPUT/data" ]]
(
  cd "$OUTPUT/data"
  sha256sum -c ../SHA256SUMS
)

# A second run must fail closed rather than overwrite generated client paths.
if bash "$UNDER_TEST" "$CLIENT" "$TOOLS" "$TMP/second-output" >/dev/null 2>&1; then
  echo 'Expected second extraction attempt to fail closed on pre-existing generated paths.' >&2
  exit 1
fi

# A client root without Wow.exe must also be rejected.
BAD_CLIENT="$TMP/bad-client"
mkdir -p "$BAD_CLIENT/Data"
if bash "$UNDER_TEST" "$BAD_CLIENT" "$TOOLS" "$TMP/bad-output" >/dev/null 2>&1; then
  echo 'Expected missing Wow.exe input to be rejected.' >&2
  exit 1
fi

echo 'CLIENT_DATA_GATE_CONTRACT=PASS'
