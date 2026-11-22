"""Write the vectors of Serato's two objects from the format as docs/spec/serato.md states it,
apart from the Zig code.

    uv run --no-project python tools/serato_vectors.py src/testdata/serato.txt

Each line is a kind, a name, the object's bytes in hexadecimal, and what a decoder gives:
`malformed`, `-` for an object that holds nothing, or the values, as the file's header says.
The one entry taken from a real file (`real_cue`) is the body of a cue Serato wrote into an
MP3; everything else is made from the format.
"""
import struct
import sys

HEADER = [
    "# Serato's two objects, as they sit in a file's tag, and what a decoder gives.",
    "# docs/spec/serato.md. Made by tools/serato_vectors.py, from that text and apart from the Zig code.",
    "# kind name object(hex) expected",
    "# beatgrid expected: markers by commas; an inner one is seconds+beats to the next, the last",
    "#   seconds:bpm; `-` for no markers; `malformed`. Seconds and bpm are written as decimals",
    "#   each 32-bit float holds exactly.",
    "# markers expected: entries by commas in their order; cueI@MS#RRGGBB\"NAME\" or loopI@START-END;",
    "#   `-` for none; `malformed`. Entries of other names are passed over.",
]

ALPHABET = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"


def grid(markers, last, version=b"\x01\x00", count=None, cut=0):
    """markers: [(seconds, beats)], last: (seconds, bpm)."""
    n = len(markers) + (1 if last else 0)
    out = version + struct.pack(">I", n if count is None else count)
    for seconds, beats in markers:
        out += struct.pack(">fI", seconds, beats)
    if last:
        out += struct.pack(">ff", *last)
    out += b"\x00"
    return out[: len(out) - cut] if cut else out


def b64(raw):
    """Base64 as Serato writes it: no padding, lines of 72 characters."""
    text = bytearray()
    for i in range(0, len(raw), 3):
        chunk = raw[i:i + 3]
        a, b, c = (chunk + b"\x00\x00")[:3]
        quad = [ALPHABET[a >> 2], ALPHABET[(a & 3) << 4 | b >> 4], ALPHABET[(b & 15) << 2 | c >> 6], ALPHABET[c & 63]]
        text += bytes(quad[: len(chunk) + 1])
    lines = [bytes(text[i:i + 72]) for i in range(0, len(text), 72)]
    return b"\n".join(lines)


def entry(name, body):
    return name + b"\x00" + struct.pack(">I", len(body)) + body


def cue(index, ms, rgb, name):
    return entry(b"CUE", b"\x00" + bytes([index]) + struct.pack(">I", ms) + b"\x00" + rgb + b"\x00\x00" + name + b"\x00")


def loop(index, start, end):
    body = bytearray(21)
    body[1] = index
    body[2:10] = struct.pack(">II", start, end)
    body[10:14] = b"\xff\xff\xff\xff"
    return entry(b"LOOP", bytes(body))


def markers(entries, version=b"\x01\x01", inner_version=b"\x01\x01"):
    raw = inner_version + b"".join(entries) + b"\x00"
    return version + b64(raw) + b"\x00" * 20


REAL_CUE = bytes([0x00, 0x01, 0x00, 0x00, 0x71, 0x35, 0x00, 0xCC, 0x88, 0x00, 0x00, 0x00]) + b"Energy 6\x00"

CASES = [
    ("beatgrid", "steady", grid([], (0.0, 120.0)), "0:120"),
    ("beatgrid", "change", grid([(0.5, 8)], (4.5, 150.0)), "0.5+8,4.5:150"),
    ("beatgrid", "three", grid([(0.0, 4), (2.0, 16)], (9.75, 123.5)), "0+4,2+16,9.75:123.5"),
    ("beatgrid", "empty", grid([], None), "-"),
    ("beatgrid", "other_version", grid([], (0.0, 120.0), version=b"\x02\x00"), "malformed"),
    ("beatgrid", "count_past_the_end", grid([], (0.0, 120.0), count=3), "malformed"),
    ("beatgrid", "cut_short", grid([(0.5, 8)], (4.5, 150.0), cut=6), "malformed"),
    ("markers", "cues_and_a_loop", markers([
        entry(b"COLOR", b"\x00\xff\xff\xff"),
        cue(0, 0, b"\xcc\x00\x00", b""),
        cue(7, 10_000, b"\x00\xcc\x00", b"drop"),
        loop(2, 4_000, 6_000),
        entry(b"BPMLOCK", b"\x00"),
    ]), 'cue0@0#CC0000"",cue7@10000#00CC00"drop",loop2@4000-6000'),
    ("markers", "real_cue", markers([entry(b"CUE", REAL_CUE)]), 'cue1@28981#CC8800"Energy 6"'),
    ("markers", "none", markers([]), "-"),
    ("markers", "other_version", markers([cue(0, 0, b"\x00\x00\x00", b"")], version=b"\x02\x01"), "malformed"),
    ("markers", "inner_version", markers([cue(0, 0, b"\x00\x00\x00", b"")], inner_version=b"\x02\x01"), "malformed"),
    ("markers", "entry_past_the_end", markers([b"CUE\x00\x00\x00\x00\x10\x00short"]), "malformed"),
]


def main():
    out = sys.argv[1]
    with open(out, "w") as f:
        f.write("\n".join(HEADER) + "\n")
        for kind, name, data, expected in CASES:
            f.write(f"{kind} {name} {data.hex()} {expected}\n")


if __name__ == "__main__":
    main()
