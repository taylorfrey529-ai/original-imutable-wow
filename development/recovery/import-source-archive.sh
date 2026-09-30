#!/usr/bin/env bash
set -euo pipefail

ROOT=${WOW_WORKSPACE_ROOT:-/mnt/data/linux-wow-vm-workspace-trinity-trixie-2026-09-11}
SOURCE="$ROOT/01.source/TrinityCore"
EVIDENCE="$ROOT/10.evidence"
LOCK="$ROOT/00.workspace/source.lock"

source "$LOCK"

archive=${1:-}
[[ -n "$archive" && -f "$archive" ]] || {
  echo 'Usage: import-source-archive.sh /path/to/TrinityCore-source.tar.gz' >&2
  exit 2
}

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

case "$archive" in
  *.tar.gz|*.tgz) tar -xzf "$archive" -C "$tmp" ;;
  *.tar.xz) tar -xJf "$archive" -C "$tmp" ;;
  *.zip) unzip -q "$archive" -d "$tmp" ;;
  *) echo 'Supported source archive types: .tar.gz, .tgz, .tar.xz, .zip' >&2; exit 2 ;;
esac

root=''
while IFS= read -r candidate; do
  if [[ -d "$candidate/cmake" && -d "$candidate/dep" && -d "$candidate/src" ]]; then
    root=$candidate
    break
  fi
done < <(find "$tmp" -mindepth 1 -maxdepth 5 -type f -name CMakeLists.txt -printf '%h\n')

[[ -n "$root" ]] || {
  echo 'Archive does not contain a complete TrinityCore source root.' >&2
  exit 3
}

blob=$(git hash-object "$root/CMakeLists.txt")
[[ "$blob" == "$CORE_CMAKELISTS_GIT_BLOB" ]] || {
  echo "CMakeLists blob does not match pinned commit: $blob" >&2
  exit 4
}

mkdir -p "$EVIDENCE/build"
archive_sha=$(sha256sum "$archive" | awk '{print $1}')
proof_method=''
actual_commit=''

if [[ -d "$root/.git" ]]; then
  actual_commit=$(git -C "$root" rev-parse HEAD 2>/dev/null || true)
  [[ "$actual_commit" == "$CORE_COMMIT" ]] || {
    echo "Git source commit mismatch: ${actual_commit:-unknown}" >&2
    exit 5
  }
  tree=$(git -C "$root" rev-parse 'HEAD^{tree}')
  proof_method='git-commit-tree'
else
  attrs=''
  if [[ -f "$root/.gitattributes" ]]; then
    attrs="$tmp/.gitattributes.proof"
    cp "$root/.gitattributes" "$attrs"
    rm "$root/.gitattributes"
  fi

  git -C "$root" init -q
  git -C "$root" config core.autocrlf false
  git -C "$root" add -f -A

  if [[ -n "$attrs" ]]; then
    cp "$attrs" "$root/.gitattributes"
    git -C "$root" add -f -- .gitattributes
  fi

  tree=$(git -C "$root" write-tree)
  rm -rf "$root/.git"
  proof_method='raw-archive-tree-reconstruction'
fi

[[ "$tree" == "$CORE_TREE" ]] || {
  echo "Source tree does not match pinned commit tree: $tree" >&2
  exit 6
}

rm -rf "$SOURCE"
mkdir -p "$SOURCE"
cp -a "$root/." "$SOURCE/"

printf '%s  %s\n' "$archive_sha" "$archive" > "$EVIDENCE/build/source-archive.sha256"
cat > "$EVIDENCE/build/source-tree-proof.txt" <<PROOF
result=PASS
proof_method=$proof_method
archive=$archive
archive_sha256=$archive_sha
core_commit=$CORE_COMMIT
expected_tree=$CORE_TREE
reconstructed_tree=$tree
cmakelists_blob=$blob
actual_commit=${actual_commit:-not-present-in-archive}
PROOF

printf 'Imported source archive to %s\n' "$SOURCE"
printf 'Top-level CMakeLists matches pinned commit blob: %s\n' "$blob"
printf 'Complete source tree matches pinned commit tree: %s\n' "$tree"
printf 'Source proof recorded: %s\n' "$EVIDENCE/build/source-tree-proof.txt"
