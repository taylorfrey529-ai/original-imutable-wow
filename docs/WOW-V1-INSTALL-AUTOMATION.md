# WoW 1.0.0.3980 Linux installation automation

This is an additive automation lane. It does **not** redefine or overwrite the repository's certified immutable TrinityCore/Debian snapshot.

## Goal

Make the proven WoW `1.0.0.3980-enUS` Wine/QEMU installation reproducible from preserved inputs with explicit integrity gates, isolated repair media, durable state, and no CPU overclocking/tuning.

## Proven identities

- Reconstructed ISO SHA-256: `4a237e2a3a4eed78024681c48979492e80d230c6bcad0a881dbb552449361e57`
- Original `Installer.exe`: `a68ace8ae65249d3746b95d43d8f11fd497431ba6056b0e57e337601b5c8158b`
- Original `Installer Tome 3.mpq`: `2f20692c6163ed52d0718ffe4afcc9340570284cd373ee65ebfb50bcb2847c50`
- Isolated repaired `Installer Tome 3.mpq`: `0425fb34d51de1388063ad23ec806b7802d7f687effc9cfb85d75de8d6fbf175`
- Recovered BLP payload: `3180cf7689057002931105b8ad013c740362f22b81d1dc2d879766ac94e5bdab`

The original ISO/media are read-only authorities. The Tome 3 repair is produced only in a mutable copy.

## Pipeline

1. Verify required split ISO parts and runtime prerequisites.
2. Concatenate parts into a mutable-state ISO and require the canonical ISO hash.
3. Extract media into a mutable state directory.
4. Require hashes for the original installer and Tome 3.
5. Copy extracted media to an isolated repaired-media directory.
6. Apply the known fixed-span Tome 3 repair.
7. Require the exact repaired Tome 3 hash before launch.
8. Use a durable Wine prefix rather than recreating it every conversational/runtime boundary.
9. Boot the prepared IA32-capable Debian kernel under QEMU TCG when host IA32 compatibility/KVM are unavailable.
10. Initialize Xvfb locally in the guest; do not mmap the Xvfb framebuffer directly onto 9P.
11. Verify guest X11/XTest before starting Wine.
12. Initialize/reuse the Wine 11.17 WoW64 prefix and Wine Mono.
13. Launch the installer and drive only the previously authorized installer controls: Install World of Warcraft, Agree, decline DirectX replacement while continuing, accept the default destination.
14. Monitor QEMU PID plus destination byte/file growth. High CPU utilization is not an overclock.
15. Never restart a live advancing install.
16. Preserve a screenshot/log before acting on a genuine installer error or completion prompt.
17. On completion, hash/checkpoint the installed tree and persist the initialized prefix/runtime state.

## No-overclock invariant

Automation must never alter CPU multiplier/BCLK, voltage, turbo limits, P-states, MSRs, cpufreq limits, or firmware settings. QEMU TCG CPU utilization may exceed 100% across threads; that is utilization, not clock frequency.

## Committed automation components

- `scripts/install-wow-v1-linux.sh` — top-level fail-closed orchestrator.
- `scripts/extract-wow-v1-media.sh` — extracts only into a new mutable directory and refuses a non-empty destination.
- `scripts/repair-wow-v1-tome3.py` — exact fixed-span repair with original archive, recovered payload, and final repaired archive SHA-256 gates.
- `scripts/run-wow-v1-v13.sh` — fail-closed wrapper around the proven v13 guest harness.
- `scripts/watch-wow-v1-install.sh` — QEMU liveness plus byte/file/newest-archive monitoring.
- `scripts/verify-wow-v1-lane.sh` — preflight validation.

## Proven v13 runner contract

A recreated v13 harness is not accepted merely because QEMU boots. It must reproduce these observed gates from the prior successful lane:

1. Prepared Debian `6.12.96+deb13-amd64` IA32-capable kernel boots under QEMU TCG.
2. 9P media/runtime share mounts successfully.
3. Guest Xvfb/XTest is reachable before Wine starts.
4. Durable Wine 11.17 WoW64 prefix reaches the known populated state; the prior restored run observed 854 `syswow64` files.
5. PE32 smoke gate exits `42`.
6. Installer launcher advances.
7. Native Win32 control helper emits `CONTROL_SEQUENCE_PASS` after the authorized sequence: Install -> Agree -> skip DirectX replacement -> destination OK.
8. Destination tree shows real byte growth under a live QEMU PID.
9. The repaired Tome 3 hash remains exactly `0425fb34d51de1388063ad23ec806b7802d7f687effc9cfb85d75de8d6fbf175`.
10. No CPU clock, multiplier, voltage, turbo-limit, P-state, cpufreq, or MSR tuning is performed.

The historical `run-tcg-wow-installer-start-v13.sh` source did not survive the runtime boundary. The wrapper therefore reports **BLOCKED** if that harness is absent instead of fabricating an unverified replacement.

## Current local preflight status

At the latest validation checkpoint:

- immutable split ISO parts present: 11/11;
- repository helper syntax: PASS;
- Python repair helper compilation: PASS;
- local ISO extraction backend: BLOCKED until `7z` or `bsdtar` is available (or a reviewed bundled extractor is added);
- historical proven v13 harness source: BLOCKED / absent from durable storage.

Those blockers are explicit and are not installer failures.

## Expected clean runtime

Once the Wine prefix is initialized and durable, budget roughly 1–2 hours for the TCG-backed installation. Progress should be judged primarily by destination-file growth and installer state, not elapsed time alone.
