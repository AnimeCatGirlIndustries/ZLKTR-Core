# import: a file's facts, its rows, and what a scan found

`read`, `trackRow` and `isAudioName` are **built**; the rest is **proposed**. Agreed by the
desktop. Phase 3 of the [library plan](../library-development.md#order-of-work). For the desktop's scan
(`zlktr-desktop`, `docs/spec/library.md`), which walks folders, opens files and holds the
results. Core opens nothing, waits for nothing and allocates nothing.

Three pieces, in `src/import.zig`:

| Piece | From | To |
|---|---|---|
| `read` | one open file | its facts, a value |
| `trackRow`, `fileRow` | facts, and what only the caller knows | the rows of `model.library` |
| `look`, `settle`, `Moves` | what was known, what a scan found | new, changed, unchanged, moved, missing |

## Reading a file

```zig
pub fn read(source: anytype, file_bytes: u64, room: *Room, marks: ?*Marks) error{ReadFailed}!Read
pub const Read = union(enum) { audio: Facts, refused: Refusal };
```

| Topic | |
|---|---|
| `source` | the caller's, `readAt(offset, buffer) error{ReadFailed}!usize`, as every reader here takes. It is asked for ranges anywhere in the file, never for the whole |
| To stop a scan | the source answers `ReadFailed` once the scan is cancelled. `read` then returns at once, having kept nothing. So a scan stops between any two reads, and the caller, who knows that it cancelled, tells that from a file that could not be read |
| Largest step | one `readAt` of 64 KiB, the audio key's window. Between two reads there is at most that much to hash |
| Memory | `Room`, fixed and the caller's, one a scan: the key's window, the texts' buffer and the marks' working room. `Facts` holds no pointer; its texts lie in `room` until the next `read` |
| Bytes of one file | about 200 KiB for a file longer than that: three windows for the key, a few KiB of headers and tags. Held by a test: at most 8 KiB over the windows for a tag with every field. A tag made to be hard to read costs more, bounded by `constants.tags`; its worst case is not counted |
| The audio key | part of it, and it does not need the whole file: at most three windows ([audio-key.md](audio-key.md)) |

A first scan of 50,000 files thus reads about 10 GB in some 20 reads a file. By arithmetic, not
measured: minutes on a solid-state disk; hours on a spinning one at 10 ms a seek; about ten
minutes for the bytes alone on a USB flash drive at the 19.5 MiB/s
[measured](../library-development.md#what-the-unit-gives).

| `Facts` | |
|---|---|
| `header` | `audio.Header`: rate, frames, bits, where the audio lies |
| `container` | which kind of file; `encoding()` how its audio is held |
| `key` | the audio key. Null for an MP3, whose region is [not defined](#what-waits), and for a file in the deck's page form |
| `made` | the file is in the deck's [page form](audio-form.md): made from another file, so its key would name the copy, and its row's `quality` is 0 |
| `unplayable` | why no deck plays a file whose header is read (`form_file.refusalOf`, the rule its conversion goes by): a rate none takes, more audio than the file holds, too long. A list shows it as it shows a refusal |
| `bitrate_kbps` | an MP3's mean: its bytes from the first frame to the file's end over its length |
| `texts` | `tags.Texts`, made fit to store (below); `Facts.text(room, field)` gives one |
| `unread` | the tags, or Serato's objects in them, did not hold together |
| `marks_left_out` | entries of Serato's markers with no place in the model |

`marks`, when it is given, receives the points and the beat grid (`model.marks.read`), about 3 KiB
a track. Null looks for none. The desktop gives null until there is a store to put them in:
50,000 would take 150 MB and nothing shows them.

| The file | Gives |
|---|---|
| No tags | `audio`, with no text |
| Bad tags | `audio`, `unread` set, never a refusal: the audio plays. A tag broken anywhere gives no text at all, as `tags.texts` has it |
| A header no deck takes: mono, 8 or 32 bits, floating point, an MP3 with no encoder's tag, an `.m4a`, no audio file at all | `refused`, with `audio.refusal`'s word. The scan lists it by its name with that word |
| Shorter than its header says | `audio`; the region, and so the key, is of what is there |
| A read that fails | `ReadFailed`. The scan says so of that file, keeps what it knew of it and goes on |

`isAudioName(name)` says whether a name's extension is worth opening: `wav`, `wave`, `aif`,
`aiff`, `aifc`, `flac`, `mp3`, and `m4a`, so that one is listed as refused. The list is
Core's, so that every program finds the same files.

## The rows

```zig
pub fn trackRow(facts: *const Facts, room: *const Room, given: Given) library.Track
pub fn fileRow(facts: *const Facts, given: GivenFile) error{NoAudioKey}!library.File
```

Pure. `Given` is what a file does not say: for a track its uid and when it was added. The caller
makes uids; Core has no random source. A row is a view: its texts are slices of `room`, to be copied
before the next `read` with it.

| `Track` | From |
|---|---|
| `title` to `comment` | the tag's text, made fit to store (below). A file with no title has an empty one: a list shows the file's name in its place and sorts by it |
| `year`, `rating` | the tag's |
| `tempo_micro_bpm` | the tag's, when in range (`units.inRange`), else null |
| `frames`, `rate_hz`, `quality` | the header's; `quality` by `File.quality`'s rule |
| `play_count` | Serato's count in the file, else the tag's own, else 0 ([C15](../library-plan.md#answered)) |
| `added_ms`, `uid` | given |
| `key` | null: its stored cases are [undecided](../open.md) (O7). The text stays in `Facts` to be shown |
| `kind` | `stem_set`: a plain file is stem 0 alone |
| `gain_mdb`, `colour`, `content`, the variation's, `last_played_*`, `rotation` | none: no file says them |

| `File` | From |
|---|---|
| `container`, `encoding`, `rate_hz`, `channels`, `depth_bits`, `frames` | the header; for an MP3 `depth_bits` 0. The header gains an MP3's channels, which it reads and does not keep |
| `bitrate_kbps` | `Facts.bitrate_kbps`, null for all but an MP3 |
| `region_offset`, `region_bytes` | new fields, `audio.Header.region` |
| `audio_key`, `path`, `size_bytes`, `mtime_ms`, `root` | the key; given |
| `analysis`, `missing` | none; false |

`fileRow` refuses a file with no key, as the column may not be null. `trackRow` does not, so an MP3
is listed and sorted like the rest.

Made fit to store: `texts` gives valid UTF-8. A control character becomes a space; a byte-order mark,
a zero-width space and a soft hyphen are dropped; spaces at either end go. The text only gets
shorter, so `read` does it in `Room`, once. It is for the row and is never written back to a file.

A test ties the types to the schema: every field of `File`, `Track` and `Point` is a column of its
table, and every column is a field or stands in a list in the test that says who fills it (`id`,
`rev`, `deleted`, the sort keys, `content_hash`, `artwork`).

## What a scan found

A file's name across scans is its root's uid and its path, as bytes. Its version is its size and
modification time, to the millisecond as the system gives it.

```zig
pub const Known = struct { size_bytes: u64, mtime_ms: WallMs, key: ?AudioKey };
pub fn look(known: ?Known, size_bytes: u64, mtime_ms: WallMs) enum { unchanged, read };
pub fn settle(known: ?Known, key: ?AudioKey) enum { new, retagged, replaced };
```

| Step | |
|---|---|
| 1. For each file walked, in any order | the caller finds what it knew of that path and asks `look`. `unchanged` is not opened |
| 2. After a `read` | `settle`. `new`: the path was not known. `retagged`: the same key, so the track, its points and its counts stay and its texts are taken again. `replaced`: another key, so another track. Without a key on both sides it is `replaced`: nothing shows that the audio is the same |
| 3. When the walk has ended whole | what was known and not walked is gone from its path. `Moves` pairs it with what is `new` by key: a pair is one file that moved, and keeps its track. What is left over is missing |

`Moves` is a merge of two lists sorted by key, given to it a piece at a time, so neither is held
whole on its account. Two with one key pair in the order of their paths. A file still at its old path
never pairs: a copy is a second file.

| Rule | |
|---|---|
| A refused file is `Known` too, with no key | so `look` calls it unchanged and it is not opened at every scan. A program that reads more kinds than the last reads it again |
| Only a whole walk makes a file missing | not one cancelled, nor a root that is away. A folder that could not be read keeps everything known below it as it was |
| `missing` is a mark | a missing file's row, its points and its plays are kept |
| A result for a root that is gone | is the caller's to drop: each scan has a number of the caller's, sent with each result, and one whose number does not stand is dropped. Core keeps no scan |
| A file changed with its size and time as they were | is not seen. A scan asked to read everything again finds it |

Before there is a store, `Known` is the desktop's table in memory, and a restart scans anew.

## What waits

Built now is only what holds under every answer.

| Question | Changes here |
|---|---|
| 28, how the track list is stored | nothing. A row's values are the same in columns or in a table |
| 29, what the first library holds | nothing. Tags, notes and self-filling playlists are not in a file |
| 34, AAC | with (b), the header reads an `.m4a`, and its key's region and its tags are defined. Until then it is refused. No type here changes: `Container` and `Encoding` have its cases |
| [C5](../library-plan.md#decisions), which bytes of an MP3 its key is made of | **not among the numbered questions, and it holds up the most.** Until it is answered an MP3 has no key, so no `File` row; retagged it is `replaced`, and moved it is missing and new. In the one collection counted, 23,280 of 43,669 files are MP3. In memory that costs nothing, as nothing is stored. Once stored it would lose a track's points and plays at a retag, so it is answered before phase 4. [Proposed](audio.md#open): the first frame to the file's end, less the tags at the end |
| O7, the musical key's cases | `Track.key` is null until then |

## Tests

All over files made in the test by `tags.build` and the header vectors. No file of a person's.

| Held | By |
|---|---|
| Each row of the tables above | a file a container with every field set, and one with none |
| Each value read | the readers' own vectors, made apart from the Zig code; here, that each reaches its field |
| A cancelled scan | a source that fails at its nth read, for every n: `ReadFailed`, and nothing asked after it |
| The bytes and the largest read | a source that counts, over a file a container |
| Move, copy, retag, replace, missing | a made-up tree changed at random and scanned; the result against a plain model that holds everything |
| `Moves` in pieces | every way of cutting its lists gives the same pairs |

## Order of work

1. `read` and `trackRow`: done. The desktop's scan and table can be built on them.
2. `look`, `settle` and `Moves`.
3. `fileRow`, the header's addition and the schema's test.

## Not in this piece

A picture is found by `audio.picture` when it is shown. Sort names (`TSOT` and the like) are not read,
so a list sorts by the text shown ([sort-key.md](sort-key.md#what-the-key-is-made-from) wants them).
Tags at an MP3's end are not read ([tags.md](tags.md#gaps)). Edits kept against a retag, and a count
that rises on both sides, are phase 4's.
