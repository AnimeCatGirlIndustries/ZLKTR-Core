"""Write the vectors of a list's file from its layout in src/list/file.zig's header and
src/list/reference.zig, apart from the Zig code.

    uv run --no-project python tools/list_vectors.py src/testdata/list.txt
"""
import struct
import sys

M = (1 << 64) - 1
P1, P2, P3, P4, P5 = (0x9E3779B185EBCA87, 0xC2B2AE3D27D4EB4F, 0x165667B19E3779F9,
                      0x85EBCA77C2B2AE63, 0x27D4EB2F165667C5)


def rotl(x, r):
    return ((x << r) | (x >> (64 - r))) & M


def step(acc, lane):
    return rotl((acc + lane * P2) & M, 31) * P1 & M


def xxh64(data: bytes) -> int:
    """XxHash64, seed 0, from its published description."""
    at, n = 0, len(data)
    if n >= 32:
        v = [(P1 + P2) & M, P2, 0, -P1 & M]
        while at + 32 <= n:
            v = [step(a, x) for a, x in zip(v, struct.unpack_from("<4Q", data, at))]
            at += 32
        h = sum(rotl(a, r) for a, r in zip(v, (1, 7, 12, 18))) & M
        for a in v:
            h = ((h ^ step(0, a)) * P1 + P4) & M
    else:
        h = P5
    h = (h + n) & M
    while at + 8 <= n:
        h = (rotl(h ^ step(0, struct.unpack_from("<Q", data, at)[0]), 27) * P1 + P4) & M
        at += 8
    if at + 4 <= n:
        h = (rotl(h ^ struct.unpack_from("<I", data, at)[0] * P1 & M, 23) * P2 + P3) & M
        at += 4
    for b in data[at:]:
        h = rotl(h ^ b * P5 & M, 11) * P1 & M
    h = (h ^ h >> 33) * P2 & M
    h = (h ^ h >> 29) * P3 & M
    return h ^ h >> 32


assert xxh64(b"") == 0xEF46DB3751D8E999 and xxh64(b"abc") == 0x44BC2CF5AD770999


def raw(b: bytes) -> bytes:
    return struct.pack("<H", len(b)) + b


def text(s: str) -> bytes:
    return raw(s.encode("utf-8"))


def optional(b) -> bytes:
    return b"\0" if b is None else b"\1" + b


def file_of(path: bytes, length, stamp) -> bytes:
    return raw(path) + struct.pack("<QI", length, stamp)


def drive(uid, serial, sectors) -> bytes:
    return b"\0" + optional(None if uid is None else struct.pack("<Q", uid)) + struct.pack("<IQ", serial, sectors)


def desktop(library) -> bytes:
    return b"\1" + struct.pack("<Q", library)


def reference(on, source, track=None, audio=None, copy=None) -> bytes:
    if audio:
        key, rule, rate, frames = audio
        audio = struct.pack("<QBI", key, rule, rate) + optional(None if frames is None else struct.pack("<Q", frames))
    return on + source + optional(struct.pack("<QQ", *track) if track else None) + optional(audio) + optional(copy)


def entry(uid, place, title, artist, ref) -> bytes:
    return struct.pack("<QQ", uid, place) + text(title) + text(artist) + ref


def marks(m) -> bytes:
    return struct.pack("<H", len(m)) + b"".join(struct.pack("<QQ", *x) for x in m)


def whole(entries, tie=None, form=1, extra=b"", count=None) -> bytes:
    fields = struct.pack("<BQQQ", form, 0xA1, 7, 0xB2)
    fields += optional(None if tie is None else struct.pack("<QQ", *tie[0]) + marks(tie[1]) + marks(tie[2]))
    fields += struct.pack("<H", len(entries) if count is None else count) + b"".join(entries) + extra
    record = struct.pack("<I", len(fields)) + fields
    return record + struct.pack("<Q", xxh64(record))


ONE = entry(0x11, 0x12, "Title", "Ärtist",
            reference(drive(None, 0xCAFEF00D, 0x1_0000_0001), file_of(b"House/a\xff.wav", 0x1_0000_0002, 0x65000000)))
TWO = entry(0x21, 0x22, "", "",
            reference(desktop(0x31), file_of(b"Music/b.mp3", 5, 6), (0x41, 0x42), (0x51, 1, 44100, None), file_of(b"b.mp3", 7, 8)))
THREE = entry(0x61, 0x62, "x", "y",
              reference(drive(0x71, 1, 2), file_of(b"c.flac", 3, 4), None, (0x81, 1, 48000, 9)))
TIE = ((6, 0xC3), [(0x11, 0x12), (0x21, 0x99)], [(0x61, 0x62)])

CASES = [
    ("empty", whole([])),
    ("alone", whole([ONE, TWO, THREE])),
    ("tied", whole([ONE, TWO, THREE], TIE)),
    ("later", whole([ONE, TWO, THREE], TIE, extra=b"\x05later")),
]
BAD = entry(0x11, 0x12, "T", "A", reference(desktop(1), file_of(b"no-root.wav", 1, 1)))
MALFORMED = [
    ("form", whole([], form=2)),
    ("hash", whole([ONE])[:-1] + b"\0"),
    ("taken-twice", whole([], (TIE[0], [(1, 2), (1, 3)], []))),
    ("sent-twice", whole([], (TIE[0], [], [(1, 2), (1, 3)]))),
    ("marks-over", whole([], (TIE[0], [(i, i) for i in range(501)], []))),
    ("entry-twice", whole([ONE, ONE])),
    ("entry-short", whole([ONE], count=2)),
    ("entry-invalid", whole([BAD])),
    ("title-long", whole([entry(1, 2, "t" * 129, "", reference(drive(None, 1, 2), file_of(b"a", 1, 1)))])),
    ("artist-long", whole([entry(1, 2, "", "a" * 97, reference(drive(None, 1, 2), file_of(b"a", 1, 1)))])),
    ("kind", whole([ONE.replace(text("Ärtist") + b"\0", text("Ärtist") + b"\2")])),
]


def main():
    lines = [
        "# A list's file, as src/list/file.zig's header says. Made by tools/list_vectors.py, apart from",
        "# the Zig code. `later` is a later writer's, with a field more. A name starting `malformed` is",
        "# refused.",
        "# name hex",
    ]
    for name, b in CASES + [("malformed-" + n, b) for n, b in MALFORMED]:
        lines.append(f"{name} {b.hex()}")
    with open(sys.argv[1], "w") as out:
        out.write("\n".join(lines) + "\n")


main()
