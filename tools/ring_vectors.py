"""Write the ring's vectors from draw.md's text, in floats and apart from the Zig code.
docs/spec/draw.md, A ring.

    uv run --no-project python tools/ring_vectors.py src/testdata/ring.txt
"""
import math
import random
import sys

OUTER, HOLE, RIM, TICK_END = 18, 10, 16, 21


def turned(px, py, turn):
    """The place in a frame whose way up is `turn` of a circle clockwise from twelve."""
    a = 2 * math.pi * turn
    out = px * math.sin(a) - py * math.cos(a)
    past = px * math.cos(a) + py * math.sin(a)
    return out, past


def inside(count, part, which, side, x, y):
    """How many pixels inside the shape the pixel's middle is; below 0 outside it."""
    unit = side / 48
    px, py = x + 0.5 - side / 2, y + 0.5 - side / 2
    r = math.hypot(px, py)
    band = {"segments": (HOLE, OUTER), "rim": (RIM, OUTER), "within": (HOLE, RIM), "edge": (HOLE, OUTER)}.get(part)
    ring = min(band[1] * unit - r, r - band[0] * unit) if band else -math.inf
    chosen = [k for k in range(count) if which >> k & 1]
    if part in ("ticks", "edge"):
        best = ring
        for k in chosen:
            out, past = turned(px, py, k / count)
            best = max(best, min(unit - abs(past), out - OUTER * unit, TICK_END * unit - out))
        return best
    if count == 1:
        return ring if chosen else -math.inf
    sides = -math.inf
    for k in chosen:
        _, past = turned(px, py, k / count)
        _, before = turned(px, py, (k + 1) / count)
        sides = max(sides, min(past, -before) - unit)
    return min(ring, sides)


def cover(count, part, which, side, x, y):
    d = inside(count, part, which, side, x, y)
    unit = side / 48
    share = (d + 3 * unit) / (2 * unit) if part == "edge" else d + 0.5
    return round(255 * min(1, max(0, share)))


def main():
    rng = random.Random(1)
    lines = [
        "# What of a pixel a ring covers, of 255. Made by tools/ring_vectors.py, apart from the Zig",
        "# code: count part which side x y cover",
    ]
    for part in ("segments", "rim", "within", "ticks", "edge"):
        for count in (1, 2, 3, 4, 6, 7, 32):
            for side in (48, 96, 73):
                # one place anywhere, and three on a line of the shape
                partly = 0
                tries = 0
                while partly < 3 and tries < 4000:
                    tries += 1
                    which = rng.getrandbits(count) or 1
                    x, y = rng.randrange(side), rng.randrange(side)
                    c = cover(count, part, which, side, x, y)
                    if 0 < c < 255:
                        partly += 1
                    elif tries > 1:
                        continue
                    lines.append(f"{count} {part} {which} {side} {x} {y} {c}")
    with open(sys.argv[1], "w") as f:
        f.write("\n".join(lines) + "\n")


main()
