"""Write discovery's vectors: mDNS messages built field by field from RFC 1035's layouts and
the profile's text (the umbrella's ../docs/specs/link/discovery.md, Layout), apart from the Zig code.

    uv run --no-project python tools/discovery_vectors.py src/testdata/discovery.txt

They are what a desktop that builds its records by hand sends: no name is compressed. The
uid, the name and every address are made up; the addresses are documentation ones
(RFC 5737, RFC 3849) and a made-up link-local one.
"""
import struct
import sys

SERVICE = ["_zlktr", "_tcp", "local"]
PORT = 5640  # constants.ninep.port
UID = "0000000000000042"
INSTANCE = ["Studio-" + UID] + SERVICE
HOST = ["desktop-" + UID, "local"]
V4 = bytes([192, 0, 2, 20])
LINK = bytes.fromhex("fe80000000000000" + "0000000000000020")
ROUTABLE = bytes.fromhex("20010db800000000" + "0000000000000020")
IN, FLUSH = 1, 0x8000
A, PTR, TXT, AAAA, SRV = 1, 12, 16, 28, 33

HEADER = [
    "# Discovery's messages, built field by field from RFC 1035 and ../docs/specs/link/discovery.md,",
    "# apart from the Zig code and with no name compressed: what a desktop that makes its",
    "# records by hand sends. Made again by",
    "#     uv run --no-project python tools/discovery_vectors.py src/testdata/discovery.txt",
    "# The uid, the name and the addresses are made up: documentation addresses only.",
    "# name hex",
]


def name(labels):
    return b"".join(bytes([len(label)]) + label.encode() for label in labels) + b"\x00"


def record(owner, kind, cls, ttl, data):
    return name(owner) + struct.pack(">HHIH", kind, cls, ttl, len(data)) + data


def txt(pairs):
    return b"".join(bytes([len(pair)]) + pair.encode() for pair in pairs)


def response(records):
    return struct.pack(">HHHHHH", 0, 0x8400, 0, len(records), 0, 0) + b"".join(records)


def announcement(addresses, goodbye=False, uid=UID):
    long_ttl = 0 if goodbye else 4500
    short_ttl = 0 if goodbye else 120
    records = [
        record(SERVICE, PTR, IN, long_ttl, name(INSTANCE)),
        record(INSTANCE, SRV, IN | FLUSH, short_ttl, struct.pack(">HHH", 0, 0, PORT) + name(HOST)),
        record(INSTANCE, TXT, IN | FLUSH, long_ttl, txt(["uid=" + uid, "kind=desktop", "name=Studio"])),
    ]
    for kind, data in addresses:
        records.append(record(HOST, kind, IN | FLUSH, short_ttl, data))
    return response(records)


def question(owner, kind):
    return struct.pack(">HHHHHH", 0, 0, 1, 0, 0, 0) + name(owner) + struct.pack(">HH", kind, IN)


def main():
    cases = [
        ("desktop-v4", announcement([(A, V4)])),
        ("desktop-both", announcement([(A, V4), (AAAA, ROUTABLE), (AAAA, LINK)])),
        ("desktop-v6", announcement([(AAAA, LINK)])),
        ("desktop-goodbye", announcement([(A, V4)], goodbye=True)),
        ("desktop-short-uid", announcement([(A, V4)], uid=UID[1:])),
        ("query-service", question(SERVICE, PTR)),
    ]
    lines = list(HEADER) + [f"{label} {packet.hex()}" for label, packet in cases]
    with open(sys.argv[1], "w") as out:
        out.write("\n".join(lines) + "\n")


if __name__ == "__main__":
    main()
