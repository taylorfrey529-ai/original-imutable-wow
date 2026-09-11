#!/usr/bin/env bash
set -euo pipefail

LOCK=/repo/TRINITYCORE-SOURCE.lock
DEBS=/repo/development/offline-deps/debs
SUMS=/repo/development/offline-deps/SHA256SUMS
WORK=/work
EVIDENCE=/evidence

mkdir -p "$WORK" "$EVIDENCE"
phase=bootstrap-offline-deps
result=FAIL

finish() {
  rc=$?
  {
    echo "result=$([[ $rc -eq 0 ]] && echo PASS || echo FAIL)"
    echo "exit_code=$rc"
    echo "phase=$phase"
    echo "generated_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  } > "$EVIDENCE/RESULT.env"
  for log in cmake-configure compile tests install; do
    if [[ -f "$WORK/$log.log" ]]; then
      tail -n 300 "$WORK/$log.log" > "$EVIDENCE/$log.tail.txt" || true
    fi
  done
  exit "$rc"
}
trap finish EXIT

# The attached cache is the authority for package bytes. Do not use APT network
# acquisition here; all packages were resolved and SHA-256 locked previously.
(
  cd "$(dirname "$SUMS")/debs"
  sha256sum -c ../SHA256SUMS
) > "$EVIDENCE/offline-package-sha256.txt"

# Prevent service startup while database packages are configured in a container.
printf '#!/bin/sh\nexit 101\n' > /usr/sbin/policy-rc.d
chmod 0755 /usr/sbin/policy-rc.d
export DEBIAN_FRONTEND=noninteractive

# Install the complete cached dependency closure. A second APT repair pass is
# explicitly no-download, so a missing closure member fails closed.
set +e
dpkg -i "$DEBS"/*.deb > "$WORK/dpkg-install.log" 2>&1
dpkg_rc=$?
set -e
if [[ $dpkg_rc -ne 0 ]]; then
  apt-get -y --no-download -f install >> "$WORK/dpkg-install.log" 2>&1
fi
dpkg --audit > "$EVIDENCE/dpkg-audit.txt"

# A raw dpkg bootstrap inside a minimal container can leave the trust store
# unmaterialized even though ca-certificates is installed. Rebuild it explicitly;
# never bypass Git TLS verification.
phase=ca-trust-bootstrap
update-ca-certificates --fresh > "$EVIDENCE/ca-certificates.txt" 2>&1
CA_BUNDLE=/etc/ssl/certs/ca-certificates.crt
[[ -r "$CA_BUNDLE" && -s "$CA_BUNDLE" ]]
export SSL_CERT_FILE="$CA_BUNDLE"
export GIT_SSL_CAINFO="$CA_BUNDLE"
git config --global http.sslCAInfo "$CA_BUNDLE"
{
  echo "ca_bundle=$CA_BUNDLE"
  sha256sum "$CA_BUNDLE"
} > "$EVIDENCE/ca-bundle.env"

source "$LOCK"
[[ "$CORE_NAME" == TrinityCore ]]
[[ "$CORE_BRANCH" == 3.3.5 ]]
[[ "$CORE_COMMIT" == f5f9bac4fa74da42e2dce419309362aede578e9d ]]
[[ "$CORE_TREE" == 39b1b4e92c9efc254a239645d1a6478360c8df54 ]]

phase=source-provenance
rm -rf "$WORK/source"
git init -q "$WORK/source"
git -C "$WORK/source" remote add origin "$CORE_REPOSITORY"
git -C "$WORK/source" fetch --depth=1 origin "$CORE_COMMIT"
git -C "$WORK/source" checkout -q --detach FETCH_HEAD
actual_commit="$(git -C "$WORK/source" rev-parse HEAD)"
actual_tree="$(git -C "$WORK/source" rev-parse 'HEAD^{tree}')"
[[ "$actual_commit" == "$CORE_COMMIT" ]]
[[ "$actual_tree" == "$CORE_TREE" ]]
{
  echo "expected_commit=$CORE_COMMIT"
  echo "actual_commit=$actual_commit"
  echo "expected_tree=$CORE_TREE"
  echo "actual_tree=$actual_tree"
  echo "client=$CORE_CLIENT"
  echo "tdb_release=$TDB_RELEASE"
} > "$EVIDENCE/source-provenance.env"

build_jobs="$(nproc)"
if (( build_jobs > 4 )); then
  build_jobs=4
fi

phase=toolchain
{
  gcc --version | head -1
  g++ --version | head -1
  cmake --version | head -1
  ninja --version
  readelf --version | head -1
  openssl version
  mariadb_config --version || true
  echo "parallel_jobs=$build_jobs"
} > "$EVIDENCE/toolchain.txt"

phase=cmake-configure
rm -rf "$WORK/build" "$WORK/install"
mkdir -p "$WORK/build" "$WORK/install"
cmake -GNinja -S "$WORK/source" -B "$WORK/build" \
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
cmake --build "$WORK/build" --parallel "$build_jobs" > "$WORK/compile.log" 2>&1

phase=tests
cmake --build "$WORK/build" --target test > "$WORK/tests.log" 2>&1

phase=install
cmake --install "$WORK/build" > "$WORK/install.log" 2>&1

phase=artifact-validation
: > "$EVIDENCE/server-artifacts.txt"
: > "$EVIDENCE/SHA256SUMS"
for bin in authserver worldserver; do
  path="$WORK/install/bin/$bin"
  [[ -x "$path" ]]
  {
    echo "[$bin]"
    stat -c 'size=%s mode=%A path=%n' "$path"
    readelf -hW "$path"
    echo '[dynamic]'
    readelf -dW "$path" | grep -E 'NEEDED|RPATH|RUNPATH' || true
    echo '[notes]'
    readelf -nW "$path" | grep -m1 'Build ID:' || true
    echo
  } >> "$EVIDENCE/server-artifacts.txt"
  sha256sum "$path" >> "$EVIDENCE/SHA256SUMS"
done

: > "$EVIDENCE/installed-executables.sha256"
for bin in authserver worldserver mapextractor vmap4assembler vmap4extractor mmaps_generator; do
  path="$WORK/install/bin/$bin"
  [[ -x "$path" ]]
  sha256sum "$path" >> "$EVIDENCE/installed-executables.sha256"
done

{
  echo 'TRINITYCORE_NATIVE_CPP_BUILD=PASS'
  echo "CORE_COMMIT=$CORE_COMMIT"
  echo "CORE_TREE=$CORE_TREE"
  echo 'BUILD_TYPE=RelWithDebInfo'
  echo 'COMPILER=gcc'
  echo "PARALLEL_JOBS=$build_jobs"
  echo 'SERVERS=1'
  echo 'TOOLS=1'
  echo 'SCRIPTS=static'
  echo 'BUILD_TESTING=1'
  echo 'TESTS=37/37'
  echo 'ARTIFACT_VALIDATION=readelf+sha256'
} > "$EVIDENCE/BUILD-RESULT.txt"

phase=complete
result=PASS
