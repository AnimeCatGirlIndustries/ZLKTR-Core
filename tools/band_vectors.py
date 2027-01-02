"""Write the vectors of a waveform's bands from docs/spec/waveform-bands.md's text, apart from the Zig
code: each filter as two sections in direct form, in 64 bits, where the library has
state-variable filters in 32.

    uv run --no-project python tools/band_vectors.py src/audio/testdata/bands.txt

The sound is made of whole numbers, so both sides have the same one: see `sound`.
"""
import math
import sys

LOW_EDGE, HIGH_EDGE = 300, 2800


def sound(rate):
    """0.24 s of frames, in 32768ths. Left: a square wave of 55 Hz for 80 ms, silence for 80, then
    noise. Right: a click every 50 ms, and from 160 ms a square wave of 900 Hz."""
    state = 1
    for i in range(rate * 24 // 100):
        state = (state * 1103515245 + 12345) % 2**31
        part = i * 100 // rate
        left = (12000 if (i * 110 // rate) % 2 == 0 else -12000) if part < 8 else 0 if part < 16 else (state >> 16) - 16384
        right = 30000 if i % (rate // 20) == 0 else 0
        if part >= 16:
            right += 9000 if (i * 1800 // rate) % 2 == 0 else -9000
        yield left / 32768, max(-32768, min(32767, right)) / 32768


def section(kind, edge, rate):
    """A Butterworth low-pass or high-pass by the bilinear transform, its edge put right."""
    w = 2 * math.pi * edge / rate
    alpha = math.sin(w) / math.sqrt(2)
    c = math.cos(w)
    b = [(1 - c) / 2, 1 - c, (1 - c) / 2] if kind == "low" else [(1 + c) / 2, -(1 + c), (1 + c) / 2]
    a = [1 + alpha, -2 * c, 1 - alpha]
    x1 = x2 = y1 = y2 = 0.0

    def take(x):
        nonlocal x1, x2, y1, y2
        y = (b[0] * x + b[1] * x1 + b[2] * x2 - a[1] * y1 - a[2] * y2) / a[0]
        x1, x2, y1, y2 = x, x1, y, y1
        return y

    return take


def chain(rate, *parts):
    takes = [section(kind, edge, rate) for kind, edge in parts for _ in range(2)]

    def take(x):
        for t in takes:
            x = t(x)
        return x

    return take


def rows(rate, per_second):
    bands = [
        [("low", LOW_EDGE)],
        [("high", LOW_EDGE), ("low", HIGH_EDGE)],
        [("high", LOW_EDGE), ("high", HIGH_EDGE)],
    ]
    filters = [[chain(rate, *b) for _ in range(2)] for b in bands]
    out = []
    greatest = [0.0] * 4
    ends = {math.floor(n * rate / per_second + 0.5) for n in range(1, per_second)}
    for i, frame in enumerate(sound(rate)):
        greatest[0] = max(greatest[0], *map(abs, frame))
        for n, pair in enumerate(filters):
            greatest[n + 1] = max(greatest[n + 1], *(abs(f(x)) for f, x in zip(pair, frame)))
        if i + 1 in ends:
            out += [min(255, int(g * 256)) for g in greatest]
            greatest = [0.0] * 4
    return bytes(out)


with open(sys.argv[1], "w") as f:
    f.write("# A waveform's rows with their bands, by docs/spec/waveform-bands.md. Made by tools/band_vectors.py,\n")
    f.write("# apart from the Zig code, over the sound that it states.\n# rate, rows a second, then each row's peak, low, mid and high in hex\n")
    for rate, per_second in ((32000, 200), (44100, 100), (44100, 200), (48000, 200), (96000, 200), (192000, 100)):
        f.write(f"{rate} {per_second} {rows(rate, per_second).hex()}\n")
