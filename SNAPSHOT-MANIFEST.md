# Immutable Snapshot Manifest

Setup date: 2026-09-11

## Source package

- File: `original-imutable-wow.zip`
- SHA-256: `a5bdc58e94607ff78a3ea203fe2ea9d8d0220c8efd25b37f561157b1be16848b`
- ZIP integrity test: PASS
- Extracted file count: 135

## Certified handoff archive

- File: `linux-wow-vm-workspace-trinity-trixie-nativeaot-2026-09-11.tar.gz`
- SHA-256: `ab1c9a6f4d3377a12240597700bbeb56a445d0e5c938e74581a02818d0fdfa71`
- Internal manifest verification: PASS
- Native AOT delivered-archive recertification: PASS

## Native AOT evidence archive

- File: `linux-wow-nativeaot-delivered-archive-recertification-evidence-2026-09-11.tar.gz`
- SHA-256: `6adee294dc24a7a599ad8c3fb185d308f3ad9efe4e5d775c3f064691517c2310`
- Sidecar hash verification: PASS

## Runtime reproduction

Restored working root:

`/mnt/data/linux-wow-vm-workspace-trinity-trixie-2026-09-11`

Verification result reproduced from the immutable snapshot:

- PASS: 18
- WARN: 4
- FAIL: 6

Current hard failures are the five required Boost development linker inputs and `libreadline-dev` headers. Full TrinityCore source, database server runtime, `authserver`, and `worldserver` remain unstaged/unbuilt gates.

## Preservation rule

Treat the hashes above and the pinned TrinityCore source lock as the identity of this snapshot. Do not replace certified binaries or evidence in-place; create additive later snapshots for evolved states.
