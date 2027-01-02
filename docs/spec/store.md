# The track store: a library's tracks as an Arrow file

**Proposed.** Decided: an Arrow file beside SQLite. Its form, its columns and its place are not.

It takes the place of the `track`, `track_file` and `asset` tables of [tables.md](tables.md) and of
their indexes. `file` stays a table, the desktop's, as it holds what a scan knows, files of no
track among it; a row here has a copy of the place of the file its track plays from
([tracks.md](tracks.md)). SQLite keeps the songs, the lists, the points, the
grids, the history and what a scan knows of each file.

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

The fields
[tables.md](tables.md) gives a file and a track, and three kinds that are new.

| Columns | Are |
|---|---|
| A track's fields, and of the file it plays from | `uid`, `audio_key`, `path`, the text fields and `producer`, tempo, key, rating, the counts, the flags; and what [the model](tables.md#to-settle-before-the-tables-are-fixed) adds: the song, the version, `live`, `edited`, `song_uid`, `song_place` and the track's `skip`, and a copy of its file's root, length, time, frames, rate, `skip`, `form` and `refusal`. Beside the columns, the number of the [audio keys' rule](audio-key.md) |
| `deleted`, `content`, `live` | a byte a track: read whole into memory by a browser (44 KB each at the sized library) and judged as a page is walked, in place of the indexes that covered them |
| The assets' places | the number of its place among the browser's [small waveforms](waveform-sizes.md#the-small-ones-together); and for each of a track's whole waveform, its rows, spectrogram, transients and grid found: a pack, an offset, a length. The `asset` table goes |
| The orders | one column a sort, and one by song: the tracks' numbers in that order. A typed text is looked for in [the texts themselves](tracks.md#what-is-typed); no sort key is stored |

Measured: an Arrow file of 62 such columns and 43,669 made-up tracks is 16.9 MiB, against
50.5 MiB as rows of SQLite. Made by pyarrow with made-up values, on a host, 2026-11-30.

## Where it lies, and how it is replaced

| | |
|---|---|
| Its place | a file of its own under `.zlktr`, its generation in its name. **To confirm with the owner**: "in our container" may have meant an entry of [a pack](library.md#6-what-is-kept-beside-the-database) |
| Named by | one row of the database: the file's name, length and hash |
| Replaced | the new store written as a new file and synced, its directory with it, then the row that names it committed, then the old file removed: the order, and what a pull leaves, are [below](#the-track-store-beside-sqlite) |
| Written whole | a store is never changed in place. An edit between two writings is a row of the database that its writer alone reads over the store; a deck sees it at the next writing |
| By whom | the desktop, or [recovery](scan.md#a-library-made-on-a-drive) when it makes a library or brings one up to date. A running player never. What a deck adds is proposed to go to [the drive's log](drive.md#the-drives-log-proposed) |

## The track store beside SQLite

Desktop writes both, and recovery where it scans a drive, by the same rules; "Desktop" below is whichever of them holds the library. Nothing here is built or measured except where it says so.

| | |
|---|---|
| An edit, and what a scan finds | committed to SQLite at once, in a table of pending edits: a row a changed track, whole, with the change's number, so a crash of the program loses none, and on a drive neither does a pull. Desktop reads them over the store. A deck does not: it reads a track in one place and sees an edit when the store is next written |
| When the store is written | a constant time after the last edit, no later than a longer one after the first, and before Desktop lets a drive go, for counts that moved as well. A drive ejected from elsewhere, or pulled, loses nothing, but a deck shows the older store until the next writing. 17 MB is nothing on a Mac's disk; on a stick it is to be measured, and both times follow from that |
| How | a new file, its generation in its name and greater than that of any store there, named or not. It is written and synced, then its directory. One transaction names it, with its length and hash, and deletes the pending edits up to the number the writing began with; one made since stays. When that commit is on the disk the file before is removed |
| "On the disk" | on macOS `F_FULLFSYNC`, for the files and for SQLite. A drive's connection asks for it (`fullfsync=ON` with `synchronous=FULL`). The local library is `synchronous=NORMAL`, whose commit may be lost with the power, so the commit that names a store is made at `FULL` with the same call, and so are its checkpoints, or a later one could lose it. An edit made there just before a power cut may still be lost. macOS answers the call on an exFAT disk image; no stick is tried |
| Tracks added and removed | an added track is in the store, or a pending row, before a playlist, point or play names it; a removed one leaves playlists and points first, and its plays stay. These go in batches under the [cap on a transaction](tables.md), each whole on its own. The pending edits are deleted by one statement, and sync does not ask for them once a store holds them, so the cap does not hold for them. Which side changed a track is then to be told from the store: a `rev` for each track in it, not yet specified |
| What a pull leaves | the store that is named, whole, and perhaps one file no row names. Desktop removes such a file at its next open for writing; a deck ignores it |
| The named store is absent, or not of the length its row says | the library is refused by name and the drive is browsed by folder. A deck checks the length and that the file opens, not the hash, which would read the whole file; Desktop checks the hash |
| A row whose track is not in the store | shown as missing, never an error |
| A pending row | its number, never given twice; the track whole, as it now stands, or that it is gone. Written in the transaction of the `file` row or the point that goes with it, by a scan and by a person's edit alike. Every rule reads a track as it stands: its pending row, else the store's |
| A file moved | changes its row of `file`, and makes a pending row of each of its tracks, as the store has a copy of the path. Until the store is written a deck that looks at the old path finds nothing there, and says that the track's file is missing. So whoever moved it writes the store before the drive is let go |
| A first scan | is all pending rows, and the store is written once, at the scan's end. So a scan that is stopped goes on from the rows. Their room is that of the store and about as much again, until they are deleted |
| Counts | the plays and each track's count are SQLite's, kept in one transaction. The store's column is a copy from its last writing, which a deck shows and sorts by. A play forces no writing at once |
| A page on a deck | the columns a list shows, those that hide a row, the uids, the audio keys, [the songs' places](tracks.md#what-the-store-gives-for-it) and the order in use are read whole into memory once after the mount, by the shuttle behind its urgent reads and in pieces. Pages are then memory. Another sort reads its order, about 175 KB; a column not held is read at the page |
| Why | worked out, not measured: a text is two reads and a sort scatters its rows, so 12 rows of two texts read cold are up to 48 reads, 1.0 to 1.4 s at the 20 to 30 ms of the [readings](library.md#8-measured). The limit proposed is 58 ms |
| Its memory | its own, for each drive, fixed at compile time and never taken from where tracks are loaded. 8 MiB a drive proposed, 16 MiB with two; what the unit has free with the deck running is not yet read. For 43,669 tracks with texts of 25 bytes, the length in the made-up rows, it comes to about 5.9 MB with the albums' names, which [a search](tracks.md#what-is-typed) reads, and the tempo and length that the list shows at first: 0.3 s at 19.5 MiB/s on an idle drive. With the audio keys in memory a file is found by its audio in one pass over 350 KB. Real texts are longer. A library that does not fit is paged from the drive, slower, and the deck says so |
| Before the form is fixed | a page read cold and the columns read whole, timed in the deck's program on the unit |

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
| Whether the orders belong in the store or beside it: they are made again from the columns, and a store rewritten for one rating rewrites ten orders |
| Arrow's 32-bit text offsets cap a text column at 2 GiB: far past any library |
