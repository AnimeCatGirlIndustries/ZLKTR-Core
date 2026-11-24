"""Write the device record's vectors from its layout in src/model/device.zig's header,
apart from the Zig code.

    uv run --no-project python tools/device_vectors.py src/testdata/device.txt
"""
import struct
import sys


def text(s: str) -> bytes:
    b = s.encode("utf-8")
    return struct.pack("<H", len(b)) + b


def device(uid, kind, name, program, tree, schema, batch, changes, ahead, free) -> bytes:
    fields = (struct.pack("<QB", uid, kind) + text(name) + text(program)
              + struct.pack("<IIIIIB", tree, schema, batch, changes, ahead, free))
    return struct.pack("<I", len(fields)) + fields


CASES = [
    ("a-deck", device(0x0123456789ABCDEF, 1, "Left booth", "zlktr-xz 0.1.0", 1, 1, 64, 256, 6000, 2)),
    ("a-desktop", device(0xFEDCBA9876543210, 0, "Studio’s laptop", "zlktr-desktop 0.1", 1, 1, 4096, 4096, 0, 8)),
    ("no-name", device(1, 0, "", "", 0, 0, 0, 0, 0, 0)),
    ("unknown-kind", device(2, 200, "future", "x", 2, 2, 1, 1, 1, 1)),
]
MALFORMED = [
    ("malformed-cut", device(3, 1, "deck", "p", 1, 1, 1, 1, 1, 1)[:-1]),
]


def main():
    lines = [
        "# A device's record: length u32, uid u64, kind u8, name and program as u16-length UTF-8,",
        "# tree, schema, batch_rows, changes_rows, write_ahead_ms as u32, connections_free u8; little",
        "# endian. Made by tools/device_vectors.py, apart from the Zig code. A name starting",
        "# `malformed` is refused.",
        "# name hex",
    ]
    for name, b in CASES + MALFORMED:
        lines.append(f"{name} {b.hex()}")
    with open(sys.argv[1], "w") as out:
        out.write("\n".join(lines) + "\n")


main()
