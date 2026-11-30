"""Write the resume's and the key schedule's vectors, apart from the Zig code.
docs/ninep-plan.md, The handshake and keying (O42); docs/spec/ninep.md, Pairing.

    uv run --no-project python tools/resume_vectors.py src/ninep/testdata/resume.txt

ristretto255 here is written from RFC 9496's formulas and checked against its encodings of
the generator's first multiples before anything is written; HMAC, HKDF and SHA-512 are
Python's own. Nothing of the Zig code is used. Keys, uids and random bytes are made up.
"""
import hashlib
import hmac
import sys

# ---- ristretto255, RFC 9496

P = 2**255 - 19
D = (-121665 * pow(121666, P - 2, P)) % P
SQRT_M1 = pow(2, (P - 1) // 4, P)


def is_negative(x):
    return (x % P) & 1


def ct_abs(x):
    x %= P
    return (P - x) % P if is_negative(x) else x


def sqrt_ratio_m1(u, v):
    u %= P
    v %= P
    r = (u * pow(v, 3, P)) * pow(u * pow(v, 7, P), (P - 5) // 8, P) % P
    check = v * r * r % P
    correct = check == u
    flipped = check == (-u) % P
    flipped_i = check == (-u * SQRT_M1) % P
    if flipped or flipped_i:
        r = r * SQRT_M1 % P
    return (correct or flipped), ct_abs(r)


INVSQRT_A_MINUS_D = sqrt_ratio_m1(1, (-1 - D) % P)[1]


def add(p1, p2):
    x1, y1, z1, t1 = p1
    x2, y2, z2, t2 = p2
    a = (y1 - x1) * (y2 - x2) % P
    b = (y1 + x1) * (y2 + x2) % P
    c = t1 * 2 * D * t2 % P
    d = z1 * 2 * z2 % P
    e, f, g, h = b - a, d - c, d + c, b + a
    return (e * f % P, g * h % P, f * g % P, e * h % P)


IDENTITY = (0, 1, 1, 0)


def mul(k, point):
    out = IDENTITY
    for bit in bin(k)[2:]:
        out = add(out, out)
        if bit == "1":
            out = add(out, point)
    return out


def base_point():
    y = 4 * pow(5, P - 2, P) % P
    _, x = sqrt_ratio_m1((y * y - 1) % P, (D * y * y + 1) % P)
    return (x, y, 1, x * y % P)


def encode(point):
    x0, y0, z0, t0 = point
    u1 = (z0 + y0) * (z0 - y0) % P
    u2 = x0 * y0 % P
    _, invsqrt = sqrt_ratio_m1(1, u1 * u2 * u2)
    den1 = invsqrt * u1 % P
    den2 = invsqrt * u2 % P
    z_inv = den1 * den2 * t0 % P
    ix0 = x0 * SQRT_M1 % P
    iy0 = y0 * SQRT_M1 % P
    enchanted = den1 * INVSQRT_A_MINUS_D % P
    rotate = is_negative(t0 * z_inv)
    x, y, den_inv = (iy0, ix0, enchanted) if rotate else (x0, y0, den2)
    if is_negative(x * z_inv):
        y = (-y) % P
    s = ct_abs(den_inv * (z0 - y))
    return s.to_bytes(32, "little")


def decode(data):
    s = int.from_bytes(data, "little")
    assert s < P and not is_negative(s), "not a canonical encoding"
    ss = s * s % P
    u1 = (1 - ss) % P
    u2 = (1 + ss) % P
    u2_sqr = u2 * u2 % P
    v = (-(D * u1 * u1) - u2_sqr) % P
    was_square, invsqrt = sqrt_ratio_m1(1, v * u2_sqr)
    den_x = invsqrt * u2 % P
    den_y = invsqrt * den_x * v % P
    x = ct_abs(2 * s * den_x)
    y = u1 * den_y % P
    t = x * y % P
    assert was_square and not is_negative(t) and y != 0, "not a point"
    return (x, y, 1, t)


B = base_point()
RFC9496_MULTIPLES = [
    "0000000000000000000000000000000000000000000000000000000000000000",
    "e2f2ae0a6abc4e71a884a961c500515f58e30b6aa582dd8db6a65945e08d2d76",
    "6a493210f7499cd17fecb510ae0cea23a110e8d5b901f8acadd3095c73a3b919",
    "94741f5d5d52755ece4f23f044ee27d5d1ea1e2bd196b462166b16152a9d0259",
]
for i, expected in enumerate(RFC9496_MULTIPLES):
    assert encode(mul(i, B)).hex() == expected, f"ristretto255 disagrees with RFC 9496 at {i}B"
    if i:
        assert encode(decode(bytes.fromhex(expected))).hex() == expected

# ---- the resume and the key schedule, as docs/ninep-plan.md has them


def sample_scalar(random):
    b = bytearray(random)
    b[31] &= 0x0F
    return int.from_bytes(b, "little")


def lv(data):
    n = len(data)
    out = bytearray()
    while True:
        byte = n & 0x7F
        n >>= 7
        out.append(byte | (0x80 if n else 0))
        if not n:
            return bytes(out) + data


def u64(v):
    return v.to_bytes(8, "little")


def hkdf_expand(prk, info):
    return hmac.new(prk, info + b"\x01", hashlib.sha512).digest()[:32]


def resume_case(key, server, client, sid, random_s, random_c):
    yr = sample_scalar(hashlib.sha512(b"zlktr 9P2000 resume scalar" + random_s).digest()[:32])
    yc = sample_scalar(random_c)
    point_r = encode(mul(yr, B))
    point_c = encode(mul(yc, B))
    e_server = encode(mul(yr, decode(point_c)))
    e_client = encode(mul(yc, decode(point_r)))
    assert e_server == e_client
    t = lv(b"zlktr 9P2000 resume") + lv(u64(server)) + lv(u64(client)) + lv(sid) + lv(point_r) + lv(point_c)
    tag_c = hmac.new(key, b"zlktr 9P2000 resume client" + t, hashlib.sha512).digest()
    tag_s = hmac.new(key, b"zlktr 9P2000 resume server" + t, hashlib.sha512).digest()
    challenge = bytes([5]) + u64(server) + sid + bytes(32) + point_r
    response = bytes([7]) + point_c + tag_c
    confirmation = bytes([4]) + tag_s
    th = hashlib.sha512(challenge + response).digest()
    prk = hmac.new(b"zlktr 9P2000 keys", key + e_server, hashlib.sha512).digest()
    keys = [hkdf_expand(prk, label + th) for label in (b"zlktr 9P2000 to server", b"zlktr 9P2000 to client", b"zlktr 9P2000 binding")]
    return [challenge, response, confirmation] + keys


CASES = [
    # kept key, server uid, client uid, sid, the server's random, the client's random
    (bytes(range(64)), 0x1111222233334444, 0x5555666677778888, bytes(range(16)), bytes([0x11] * 32), bytes([0x22] * 32)),
    (bytes([0xA5] * 64), 0x0102030405060708, 0x1112131415161718, bytes([0x5A] * 16), bytes(range(32, 64)), bytes(range(64, 96))),
]

HEADER = [
    "# A resume and its connection keys. The challenge: kind 5, the server's uid (8, little",
    "# endian), sid, the code's point (zero: no code shown), Yr = yr*B, where yr is the draft's",
    "# sample_scalar of SHA-512(\"zlktr 9P2000 resume scalar\" || the server's random)[0..32]. The",
    "# response: kind 7, Yc = yc*B (yc the sample_scalar of the client's random), and HMAC-SHA512",
    "# under the kept key over \"zlktr 9P2000 resume client\" || T, where T is lv_cat of",
    "# \"zlktr 9P2000 resume\", both uids, sid, Yr, Yc. The confirmation: kind 4, the same tag with",
    "# \"server\". Keys: HKDF-SHA512, extract under \"zlktr 9P2000 keys\" from the kept key || E (E",
    "# = yr*Yc), expand to 32 bytes under \"zlktr 9P2000 to server\" / \"to client\" / \"binding\"",
    "# || SHA-512(challenge || response). docs/ninep-plan.md, The handshake and keying (O42).",
    "# Made by tools/resume_vectors.py, with ristretto255 from RFC 9496 and nothing of the Zig code.",
    "# resume key server client sid random_s random_c challenge response confirmation to_server to_client binding",
]


def main():
    lines = list(HEADER)
    for key, server, client, sid, random_s, random_c in CASES:
        out = resume_case(key, server, client, sid, random_s, random_c)
        fields = [key.hex(), f"{server:016x}", f"{client:016x}", sid.hex(), random_s.hex(), random_c.hex()] + [x.hex() for x in out]
        lines.append("resume " + " ".join(fields))
    with open(sys.argv[1], "w") as f:
        f.write("\n".join(lines) + "\n")


main()
