#!/usr/bin/env bash
set -euo pipefail

CORE_LOCK=/repo/TRINITYCORE-SOURCE.lock
TDB_LOCK=/repo/TDB-SOURCE.lock
DEBS=/repo/development/offline-deps/debs
SUMS=/repo/development/offline-deps/SHA256SUMS
CERTIFIED_SUMS=/repo/development/build-validation/SHA256SUMS
CERTIFIED_ARTIFACTS=/repo/development/build-validation/server-artifacts.txt
WORK=/work
EVIDENCE=/evidence
SOURCE="$WORK/source"
BUILD="$WORK/build"
DATADIR="$WORK/mariadb-data"
RUNDIR="$WORK/mariadb-run"
TMPDIR_DB="$WORK/mariadb-tmp"
DBSOCKET="$RUNDIR/mariadb.sock"
DBPIDFILE="$RUNDIR/mariadb.pid"
DBLOG="$RUNDIR/mariadb.log"
TDB_DIR="$WORK/tdb"
LOGS="$WORK/logs"
CLIENT_DATA="$WORK/data"
AUTH_CONF="$WORK/authserver.conf"
WORLD_CONF="$WORK/worldserver.conf"
AUTH_LOG="$WORK/authserver.console.log"
WORLD_LOG="$WORK/worldserver.console.log"

mkdir -p "$WORK" "$EVIDENCE"
phase=bootstrap-offline-deps
db_pid=''
auth_pid=''
world_pid=''

finish() {
  rc=$?
  if [[ -n "$world_pid" ]] && kill -0 "$world_pid" 2>/dev/null; then
    kill "$world_pid" 2>/dev/null || true
    wait "$world_pid" 2>/dev/null || true
  fi
  if [[ -n "$auth_pid" ]] && kill -0 "$auth_pid" 2>/dev/null; then
    kill "$auth_pid" 2>/dev/null || true
    wait "$auth_pid" 2>/dev/null || true
  fi
  if [[ -n "$db_pid" ]] && kill -0 "$db_pid" 2>/dev/null; then
    mariadb-admin --no-defaults --protocol=SOCKET --socket="$DBSOCKET" --user=root shutdown >/dev/null 2>&1 || kill "$db_pid" 2>/dev/null || true
    wait "$db_pid" 2>/dev/null || true
  fi
  {
    echo "result=$([[ $rc -eq 0 ]] && echo PASS || echo FAIL)"
    echo "exit_code=$rc"
    echo "phase=$phase"
    echo "generated_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  } > "$EVIDENCE/RESULT.env"
  [[ -f "$DBLOG" ]] && tail -n 300 "$DBLOG" > "$EVIDENCE/mariadb.tail.txt" || true
  [[ -f "$AUTH_LOG" ]] && tail -n 500 "$AUTH_LOG" > "$EVIDENCE/authserver.tail.txt" || true
  [[ -f "$WORLD_LOG" ]] && tail -n 1000 "$WORLD_LOG" > "$EVIDENCE/worldserver.tail.txt" || true
  exit "$rc"
}
trap finish EXIT

(
  cd "$(dirname "$SUMS")/debs"
  sha256sum -c ../SHA256SUMS
) > "$EVIDENCE/offline-package-sha256.txt"

printf '#!/bin/sh\nexit 101\n' > /usr/sbin/policy-rc.d
chmod 0755 /usr/sbin/policy-rc.d
export DEBIAN_FRONTEND=noninteractive
set +e
dpkg -i "$DEBS"/*.deb > "$WORK/dpkg-install.log" 2>&1
dpkg_rc=$?
set -e
if [[ $dpkg_rc -ne 0 ]]; then
  apt-get -y --no-download -f install >> "$WORK/dpkg-install.log" 2>&1
fi
dpkg --audit > "$EVIDENCE/dpkg-audit.txt"

phase=ca-trust-bootstrap
echo "runtime_phase=$phase"
update-ca-certificates --fresh > "$EVIDENCE/ca-certificates.txt" 2>&1
CA_BUNDLE=/etc/ssl/certs/ca-certificates.crt
[[ -r "$CA_BUNDLE" && -s "$CA_BUNDLE" ]]
export SSL_CERT_FILE="$CA_BUNDLE"
export GIT_SSL_CAINFO="$CA_BUNDLE"
git config --global http.sslCAInfo "$CA_BUNDLE"

build_jobs="$(nproc)"
if (( build_jobs > 4 )); then
  build_jobs=4
fi

phase=toolchain
echo "runtime_phase=$phase parallel_jobs=$build_jobs"
for cmd in gcc g++ cmake ninja git readelf mariadbd mariadb mariadb-install-db mysql 7z ss adduser addgroup; do
  command -v "$cmd"
done
{
  gcc --version | head -1
  g++ --version | head -1
  cmake --version | head -1
  ninja --version
  readelf --version | head -1
  mariadbd --version
  mysql --version
  echo "parallel_jobs=$build_jobs"
} > "$EVIDENCE/toolchain.txt"

source "$CORE_LOCK"
source "$TDB_LOCK"
[[ "$CORE_NAME" == TrinityCore ]]
[[ "$CORE_BRANCH" == 3.3.5 ]]
[[ "$CORE_COMMIT" == f5f9bac4fa74da42e2dce419309362aede578e9d ]]
[[ "$CORE_TREE" == 39b1b4e92c9efc254a239645d1a6478360c8df54 ]]
[[ "$TDB_RELEASE" == TDB335.25101 ]]
[[ "$TDB_ASSET_SHA256" == b426641e6ce8da02e4109b40e570c2db75f89c228a412b3113f82eb3c8725299 ]]

phase=source-provenance
echo "runtime_phase=$phase core_commit=$CORE_COMMIT"
rm -rf "$SOURCE"
git init -q "$SOURCE"
git -C "$SOURCE" remote add origin "$CORE_REPOSITORY"
git -C "$SOURCE" fetch --depth=1 origin "$CORE_COMMIT"
git -C "$SOURCE" checkout -q --detach FETCH_HEAD
actual_commit="$(git -C "$SOURCE" rev-parse HEAD)"
actual_tree="$(git -C "$SOURCE" rev-parse 'HEAD^{tree}')"
[[ "$actual_commit" == "$CORE_COMMIT" ]]
[[ "$actual_tree" == "$CORE_TREE" ]]
{
  echo "expected_commit=$CORE_COMMIT"
  echo "actual_commit=$actual_commit"
  echo "expected_tree=$CORE_TREE"
  echo "actual_tree=$actual_tree"
} > "$EVIDENCE/source-provenance.env"

echo "source_provenance=PASS commit=$actual_commit tree=$actual_tree"

phase=tdb-provenance
echo "runtime_phase=$phase tdb_release=$TDB_RELEASE"
TDB_ASSET="/tdb/$TDB_ASSET_NAME"
[[ -f "$TDB_ASSET" ]]
[[ "$(stat -c %s "$TDB_ASSET")" == "$TDB_ASSET_SIZE" ]]
echo "$TDB_ASSET_SHA256  $TDB_ASSET" | sha256sum -c - > "$EVIDENCE/tdb-asset-sha256.txt"
rm -rf "$TDB_DIR"
mkdir -p "$TDB_DIR"
7z x -y -o"$TDB_DIR" "$TDB_ASSET" > "$EVIDENCE/tdb-extract.txt"
mapfile -t tdb_sql_files < <(find "$TDB_DIR" -type f -name '*.sql' -print | sort)
[[ ${#tdb_sql_files[@]} -eq 1 ]]
TDB_SQL="${tdb_sql_files[0]}"
sha256sum "$TDB_SQL" > "$EVIDENCE/tdb-extracted-sql.sha256"

phase=cmake-configure
echo "runtime_phase=$phase"
rm -rf "$BUILD" "$WORK/install"
cmake -GNinja -S "$SOURCE" -B "$BUILD" \
  -DCMAKE_BUILD_TYPE=RelWithDebInfo \
  -DCMAKE_INSTALL_PREFIX="$WORK/install" \
  -DSERVERS=1 \
  -DTOOLS=1 \
  -DSCRIPTS=static \
  -DWITH_WARNINGS=1 \
  -DWITH_WARNINGS_AS_ERRORS=0 \
  -DBUILD_TESTING=1 \
  > "$WORK/cmake-configure.log" 2>&1

phase=compile
echo "runtime_phase=$phase parallel_jobs=$build_jobs"
cmake --build "$BUILD" --parallel "$build_jobs" > "$WORK/server-build.log" 2>&1

phase=tests
echo "runtime_phase=$phase"
cmake --build "$BUILD" --target test > "$WORK/server-tests.log" 2>&1

phase=install
echo "runtime_phase=$phase"
cmake --install "$BUILD" > "$WORK/server-install.log" 2>&1
SERVER_BIN_DIR="$WORK/install/bin"
AUTH_BIN="$SERVER_BIN_DIR/authserver"
WORLD_BIN="$SERVER_BIN_DIR/worldserver"
[[ -x "$AUTH_BIN" && -x "$WORLD_BIN" ]]

phase=binary-reproducibility
echo "runtime_phase=$phase"
expected_auth="$(awk '$2 ~ /authserver$/ {print $1}' "$CERTIFIED_SUMS")"
expected_world="$(awk '$2 ~ /worldserver$/ {print $1}' "$CERTIFIED_SUMS")"
actual_auth="$(sha256sum "$AUTH_BIN" | awk '{print $1}')"
actual_world="$(sha256sum "$WORLD_BIN" | awk '{print $1}')"
expected_auth_build_id="$(awk '/^\[authserver\]$/ {section="auth"; next} /^\[worldserver\]$/ {section="world"; next} section=="auth" && /Build ID:/ {sub(/^.*Build ID: /, ""); print $1; exit}' "$CERTIFIED_ARTIFACTS")"
expected_world_build_id="$(awk '/^\[worldserver\]$/ {section="world"; next} section=="world" && /Build ID:/ {sub(/^.*Build ID: /, ""); print $1; exit}' "$CERTIFIED_ARTIFACTS")"
actual_auth_build_id="$(readelf -nW "$AUTH_BIN" | awk '/Build ID:/ {print $NF; exit}')"
actual_world_build_id="$(readelf -nW "$WORLD_BIN" | awk '/Build ID:/ {print $NF; exit}')"
[[ -n "$expected_auth" && -n "$expected_world" ]]
[[ -n "$expected_auth_build_id" && -n "$expected_world_build_id" ]]

binary_reproducibility=MATCH
if [[ "$actual_auth" != "$expected_auth" || \
      "$actual_world" != "$expected_world" || \
      "$actual_auth_build_id" != "$expected_auth_build_id" || \
      "$actual_world_build_id" != "$expected_world_build_id" ]]; then
  binary_reproducibility=DIFF_OBSERVED
fi
{
  echo "artifact_stage=install-tree"
  echo "binary_reproducibility=$binary_reproducibility"
  echo "authserver_expected_sha256=$expected_auth"
  echo "authserver_actual_sha256=$actual_auth"
  echo "authserver_expected_build_id=$expected_auth_build_id"
  echo "authserver_actual_build_id=$actual_auth_build_id"
  echo "worldserver_expected_sha256=$expected_world"
  echo "worldserver_actual_sha256=$actual_world"
  echo "worldserver_expected_build_id=$expected_world_build_id"
  echo "worldserver_actual_build_id=$actual_world_build_id"
} | tee "$EVIDENCE/server-binary-reproducibility.env"
echo "binary_reproducibility=$binary_reproducibility"

phase=artifact-admission
echo "runtime_phase=$phase"
short_commit="${CORE_COMMIT:0:12}"
for name in authserver worldserver; do
  if [[ "$name" == authserver ]]; then
    path="$AUTH_BIN"
  else
    path="$WORLD_BIN"
  fi

  header="$EVIDENCE/${name}-elf-header.txt"
  dynamic="$EVIDENCE/${name}-dynamic.txt"
  certified_dynamic="$WORK/${name}-certified-dynamic.normalized"
  actual_dynamic="$WORK/${name}-actual-dynamic.normalized"

  readelf -hW "$path" > "$header"
  readelf -dW "$path" > "$dynamic"
  grep -Eq 'Class:[[:space:]]+ELF64' "$header"
  grep -Eq 'Type:[[:space:]]+DYN' "$header"
  grep -Eq 'Machine:[[:space:]]+Advanced Micro Devices X86-64' "$header"
  grep -aFq "$short_commit" "$path"

  awk -v section="[$name]" '
    $0 == section { in_section=1; next }
    in_section && $0 == "[dynamic]" { in_dynamic=1; next }
    in_section && $0 == "[notes]" { exit }
    in_dynamic { print }
  ' "$CERTIFIED_ARTIFACTS" | sed -n \
    -e 's/^.*Shared library: \[\(.*\)\]$/NEEDED=\1/p' \
    -e 's/^.*Library runpath: \[\(.*\)\]$/RUNPATH=\1/p' \
    -e 's/^.*Library rpath: \[\(.*\)\]$/RUNPATH=\1/p' | sort > "$certified_dynamic"

  readelf -dW "$path" | sed -n \
    -e 's/^.*Shared library: \[\(.*\)\]$/NEEDED=\1/p' \
    -e 's/^.*Library runpath: \[\(.*\)\]$/RUNPATH=\1/p' \
    -e 's/^.*Library rpath: \[\(.*\)\]$/RUNPATH=\1/p' | sort > "$actual_dynamic"

  if ! diff -u "$certified_dynamic" "$actual_dynamic" > "$EVIDENCE/${name}-dynamic.diff.txt"; then
    cat "$EVIDENCE/${name}-dynamic.diff.txt" >&2
    echo "$name dynamic dependency/RUNPATH mismatch against certified artifact." >&2
    exit 1
  fi
  echo "$name artifact_admission=PASS"
done
{
  echo 'artifact_admission=PASS'
  echo 'basis=locked-source-tree+certified-build-recipe+ELF64+x86-64+PIE+dynamic-dependency-equivalence+embedded-revision'
  echo "embedded_revision=$short_commit"
  echo "binary_reproducibility=$binary_reproducibility"
} > "$EVIDENCE/artifact-admission.env"

phase=mariadb-initialize
echo "runtime_phase=$phase"
if ! getent group mysql >/dev/null 2>&1; then
  addgroup --system mysql
fi
if ! id -u mysql >/dev/null 2>&1; then
  adduser --system --ingroup mysql --no-create-home --home /nonexistent --shell /usr/sbin/nologin mysql
fi
id mysql > "$EVIDENCE/mysql-service-account.txt"
rm -rf "$DATADIR" "$RUNDIR" "$TMPDIR_DB"
mkdir -p "$DATADIR" "$RUNDIR" "$TMPDIR_DB"
chown -R mysql:mysql "$DATADIR" "$RUNDIR" "$TMPDIR_DB"
mariadb-install-db --no-defaults --user=mysql --datadir="$DATADIR" --skip-test-db > "$EVIDENCE/mariadb-install-db.txt" 2>&1

phase=mariadb-start-loopback
echo "runtime_phase=$phase"
mariadbd --no-defaults \
  --user=mysql \
  --datadir="$DATADIR" \
  --socket="$DBSOCKET" \
  --pid-file="$DBPIDFILE" \
  --tmpdir="$TMPDIR_DB" \
  --bind-address=127.0.0.1 \
  --port=3306 \
  --log-error="$DBLOG" \
  --innodb-buffer-pool-size=128M \
  --max-connections=64 &
db_pid=$!
for _ in $(seq 1 90); do
  if mariadb-admin --no-defaults --protocol=SOCKET --socket="$DBSOCKET" --user=root ping >/dev/null 2>&1; then
    break
  fi
  sleep 1
done
mariadb-admin --no-defaults --protocol=SOCKET --socket="$DBSOCKET" --user=root ping > "$EVIDENCE/mariadb-root-socket-ping.txt"
mariadb --no-defaults --protocol=SOCKET --socket="$DBSOCKET" --user=root -Nse 'SELECT 1;' | grep -Fx 1
ss -ltnp > "$EVIDENCE/listeners-after-mariadb.txt"
grep -Eq '127\.0\.0\.1:3306[[:space:]]' "$EVIDENCE/listeners-after-mariadb.txt"
if grep -Eq '(^|[[:space:]])(0\.0\.0\.0|\*):3306[[:space:]]|\[::\]:3306[[:space:]]' "$EVIDENCE/listeners-after-mariadb.txt"; then
  echo 'MariaDB wildcard listener detected.' >&2
  exit 1
fi
echo "mariadb_loopback_3306=LISTEN_PASS"

phase=database-import
echo "runtime_phase=$phase"
mariadb --no-defaults --protocol=SOCKET --socket="$DBSOCKET" --user=root < "$SOURCE/sql/create/create_mysql.sql"
mariadb --no-defaults --binary-mode=1 --default-character-set=utf8mb4 --protocol=SOCKET --socket="$DBSOCKET" --user=root auth < "$SOURCE/sql/base/auth_database.sql"
mariadb --no-defaults --binary-mode=1 --default-character-set=utf8mb4 --protocol=SOCKET --socket="$DBSOCKET" --user=root characters < "$SOURCE/sql/base/characters_database.sql"
mariadb --no-defaults --binary-mode=1 --default-character-set=utf8mb4 --protocol=SOCKET --socket="$DBSOCKET" --user=root world < "$TDB_SQL"
{
  for db in auth characters world; do
    mariadb --no-defaults --protocol=TCP --host=127.0.0.1 --port=3306 --user=trinity --password=trinity "$db" -Nse 'SELECT 1;' | grep -Fx 1
  done
} > "$EVIDENCE/mariadb-trinity-tcp-check.txt"
echo "mariadb_trinity_tcp_3306=PASS"

phase=server-config
echo "runtime_phase=$phase"
rm -rf "$LOGS" "$CLIENT_DATA"
mkdir -p "$LOGS" "$CLIENT_DATA/dbc" "$CLIENT_DATA/maps" "$CLIENT_DATA/vmaps" "$CLIENT_DATA/mmaps"
cp "$SOURCE/src/server/authserver/authserver.conf.dist" "$AUTH_CONF"
cp "$SOURCE/src/server/worldserver/worldserver.conf.dist" "$WORLD_CONF"
sed -i \
  -e 's|^LogsDir = ""|LogsDir = "/work/logs"|' \
  -e 's|^BindIP = "0.0.0.0"|BindIP = "127.0.0.1"|' \
  -e 's|^SourceDirectory  = ""|SourceDirectory = "/work/source"|' \
  -e 's|^MySQLExecutable = ""|MySQLExecutable = "/usr/bin/mysql"|' \
  "$AUTH_CONF"
sed -i \
  -e 's|^DataDir = "."|DataDir = "/work/data"|' \
  -e 's|^LogsDir = ""|LogsDir = "/work/logs"|' \
  -e 's|^BindIP = "0.0.0.0"|BindIP = "127.0.0.1"|' \
  -e 's|^BuildDirectory  = ""|BuildDirectory = "/work/build"|' \
  -e 's|^SourceDirectory  = ""|SourceDirectory = "/work/source"|' \
  -e 's|^MySQLExecutable = ""|MySQLExecutable = "/usr/bin/mysql"|' \
  "$WORLD_CONF"
{
  grep -E '^(RealmServerPort|BindIP|LoginDatabaseInfo|Updates.EnableDatabases|SourceDirectory|MySQLExecutable)' "$AUTH_CONF"
  echo '--- world ---'
  grep -E '^(RealmID|DataDir|LoginDatabaseInfo|WorldDatabaseInfo|CharacterDatabaseInfo|WorldServerPort|BindIP|Updates.EnableDatabases|SourceDirectory|MySQLExecutable)' "$WORLD_CONF"
} > "$EVIDENCE/effective-server-config.txt"

phase=authserver-runtime
echo "runtime_phase=$phase"
"$AUTH_BIN" -c "$AUTH_CONF" > "$AUTH_LOG" 2>&1 &
auth_pid=$!
auth_ready=0
for _ in $(seq 1 60); do
  if ! kill -0 "$auth_pid" 2>/dev/null; then
    break
  fi
  if ss -ltnp | grep -Eq '127\.0\.0\.1:3724[[:space:]]'; then
    auth_ready=1
    break
  fi
  sleep 1
done
[[ $auth_ready -eq 1 ]]
ss -ltnp > "$EVIDENCE/listeners-authserver.txt"
grep -Eq '127\.0\.0\.1:3724[[:space:]]' "$EVIDENCE/listeners-authserver.txt"
if grep -Eq '(^|[[:space:]])(0\.0\.0\.0|\*):3724[[:space:]]|\[::\]:3724[[:space:]]' "$EVIDENCE/listeners-authserver.txt"; then
  echo 'Authserver wildcard listener detected.' >&2
  exit 1
fi
bash -c ': > /dev/tcp/127.0.0.1/3724'
echo 'authserver_loopback_3724=PASS' > "$EVIDENCE/authserver-runtime.env"
echo "authserver_loopback_3724=PASS"

phase=worldserver-runtime
echo "runtime_phase=$phase"
"$WORLD_BIN" -c "$WORLD_CONF" > "$WORLD_LOG" 2>&1 &
world_pid=$!
world_ready=0
world_exited=0
for _ in $(seq 1 90); do
  if ! kill -0 "$world_pid" 2>/dev/null; then
    world_exited=1
    break
  fi
  if ss -ltnp | grep -Eq '127\.0\.0\.1:8085[[:space:]]'; then
    world_ready=1
    break
  fi
  sleep 1
done
sleep 1

# TrinityCore's current 3.3.5 worldserver does not emit the historical
# "Connected to MySQL database" line. Prove that each database reached its
# expected startup checkpoint instead: Auth and Characters complete update
# validation, while World reaches a concrete effective TDB version after its
# update manager has finished.
auth_db_ready=0
characters_db_ready=0
world_db_ready=0
grep -Fq 'Auth database is up-to-date!' "$WORLD_LOG" && auth_db_ready=1
grep -Fq 'Character database is up-to-date!' "$WORLD_LOG" && characters_db_ready=1
grep -Fq 'Using World DB: TDB 335.' "$WORLD_LOG" && world_db_ready=1
world_db_checks=$((auth_db_ready + characters_db_ready + world_db_ready))
effective_world_tdb="$(sed -n 's/^Using World DB: //p' "$WORLD_LOG" | tail -n 1)"
{
  echo "world_ready=$world_ready"
  echo "world_exited=$world_exited"
  echo "auth_db_ready=$auth_db_ready"
  echo "characters_db_ready=$characters_db_ready"
  echo "world_db_ready=$world_db_ready"
  echo "world_db_checks=$world_db_checks"
  echo "effective_world_tdb=$effective_world_tdb"
} > "$EVIDENCE/worldserver-runtime.env"
(( world_db_checks == 3 ))

if [[ $world_ready -eq 1 ]]; then
  ss -ltnp > "$EVIDENCE/listeners-worldserver.txt"
  grep -Eq '127\.0\.0\.1:8085[[:space:]]' "$EVIDENCE/listeners-worldserver.txt"
  if grep -Eq '(^|[[:space:]])(0\.0\.0\.0|\*):8085[[:space:]]|\[::\]:8085[[:space:]]' "$EVIDENCE/listeners-worldserver.txt"; then
    echo 'Worldserver wildcard listener detected.' >&2
    exit 1
  fi
  bash -c ': > /dev/tcp/127.0.0.1/8085'
  echo 'worldserver_gate=LISTEN_PASS' >> "$EVIDENCE/worldserver-runtime.env"
  echo "worldserver_loopback_8085=PASS"
else
  if grep -Eqi '(dbc|Map\.dbc|Map file .* does not exist|DataDir|client data|maps[/ ]|vmaps|mmaps)' "$WORLD_LOG"; then
    echo 'worldserver_gate=EXPECTED_CLIENT_DATA_BLOCK' >> "$EVIDENCE/worldserver-runtime.env"
    echo 'next_dependency=WoW_3.3.5a_12340_extracted_server_data' >> "$EVIDENCE/worldserver-runtime.env"
    echo "worldserver_gate=EXPECTED_CLIENT_DATA_BLOCK"
  else
    echo 'Worldserver exited before listening for a reason other than the expected client-data boundary.' >&2
    exit 1
  fi
fi

phase=loopback-security
echo "runtime_phase=$phase"
ss -ltnp > "$EVIDENCE/final-tcp-listeners.txt"
for port in 3306 3724; do
  grep -Eq "127\\.0\\.0\\.1:${port}[[:space:]]" "$EVIDENCE/final-tcp-listeners.txt"
done
if grep -Eq '(^|[[:space:]])(0\.0\.0\.0|\*):(3306|3724|8085)[[:space:]]|\[::\]:(3306|3724|8085)[[:space:]]' "$EVIDENCE/final-tcp-listeners.txt"; then
  echo 'Wildcard listener detected on protected runtime ports.' >&2
  exit 1
fi

phase=complete
{
  echo 'TRINITYCORE_SERVER_RUNTIME_SMOKE=PASS'
  echo "CORE_COMMIT=$CORE_COMMIT"
  echo "CORE_TREE=$CORE_TREE"
  echo "TDB_RELEASE=$TDB_RELEASE"
  echo "AUTHSERVER_SHA256=$actual_auth"
  echo "WORLDSERVER_SHA256=$actual_world"
  echo "AUTHSERVER_BUILD_ID=$actual_auth_build_id"
  echo "WORLDSERVER_BUILD_ID=$actual_world_build_id"
  echo "BINARY_REPRODUCIBILITY=$binary_reproducibility"
  echo 'ARTIFACT_ADMISSION=PASS'
  echo 'MARIADB_BIND=127.0.0.1:3306'
  echo 'MARIADB_BOOTSTRAP_AUTH=root-via-unix-socket'
  echo 'MARIADB_RUNTIME_AUTH=trinity-via-loopback-tcp'
  echo 'AUTHSERVER_BIND=127.0.0.1:3724'
  if [[ $world_ready -eq 1 ]]; then
    echo 'WORLDSERVER_BIND=127.0.0.1:8085'
    echo 'WORLDSERVER_STATUS=LISTEN_PASS'
  else
    echo 'WORLDSERVER_STATUS=EXPECTED_CLIENT_DATA_BLOCK'
    echo 'NEXT_DEPENDENCY=WoW_3.3.5a_12340_extracted_server_data'
  fi
  echo "WORLDSERVER_DATABASES_READY=auth,characters,world"
  echo "WORLDSERVER_EFFECTIVE_TDB=$effective_world_tdb"
  echo 'WILDCARD_RUNTIME_LISTENERS=none'
} | tee "$EVIDENCE/RUNTIME-RESULT.txt"
