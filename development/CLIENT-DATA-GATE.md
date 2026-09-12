# WoW 3.3.5a client-data gate

The TrinityCore/Trixie server runtime gate is certified through database readiness and authserver loopback startup. Worldserver now reaches the expected boundary where extracted World of Warcraft 3.3.5a build 12340 server data is required.

This lane intentionally does **not** download, bundle, or commit World of Warcraft client files. The client root must be supplied by the user from a lawful installation. The repository only records the target, the pinned TrinityCore extraction authority, and deterministic admission evidence for the derived server data.

## Authority

`CLIENT-DATA-TARGET.lock` pins:

- World of Warcraft 3.3.5a, build 12340
- TrinityCore branch 3.3.5
- TrinityCore commit `f5f9bac4fa74da42e2dce419309362aede578e9d`
- TrinityCore tree `39b1b4e92c9efc254a239645d1a6478360c8df54`
- upstream `contrib/extractor.sh` blob `58c3d690eba28363d500507ab1f4fe08c4d601a3`
- required worldserver data directories: `dbc`, `maps`, `vmaps`, `mmaps`

The extraction sequence follows the pinned upstream TrinityCore 3.3.5 extractor logic: `mapextractor`, `vmap4extractor`, `vmap4assembler`, then `mmaps_generator`.

## Inputs

Provide:

1. A user-supplied WoW 3.3.5a build 12340 client root containing `Data/` and `Wow.exe`.
2. A tools directory containing executable `mapextractor`, `vmap4extractor`, `vmap4assembler`, and `mmaps_generator` binaries built from the locked TrinityCore source.
3. A new or empty output directory outside the repository when practical.

The script refuses to overwrite pre-existing `Buildings`, `Cameras`, `dbc`, `maps`, `vmaps`, or `mmaps` directories in the client root. This is deliberate fail-closed behavior.

## Extract and admit

```bash
bash development/ci/trinity-wow335-client-data.sh \
  /path/to/WoW-3.3.5a-12340 \
  /path/to/trinity-tools/bin \
  /path/to/wow335-server-data
```

The output contains:

- `data/dbc/`
- `data/maps/`
- `data/vmaps/`
- `data/mmaps/`
- optional `data/Cameras/`
- `logs/` for each extraction phase
- `client-executable.sha256`
- `toolchain.sha256`
- `SHA256SUMS` for every admitted server-data file
- `ADMISSION.env` with target, provenance, file count, byte count, and deterministic manifest hash

Re-verify an admitted data set with:

```bash
cd /path/to/wow335-server-data/data
sha256sum -c ../SHA256SUMS
```

## Build-number boundary

This repository does not claim a canonical retail-client executable hash. `Wow.exe` is hashed and recorded for provenance, while the target build remains explicitly pinned to 12340 and the extraction tools are pinned to the exact TrinityCore 3.3.5 source authority. A future client hash authority can strengthen this gate without changing the extracted-data format.

## Next runtime promotion

Once a passing admitted data set exists, mount or copy its `data/` directory into the worldserver runtime `DataDir`, then rerun the loopback runtime gate. Promotion requires worldserver to progress beyond the current `EXPECTED_CLIENT_DATA_BLOCK` and bind only to `127.0.0.1:8085`; wildcard listeners remain forbidden.

The generated extractor directories are left in the supplied client root after extraction. They are never deleted automatically.
