"""Write the sealed record's vectors, apart from the Zig code. docs/spec/ninep.md, The seal.

    uv run --no-project --with cryptography python tools/seal_vectors.py src/ninep/testdata/seal.txt

ChaCha20-Poly1305 here is the `cryptography` package's (OpenSSL's), not Zig's. The keys and
messages are made up.
"""
import struct
import sys

from cryptography.hazmat.primitives.ciphers.aead import ChaCha20Poly1305

# RFC 8439, section 2.8.2: the AEAD's own vector, so the primitive is checked as well as the
# record around it.
RFC_KEY = bytes(range(0x80, 0xA0))
RFC_NONCE = bytes.fromhex("070000004041424344454647")
RFC_AAD = bytes.fromhex("50515253c0c1c2c3c4c5c6c7")
RFC_PLAINTEXT = (
    b"Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the "
    b"future, sunscreen would be it."
)
RFC_CIPHERTEXT = bytes.fromhex(
    "d31a8d34648e60db7b86afbc53ef7ec2a4aded51296e08fea9e2b5a736ee62d63dbea45e8ca9671282fafb69da92728b"
    "1a71de0a9e060b2905d6a5b67ecd3b3692ddbd7f2d778b8c9803aee328091b58fab324e4fad675945585808b4831d7bc"
    "3ff4def08e4b7a9de576d26586cec64b6116"
)
RFC_TAG = bytes.fromhex("1ae10b594f09e26a7e902ecbd0600691")

# A 9P2000 Tclunk of fid 3, tag 1, and an Rread of four bytes, as whole messages.
TCLUNK = bytes.fromhex("0b000000780100" + "03000000")
RREAD = bytes.fromhex("0f000000750200" + "04000000" + "61626364")

RECORDS = [
    # key, the direction's count, the message
    (bytes(range(32)), 0, TCLUNK),
    (bytes(range(32)), 1, TCLUNK),
    (bytes(range(32, 64)), 0, RREAD),
    (bytes([0xFF] * 32), 0xFFFFFFFFFFFFFFFE, RREAD),
]

HEADER = [
    "# The sealed record: length[4], little endian, of what follows; one whole 9P message under",
    "# ChaCha20-Poly1305, the nonce four zero bytes and the direction's count as eight bytes",
    "# little endian, the length's four bytes as associated data; the tag[16].",
    "# docs/spec/ninep.md, The seal. Made by tools/seal_vectors.py with the `cryptography`",
    "# package, apart from the Zig code. Keys and messages are made up.",
    "# aead key nonce aad plaintext ciphertext tag  (RFC 8439, 2.8.2)",
    "# record key count message record",
]


def record(key, count, message):
    length = struct.pack("<I", len(message) + 16)
    nonce = b"\x00\x00\x00\x00" + struct.pack("<Q", count)
    sealed = ChaCha20Poly1305(key).encrypt(nonce, message, length)  # ciphertext || tag
    return length + sealed


def main():
    sealed = ChaCha20Poly1305(RFC_KEY).encrypt(RFC_NONCE, RFC_PLAINTEXT, RFC_AAD)
    assert sealed == RFC_CIPHERTEXT + RFC_TAG, "the package disagrees with RFC 8439"
    lines = list(HEADER)
    lines.append(
        "aead "
        + " ".join(x.hex() for x in (RFC_KEY, RFC_NONCE, RFC_AAD, RFC_PLAINTEXT, RFC_CIPHERTEXT, RFC_TAG))
    )
    for key, count, message in RECORDS:
        lines.append(f"record {key.hex()} {count} {message.hex()} {record(key, count, message).hex()}")
    with open(sys.argv[1], "w") as out:
        out.write("\n".join(lines) + "\n")


main()
