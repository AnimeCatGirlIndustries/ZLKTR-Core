# The track store: a library's tracks as an Arrow file

**Proposed; nothing is built** ([library-plan.md](../library-plan.md), L17; a plan, documents
only). Colin's direction ([open.md](../open.md), O47; 2026-12-03 and 2026-12-04): track data
in "a columnar data store a la polars", playlists holding references to tracks, the library
data in SQLite; and of its form, "we can use a vanilla arrow file in our container format."

It takes the place of the `file`, `track`, `track_file` and `asset` tables of
[tables.md](tables.md) and of their indexes. What SQLite keeps is the plan's to say.

## What it is

One Arrow file a library: a row a track, a column a field. Every title lies together, every
tempo together. A track is its row's number, and its `uid` is a column.

| Why columns | |
|---|---|
| A value is reached by arithmetic | a number is `row * width` into its column; a text is two offsets and then its bytes. One or two reads at computed places, through the `readAt` every reader here takes: no tree, no page cache, no decoder |
| A page costs the same anywhere | each of the browser's orders is itself a column, the tracks' numbers in that order |
| It streams | a deck reading another device's library, or a page in a browser, reads the columns of what it shows, at offsets, over 9P or HTTP ranges, and holds nothing whole |
| Any Arrow reader opens it | Polars among them, with no tool of ours |

## The profile

Arrow's file form as Arrow defines it, and of it only what follows. A writer here writes
exactly this; a reader here reads this and refuses anything else by name
(`unsupported_store`, a refusal to add), never guessing.

| | |
|---|---|
| Little endian, metadata version 5 | as every Arrow writer in use writes |
| One schema, no dictionaries | a text is its own bytes |
| One record batch, or a few, each whole | a reader takes a row to its batch by the batches' lengths. One is what a writer here writes |
| Not compressed | a compressed body is refused: a deck has no memory to inflate a column |
| Columns | whole numbers, unsigned, of 8, 16, 32 and 64 bits; text (`Utf8`, 32-bit offsets); nothing nested |
| A value that may be absent | a validity bit a row, Arrow's way; a column with none absent has no such buffer |
| Buffers on 8-byte boundaries | Arrow's rule |

## How it is read

Checked by reading a file pyarrow 26.0.1 wrote, by hand and with no Arrow library, value for
value; Polars 2.2.0 reads the same file whole, and cut from inside a larger file.

| Step | Reads | Gives |
|---|---|---|
| 1. The tail | the file's last 10 bytes: the footer's length (`i32`) and `ARROW1` | where the footer lies. The file also begins `ARROW1` and two zero bytes |
| 2. The footer | a FlatBuffers table: the schema (each field's name, type and whether it may be absent) and a block a record batch (its offset, its metadata's length, its body's length) | the columns by name, and where each batch is |
| 3. A batch's message | at the block's offset: `FFFFFFFF`, a length, then a FlatBuffers table: the rows, and for every column in the schema's order its buffers, each an offset into the body and a length. A number has two (validity, values), a text three (validity, offsets, bytes) | where every column's bytes lie in the file: the block's offset, its metadata's length, the buffer's offset |
| 4. A value | `values + row * width`; for a text, the two 32-bit offsets at `offsets + row * 4`, then the bytes between | |

Steps 1 to 3 are done once, at open, and cost what the metadata weighs: for 62 columns the
footer is 3,240 bytes and a batch's message 3,176 (pyarrow, the sized library's shape). Step
4 is every read after.

## The reader

In `zlktr_core`, pure: no SQLite, no allocation, bytes through the caller's `readAt`.

```zig
pub fn open(source: anytype, file: Span, scratch: []u8, out: *Store) Error!void
```

| Topic | |
|---|---|
| `file` | where the Arrow file's bytes are: a whole file, or an entry's body inside a pack |
| `scratch` | the caller's, for the footer and a batch's message while they are parsed; at least `constants.store.metadata_bytes`. Not kept |
| `Store` | placed: for each column this build knows, by name, where its buffers lie; the rows. Fixed size, no slice into `scratch`. A column the build does not know is passed over; one it needs and does not find is `unsupported_store` |
| `number(source, column, row) Error!?u64` | one read of the column's width; null where the row's validity bit says absent (one more read, or none when the column has no absent value) |
| `text(source, column, row, out) Error!Cut` | one read of two offsets, one of the bytes into the caller's `out`, cut at a code point's boundary and said to be, as [tags.md](tags.md#a-tracks-text)'s texts are |
| `numbers(source, column, from, out)` | a run of a column in one read: a page of an order, a screen's tempos |
| Bounds | at open, the metadata's bytes and `constants.store.max_columns`; after, one or two reads a value. Nothing loops on a count the file states past those |
| Errors | `ReadFailed`, the reader's; `unsupported_store`; `malformed`, a table or an offset that does not hold together, an offset outside the file |

## The columns

**Proposed, with the schema** ([library-plan.md](../library-plan.md), C1): the fields
[tables.md](tables.md) gives a file and a track, and three kinds that are new.

| Columns | Are |
|---|---|
| A track's and its file's fields | as the tables had them: `uid`, `audio_key`, `path`, the text fields and `producer`, tempo, key, rating, the counts, the flags |
| `deleted`, `content`, `variation_rank` | a byte or two a track: read whole into memory by a browser (44 KB each at the sized library) and judged as a page is walked, in place of the indexes that covered them |
| The assets' places | for each of a track's overview, detail and grid: a pack, an offset, a length. The `asset` table goes |
| The orders | one column a sort: the tracks' numbers in that order. A typed prefix is a binary search of an order, folding each title it lands on; no sort key is stored |

Measured: an Arrow file of 62 such columns and 43,669 made-up tracks is 16.9 MiB, against
50.5 MiB as rows of SQLite ([library-plan.md](../library-plan.md#measured)).

## Where it lies, and how it is replaced

| | |
|---|---|
| In the container | read here as an entry of a pack ([container.md](container.md)), a kind of its own, its body the Arrow file's bytes whole. **To confirm with Colin**: he may have meant a file of its own under `.zlktr` |
| Named by | one row of the database: the entry's place and hash |
| Replaced | as any asset is: the new store written past a pack's live end and synced, then the row that names it committed. The old one is whole until then, so a reader sees one or the other, and a pull leaves the old |
| Written whole | a store is never changed in place. A track's field changed between two writings is a row of the database (the track's uid, the field, the value), laid over the store by a reader and folded in at the next writing |
| By whom | the device working with the library ([library-plan.md](../library-plan.md#a-tracks-state-written-in-one-place)). A deck in its first build writes the rows and never the store: 17 MiB written whole is not a write for a set |

## How it is checked

| | |
|---|---|
| Vectors | small Arrow files as hex with what each column holds, made by `tools/store_vectors.py` with pyarrow (`uv run --with pyarrow`), apart from the Zig: a second implementation, and the reference one |
| Refusals | a file compressed, one with a dictionary, one big endian, one nested, one cut short at each step, each with the word it gives |
| The other way | a store this library writes, opened by pyarrow and by Polars in the same tool |
| The deck's 32-bit build | the reader's tests in the ARMv7 container |

## Gaps

| Gap |
|---|
| Nothing is built or measured on the unit: the open's cost, a page's reads on a stick and over 9P |
| A writer here: its order of buffers, its padding, and whether it writes the stream's end marker and the schema message before the batch as pyarrow does, are to state from Arrow's format document, not from one file's reading |
| Text columns hold what the tags gave; a column repeated across tracks (an artist, a genre) is stored once a track. Arrow's dictionary would shrink it and is left out for a deck's sake |
| The edits' rows, and what else the database keeps, wait on the schema's sitting |
| Whether the orders belong in the store or beside it: they are made again from the columns, and a store rewritten for one rating rewrites ten orders |
| Arrow's 32-bit text offsets cap a text column at 2 GiB: far past any library |
