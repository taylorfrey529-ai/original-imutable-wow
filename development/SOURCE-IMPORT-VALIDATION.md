# TrinityCore source import validation

Validated: 2026-09-11

Mutable runtime root:

`/mnt/data/linux-wow-vm-workspace-trinity-trixie-2026-09-11`

Uploaded source archive:

`/mnt/data/source.zip`

SHA-256:

`6668dfd7bbddba4e054f6e4e6cc8d4db28991af23415dedd30e31b5c00071877`

## Upstream authority

- TrinityCore branch: `3.3.5`
- Commit: `f5f9bac4fa74da42e2dce419309362aede578e9d`
- Upstream commit tree: `39b1b4e92c9efc254a239645d1a6478360c8df54`
- Commit date: `2026-09-10T12:31:15Z`
- GitHub commit verification: valid
- Top-level `CMakeLists.txt` blob: `cc306ab0ce120d3d5e92d09b33b5c5442a303b6c`

## Archive result

- Extracted TrinityCore file count: **15,488**
- Required source directories present: `cmake`, `dep`, `src`, `sql`
- `src/server/authserver/Main.cpp`: present
- `src/server/worldserver/Main.cpp`: present
- Archive top-level `CMakeLists.txt` Git blob: `cc306ab0ce120d3d5e92d09b33b5c5442a303b6c`
- CMake blob comparison: **PASS**
- `.git` metadata in uploaded source: absent

## Full Git-tree reconstruction

A fresh Git index was reconstructed from the raw archive contents and Unix modes. Clean-filter normalization was deliberately bypassed while constructing the proof so raw upstream CRLF blobs remain unchanged, and `git add -f` was used because this pinned TrinityCore tree contains tracked files that also match its own `.gitignore` rules.

Reconstructed tree:

`39b1b4e92c9efc254a239645d1a6478360c8df54`

Expected pinned tree:

`39b1b4e92c9efc254a239645d1a6478360c8df54`

**FULL TREE MATCH: PASS**

This proves that the complete 15,488-file tracked tree in the uploaded archive matches the pinned upstream TrinityCore commit tree even though the archive itself does not carry `.git` metadata.

## Importer repair

The supplied ZIP has wrapper path `02.source/TrinityCore-3.3.5/`. The mutable recovery importer was hardened to:

1. locate the actual source root by requiring `cmake/`, `dep/`, and `src/`;
2. verify the pinned `CMakeLists.txt` Git blob;
3. reconstruct the complete raw Git tree;
4. reject the archive unless the reconstructed tree equals `CORE_TREE`;
5. record archive SHA-256 and tree proof as build evidence.

The immutable `source.zip` itself was not modified.

## Runtime verification after promotion

`09.recovery/verify-runtime.sh` now reports:

- PASS: **21**
- WARN: **3**
- FAIL: **6**

The three warnings are database server not staged, `authserver` not built, and `worldserver` not built.

The six hard failures are exclusively:

- `libboost_filesystem.so`
- `libboost_locale.so`
- `libboost_program_options.so`
- `libboost_regex.so`
- `libboost_thread.so`
- `libreadline-dev` headers

Running `03.build/build-core.sh` reaches dependency preflight and currently stops at `Missing libreadline-dev`. No TrinityCore compile is claimed yet.
