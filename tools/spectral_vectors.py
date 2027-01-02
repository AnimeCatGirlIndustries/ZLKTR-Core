"""Write the vectors of a track's two small pictures from docs/spec/waveform.md's and
waveform-sizes.md's text, apart from the Zig code: numpy's transform, in 64 bits, of each channel
by itself, where the library has its own in 32 and of both at once.

    uv run --no-project --with numpy python tools/spectral_vectors.py src/audio/testdata/spectral.txt

The sound is made of whole numbers, so both sides have the same one: see `sound`.
"""
import sys

import numpy as np

COLUMNS = 1024, 96


def sound(rate, frames):
    """Frames in 32768ths, in parts of 0.1 s, five kinds of them in turn: a square wave of 60 Hz on
    the left; noise on both; silence; a square wave of 2,500 Hz on the right; and the first and
    the noise at a sixteenth, together."""
    state = 1
    out = np.zeros((frames, 2))
    for i in range(frames):
        state = (state * 1103515245 + 12345) % 2**31
        noise = (state >> 16) - 16384
        low = 12000 if (i * 120 // rate) % 2 == 0 else -12000
        kind = (i * 10 // rate) % 5
        if kind == 0:
            out[i, 0] = low
        elif kind == 1:
            out[i] = noise
        elif kind == 3:
            out[i, 1] = 9000 if (i * 5000 // rate) % 2 == 0 else -9000
        elif kind == 4:
            out[i] = low + noise // 16
    return out / 32768


def pictures(rate, frames):
    n = 2048 if rate <= 48000 else 4096 if rate <= 96000 else 8192
    x = sound(rate, frames)
    padded = np.pad(x, ((n // 2, n), (0, 0)))
    window = 0.5 - 0.5 * np.cos(2 * np.pi * np.arange(n) / n)
    hz = np.arange(n // 2 + 1) * rate / n
    ok = (hz >= 40) & (hz < 16000) & (hz < rate / 2)
    weight = (hz[ok] / 1000) ** 0.8
    place = np.log2(hz[ok] / 40) / np.log2(400)
    at, sums = [], []
    while (frame := (2 * len(at) * rate + 100) // 200) < frames:
        spectrum = np.fft.rfft(padded[frame : frame + n] * window[:, None], axis=0)
        power = (np.abs(spectrum) ** 2).sum(1)[ok] / ((n / 4) ** 2 * 1.5) * weight
        at.append(frame)
        sums.append([round(power.sum() * 2**36), round((power * place).sum() * 2**36)])
    for columns in COLUMNS:
        for c in range(columns):
            first, end = c * frames // columns, (c + 1) * frames // columns
            if first == end:
                yield from (0, 0)
                continue
            own = [s for a, s in zip(at, sums) if first <= a < end]
            if not own:
                own = [sums[min(range(len(at)), key=lambda t: abs(2 * at[t] - first - end))]]
            w, p = sum(s[0] for s in own), sum(s[1] for s in own)
            yield min(255, int(np.abs(x[first:end]).max() * 256))
            yield 1 + (2 * 254 * p + w) // (2 * w) if w else 0


with open(sys.argv[1], "w") as f:
    f.write("# A track's picture in 1,024 columns and then in 96, by docs/spec/waveform.md and waveform-sizes.md.\n")
    f.write("# Made by tools/spectral_vectors.py, apart from the Zig code, over the sound that it states.\n")
    f.write("# rate, frames, then each column's peak and spectral value in hex\n")
    for rate, frames in ((44100, 529200), (44100, 30011), (22050, 9999), (48000, 48000), (96000, 50000), (192000, 70000), (8000, 90001), (44100, 50)):
        f.write(f"{rate} {frames} {bytes(pictures(rate, frames)).hex()}\n")
