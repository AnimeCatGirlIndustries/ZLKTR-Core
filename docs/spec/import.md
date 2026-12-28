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
| `file_bytes` | the length it was read as |
| `named` | the audio key and the region it was made of. Null for an MP3, whose region is [not defined](#what-waits), and for a file with no byte of audio, which would share its key with every other such file |
| `made` | the mark of a file in the deck's [page form](audio-form.md), made from another file. `rate()` and `frames()` are then its source's, by the mark, in both rows and for its marks' places ([agreed](audio-form.md#what-this-changes-elsewhere)). Its key names this copy, and its track's `quality` is 0. Null for any other file |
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
root, its path, and its time, taken with its size before the read. The caller makes uids; Core has no random
source. A file's row holds the path it was given, not a copy. A row is a view: its texts are slices of `room`, to be copied
before the next `read` with it.

| `Track` | From |
|---|---|
| `title` to `comment` | the tag's text, made fit to store (below). A file with no title has an empty one: a list shows the file's name in its place and sorts by it |
| `year`, `rating` | the tag's |
| `tempo_micro_bpm` | the tag's, when in range (`units.inRange`), else null |
| `frames`, `rate_hz` | `Facts.frames()`, `Facts.rate()` |
| `quality` | by `File.quality`'s rule from the header; 0 for a file `made` |
| `play_count` | Serato's count in the file, else the tag's own, else 0 ([C15](../library-plan.md#answered)) |
| `added_ms`, `uid` | given |
| `key` | null: its stored cases are [undecided](../open.md) (O7). The text stays in `Facts` to be shown |
| `kind` | `stem_set`: a plain file is stem 0 alone |
| `gain_mdb`, `colour`, `content`, the variation's, `last_played_*`, `rotation` | none: no file says them |

| `File` | From |
|---|---|
| `container`, `encoding`, `rate_hz`, `channels`, `depth_bits`, `frames` | the header, but for the rate and frames of a file `made`; for an MP3 `depth_bits` 0, and `channels` its first frame's |
| `bitrate_kbps` | `Facts.bitrate_kbps`, null for all but an MP3 |
| `region_offset`, `region_bytes` | `Facts.named`: what the key was made of |
| `audio_key`, `size_bytes` | `Facts` |
| `path`, `mtime_ms`, `root` | given |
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

Proposed, for phase 4: the principle, what it needs of the tables, and the rules that hold. It is not
yet a design to build from: [what is open](#open-with-a-store) comes first.

**A track is its audio, not its path.** A file is a track's when it has the track's audio key and its
count of frames, as two libraries' tracks are joined ([sync.md](sync.md#matching)); one key with
another count is other audio. Nothing pairs a file gone with a file come.

The [schema](schema.sql) as proposed cannot hold this: `track_file` names a file's row, and a file's
row is one a path, so once a path holds other audio the key of what lay there is nowhere. What it
needs goes to decisions 5 and 6 of
[library development](../library-development.md#decisions-that-gate-the-work). If the tracks are a
store of columns, it needs the same facts there, and more than one file a track.

| | Change |
|---|---|
| `track_file` | `audio_key`, indexed, in place of `file` and its reference. `model.library.Stem` holds it so already. A track then keeps its audio's name whatever becomes of its files |
| `file` | a row is a file that is there. One that is [gone](#when-a-file-is-gone) loses its row, so `missing` goes. A file that moved is a new row, whose `artwork` and `analysis` are found again by its key |
| `file` | `refusal`: why no deck plays it, null for one that plays. For a file whose header is refused, `audio_key` and the header's columns are null; for one with no byte of audio the key alone, and its `refusal` is `incomplete`. It is then not opened at every scan, and is listed with its word. A file with a key may have one too (`Facts.unplayable`) |
| `file` | `reader`, the version of the reader that made the row, in place of the scanner's version in `meta`. A row of an older one is read again |

`model.library.File`, `fileRow` and the test that ties them to the table change with it.

| What happened | Follows |
|---|---|
| Moved, renamed, two names swapped, or taken to another root | only `file` rows change. The key's track has its points, plays and lists |
| Two files of one track | shown once: a choice the owner should see before it is stored. It plays from the first, by root's uid and path, whose root is present and which has no `refusal`. Its texts are those of the first, present or not, so a disk unplugged changes no text; when that file goes, the next is read again |
| Retagged | the same key, so the same track. Its texts are taken again if they are that file's |
| Other audio under the old name | the row takes the new key, and the file is that audio's track's |
| A track's state | worked out from its files, never stored or sent by sync: it plays; or it does not, by its files' `refusal`; or the roots of all that could play are away; or it is missing, with no file at all. A missing one keeps all it has, and a file with its key brings it back, at any path |
| A key that is a deleted track's | the file is that track's, and makes no new one. A person brings it back. So its row stays while a file has its key, longer than [sync.md](sync.md) keeps a deletion now |

#### When a file is gone

Only when its folder was read to its end and it was not in it, or when a folder above was, and the
one below it was not in that. So a folder finished before a scan was stopped counts, and the rest of
that scan does not. A root that is away, or a folder that could not be read, makes nothing gone. A
root is present when its volume's id is the one its row holds, so an empty mount point is a root that
is away, not an empty one. A drive's own root, which has no id there, is present while its library is open. A root the person removes loses its files' rows at once.

#### Open with a store

| Open | |
|---|---|
| A track with no file and nothing of a person's: forgotten [recommended], or kept | the owner's. A file scanned while it is copied has another key each time and would leave a track behind each time. If forgotten: only after every root was present and read whole, or a file moved to one not yet read would come back as a new track; never for a root the person removed without asking; and never as a delete that sync sends |
| What is a person's | a row does not say whether a point, a rating or a count came from the file's tags or from a person. The store must, for that question and for edits kept against a retag |
| Points, rating and count of two copies whose tags differ | the texts' rule would make them the first copy's, but a person's edits must stay. Waits for the line above |
| Stem sets | how a set is made and undone; what becomes of a track whose file joins a set; a file in two sets; stems of equal length and all silent, which share one key |
| A file in the page form | found among a library's files, it is its own source, as [audio-form.md](audio-form.md#what-a-deck-does-with-it) has it. On a drive the desktop prepared, its row is to carry the source's key and say the stored form (decision 15). Where that is kept, and how a scan of the drive leaves it as it was, is not said. Nor does a file's row say that it was made from another, so `File.quality` ranks it as the lossless file it lies as, where its track's `quality` is 0 |
| A volume with no id, as some network shares are | how it is told from an empty mount point |

## What waits

Built now is only what holds under every answer, but for `File` and `fileRow`, which change if the
proposal above is taken.

| Question | Changes here |
|---|---|
| 28, how the track list is stored | nothing built. A row's values are the same in columns or in a table; [a store](#with-a-store) differs |
| 29, what the first library holds | nothing. Tags, notes and self-filling playlists are not in a file |
| 34, AAC | with (b), the header reads an `.m4a`, and its key's region and its tags are defined. Until then it is refused. No type here changes: `Container` and `Encoding` have its cases |
| [C5](../library-plan.md#decisions), which bytes of an MP3 its key is made of | **it holds up the most.** Until it is answered an MP3 has no key, so no `File` row, and moved it is another track. In the one collection counted, 23,280 of 43,669 files are MP3. In memory that costs nothing, as nothing is stored. Once stored it would lose a track's points and plays at a move, so it is answered before phase 4. [Proposed](audio.md#open): the first frame to the file's end, less the tags at the end |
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
