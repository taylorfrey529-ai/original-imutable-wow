# WoW 1.0.0.3980 Linux installation automation

This is an additive automation lane. It does **not** redefine or overwrite the repository's certified immutable TrinityCore/Debian snapshot.

## Goal

Make the proven WoW `1.0.0.3980-enUS` Wine/QEMU installation reproducible from preserved inputs with explicit integrity gates, isolated repair media, durable state, and no CPU overclocking/tuning.

## Proven identities

- Reconstructed ISO SHA-256: `4a237e2a3a4eed78024681c48979492e80d230c6bcad0a881dbb552449361e57`
- Original `Installer.exe`: `a68ace8ae65249d3746b95d43d8f11fd497431ba6056b0e57e337601b5c8158b`
- Original `Installer Tome 3.mpq`: `2f20692c6163ed52d0718ffe4afcc9340570284cd373ee65ebfb50bcb2847c50`
- Isolated repaired `Installer Tome 3.mpq`: `0425fb34d51de1388063ad23ec806b7802d7f687effc9cfb85d75de8d6fbf175`

The original ISO/media are read-only authorities. The Tome 3 repair must be produced only in a mutable copy.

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

## Current orchestrator

`scripts/install-wow-v1-linux.sh`

The orchestrator deliberately expects two reviewable helper components rather than embedding opaque media manipulation:

- `extract-wow-v1-media.sh`
- `repair-wow-v1-tome3.py`

It also expects the proven v13 QEMU runner. Until those helpers/runner are committed and tested, the automation lane is **incomplete by design** and must fail closed rather than silently improvise.

## Expected clean runtime

Once the Wine prefix is initialized and durable, budget roughly 1–2 hours for the TCG-backed installation. Progress should be judged primarily by destination-file growth and installer state, not elapsed time alone.
