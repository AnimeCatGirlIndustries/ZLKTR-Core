"""Write the measured-clock tempo vectors from units.md's text, apart from the Zig code.
docs/spec/units.md, Musical time.

    uv run --no-project python tools/tempo_vectors.py src/testdata/tempo.txt

Every value is worked out with exact fractions and rounded to the nearest, a half up.
"""
import sys
from fractions import Fraction

ONE = 1 << 32  # the fraction of a frame a beat, and of a nanosecond a frame


def nearest(x: Fraction) -> int:
    return (2 * x.numerator + x.denominator) // (2 * x.denominator)


def frame_ns(rate_hz, ppm=0):
    # a frame's length on the host clock, 32.32, ppm parts a million longer than nominal
    return nearest(Fraction(10**9, rate_hz) * (1 + Fraction(ppm, 10**6)) * ONE)


CASES = [  # (rate, ppm off nominal, nanoseconds a beat)
    (44_100, 0, 500_000_000),
    (48_000, 0, 500_000_000),
    (44_100, 40, 500_000_000),
    (44_100, -40, 500_000_000),
    (44_100, 0, 3_000_000_000),
    (96_000, 0, 60_060_060),
]


def main():
    lines = [
        "# A tempo on a measured audio clock: frame_ns is 32.32 ns a frame, beat_frames 32.32",
        "# frames a beat. beat_frames = beat_ns * 2^64 / frame_ns; back = beat_frames * frame_ns / 2^64,",
        "# each to the nearest. Made by tools/tempo_vectors.py, apart from the Zig code.",
        "# frame_ns beat_ns beat_frames back",
    ]
    for rate, ppm, beat_ns in CASES:
        f = frame_ns(rate, ppm)
        bf = nearest(Fraction(beat_ns * ONE * ONE, f))
        back = nearest(Fraction(bf * f, ONE * ONE))
        lines.append(f"{f} {beat_ns} {bf} {back}")
    with open(sys.argv[1], "w") as out:
        out.write("\n".join(lines) + "\n")


main()
