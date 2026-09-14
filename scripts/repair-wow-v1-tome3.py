#!/usr/bin/env python3
import hashlib, pathlib, sys, zlib

ORIGINAL_SHA = "2f20692c6163ed52d0718ffe4afcc9340570284cd373ee65ebfb50bcb2847c50"
REPAIRED_SHA = "0425fb34d51de1388063ad23ec806b7802d7f687effc9cfb85d75de8d6fbf175"
RECOVERED_SHA = "3180cf7689057002931105b8ad013c740362f22b81d1dc2d879766ac94e5bdab"
BLOCK_OFFSET = 314_109_684
BLOCK_SIZE = 37_430
DECLARED_SIZE = 66_708


def sha256(b: bytes) -> str:
    return hashlib.sha256(b).hexdigest()


def main() -> int:
    if len(sys.argv) != 2:
        print(f"usage: {sys.argv[0]} 'Installer Tome 3.mpq'", file=sys.stderr)
        return 64
    path = pathlib.Path(sys.argv[1])
    data = bytearray(path.read_bytes())
    current = sha256(data)
    if current == REPAIRED_SHA:
        print(f"already repaired sha256={current}")
        return 0
    if current != ORIGINAL_SHA:
        print(f"refusing unexpected Tome3 sha256={current}", file=sys.stderr)
        return 65
    block = bytes(data[BLOCK_OFFSET:BLOCK_OFFSET + BLOCK_SIZE])
    if len(block) != BLOCK_SIZE:
        print("target block outside file", file=sys.stderr)
        return 66
    if block[0] != 0x02:
        print(f"unexpected MPQ compression mask 0x{block[0]:02x}", file=sys.stderr)
        return 67

    stream = block[1:]
    try:
        zlib.decompress(stream)
        print("unexpectedly valid original zlib stream; refusing mutation", file=sys.stderr)
        return 68
    except zlib.error:
        pass

    if len(stream) < 6:
        return 69
    try:
        recovered_plus = zlib.decompress(stream[2:-4], -15)
    except zlib.error as e:
        print(f"raw deflate recovery failed: {e}", file=sys.stderr)
        return 70
    if len(recovered_plus) < DECLARED_SIZE:
        print(f"recovered only {len(recovered_plus)} bytes", file=sys.stderr)
        return 71
    recovered = recovered_plus[:DECLARED_SIZE]
    if recovered[:4] != b"BLP2":
        print("recovered payload is not BLP2", file=sys.stderr)
        return 72
    if sha256(recovered) != RECOVERED_SHA:
        print(f"recovered payload hash mismatch: {sha256(recovered)}", file=sys.stderr)
        return 73

    replacement = b"\x02" + zlib.compress(recovered, 9)
    if len(replacement) > BLOCK_SIZE:
        print("recompressed member no longer fits fixed MPQ block", file=sys.stderr)
        return 74
    replacement += block[len(replacement):]
    if len(replacement) != BLOCK_SIZE:
        return 75
    data[BLOCK_OFFSET:BLOCK_OFFSET + BLOCK_SIZE] = replacement
    final = sha256(data)
    if final != REPAIRED_SHA:
        print(f"repaired archive hash mismatch: {final}", file=sys.stderr)
        return 76
    path.write_bytes(data)
    print(f"repaired sha256={final} payload_sha256={RECOVERED_SHA}")
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
