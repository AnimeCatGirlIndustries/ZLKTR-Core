"""Measure a library's database at a stated number of tracks: the bytes each part of
docs/spec/schema.sql costs, and what docs/library-plan.md's S1 and S2 would cost instead.
Step L1 of that plan: the measure a reading of the schema is made over.

    uv run --no-project python tools/library_size.py docs/spec/schema.sql <an empty directory> [tracks]

Makes proposed.db, variant.db and rest.db in the directory and prints the bytes. `tracks` is 43,669
unless given: the library the schema is sized for (docs/spec/tables.md, Limits). Pages are
4,096 bytes, as constants.schema fixes them. Every value is made up: no name, path or key
from a real library. The row sizes are choices, stated below; a real library's differ.

The bytes are the file's growth as each part is loaded in the order a scan would write it,
so an index over random keys (a uid, an audio key, a hash) is as full as inserts leave it,
not as VACUUM would. The SQLite is Python's, whose version is printed: page accounting is
the same as 3.54.1's, which every program builds.
"""
import os
import random
import sqlite3
import sys

TRACKS = 43_669
# What a track is given: choices, not measures.
POINTS_A_TRACK = 4  # the cue and three hot cues
SECONDS_A_TRACK = 362  # what container.md's 5.9 GiB of detail waveforms comes to a track
DETAIL_CHUNK_SECONDS = 10.24  # constants.waveform.detail_chunk_rows at 100 rows a second
TRACKS_AN_ARTWORK = 10  # an album's tracks share one
PACK_BYTES = 1 << 30
BLOCK = 4096

# What a track's row would take as columns (docs/open.md, O47: track data in a columnar
# store), counted here and written nowhere: no such store is designed. A column of numbers
# is its width a track; a column of text is a 4-byte offset a track and the text's bytes.
COLUMN_BYTES = {
    8: ["uid", "audio_key", "size_bytes", "mtime_ms", "frames", "region_offset", "region_bytes", "added_ms",
        "last_played_rev", "last_played_ms", "variation_group", "rev", "artwork"],
    4: ["tempo_micro_bpm", "gain_mdb", "rate_hz", "quality", "colour", "play_count"],
    2: ["year", "bitrate_kbps", "variation_rank"],
    1: ["kind", "container", "encoding", "channels", "depth_bits", "key", "rating", "content", "variation_kind",
        "variation_pinned", "rotation", "analysis", "missing", "deleted"],
}
TEXT_COLUMNS = ["path", "title", "artist", "album", "genre", "label", "comment"]
# where a track's overview, detail and grid lie in the packs: a pack, an offset, a length
PLACE_BYTES = 3 * (2 + 4 + 4)
# the browser's sorts, each the tracks' numbers in that order
SORTS = 10

# The plan's S1 and S2: no stored row waveform; one detail entry a track; the pack a number.
VARIANT = """
DROP TABLE row_waveform;
DROP TABLE asset;
CREATE TABLE asset (
    id            INTEGER PRIMARY KEY,
    kind          INTEGER NOT NULL,
    audio_key     INTEGER NOT NULL,
    part          INTEGER NOT NULL DEFAULT 0,
    pack          INTEGER NOT NULL,
    offset_bytes  INTEGER NOT NULL,
    length_bytes  INTEGER NOT NULL,
    version       INTEGER NOT NULL,
    content_hash  INTEGER NOT NULL
);
CREATE INDEX asset_audio_key ON asset (audio_key, kind, part);
CREATE INDEX asset_hash      ON asset (content_hash);
"""


def bits() -> int:
    return random.getrandbits(63)


def text(least: int, most: int) -> str:
    return "".join(random.choice("abcdefghijklmnopqrstuvwxyz ") for _ in range(random.randint(least, most)))


def blocks(length: int) -> int:
    """An entry's place in a pack: its bytes with the 36-byte header, to the next block."""
    return -(-(length + 36) // BLOCK) * BLOCK


class Library:
    def __init__(self, path: str, schema: str, more: str = ""):
        if os.path.exists(path):
            os.remove(path)
        self.path = path
        self.db = sqlite3.connect(path)
        self.db.execute("PRAGMA page_size = 4096")
        self.db.execute("PRAGMA journal_mode = OFF")
        self.db.execute("PRAGMA synchronous = OFF")
        self.db.executescript(schema + more)
        self.keys: list[int] = []
        self.text_bytes = 0

    def bytes(self) -> int:
        self.db.commit()
        return os.path.getsize(self.path)

    def rows(self, tracks: int) -> None:
        """The library's row, a root, and for each track its file, its row, stem 0 and points."""
        db = self.db
        db.execute("INSERT INTO library (uid, is_self, kind, name, rev) VALUES (?, 1, 1, 'drive', 1)", (bits(),))
        db.execute("INSERT INTO root (id, uid, path) VALUES (1, ?, '')", (bits(),))
        for i in range(1, tracks + 1):
            key = bits()
            self.keys.append(key)
            title, artist, album, genre = text(8, 40), text(6, 24), text(6, 30), text(4, 12)
            label, said = text(4, 16), text(0, 40)
            path = f"{artist}/{album}/{i % 20:02d} {title}.flac"
            self.text_bytes += sum(len(s.encode()) for s in (path, title, artist, album, genre, label, said))
            db.execute(
                "INSERT INTO file (id, audio_key, root, path, size_bytes, mtime_ms, container, encoding, rate_hz,"
                " channels, depth_bits, frames, region_offset, region_bytes, analysis, rev)"
                " VALUES (?, ?, 1, ?, ?, ?, 2, 1, 44100, 2, 16, ?, 8192, ?, 2, 1)",
                (i, key, path, 35_000_000 + i, 1_700_000_000_000 + i, 15_900_000 + i, 34_000_000 + i),
            )
            db.execute(
                "INSERT INTO track (id, uid, title, title_key, artist, artist_key, album, album_key, genre, genre_key,"
                " label, comment, year, tempo_micro_bpm, key, gain_mdb, frames, rate_hz, rating, added_ms, quality, rev)"
                " VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 44100, ?, ?, 1016044, 1)",
                (i, bits(), title, title.encode(), artist, artist.encode(), album, album.encode(), genre, genre.encode(),
                 label, said, 1990 + i % 35, 120_000_000 + (i % 400) * 100_000, i % 24, i % 6000 - 3000,
                 15_900_000 + i, i % 6, 1_700_000_000_000 + i),
            )
            db.execute("INSERT INTO track_file (track, stem, file, rev) VALUES (?, 0, ?, 1)", (i, i))
            for slot in range(POINTS_A_TRACK):
                db.execute(
                    "INSERT INTO point (track, kind, slot, frame, swatch, colour, rev) VALUES (?, ?, ?, ?, ?, 13369344, 1)",
                    (i, 0 if slot == 0 else 1, 0 if slot == 0 else slot, 1_323_000 * slot, slot),
                )

    def points_only(self, tracks: int) -> None:
        """What stays in the database of a track under O47, as counted here: its points."""
        for i in range(1, tracks + 1):
            for slot in range(POINTS_A_TRACK):
                self.db.execute(
                    "INSERT INTO point (track, kind, slot, frame, swatch, colour, rev) VALUES (?, ?, ?, ?, ?, 13369344, 1)",
                    (i, 0 if slot == 0 else 1, 0 if slot == 0 else slot, 1_323_000 * slot, slot),
                )

    def row_waveforms(self) -> None:
        self.db.executemany("INSERT INTO row_waveform (track, columns) VALUES (?, ?)", ((i + 1, random.randbytes(1024)) for i in range(len(self.keys))))

    def entries(self, chunked: bool):
        """Each asset's kind, key, part and place: an overview, a grid, the detail, an artwork."""
        chunks = round(SECONDS_A_TRACK / DETAIL_CHUNK_SECONDS)
        offset = BLOCK
        for n, key in enumerate(self.keys):
            found = [(1, key, 0, 4096), (3, key, 0, 1024)]
            found += [(2, key, c, 4096) for c in range(chunks)] if chunked else [(2, key, 0, chunks * 4096)]
            if n % TRACKS_AN_ARTWORK == 0:
                found.append((4, bits(), 0, 18_000))
            for kind, of, part, body in found:
                length = blocks(body)
                if offset % PACK_BYTES + length > PACK_BYTES:
                    offset = (offset // PACK_BYTES + 1) * PACK_BYTES + BLOCK
                yield kind, of, part, offset // PACK_BYTES, offset % PACK_BYTES, body + 36, bits()
                offset += length
        self.pack_bytes = offset

    def assets_as_proposed(self) -> int:
        self.db.executemany(
            "INSERT INTO asset (kind, audio_key, part, path, offset_bytes, length_bytes, version, content_hash) VALUES (?, ?, ?, ?, ?, ?, 1, ?)",
            ((kind, of, part, f"pack-{pack:04d}.zpk", at, length, hashed) for kind, of, part, pack, at, length, hashed in self.entries(True)),
        )
        return self.db.execute("SELECT count(*) FROM asset").fetchone()[0]

    def assets_variant(self) -> int:
        self.db.executemany(
            "INSERT INTO asset (kind, audio_key, part, pack, offset_bytes, length_bytes, version, content_hash) VALUES (?, ?, ?, ?, ?, ?, 1, ?)",
            self.entries(False),
        )
        return self.db.execute("SELECT count(*) FROM asset").fetchone()[0]

    def sort_index_bytes(self) -> int:
        """The bytes the browser's sort indexes on `track` hold: a copy of the file packed,
        less the copy packed without them. The library itself keeps its indexes."""
        self.db.commit()
        copy = self.path + ".copy"
        if os.path.exists(copy):
            os.remove(copy)
        self.db.execute("VACUUM INTO ?", (copy,))
        db = sqlite3.connect(copy)
        names = [row[0] for row in db.execute("SELECT name FROM sqlite_master WHERE type = 'index' AND tbl_name = 'track' AND name NOT IN ('track_rev', 'track_variation') AND sql IS NOT NULL")]
        packed = os.path.getsize(copy)
        for name in names:
            db.execute(f"DROP INDEX {name}")
        db.commit()
        db.execute("VACUUM")
        db.close()
        without = os.path.getsize(copy)
        os.remove(copy)
        return packed - without


def mib(n: int) -> str:
    return f"{n / (1 << 20):8.1f} MiB"


def main() -> None:
    schema = open(sys.argv[1], encoding="utf-8").read()
    out = sys.argv[2]
    tracks = int(sys.argv[3]) if len(sys.argv) > 3 else TRACKS
    print(f"SQLite {sqlite3.sqlite_version}, pages of 4,096 bytes, {tracks:,} tracks, made-up rows")

    random.seed(1)
    proposed = Library(os.path.join(out, "proposed.db"), schema)
    proposed.rows(tracks)
    rows = proposed.bytes()
    proposed.row_waveforms()
    waveforms = proposed.bytes()
    count = proposed.assets_as_proposed()
    whole = proposed.bytes()
    print("\nschema.sql as proposed")
    print(f"  {mib(rows)}  the rows: a file, a track, stem 0 and {POINTS_A_TRACK} points a track")
    print(f"  {mib(waveforms - rows)}  row_waveform")
    print(f"  {mib(whole - waveforms)}  asset: {count:,} rows, one a detail chunk")
    print(f"  {mib(whole)}  the file")
    print(f"  {mib(proposed.pack_bytes)}  its packs on the drive, entries on 4 KiB boundaries")

    random.seed(1)
    variant = Library(os.path.join(out, "variant.db"), schema, VARIANT)
    variant.rows(tracks)
    rows = variant.bytes()
    count = variant.assets_variant()
    whole = variant.bytes()
    print("\nwith S1 and S2: no row_waveform; one detail entry a track; asset.pack a number")
    print(f"  {mib(rows)}  the rows")
    print(f"  {mib(whole - rows)}  asset: {count:,} rows")
    print(f"  {mib(whole)}  the file")
    print(f"  {mib(variant.pack_bytes)}  its packs on the drive")
    print(f"  {mib(variant.sort_index_bytes())}  of the file, packed, is the ten sort indexes on track")

    numbers = sum(width * len(names) for width, names in COLUMN_BYTES.items()) + PLACE_BYTES
    texts = 4 * len(TEXT_COLUMNS) * tracks + variant.text_bytes
    rest = Library(os.path.join(out, "rest.db"), schema)
    empty = rest.bytes()
    rest.points_only(tracks)
    print("\nwith O47: a track's row as columns, counted from the same rows and written nowhere")
    print(f"  {mib(numbers * tracks)}  the columns of numbers: {numbers} bytes a track, its assets' places among them")
    print(f"  {mib(texts)}  the {len(TEXT_COLUMNS)} columns of text: an offset a track, and the text")
    print(f"  {mib(SORTS * 4 * tracks)}  {SORTS} sorts, each the tracks' numbers in order")
    print(f"  {mib(numbers * tracks + texts + SORTS * 4 * tracks)}  the store")
    print(f"  {mib(rest.bytes() - empty)}  the points, left in the database, whose empty file is {empty // 1024} KiB")


if __name__ == "__main__":
    main()
