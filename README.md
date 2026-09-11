# original-imutable-wow

Canonical immutable-source registry for the **World of Warcraft Linux :: TrinityCore + Debian Trixie** workspace.

> Repository spelling is intentionally preserved as `original-imutable-wow`.

## Immutable snapshot

Setup date: **2026-09-11**

Local immutable vault:

`/mnt/data/original-imutable-wow`

Mutable runtime working copy:

`/mnt/data/linux-wow-vm-workspace-trinity-trixie-2026-09-11`

Uploaded source package:

`original-imutable-wow.zip`

SHA-256:

`a5bdc58e94607ff78a3ea203fe2ea9d8d0220c8efd25b37f561157b1be16848b`

Certified delivered handoff archive:

`linux-wow-vm-workspace-trinity-trixie-nativeaot-2026-09-11.tar.gz`

SHA-256:

`ab1c9a6f4d3377a12240597700bbeb56a445d0e5c938e74581a02818d0fdfa71`

Native AOT recertification evidence archive:

`linux-wow-nativeaot-delivered-archive-recertification-evidence-2026-09-11.tar.gz`

SHA-256:

`6adee294dc24a7a599ad8c3fb185d308f3ad9efe4e5d775c3f064691517c2310`

## TrinityCore authority

- Core: TrinityCore
- Branch: `3.3.5`
- Commit: `f5f9bac4fa74da42e2dce419309362aede578e9d`
- Tree: `39b1b4e92c9efc254a239645d1a6478360c8df54`
- Client: WoW `3.3.5a.12340`
- TDB: `TDB335.25101`
- Database policy: MySQL 8.4 LTS

TrinityCore itself is C++. The included .NET 10 Native AOT evidence is a separate optional toolchain-validation lane and must not be represented as TrinityCore build proof.

## Current runtime verification

The restored mutable working copy reproduces the handoff gate:

- PASS: 18
- WARN: 4
- FAIL: 6

The six failures are the five required Boost development linker inputs plus the readline development header. The full pinned TrinityCore source, database server runtime, `authserver`, and `worldserver` are not yet staged/built.

## Preservation rule

Do not overwrite certified artifacts or rewrite their hashes. New development belongs in a separate mutable workspace or later additive snapshot. Verify `SNAPSHOT-MANIFEST.md` and `TRINITYCORE-SOURCE.lock` before using a delivered artifact as authority.
