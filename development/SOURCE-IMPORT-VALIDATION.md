# TrinityCore source import validation

Validated: 2026-09-11

Mutable runtime root:

`/mnt/data/linux-wow-vm-workspace-trinity-trixie-2026-09-11`

Uploaded source archive:

`/mnt/data/source.zip`

SHA-256:

`6668dfd7bbddba4e054f6e4e6cc8d4db28991af23415dedd30e31b5c00071877`

## Result

- Extracted TrinityCore file count: **15,488**
- Required source directories present: `cmake`, `dep`, `src`, `sql`
- `src/server/authserver/Main.cpp`: present
- `src/server/worldserver/Main.cpp`: present
- Top-level `CMakeLists.txt` Git blob: `cc306ab0ce120d3d5e92d09b33b5c5442a303b6c`
- Locked top-level `CMakeLists.txt` Git blob: `cc306ab0ce120d3d5e92d09b33b5c5442a303b6c`
- Blob comparison: **PASS**
- `.git` metadata in uploaded source: **absent**

The source is therefore accepted as **content-validated against the pinned top-level CMake blob**, but the complete Git commit identity remains unproven because the archive does not contain `.git` metadata.

## Importer repair

The supplied source ZIP has a wrapper path `02.source/TrinityCore-3.3.5/`. The mutable recovery importer originally selected the first nested `CMakeLists.txt`, which could resolve to a dependency subdirectory instead of the source root. The mutable importer was repaired to select the first candidate that simultaneously contains `cmake/`, `dep/`, and `src/`.

The immutable source ZIP itself was not modified.

## Build gate after import

Running `03.build/build-core.sh` now reaches the dependency preflight and stops at:

`Missing libreadline-dev`

No TrinityCore compile has yet been claimed.
