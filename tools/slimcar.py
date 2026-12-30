#!/usr/bin/env python3
"""tools/slimcar.py Assets.car - every picture once: actool writes the same bytes again for each icon that has them
(the dynamic icons' one dark picture 14 times over, for phones and for tablets). the file is a table of blocks,
number -> place: the ones that are alike get the same place, nothing else changes"""
import struct
import sys
from pathlib import Path


def blocks(d):
    """where the table is, and each block's place and length"""
    at = struct.unpack(">I", d[16:20])[0]
    n = struct.unpack(">I", d[at:at + 4])[0]
    return at, [struct.unpack(">II", d[at + 4 + 8 * i:at + 12 + 8 * i]) for i in range(n)]


def slim(d):
    if d[:8] != b"BOMStore":
        raise SystemExit("not an asset catalog")
    at, table = blocks(d)
    size, vars_at, vars_len = struct.unpack(">III", d[20:32])
    out = bytearray(d[:512])
    place = {}

    def put(b):
        out.extend(b"\0" * (-len(out) % 16))
        out.extend(b)
        return len(out) - len(b)
    new = []
    for a, n in table:
        b = d[a:a + n]
        if n and b not in place:
            place[b] = put(b)
        new.append((place[b] if n else 0, n))
    names = put(d[vars_at:vars_at + vars_len])
    # the table's own tail (the list of free places) is empty now: all of it is in use
    index = struct.pack(">I", len(new)) + b"".join(struct.pack(">II", *p) for p in new)
    index += b"\0" * (size - len(index))
    out[16:32] = struct.pack(">IIII", put(index), size, names, vars_len)
    out = bytes(out)
    if [d[a:a + n] for a, n in table] != [out[a:a + n] for a, n in blocks(out)[1]]:
        raise SystemExit("a block changed")
    return out


if __name__ == "__main__":
    f = Path(sys.argv[1])
    old = f.read_bytes()
    new = slim(old)
    f.write_bytes(new)
    print(f"{f.name}: {len(old)} -> {len(new)}")
