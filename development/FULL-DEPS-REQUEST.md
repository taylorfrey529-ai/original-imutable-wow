# Complete TrinityCore / Debian Trixie dependency attachment

Requested 2026-09-11 for the World of Warcraft Linux workspace.

The development dependency cache must include CMake, Ninja, Git, compiler/development runtime and libc6-dev; Boost filesystem, program_options, regex and locale; libssl-dev, libreadline-dev, libncurses-dev and libbz2-dev; plus a MySQL-compatible server, client and development library/header set.

On Debian Trixie, default-mysql-* is accepted when it resolves to the distribution-supported MariaDB implementation. The cache is additive development material and must not modify the immutable main snapshot.

See `.github/workflows/trinity-trixie-offline-deps.yml` and `development/offline-deps/` for the generated package closure, package manifest and SHA-256 evidence.
