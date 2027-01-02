"""Vectors for src/pack.zig: entries of a pack as docs/spec/pack.md has them, made apart from
the Zig code, with python-xxhash's XxHash64.

    uv run --with xxhash python tools/pack_vectors.py > src/testdata/pack.txt
"""
import struct

import xxhash

BLOCK = 4096


def body(length):
    """Bytes that differ from block to block."""
    return bytes((i * 31 + (i >> 8) * 7 + (i >> 16) * 13 + 5) & 0xFF for i in range(length))


def entry(kind, form, method, part, rate, key, frames, skip, length):
    data = body(length)
    hashes = b""
    for at in range(0, length, BLOCK):
        hashes += struct.pack("<Q", xxhash.xxh64(data[at : at + BLOCK], seed=0).intdigest())
    head = b"zlkp" + struct.pack("<BBHHHIQQII", 1, part, kind, form, method, rate, key, frames, skip, length)
    assert len(head) == 40
    head += struct.pack("<Q", xxhash.xxh64(head + hashes, seed=0).intdigest()) + hashes
    if len(head) + length > BLOCK:
        head += bytes(-len(head) % BLOCK)
    whole = head + data
    return whole + bytes(-len(whole) % BLOCK)


print("# Entries of a pack, as docs/spec/pack.md has them. Made by tools/pack_vectors.py, apart")
print("# from the Zig code. A body's byte i is (i * 31 + (i >> 8) * 7 + (i >> 16) * 13 + 5) mod")
print("# 256. Given are the head with its hashes, as hex, and the XxHash64 of the whole entry with its zeros.")
print("# kind form method part rate key frames skip body-length entry-length head whole")
KEY = 0x0123456789ABCDEF
CASES = [
    (1, 1, 1, 0, 44100, KEY, 13230000, 0, 1),
    (2, 1, 3, 0, 48000, KEY, 14400000, 1105, 2048),
    (1, 1, 1, 1, 44100, KEY, 13230000, 0, 240000),
    (1, 1, 1, 0, 44100, KEY, 13230000, 0, 0),
    (999, 1, 1, 0, 0, KEY, 0, 0, 5000),
    (1, 2, 1, 0, 96000, KEY, 2**40, 2**32 - 1, 2 * BLOCK),
    (1, 1, 1, 0, 44100, 2**64 - 1, 13230000, 0, 240000),
    (1, 1, 1, 0, 44100, KEY, 13230000, 0, 506 * BLOCK),
    (1, 1, 1, 0, 44100, KEY, 13230000, 0, 506 * BLOCK + 1),
] + [
    (1, 1, 1, 0, 44100, KEY, 5, 576, length)
    for end in (BLOCK - 56, BLOCK)
    for length in (end - 1, end, end + 1)
] + [
    (1, 1, 1, 0, 44100, KEY, 5, 576, 2 * BLOCK + off) for off in (-1, 1)
]
for case in CASES:
    whole = entry(*case)
    kind, form, method, part, rate, key, frames, skip, length = case
    blocks = -(-length // BLOCK)
    head = whole[: 48 + 8 * blocks]
    print(kind, form, method, part, rate, f"{key:016x}", frames, skip, length, len(whole), head.hex(),
          f"{xxhash.xxh64(whole, seed=0).intdigest():016x}")
