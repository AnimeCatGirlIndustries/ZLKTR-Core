"""Write the controller uid's vectors from the spec's text, apart from the Zig code.
docs/spec/units.md, A controller's uid.

    uv run --no-project python tools/controller_uid_vectors.py src/testdata/controller_uid.txt

The addresses are made up. No unit's real values are ever written here.
"""
import hashlib
import struct
import sys

CONTEXT = b"zlktr device uid v1"
CASES = ["000000000000", "0123456789ab", "aabbccddeeff", "aabbccddeefe"]
HEADER = [
    "# A controller's uid: SHA-256 over the context and the address's six bytes; the uid is",
    "# the digest's first eight bytes, read little-endian. docs/spec/units.md, A controller's uid.",
    "# Made by tools/controller_uid_vectors.py, from that text and apart from the Zig code.",
    "# The addresses are made up: no unit's real values are ever written here.",
    "# address uid (hexadecimal)",
]


def main():
    lines = list(HEADER)
    for address in CASES:
        digest = hashlib.sha256(CONTEXT + bytes.fromhex(address)).digest()
        uid = struct.unpack("<Q", digest[:8])[0]
        lines.append(f"{address} {uid:016x}")
    with open(sys.argv[1], "w") as out:
        out.write("\n".join(lines) + "\n")


main()
