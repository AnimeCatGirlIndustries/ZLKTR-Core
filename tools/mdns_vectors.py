# /// script
# dependencies = ["zeroconf==0.136.0"]
# ///
"""Write the mDNS codec's vectors (src/mdns.zig) with python-zeroconf, an mDNS
implementation apart from ours.

    uv run tools/mdns_vectors.py src/testdata/mdns.txt

Every address is from the range kept for documentation (RFC 5737), no host's.
"""
import sys
import struct

from zeroconf import DNSAddress, DNSOutgoing, DNSPointer, DNSQuestion, DNSService, DNSText, const

SERVICE = "_zlktr._tcp.local."
PORT = 5640  # constants.ninep.port
UNIQUE = const._CLASS_IN | const._CLASS_UNIQUE


def txt(*pairs: str) -> bytes:
    out = b""
    for p in pairs:
        b = p.encode()
        out += bytes([len(b)]) + b
    return out


def add_service(out, instance: str, host: str, port: int, pairs, address: bytes):
    out.add_answer_at_time(DNSPointer(SERVICE, const._TYPE_PTR, const._CLASS_IN, 4500, instance), 0)
    out.add_answer_at_time(DNSService(instance, const._TYPE_SRV, UNIQUE, 120, 0, 0, port, host), 0)
    out.add_answer_at_time(DNSText(instance, const._TYPE_TXT, UNIQUE, 4500, txt(*pairs)), 0)
    out.add_answer_at_time(DNSAddress(host, const._TYPE_A, UNIQUE, 120, address), 0)


def response(instance: str, host: str, port: int, pairs, address: bytes) -> bytes:
    out = DNSOutgoing(const._FLAGS_QR_RESPONSE | const._FLAGS_AA)
    add_service(out, instance, host, port, pairs, address)
    return out.packets()[0]


def query(name: str, kind: int) -> bytes:
    out = DNSOutgoing(const._FLAGS_QR_QUERY)
    out.add_question(DNSQuestion(name, kind, const._CLASS_IN))
    return out.packets()[0]


CASES = [
    # a query for every zlktr service on the link
    ("query-ptr", query(SERVICE, const._TYPE_PTR)),
    # a desktop answering: its instance, its port, its uid, kind and name, its address
    ("desktop-answer", response("Studio._zlktr._tcp.local.", "studio-mac.local.", PORT,
                                ("uid=fedcba9876543210", "kind=desktop", "name=Studio"), bytes([192, 0, 2, 20]))),
    # the deck's own announcement, as the deck writes it
    ("deck-announce", response("DECK-0123456789abcdef._zlktr._tcp.local.", "deck-0123456789abcdef.local.", PORT,
                               ("uid=0123456789abcdef", "kind=deck", "name=DECK"), bytes([192, 0, 2, 30]))),
]

ok = CASES[0][1]
MALFORMED = [
    # cut inside the question
    ("malformed-cut", ok[:-3]),
    # the question's name a pointer to itself
    ("malformed-loop", ok[:12] + bytes([0xC0, 12]) + ok[-4:]),
    # a pointer forward, past the message's end
    ("malformed-forward", ok[:12] + bytes([0xC0, 0xFF]) + ok[-4:]),
]

# Each section is populated independently by the reference implementation. The
# authority record is probe data, not an answer to put into a response cache.
instance = "Studio._zlktr._tcp.local."
host = "studio-mac.local."
sections = DNSOutgoing(const._FLAGS_QR_QUERY | const._FLAGS_TC)
sections.add_question(DNSQuestion(instance, const._TYPE_ANY, UNIQUE))
sections.add_answer_at_time(DNSPointer(SERVICE, const._TYPE_PTR, const._CLASS_IN, 4500, instance), 0)
# This pinned release's add_authorative_answer helper is typed only for PTR;
# the outgoing section itself accepts the SRV probe record through DNSRecord.
sections.authorities.append(DNSService(instance, const._TYPE_SRV, const._CLASS_IN, 120, 0, 0, PORT, host))
sections.add_additional_answer(DNSText(instance, const._TYPE_TXT, const._CLASS_IN, 4500,
                                      txt("uid=fedcba9876543210", "kind=desktop", "name=Studio")))
sections.add_additional_answer(DNSAddress(host, const._TYPE_A, const._CLASS_IN, 120, bytes([192, 0, 2, 20])))


def with_large_txt(payload):
    out = DNSOutgoing(const._FLAGS_QR_RESPONSE | const._FLAGS_AA)
    out.add_answer_at_time(DNSText("unrelated.local.", const._TYPE_TXT, UNIQUE, 120, payload), 0)
    add_service(out, instance, host, PORT,
                ("uid=fedcba9876543210", "kind=desktop", "name=Studio"), bytes([192, 0, 2, 20]))
    return out.packets()[0]


# Deliberately malformed length-prefixed text can be emitted by the reference,
# which treats TXT RDATA as opaque. No Zig serializer supplies these bytes.
tail = DNSOutgoing(const._FLAGS_QR_RESPONSE | const._FLAGS_AA)
tail.add_answer_at_time(DNSAddress(host, const._TYPE_A, UNIQUE, 120, bytes([192, 0, 2, 20])), 0)
tail.add_answer_at_time(DNSText(instance, const._TYPE_TXT, UNIQUE, 120,
                                txt("uid=fedcba9876543210") + bytes([10]) + b"x"), 0)

# These DNS edge cases are assembled from the RFC field layout using Python's
# independent struct packer, not by calling either copy of the Zig codec.
def wire_name(*labels):
    return b"".join(bytes([len(label)]) + label for label in labels) + b"\0"


def raw_answer(kind, rrclass, rdata):
    return (struct.pack("!6H", 0, 0x8400, 0, 1, 0, 0) + wire_name(b"other", b"local")
            + struct.pack("!HHIH", kind, rrclass, 120, len(rdata)) + rdata)


long_name = wire_name(b"a" * 63, b"b" * 63, b"c" * 63, b"d" * 62)
assert len(long_name) == 256  # RFC 6762 appendix C, final root byte included.
long_query = (struct.pack("!6H", 0, 0, 2, 0, 0, 0) + long_name + struct.pack("!HH", 1, 1)
              + b"\xc0\x0c" + struct.pack("!HH", 1, 1))
EXTRA = [
    ("sections-query", sections.packets()[0]),
    ("answer-large-txt", with_large_txt(bytes([255]) + b"x" * 255 + bytes([1]) + b"y")),
    ("malformed-large-txt", with_large_txt(bytes([255]) + b"x" * 255 + bytes([10]) + b"y")),
    ("malformed-txt-tail", tail.packets()[0]),
    # An A in another class is opaque to the Internet decoder, even when its
    # layout differs. The high bit is still a record flush flag for this type.
    ("answer-foreign-class", raw_answer(1, 0x8003, b"foreign")),
    # For an OPT pseudo-RR, all 16 class bits encode a size, not cache flush.
    ("answer-opt", raw_answer(41, 0x9000, b"")),
    ("query-long-name", long_query),
]

with open(sys.argv[1], "w") as f:
    f.write("# mDNS messages written by python-zeroconf 0.136.0, apart from the Zig code. Made again by\n")
    f.write("#     uv run tools/mdns_vectors.py src/testdata/mdns.txt\n")
    f.write("# and kept in the tree: a few lines of text from a pinned reference, documentation addresses\n")
    f.write("# only, so the build and the tests stay offline. A name starting `malformed` is refused.\n")
    f.write("# answer-foreign-class, answer-opt and query-long-name use Python struct field layouts.\n")
    f.write("# name hex\n")
    for name, data in CASES + MALFORMED + EXTRA:
        f.write(f"{name} {data.hex()}\n")
