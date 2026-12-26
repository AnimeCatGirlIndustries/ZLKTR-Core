"""Write the tempo vectors from units.md's text, apart from the Zig code.
docs/spec/units.md, Musical time.

    uv run --no-project python tools/tempo_vectors.py src/testdata/tempo.txt

Every value is worked out with exact fractions and rounded to the nearest, a half up.
"""
import sys
from fractions import Fraction

ONE = 1 << 32  # the fraction of a frame a beat
MICRO_A_MINUTE = 60 * 1_000_000  # micro-beats a beat, times the seconds in a minute


def nearest(x: Fraction) -> int:
    return (2 * x.numerator + x.denominator) // (2 * x.denominator)


CASES = [  # (the audio's rate, millionths of a beat a minute, the rate it is taken to)
    (44_100, 120_000_000, 48_000),
    (48_000, 120_000_000, 44_100),
    (44_100, 20_000_000, 48_000),
    (44_100, 999_000_000, 48_000),
    (48_000, 87_654_321, 44_100),
    (96_000, 128_000_000, 44_100),
    (44_100, 174_500_000, 96_000),
    (22_050, 128_000_000, 44_100),
]


def main():
    lines = [
        "# A tempo as frames a beat: micro_bpm is millionths of a beat a minute, beat_frames 32.32",
        "# frames a beat of audio at rate_hz. beat_frames = rate_hz * 60 * 10^6 * 2^32 / micro_bpm;",
        "# back = rate_hz * 60 * 10^6 * 2^32 / beat_frames; at = beat_frames * to_hz / rate_hz, the",
        "# same tempo in frames a beat at to_hz; each to the nearest. Made by tools/tempo_vectors.py,",
        "# apart from the Zig code.",
        "# rate_hz micro_bpm beat_frames back to_hz at",
    ]
    for rate, micro_bpm, to in CASES:
        a_minute = rate * MICRO_A_MINUTE * ONE
        bf = nearest(Fraction(a_minute, micro_bpm))
        back = nearest(Fraction(a_minute, bf))
        at = nearest(Fraction(bf * to, rate))
        lines.append(f"{rate} {micro_bpm} {bf} {back} {to} {at}")
    with open(sys.argv[1], "w") as out:
        out.write("\n".join(lines) + "\n")


main()
