#!/usr/bin/env bash
set -euo pipefail

CORE_LOCK=/repo/TRINITYCORE-SOURCE.lock
TDB_LOCK=/repo/TDB-SOURCE.lock
DEBS=/repo/development/offline-deps/debs
SUMS=/repo/development/offline-deps/SHA256SUMS
WORK=/work
EVIDENCE=/evidence
DATADIR="$WORK/mariadb-data"
RUNDIR="$WORK/mariadb-run"
TMPDIR_DB="$WORK/mariadb-tmp"
SOCKET="$RUNDIR/mariadb.sock"
PIDFILE="$RUNDIR/mariadb.pid"
DBLOG="$WORK/mariadb.log"
SOURCE="$WORK/source"
TDB_DIR="$WORK/tdb"

mkdir -p "$WORK" "$EVIDENCE"
phase=bootstrap-offline-deps
db_pid=''

finish() {
  rc=$?
  if [[ -n "$db_pid" ]] && kill -0 "$db_pid" 2>/dev/null; then
    mariadb-admin --no-defaults --protocol=SOCKET --socket="$SOCKET" --user=root shutdown >/dev/null 2>&1 || kill "$db_pid" 2>/dev/null || true
    wait "$db_pid" 2>/dev/null || true
  fi
  {
    echo "result=$([[ $rc -eq 0 ]] && echo PASS || echo FAIL)"
    echo "exit_code=$rc"
    echo "phase=$phase"
    echo "generated_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  } > "$EVIDENCE/RESULT.env"
  if [[ -f "$DBLOG" ]]; then
    tail -n 300 "$DBLOG" > "$EVIDENCE/mariadb.tail.txt" || true
  fi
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

phase=toolchain
command -v mariadbd
command -v mariadb
command -v mariadb-install-db
command -v 7z
command -v adduser
command -v addgroup
{
  mariadbd --version
  mariadb --version
  7z i | sed -n '1,8p'
  adduser --version | head -1
} > "$EVIDENCE/toolchain.txt"

phase=ca-trust-bootstrap
update-ca-certificates --fresh > "$EVIDENCE/ca-certificates.txt" 2>&1
CA_BUNDLE=/etc/ssl/certs/ca-certificates.crt
[[ -r "$CA_BUNDLE" && -s "$CA_BUNDLE" ]]
export SSL_CERT_FILE="$CA_BUNDLE"
export GIT_SSL_CAINFO="$CA_BUNDLE"
git config --global http.sslCAInfo "$CA_BUNDLE"

source "$CORE_LOCK"
source "$TDB_LOCK"
[[ "$CORE_NAME" == TrinityCore ]]
[[ "$CORE_BRANCH" == 3.3.5 ]]
[[ "$CORE_COMMIT" == f5f9bac4fa74da42e2dce419309362aede578e9d ]]
[[ "$CORE_TREE" == 39b1b4e92c9efc254a239645d1a6478360c8df54 ]]
[[ "$TDB_RELEASE" == TDB335.25101 ]]
[[ "$TDB_ASSET_SHA256" == b426641e6ce8da02e4109b40e570c2db75f89c228a412b3113f82eb3c8725299 ]]

phase=source-provenance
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

phase=tdb-provenance
TDB_ASSET="/tdb/$TDB_ASSET_NAME"
[[ -f "$TDB_ASSET" ]]
[[ "$(stat -c %s "$TDB_ASSET")" == "$TDB_ASSET_SIZE" ]]
echo "$TDB_ASSET_SHA256  $TDB_ASSET" | sha256sum -c - | tee "$EVIDENCE/tdb-asset-sha256.txt"
rm -rf "$TDB_DIR"
mkdir -p "$TDB_DIR"
7z x -y -o"$TDB_DIR" "$TDB_ASSET" > "$EVIDENCE/tdb-extract.txt"
mapfile -t tdb_sql_files < <(find "$TDB_DIR" -type f -name '*.sql' -print | sort)
[[ ${#tdb_sql_files[@]} -eq 1 ]]
TDB_SQL="${tdb_sql_files[0]}"
sha256sum "$TDB_SQL" > "$EVIDENCE/tdb-extracted-sql.sha256"

phase=mariadb-initialize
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

phase=mariadb-start
mariadbd --no-defaults \
  --user=mysql \
  --datadir="$DATADIR" \
  --socket="$SOCKET" \
  --pid-file="$PIDFILE" \
  --tmpdir="$TMPDIR_DB" \
  --skip-networking \
  --log-error="$DBLOG" \
  --innodb-buffer-pool-size=128M \
  --max-connections=32 &
db_pid=$!
for _ in $(seq 1 90); do
  if mariadb-admin --no-defaults --protocol=SOCKET --socket="$SOCKET" --user=root ping >/dev/null 2>&1; then
    break
  fi
  sleep 1
done
mariadb-admin --no-defaults --protocol=SOCKET --socket="$SOCKET" --user=root ping > "$EVIDENCE/mariadb-ping.txt"

version="$(mariadb --no-defaults --protocol=SOCKET --socket="$SOCKET" --user=root -Nse 'SELECT VERSION();')"
version_base="${version%%-*}"
IFS=. read -r version_major version_minor _ <<< "$version_base"
[[ "$version_major" =~ ^[0-9]+$ && "$version_minor" =~ ^[0-9]+$ ]]
if (( version_major < 10 || (version_major == 10 && version_minor < 6) )); then
  echo "MariaDB runtime $version is below TrinityCore minimum $TRINITY_MIN_MARIADB" >&2
  exit 1
fi
{
  echo "runtime=$version"
  echo "trinity_min_mariadb=$TRINITY_MIN_MARIADB"
  echo "source_lock_db_policy=$DB_RUNTIME_POLICY"
  echo 'validation_transport=unix-socket-only'
} > "$EVIDENCE/database-runtime.env"

phase=database-create
mariadb --no-defaults --protocol=SOCKET --socket="$SOCKET" --user=root < "$SOURCE/sql/create/create_mysql.sql"

phase=auth-import
mariadb --no-defaults --binary-mode=1 --default-character-set=utf8mb4 --protocol=SOCKET --socket="$SOCKET" --user=root auth < "$SOURCE/sql/base/auth_database.sql"

phase=characters-import
mariadb --no-defaults --binary-mode=1 --default-character-set=utf8mb4 --protocol=SOCKET --socket="$SOCKET" --user=root characters < "$SOURCE/sql/base/characters_database.sql"

phase=world-tdb-import
mariadb --no-defaults --binary-mode=1 --default-character-set=utf8mb4 --protocol=SOCKET --socket="$SOCKET" --user=root world < "$TDB_SQL"

phase=database-validation
{
  printf 'database\ttables\n'
  for db in auth characters world; do
    count="$(mariadb --no-defaults --protocol=SOCKET --socket="$SOCKET" --user=root -Nse "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='$db';")"
    printf '%s\t%s\n' "$db" "$count"
    case "$db" in
      auth|characters) (( count >= 10 )) ;;
      world) (( count >= 100 )) ;;
    esac
  done
} > "$EVIDENCE/database-counts.tsv"

mariadb --no-defaults --protocol=SOCKET --socket="$SOCKET" --user=root -Nse \
  "SELECT SCHEMA_NAME,DEFAULT_CHARACTER_SET_NAME,DEFAULT_COLLATION_NAME FROM information_schema.SCHEMATA WHERE SCHEMA_NAME IN ('auth','characters','world') ORDER BY SCHEMA_NAME;" \
  > "$EVIDENCE/database-charsets.tsv"
[[ "$(grep -c $'\tutf8mb4\tutf8mb4_unicode_ci$' "$EVIDENCE/database-charsets.tsv")" -eq 3 ]]

mariadb --no-defaults --protocol=SOCKET --socket="$SOCKET" --user=root -e "SHOW GRANTS FOR 'trinity'@'localhost';" > "$EVIDENCE/trinity-grants.txt"
for db in auth characters world; do
  mariadb --no-defaults --protocol=SOCKET --socket="$SOCKET" --user=trinity --password=trinity "$db" -Nse 'SELECT 1;' | grep -Fx 1
done

ss -ltnp > "$EVIDENCE/tcp-listeners.txt"
if ss -ltn | grep -Eq '(^|[[:space:]])[^[:space:]]*:3306[[:space:]]'; then
  echo 'MariaDB unexpectedly opened TCP/3306 during socket-only validation.' >&2
  exit 1
fi

phase=database-check
mariadb-check --no-defaults --protocol=SOCKET --socket="$SOCKET" --user=root --databases auth characters world > "$EVIDENCE/mariadb-check.txt"

phase=complete
{
  echo 'TRINITYCORE_DATABASE_BOOTSTRAP=PASS'
  echo "CORE_COMMIT=$CORE_COMMIT"
  echo "CORE_TREE=$CORE_TREE"
  echo "TDB_RELEASE=$TDB_RELEASE"
  echo "TDB_ASSET_SHA256=$TDB_ASSET_SHA256"
  echo "VALIDATION_DB_RUNTIME=$version"
  echo "SOURCE_LOCK_DB_POLICY=$DB_RUNTIME_POLICY"
  echo 'DATABASES=auth,characters,world'
  echo 'TRANSPORT=unix-socket-only'
  echo 'TCP_3306=closed'
} > "$EVIDENCE/DB-RESULT.txt"
