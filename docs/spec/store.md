# The track store: a library's tracks as an Arrow file

**Built, and read by no program yet:** the file's form in [`src/arrow.zig`](../../src/arrow.zig), and its [first columns](#the-columns-built) in [`src/store.zig`](../../src/store.zig). Decided: an Arrow file beside SQLite. The rest is proposed.

Until the owner has approved the [tables](tables.md#to-settle-before-the-tables-are-fixed) a store is a **trial**: its form's name says so, a program reads only the form that it was built with, and where
the form is another the store is made again from the files. None is ever carried over.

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

Arrow's file form as its own format documents define it, and of it only what follows. A writer here writes
exactly this. A reader here refuses what would be read wrongly otherwise; what it passes over is [said below](#how-it-is-read).

| | |
|---|---|
| Little endian, metadata version 5 | as every Arrow writer in use writes |
| One schema, no dictionaries | a text is its own bytes |
| The form's name | in the schema's metadata, under the key `zlktr`. It says what the columns mean. Another name, or none, is refused |
| One record batch | so a track is its row's number |
| Not compressed | a deck has no memory to inflate a column |
| Columns | whole numbers, unsigned, of 8, 16, 32 and 64 bits; text (`Utf8`) and bytes (`Binary`), both with 32-bit offsets; nothing nested |
| A value that may be absent | a validity bit a row, Arrow's way. A column with none absent has no such buffer |
| Buffers on 8-byte boundaries | Arrow's rule |
| What a writer here writes, in order | `ARROW1` and two zero bytes; the schema as a message; the batch's message and its body, each column's buffers in the schema's order; the stream's end, `FFFFFFFF` and a zero length; the footer; its length; `ARROW1`. So the file, from its ninth byte on, is an Arrow stream too |

## How it is read

| Step | Reads | Gives |
|---|---|---|
| 1. The tail | the file's last 10 bytes: the footer's length (`i32`) and `ARROW1` | where the footer lies |
| 2. The footer | a FlatBuffers table: the schema (each field's name, type and whether it may be absent) and a block for the batch (its offset, its metadata's length, its body's length) | the columns by name, and where the batch is |
| 3. The batch's message | at the block's offset: `FFFFFFFF`, a length, then a FlatBuffers table: the rows, and for every column in the schema's order its buffers, each an offset into the body and a length. A number has two (validity, values), a text three (validity, offsets, bytes) | where every column's bytes lie |
| 4. A value | `values + row * width`; for a text, the two 32-bit offsets at `offsets + row * 4`, then the bytes between | |

Steps 1 to 3 are three reads, done once, at open. Step 4 is every read after.

`arrow.Table(Columns)`, of an enum whose cases are the columns:

| | |
|---|---|
| `measure(values, rows)`, `write(sink, values, sizes, form, scratch)` | counts, then the whole file in order through `sink.writeAll`. `values` is asked for each value twice or more, and gives the same each time |
| `open(source, file, form, scratch)` | the three steps, through `source.readAt`. `file` is where the Arrow file's bytes are: a whole file, or a part of one. What comes back is of a fixed size and holds no slice. A column that the enum has not is passed over |
| `number`, `textAt`, `text` | one value: one read, one more where its column has any absent, and for `text` one for the bytes |
| `numbers(T, source, column, from, out)` | a run of a column in one read. What they say is the file's word: one that is a row's is held to `rows` before it is used as one |
| `scratch` | the caller's, `constants.arrow.metadata_bytes`, 32 KiB. Not kept. 96 columns are the most, and that their names fit it is seen to as a table is compiled |
| Refused | `AnotherForm`: a whole Arrow file that is not of this profile or this form, or lacks a column. `Malformed`: no Arrow file, one cut short, or one whose parts do not hold together: a buffer or a text past the batch's body, off its 8 bytes or too short for the rows, a column of another count of rows, absent values with no word of which. `ReadFailed`: the reader's. `TooLong`: of `text`, more than `out` holds; of `measure`, more than 2²⁴ rows or 2 GiB in a column's texts |
| Passed over | `ARROW1` at the file's front, the schema as a message, the length before the batch's message, the stream's end, whether a text is UTF-8, the count of absent values where there is a word of which, and whether the batch begins on 8 bytes. None of them has a part in where a value lies. Nor is it seen whether the rows and the lists of keys are in order: in a damaged file that decides what is found, and no more |

Nothing allocates, nothing reads outside the file, and no loop runs on a count that the file states past 96, of columns or of the schema's pairs.

## The columns, built

The form `zlktr tracks, trial 1`: what [the scan](scan.md) finds of a file, and where its pictures lie.

| Columns | |
|---|---|
| `uid` | the track's. **The rows are in its order**, so a track is found by it with no list beside |
| `root`, `path`, `file_bytes`, `stamp` | its file: the folder's number in the database, 0 for the drive that the library is on; [the path from there](#a-path); the length; the [time](files.md) it was last written |
| `refusal` | the [word](refusal.md) for why no deck plays it, absent for one that plays |
| `audio_key`, `rate_hz`, `frames`, `skip`, `format`, `bits` | its audio. All are absent where the file's header is refused. `format` is a word: `wav`, `aiff`, `flac` or `mp3`. `bits` are of a sample as the file holds it, absent for an MP3. The keys are of [rule](audio-key.md) 1: another rule is another form |
| `title`, `artist`, `album`, `genre`, `label`, `remixer`, `comment`, `year`, `key`, `producer`, `tempo_micro_bpm`, `rating` | [what its tags say](tags.md#a-tracks-text), absent for none. A rating is 1 to 5 stars; a damaged file may give any byte. One that a person gives is [to come](#the-columns-to-come) |
| `small` | its place among the [small waveforms](waveform-sizes.md#the-small-ones-together), absent for none |
| `whole`, `rows` | its [entries](pack.md): the pack's number × 2³² and the entry's first byte. The length is in the entry's own head, which is read first anyway. Absent for none |

What lies in the same rows and is not of them:

| Columns | |
|---|---|
| `path_hash` and `path_row` | every track's hash of its file's place, rising, and beside each its row. The hash is XxHash64, seed 0, of `root` in 4 bytes and then the path |
| `audio_sorted` and `audio_row` | every audio key, rising, and beside each its row. The tracks with no audio come last, with no row |
| `by_title`, `by_artist`, `by_album`, `by_genre`, `by_tempo`, `by_path` | the rows in that order, a text by its [sort key](sort-key.md). Rows alike in it go by a second: the artist for a title and a genre, the title for an artist, an album and a tempo, the path for a folder. Then by their uids. A track with none comes last |

A file of one audio with two tracks has two rows, and is found as two.

| `store` | |
|---|---|
| `write(sink, rows, work, articles, scratch)` | the whole file from rows in the order of their uids. `work` is the caller's, a `Work` a row, 320 bytes. A text that is not UTF-8 is refused before a byte is written |
| `Store.open` | |
| `order(source, which, from, out)` | a run of an order's rows in one read, or `Malformed` for a row that the store has not |
| `byUid`, `byPath`, `byAudio` | the row, or the rows one after the other, 64 at the most. A path is compared whole, so one that shares its hash is passed over. What `byPath` gives back reads the caller's path again with each row, so the path lives as long |
| `entry(source, column, row)` | where the entry lies, or `Malformed` for a place that no pack has |

**How one is found.** Uids and hashes lie evenly, so the first read, 512 keys in 4 KiB, is made where the wanted one is to be expected. Where it is not there, two more are made so, and then the rest is halved: a store whose keys lie unevenly, or that is damaged, costs at most three reads and the halvings, 15 in a library of 16 million.

Tracks with no audio share the greatest key, which makes the audio's list uneven. With 43,669 made-up tracks, 40 libraries made for each share, and every seventh audio searched. In brackets the least and the most of the 40:

| Tracks with no audio | The first read found it | Reads of a search, the mean |
|---|---|---|
| none | nearly always | 1.00 |
| 1 in 100 | 56 in 100 (12 to 87) | 1.44 (1.13 to 1.88) |
| 1 in 20 | 12 in 100 (7 to 19) | 2.02 (1.95 to 2.07) |
| 1 in 5 | 3 in 100 (2 to 4) | 2.69 (2.63 to 2.72) |

A uid is then found. An audio's row is one or two reads more, and a path's three and one for each 256 bytes of it, as its folder and its bytes are compared.

### A path

A track's path is kept **as the file system that holds the file has it**, from its folder, its names separated by `/`. A player opens the file by those bytes.

| | |
|---|---|
| A Mac does not say them | it lists the names of an exFAT drive decomposed: `é` as `e` and an accent. On the drive they are composed, as it composes them when it writes. Linux's driver changes no name by its source, so it lists and opens what is on the drive, and nothing else. That is not tried on the unit ([not decided](../plan.md#not-decided)) |
| So for a drive | a program on a Mac composes each name that was listed before it keeps or compares it. A character that is listed composed is kept as it is, and not put through NFC: U+212B, the Angstrom sign, stays on the drive as it is, and NFC would make another of it |
| Tried | on exFAT disk images with macOS 26.6.2, 2027-01-02: 2,072 characters, each in a name: every one that has a decomposed form outside Hangul, and 11 of Hangul's 11,172 syllables; made, listed, and read from the image. All were on it as they were given. 981 were listed decomposed, and composing gives back all of those but 97; the other 1,091 were listed as they were given |
| The 97 | characters that Unicode takes for another's double, or never composes: some of Devanagari's among them, and the Greek question mark. What is on the drive cannot be told from what a Mac lists. The player finds no file at such a path, and says so |
| A name put on a drive by another system decomposed | the same |
| On a computer's own disk | as its system lists it, and no player opens it there |

Not built: the function that composes. It comes with the program that writes a library onto a drive.

## The columns to come

Proposed, beside [those that are built](#the-columns-built). The fields
[tables.md](tables.md) gives a file and a track, and three kinds that are new.

| Columns | Are |
|---|---|
| A track's fields, and of the file it plays from | the counts, the flags; what a person changed of the built ones; and what [the model](tables.md#to-settle-before-the-tables-are-fixed) adds: the song, the version, `live`, `edited`, `song_uid`, `song_place`, the `skip` that the track's points are counted under, by another name than the file's, and its file's `form` |
| `deleted`, `content`, `live` | a byte a track: read whole into memory by a browser (44 KB each at the sized library) and judged as a page is walked, in place of the indexes that covered them |
| The assets' places | for each of a track's spectrogram, its transients and the grid found: a pack and the entry's first byte, as the built ones. The `asset` table goes |
| More orders | a column for each other sort, and one by song: the tracks' numbers in that order. A typed text is looked for in [the texts themselves](track-list.md#what-is-typed); no sort key is stored |

Measured: an Arrow file of 62 such columns and 43,669 made-up tracks is 16.9 MiB, against
50.5 MiB as rows of SQLite. Made by pyarrow with made-up values, on a host, 2026-11-30.

## Where it lies, and how it is replaced

| | |
|---|---|
| Its place | a file of its own under `.zlktr`, its generation in its name. **To confirm with the owner**: "in our container" may have meant an entry of [a pack](library.md#6-what-is-kept-beside-the-database) |
| Named by | one row of the database: the file's name, length and hash |
| Replaced | the new store written as a new file and synced, its directory with it, then the row that names it committed, then the old file removed: the order, and what a pull leaves, are [below](#the-track-store-beside-sqlite) |
| Written whole | a store is never changed in place. An edit between two writings is a row of the database that its writer alone reads over the store; a deck sees it at the next writing |
| By whom | the desktop, or [recovery](drive-library.md) when it makes a library or brings one up to date. A running player never. What a deck adds is proposed to go to [the drive's log](drive.md#the-drives-log-proposed) |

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
| A page on a deck | the columns a list shows, those that hide a row, the uids, the audio keys, [the songs' places](track-list.md#what-the-store-gives-for-it) and the order in use are read whole into memory once after the mount, by the shuttle behind its urgent reads and in pieces. Pages are then memory. Another sort reads its order, about 175 KB; a column not held is read at the page |
| Why | worked out, not measured: a text is two reads and a sort scatters its rows, so 12 rows of two texts read cold are up to 48 reads, 1.0 to 1.4 s at the 20 to 30 ms of the [readings](library.md#8-measured). The limit proposed is 58 ms |
| Its memory | its own, for each drive, fixed at compile time and never taken from where tracks are loaded. 8 MiB a drive proposed, 16 MiB with two; what the unit has free with the deck running is not yet read. For 43,669 tracks with texts of 25 bytes, the length in the made-up rows, it comes to about 5.9 MB with the albums' names, which [a search](track-list.md#what-is-typed) reads, and the tempo and length that the list shows at first: 0.3 s at 19.5 MiB/s on an idle drive. With the audio keys in memory a file is found by its audio in one pass over 350 KB. Real texts are longer. A library that does not fit is paged from the drive, slower, and the deck says so |
| Before the form is fixed | a page read cold and the columns read whole, timed in the deck's program on the unit |

## How it is checked

| | |
|---|---|
| Another writer's files | [`src/testdata/arrow.txt`](../../src/testdata/arrow.txt), made with pyarrow by `tools/arrow_vectors.py make`: read value for value, by itself and from inside another file. Its fields in another order and with one more, too |
| Refusals | of the same: another form or none, a column missing or of another type, signed numbers, a dictionary, a nested column, two batches, a compressed body |
| The other way | the files that this writer makes, and a whole store, are shown to pyarrow with its full validation, and to Polars: `tools/arrow_vectors.py check` and `tools/store_vectors.py`, which has the rows, the hashes and the orders worked out apart from the Zig code |
| Damage | a file cut short at every length, and with every bit and every number in it changed: refused, or read with other values, and never past its end, which is asked of it inside a larger file. And each thing that a reader looks at in the heads, changed alone, has its refusal |
| The store | each row found by its uid, its path and its audio; what is not there; a file with two tracks; paths that share a hash; more than 64 of one audio; keys that lie unevenly; none at all |

## Gaps

| Gap |
|---|
| Nothing is built or measured on the unit: the open's cost, a page's reads on a stick and over 9P |
| No program writes one. Its place, its name and the row that names it come with the database. So do the songs, the plays, the ratings and what a person changed |
| Going down an order, the tracks with none come first |
| Text columns hold what the tags gave; a column repeated across tracks (an artist, a genre) is stored once a track. Arrow's dictionary would shrink it and is left out for a deck's sake |
| Whether the orders belong in the store or beside it: they are made again from the columns, and a store rewritten for one rating rewrites every one |
| Arrow's 32-bit text offsets cap a text column at 2 GiB: far past any library |
