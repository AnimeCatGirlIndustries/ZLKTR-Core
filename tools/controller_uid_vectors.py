"""Write the controller uid's vectors from the spec's text, apart from the Zig code.
docs/spec/units.md, A controller's uid.

    uv run --no-project python tools/controller_uid_vectors.py src/testdata/controller_uid.txt

The addresses and serials are made up. No unit's real values are ever written here.
"""
import hashlib
import struct
import sys

CONTEXT = b"zlktr device uid v1"
CASES = [
    ("000000000000", b""),
    ("0123456789ab", b"1"),
    ("aabbccddeeff", b"ABC0001234"),
    ("aabbccddeeff", b"abc0001234"),
    ("aabbccddeefe", b"ABC0001234"),
    ("102030405060", b" ABC 0001234 "),
]
HEADER = [
    "# A controller's uid: SHA-256 over the context, the address's six bytes, the serial's",
    "# u16 little-endian length and its bytes; the uid is the digest's first eight bytes,",
    "# read little-endian. docs/spec/units.md, A controller's uid.",
    "# Made by tools/controller_uid_vectors.py, from that text and apart from the Zig code.",
    "# The addresses and serials are made up: no unit's real values are ever written here.",
    "# address serial uid (hexadecimal; an empty serial is -)",
]


def main():
    lines = list(HEADER)
    for address, serial in CASES:
        a = bytes.fromhex(address)
        digest = hashlib.sha256(CONTEXT + a + struct.pack("<H", len(serial)) + serial).digest()
        uid = struct.unpack("<Q", digest[:8])[0]
        lines.append(f"{address} {serial.hex() or '-'} {uid:016x}")
    with open(sys.argv[1], "w") as out:
        out.write("\n".join(lines) + "\n")


main()
