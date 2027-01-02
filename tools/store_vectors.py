"""The store that src/store.zig writes, shown to other readers.

    uv run --with pyarrow --with polars --with xxhash python tools/store_vectors.py src/testdata/store.txt

Reads the file in hex with pyarrow and with Polars, and compares every column with the rows
below, as docs/spec/store.md has them: src/store.zig's test has the same rows. The lists of keys
and the orders are worked out here apart from the Zig code.
"""
import io
import struct
import sys

import polars as pl
import pyarrow as pa
import xxhash

NONE = None
TEXTS = ["title", "artist", "album", "genre", "label", "remixer", "comment", "year", "key", "producer"]


def row(uid, root, path, file_bytes, stamp, audio, title="", artist="", album="", genre="",
        tempo=NONE, small=NONE, whole=NONE, rows=NONE, refusal=NONE, rating=NONE):
    key, rate, frames, skip, format, bits = audio or (NONE,) * 6
    place = lambda at: NONE if at is NONE else at[0] * 2**32 + at[1]
    return {
        "uid": uid, "root": root, "path": path, "file_bytes": file_bytes, "stamp": stamp, "refusal": refusal,
        "audio_key": key, "rate_hz": rate, "frames": frames, "skip": skip,
        "format": format, "bits": bits,
        **{name: NONE for name in TEXTS},
        "title": title or NONE, "artist": artist or NONE, "album": album or NONE, "genre": genre or NONE,
        "tempo_micro_bpm": tempo, "rating": rating, "small": small, "whole": place(whole), "rows": place(rows),
    }


TWO = (0xFFFF000000000001, 44100, 13230000, 1105, "mp3", NONE)
ROWS = [
    row(3, 0, b"B/two.mp3", 9000000, 1700000000, TWO, "two", "ann", "first", "", 128000000, 0, (1, 0), (1, 4096), rating=5),
    row(5, 0, b"B/two.mp3", 9000000, 1700000000, TWO, "two (mine)", "ann", "first", "house", 64000000),
    row(0x10, 2, b"a.wav", 100, 0, NONE, refusal="empty"),
    row(2**63, 0, b"a.wav", 2**33, 2**32 - 1, (7, 96000, 2**33, 0, "wav", 16), "one", "bea", "", "house", 174500000, 54612, (9999, 2**30 - 4096), rating=1),
    row(2**64 - 1, 0, b"H\xffuse/\xe9\x9f\xb3.flac", 5, 1, (2**64 - 1, 48000, 0, 0, "flac", 24), "音楽", "", "second", ""),
]


def text(r, name):
    """None last. These few need no more of the sort key than that."""
    return (r[name] is NONE, (r[name] or "").encode())


def worked_out():
    at = range(len(ROWS))
    hashes = sorted((xxhash.xxh64(struct.pack("<I", r["root"]) + r["path"], seed=0).intdigest(), n) for n, r in enumerate(ROWS))
    audio = sorted((2**64 - 1, 1, n) if r["audio_key"] is NONE else (r["audio_key"], 0, n) for n, r in enumerate(ROWS))
    by = lambda *names: sorted(at, key=lambda n: tuple(text(ROWS[n], name) for name in names) + (n,))
    return {
        "path_hash": [h for h, _ in hashes], "path_row": [n for _, n in hashes],
        "audio_sorted": [k for k, _, _ in audio], "audio_row": [NONE if none else n for _, none, n in audio],
        "by_title": by("title", "artist"), "by_artist": by("artist", "title"),
        "by_album": by("album", "title"), "by_genre": by("genre", "artist"),
        "by_tempo": sorted(at, key=lambda n: (ROWS[n]["tempo_micro_bpm"] or 2**32, text(ROWS[n], "title"), n)),
        "by_path": sorted(at, key=lambda n: (ROWS[n]["root"], ROWS[n]["path"], n)),
    }


data = bytes.fromhex(open(sys.argv[1]).read().strip())
want = {name: [r[name] for r in ROWS] for name in ROWS[0]} | worked_out()
with pa.ipc.open_file(io.BytesIO(data)) as r:
    assert r.schema.metadata == {b"zlktr": b"zlktr tracks, trial 1"}, r.schema.metadata
    table = r.read_all()
table.validate(full=True)
assert table.schema.names == list(want), table.schema.names
for reader, got in (("pyarrow", table.to_pydict()), ("polars", pl.read_ipc(io.BytesIO(data)).to_dict(as_series=False))):
    for name, values in want.items():
        assert got[name] == values, (reader, name, got[name], values)
print(len(ROWS), "rows of", len(want), "columns,", len(data), "bytes: read alike by pyarrow and by Polars")
