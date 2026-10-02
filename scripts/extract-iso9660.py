#!/usr/bin/env python3
import argparse
import struct
from pathlib import Path

SECTOR = 2048


def u32le(buf, offset):
    return struct.unpack_from('<I', buf, offset)[0]


def decode_name(raw, joliet):
    if raw in (b'\x00', b'\x01'):
        return None
    name = raw.decode('utf-16-be' if joliet else 'ascii', errors='strict')
    if ';' in name:
        name = name.rsplit(';', 1)[0]
    return name.rstrip('.')


def iter_records(fp, extent, size, joliet):
    fp.seek(extent * SECTOR)
    data = fp.read(size)
    pos = 0
    while pos < len(data):
        record_len = data[pos]
        if record_len == 0:
            pos = ((pos // SECTOR) + 1) * SECTOR
            continue
        record = data[pos:pos + record_len]
        if len(record) < 34:
            raise RuntimeError('truncated directory record')
        lba = u32le(record, 2)
        length = u32le(record, 10)
        flags = record[25]
        name_len = record[32]
        name = decode_name(record[33:33 + name_len], joliet)
        if name is not None:
            yield name, lba, length, flags
        pos += record_len


def choose_root(fp):
    primary = None
    for sector in range(16, 256):
        fp.seek(sector * SECTOR)
        desc = fp.read(SECTOR)
        if len(desc) != SECTOR or desc[1:6] != b'CD001':
            raise RuntimeError('invalid ISO volume descriptor')
        kind = desc[0]
        if kind == 1 and primary is None:
            primary = (desc, False)
        if kind == 2 and desc[88:91] in (b'%/@', b'%/C', b'%/E'):
            return desc, True
        if kind == 255:
            break
    if primary:
        return primary
    raise RuntimeError('no usable ISO9660/Joliet descriptor')


def safe_component(name):
    if name in ('', '.', '..') or '/' in name or '\\' in name or '\x00' in name:
        raise RuntimeError(f'unsafe ISO path component: {name!r}')
    return name


def extract(iso_path, out_path):
    out = Path(out_path).resolve()
    out.mkdir(parents=True, exist_ok=True)
    if any(out.iterdir()):
        raise RuntimeError(f'refusing non-empty extraction directory: {out}')

    with open(iso_path, 'rb') as fp:
        descriptor, joliet = choose_root(fp)
        root = descriptor[156:190]
        root_extent = u32le(root, 2)
        root_size = u32le(root, 10)
        stack = [(out, root_extent, root_size)]
        files = 0
        dirs = 0

        while stack:
            base, extent, size = stack.pop()
            for name, entry_extent, entry_size, flags in iter_records(fp, extent, size, joliet):
                name = safe_component(name)
                target = (base / name).resolve()
                if out != target and out not in target.parents:
                    raise RuntimeError('path escape detected')
                if flags & 0x02:
                    target.mkdir(exist_ok=True)
                    dirs += 1
                    stack.append((target, entry_extent, entry_size))
                    continue

                target.parent.mkdir(parents=True, exist_ok=True)
                fp.seek(entry_extent * SECTOR)
                remaining = entry_size
                with open(target, 'wb') as out_fp:
                    while remaining:
                        chunk = fp.read(min(1024 * 1024, remaining))
                        if not chunk:
                            raise RuntimeError(f'unexpected EOF extracting {name}')
                        out_fp.write(chunk)
                        remaining -= len(chunk)
                files += 1

    return files, dirs, joliet


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('iso')
    parser.add_argument('out')
    args = parser.parse_args()
    files, dirs, joliet = extract(args.iso, args.out)
    print(f'extracted_files={files} extracted_dirs={dirs} joliet={int(joliet)} out={Path(args.out).resolve()}')


if __name__ == '__main__':
    main()
