# import: a file's facts, its rows, and what a scan found

**Built**, but for [what a store does](#with-a-store), which is **proposed**. `read` and
`trackRow` are agreed by the desktop. Phase 3 of the [library plan](../library-development.md#order-of-work). For the desktop's scan
(`zlktr-desktop`, `docs/spec/library.md`), which walks folders, opens files and holds the
results. Core opens nothing, waits for nothing and allocates nothing.

In `src/import.zig`:

| Piece | From | To |
|---|---|---|
| `read` | one open file | its facts, a value |
| `trackRow`, `fileRow` | facts, and what only the caller knows | the rows of `model.library` |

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
| Bytes of one file | about 200 KiB for a file longer than that: three windows for the key, a few KiB of headers and tags. Held by a test: at most 8 KiB over the windows for a tag with every field. A tag made to be hard to read costs more, bounded by `constants.tags` |
| The audio key | part of it, and it does not need the whole file: at most three windows ([audio-key.md](audio-key.md)) |

A file takes about 50 to 60 reads without marks and about 100 to 160 with them (counted on a file a
container with a full tag). All but the key's are short and most lie beside the one before, so a
source over a slow medium keeps a buffer. A FLAC, a WAV or an AIFF is read at four or five places
apart. A first scan of 50,000 of them reads about 10 GB. By arithmetic, not measured: minutes on a
solid-state disk; over an hour where a read at a new place takes 20 to 30 ms, as on the flash
drive [measured](../library-development.md#what-the-unit-gives); less for an MP3, which has no key.
A tag made to be hard has cost 135,688 reads and 34.6 MB in one file, a stop possible between any two.

| `Facts` | |
|---|---|
| `header` | `audio.Header`: rate, frames, bits, where the audio lies |
| `container` | which kind of file; `encoding()` how its audio is held |
| `key` | the audio key. Null for an MP3, whose region is [not defined](#what-waits), for a file in the deck's page form, and for one with no byte of audio, which would share its key with every other such file |
| `made` | the file is in the deck's [page form](audio-form.md): made from another file, so its key would name the copy, and its row's `quality` is 0 |
| `unplayable` | why no deck plays a file whose header is read (`form_file.refusalOf`, the rule its conversion goes by): a rate none takes, a WAV or an AIFF with less audio than it says, too few frames or too many. A list shows it as it shows a refusal. Null is no promise: a FLAC or an MP3 cut short is known for one only when it is played |
| `bitrate_kbps` | an MP3's mean: its bytes from the first frame to the file's end over its length, and at most 320. A large tag at its end raises it, and one cut short lowers it |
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
| A header no deck takes: a WAV, an AIFF or a FLAC in mono, 8 or 32 bits, floating point, a rate of 0, an MP3 with no encoder's tag, an `.m4a`, no audio file at all | `refused`, with `audio.refusal`'s word. The scan lists it by its name with that word |
| Shorter than its header says | `audio`; the key is of what is there |
| A read that fails | `ReadFailed`. The scan says so of that file, keeps what it knew of it and goes on |

`isAudioName(name)` says whether a name's extension is worth opening: `wav`, `wave`, `aif`,
`aiff`, `aifc`, `flac`, `mp3`, and `m4a`, so that one is listed as refused. The list is
Core's, so that every program finds the same files.

## The rows

```zig
pub fn trackRow(facts: *const Facts, room: *const Room, given: Given) library.Track
pub fn fileRow(facts: *const Facts, given: GivenFile) error{NoAudioKey}!library.File
```

Pure. `Given` is what a file does not say: for a track its uid and when it was added, for a file its
root, its path, and the size and time it was read under. The caller makes uids; Core has no random
source. A file's row holds the path it was given, not a copy. A row is a view: its texts are slices of `room`, to be copied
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
| `container`, `encoding`, `rate_hz`, `channels`, `depth_bits`, `frames` | the header; for an MP3 `depth_bits` 0, and `channels` its first frame's |
| `bitrate_kbps` | `Facts.bitrate_kbps`, null for all but an MP3 |
| `region_offset`, `region_bytes` | `audio.Header.region`: what the key was made of |
| `audio_key`, `path`, `size_bytes`, `mtime_ms`, `root` | the key; given |
| `analysis`, `missing` | none; false |

`fileRow` refuses a file with no key, as the column may not be null. `trackRow` does not, so an MP3
is listed and sorted like the rest.

Made fit to store: `texts` gives valid UTF-8. A control character becomes a space; a byte-order mark,
a zero-width space and a soft hyphen are dropped; spaces at either end go. The text only gets
shorter, so `read` does it in `Room`, once. It is for the row and is never written back to a file.

A test in `src/library/schema.zig` ties the types to the schema: every field of `File`, `Track` and
`Point` is a column of its table, null where the column may be, and every column is a field or stands
in the test's list of those filled by others (`id`, `rev`, `deleted`, the sort keys, `content_hash`,
`artwork`, a point's `track`).

## What a scan found

A file's name across scans is its root's uid and its path, as bytes. Its version is its size and
modification time, to the millisecond as the system gives it, **taken before it is read**. Taken
after, a file that grew during the read would be kept with its new version and its old facts, and
never read again.

While the desktop holds its table in memory, these rules are all there is, and they are the
desktop's to apply:

| | |
|---|---|
| A file at a known path with the version known | is not opened. One refused is known too |
| Any other | is read, and what was known of that path is replaced |
| A read that fails | leaves what was known of the file, and says so |
| A known path that a whole walk did not meet | leaves the table. Not so for a walk cancelled, a root that is away, or what lies below a folder that could not be read |
| A result for a root that is gone | is dropped: each scan has a number of the caller's, sent with each result. Core keeps no scan |
| A file changed with its size and time as they were | is not seen. A scan asked to read everything again finds it |

### With a store

Proposed, for phase 4. **A track is its audio, not its path.** Nothing pairs a file gone with a file
come, so nothing depends on when, or in what order, a scan met them.

The [schema](schema.sql) as proposed cannot hold this. `track_file` names a file's row, and a file's
row is one a path: once a path holds other audio, the key of what lay there is nowhere. These changes
to it go to the decision on version 1's tables
([decision 6](../library-development.md#decisions-that-gate-the-work)):

| Table | Change | Why |
|---|---|---|
| `track_file` | `audio_key` in place of `file` | a track keeps its audio's name whatever becomes of the files. `model.library.Stem` holds it so already. Its files are those of that key, by `file_audio_key` |
| `file` | `audio_key`, and the columns a header gives, may be null; `refused`, null or a refusal's number | a refused file is known by its path and version, so it is not opened at every scan, and is listed with its word |
| `file` | `reader`, the version of the reader that made the row | below |

A file joins a track by the rule that joins two libraries' ([sync.md](sync.md#matching)): the same key
and the same count of frames.

| A file's key | Follows |
|---|---|
| is a track's stem 0 | it is that track's |
| is only another stem of a set | it is that stem, and no track of its own |
| is no track's | a new track, with its marks |
| is none: the page form, or no audio | a row, and no track. A file in the page form is a copy, and its source is the track; where a desktop puts one on a drive it writes the source's key itself ([decision 15](../library-development.md#decisions-that-gate-the-work)). Every MP3 has a key first, or phase 4 does not begin |

| What happened | Follows |
|---|---|
| Moved, renamed, two names swapped, taken to another root, or met in a scan that was cancelled | only `file` rows change. The key's track has its points, plays and lists |
| Two files with one key | one track. So a copied file shows once: a choice the owner should see before it is stored |
| Which of them is played | the first by root and path that is present: its root is there, and the file is not `missing` |
| Whose texts it has | those of the first by root and path that is not `missing`, whether or not its root is away, so a disk unplugged changes no text. When that file goes, the next is read again |
| Retagged | the same key, so the same track. Its texts are taken again if they are that file's |
| Other audio under the old name | the row takes the new key, and the file is that audio's track's |
| No file has a stem's key | that stem is missing. A track with none of its stems is missing: a mark, with all it has kept. A file with the key brings it back, at any path |
| A file is gone, here and above | only when its folder was read to its end and it was not in it, or the folder above was and this one was not in it. A root that is away, a folder that could not be read and a scan that was stopped make no file `missing` and forget nothing |
| A missing track that holds nothing of a person's: no point, play, list, rating or edit of theirs | the owner's choice, question 55: forgotten [recommended], or kept. A file scanned while it is copied, or saved again by an editor, has another key each time and would leave one behind each time |
| A known file now refused | its row says so and has no key |
| A refused file that is gone | is forgotten |
| A program that reads more than the last | an older `reader`'s row is read again: a file once refused |

## What waits

Built now is only what holds under every answer.

| Question | Changes here |
|---|---|
| 28, how the track list is stored | nothing. A row's values are the same in columns or in a table |
| 29, what the first library holds | nothing. Tags, notes and self-filling playlists are not in a file |
| 55, a missing track with nothing of a person's | nothing until there is a store |
| 34, AAC | with (b), the header reads an `.m4a`, and its key's region and its tags are defined. Until then it is refused. No type here changes: `Container` and `Encoding` have its cases |
| 54 ([C5](../library-plan.md#decisions)), which bytes of an MP3 its key is made of | **it holds up the most.** Until it is answered an MP3 has no key, so no `File` row, and moved it is another track. In the one collection counted, 23,280 of 43,669 files are MP3. In memory that costs nothing, as nothing is stored. Once stored it would lose a track's points and plays at a move, so it is answered before phase 4. [Proposed](audio.md#open): the first frame to the file's end, less the tags at the end |
| O7, the musical key's cases | `Track.key` is null until then |

## Tests

All over files made in the test by `tags.build` and the header vectors. No file of a person's.

| Held | By |
|---|---|
| Each row of the tables above | a file a container with every field set, and one with none |
| Each value read | the readers' own vectors, made apart from the Zig code; here, that each reaches its field |
| A cancelled scan | a source that fails at its nth read, for every n: `ReadFailed`, and nothing asked after it |
| The bytes and the largest read | a source that counts, over a file a container |
| With a store: a track kept through every change above, and nothing forgotten that a whole reading did not show gone | a made-up tree changed at random and scanned, with scans cancelled, roots away and folders that cannot be read among them; each track's file against a plain model that knows what was moved |

## Order of work

1. `read` and `trackRow`: done. The desktop's scan and table can be built on them.
2. `fileRow`, an MP3's channels and the schema's test: done. Nothing calls `fileRow` before the store does.
3. With the store, phase 4: which track a file is.

## Not in this piece

A picture is found by `audio.picture` when it is shown. Sort names (`TSOT` and the like) are not read,
so a list sorts by the text shown ([sort-key.md](sort-key.md#what-the-key-is-made-from) wants them).
Tags at an MP3's end are not read ([tags.md](tags.md#gaps)). Edits kept against a retag, and a count
that rises on both sides, are phase 4's.
