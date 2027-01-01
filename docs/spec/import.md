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
| `source` | the caller's, `readAt(offset, buffer) error{ReadFailed}!usize`, as every reader here takes. It is asked for ranges anywhere in the file. Only an MP3 whose tag does not say its length is read through, five bytes a frame ([audio.md](audio.md#an-mp3-that-does-not-say-its-length)) |
| To stop a scan | the source answers `ReadFailed` once the scan is cancelled. `read` then returns at once, having kept nothing. So a scan stops between any two reads, and the caller, who knows that it cancelled, tells that from a file that could not be read |
| Largest step | one `readAt` of 64 KiB, the audio key's window. Between two reads there is at most that much to hash |
| Memory | `Room`, fixed and the caller's, one a scan: the key's window, the texts' buffer and the marks' working room. `Facts` holds no pointer; its texts lie in `room` until the next `read` |
| Bytes of one file | about 200 KiB for a file longer than that: three windows for the key, a few KiB of headers and tags. Held by a test: at most 8 KiB over the windows for a tag with every field. A tag made to be hard to read costs more, bounded by `constants.tags` |
| The audio key | part of it, and it does not need the whole file: at most three windows ([audio-key.md](audio-key.md)) |

A file takes about 50 to 60 reads without marks and about 100 to 160 with them (counted on a file a
container with a full tag). All but the key's are short and most lie beside the one before, so a
source over a slow medium keeps a buffer. A FLAC, a WAV or an AIFF is read at four or five places
apart. An MP3 that does not say its length takes one short read a frame more, in the file's order:
by arithmetic some 11,500 for five minutes. A first scan of 50,000 of them reads about 10 GB. By arithmetic, not measured: minutes on a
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
| Bad tags | `audio`, `unread` set, never a refusal: the audio plays. What the tags hold before the fault is given, as `tags.texts` has it |
| A header no deck takes: a WAV, an AIFF or a FLAC in mono, 8 or 32 bits, floating point, a rate of 0, an `.m4a`, no audio file at all | `refused`, with `audio.refusal`'s word. The scan lists it by its name with that word |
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

**Proposed, for phase 4; no code before the owner answers** questions 54 and 55 below. Written for the
answers this plan recommends; [what another answer changes](#what-another-answer-changes) is at the
end. The tables are given as SQLite's; where a track list stored as columns differs is
[below](#beside-a-store-of-columns). Nothing here changes `schema.sql` until it is agreed.

**A track is its audio, not its path.** A file is a track's when it has the track's audio key and its
count of frames, as two libraries' tracks are joined ([sync.md](sync.md#matching)); one key with
another count is other audio. Nothing pairs a file gone with a file come. That one audio has one
track is the writer's rule, not the table's: a stem set may one day share a stem with a track.

**A file's row is a file that is there.** One that is [gone](#when-a-file-is-gone) loses its row; its
track keeps its audio's name in `track_file`. A file no deck plays has a row too, with why, so it is
listed with its word and not opened at every scan.

#### The tables

`file`, `track_file` and one new table whole, then the columns more; two tables more go with a
[store of columns](#beside-a-store-of-columns). Made in SQLite 3.50.4 with the
rest of [schema.sql](schema.sql), and the checks and the searches below tried there: 43,669 `file`
rows with paths of 60 bytes are 9.9 MiB with their indexes, `track_file` 2.3 MiB.

```sql
CREATE TABLE file (
    id            INTEGER PRIMARY KEY,       -- the order its files were found in
    root          INTEGER NOT NULL REFERENCES root (id),
    path          TEXT    NOT NULL,
    size_bytes    INTEGER NOT NULL,
    mtime_ms      INTEGER NOT NULL,
    reader        INTEGER NOT NULL,          -- the version of the reader that made the row; 0: read it again
    refusal       INTEGER,                   -- Refusal: why no deck plays it; NULL for one that plays
    form          INTEGER NOT NULL DEFAULT 0 CHECK (form IN (0, 1)), -- FileForm: as it was made; a deck's page form, made from another file
    container     INTEGER,                   -- from here to region_bytes NULL where the header is refused
    encoding      INTEGER,
    rate_hz       INTEGER,
    channels      INTEGER,
    depth_bits    INTEGER,
    bitrate_kbps  INTEGER,
    frames        INTEGER,
    audio_key     INTEGER,                   -- NULL also for a file with no byte of audio
    region_offset INTEGER,
    region_bytes  INTEGER,
    facts         INTEGER,                   -- what its tags said, as one number (below); NULL for a file whose
                                             -- tags never held together, one of no track, and a known copy
    facts_rev     INTEGER,                   -- the `rev` at which `facts` last became another number
    content_hash  BLOB,
    rev           INTEGER NOT NULL,
    UNIQUE (root, path),
    CHECK (refusal IS NOT NULL OR audio_key IS NOT NULL),
    CHECK (audio_key IS NULL OR (frames IS NOT NULL AND region_bytes > 0))
);
CREATE INDEX file_audio_key ON file (audio_key, id);

CREATE TABLE track_file (
    track     INTEGER NOT NULL REFERENCES track (id) ON DELETE CASCADE,
    stem      INTEGER NOT NULL CHECK (stem BETWEEN 0 AND 7),
    audio_key INTEGER NOT NULL,              -- its audio, whether or not a file has it now
    analysis  INTEGER NOT NULL DEFAULT 0,    -- from `file`: it is found by the key
    name      TEXT,
    deleted   INTEGER NOT NULL DEFAULT 0 CHECK (deleted IN (0, 1)),
    rev       INTEGER NOT NULL,
    PRIMARY KEY (track, stem)
) WITHOUT ROWID;
CREATE INDEX track_file_audio_key ON track_file (audio_key, stem);
CREATE INDEX track_file_rev       ON track_file (rev);

-- What a file in the page form was made from: its own audio key, and its source's.
CREATE TABLE converted (
    audio_key      INTEGER NOT NULL,
    source_key     INTEGER NOT NULL,
    source_version INTEGER NOT NULL,         -- the source's when it was made, as the mark has it
    PRIMARY KEY (audio_key, source_key)
) WITHOUT ROWID;

-- four columns more in `track`
    edited     INTEGER NOT NULL DEFAULT 0,   -- one bit a TrackField: a person set it, so no file changes it
    file_plays INTEGER NOT NULL DEFAULT 0,   -- plays its files' tags told of, beyond the rows of `play`
    artwork    INTEGER,                      -- from `file`: the picture is taken with the texts
    facts      INTEGER,                      -- the `facts` of the file it took its texts and points from.
                                             -- This library's own: never sent by sync

-- one column more in `point`, and the same in `grid` (S3)
    origin     INTEGER NOT NULL CHECK (origin IN (0, 1)), -- Origin: a file's tags; a person. No default, so no writer leaves it out
```

| | Why |
|---|---|
| `file.missing` goes | a file that is not there has no row |
| `file.reader` | in place of the scanner's version in `meta`: a constant of `import`'s, raised when it reads a file otherwise. A row of another version is read again |
| `file.artwork` to `track`, `file.analysis` to `track_file` | a file that moves is a new row, and neither is the path's. Analysis goes with the audio; the picture is a tag's, as the title is |
| `file.facts`, `track.facts` | which file a track's texts and points are of, whatever becomes of its name, its disk or its time. XxHash64, seed 0, of what the file gives the track: each text by `TrackField`'s number with its length, the rating, the tempo, each point, the grid, and the picture's kind, length and first 64 KiB. Not the count, which this library writes into files. The rule is fixed with vectors as the [audio key](audio-key.md)'s is |
| `file.content_hash` | null in a new row, and when a file is read again at another version, until something works it out |
| `track_file.file` goes | it named a row that a move takes away. `model.library.Stem` holds the key already |
| `root.volume` | the volume's id; null for a drive's own root, as now; `''` for a volume that has none, so that `UNIQUE (volume, path)` still holds |
| `TrackField`, stored numbers | title 0, artist 1, album 2, genre 3, label 4, remixer 5, comment 6, year 7, tempo 8, key 9, gain 10, colour 11, rating 12, content 13, variation 14 (all its columns), artwork 15. `producer`, which [store.md](store.md) lists and the schema has no column for, would be 16. **A stored form: the owner's approval is needed with the schema's** |
| `FileForm`, `Origin`, and `Refusal`, whose numbers are only sent today | stored numbers too, and the same approval |
| In the code | `model.library.File` has null where the table may, no `missing` and no `analysis`; `fileRow` takes a `Read` and refuses nothing; the test that ties types to tables covers `Stem` too |

A file with no byte of audio whose header names no fault, a FLAC of a header alone, gets `incomplete`:
`form_file.refusalOf` gives none for it today.

#### What a scan does with a file

One transaction a file, or a few files, under the [cap](tables.md#changes-and-their-writers), with
all it changes of the track in it. A row that would not change is not written, so its `rev` stays and
sync has nothing to send.

| | Step |
|---|---|
| 1 | A path known at its version and with this `reader` is met, and nothing else is done |
| 2 | Else it is read. A read that fails has [failed](#when-a-file-is-gone), and so has one of a file whose size or time is another after it than before: what is known of the path stays. One whose header is refused, or with no byte of audio, gets a row with its word and is no track's: steps 3 to 6 are not for it. One with a key and a `refusal` is a track's, which does not play from it |
| 3 | Its key: its own, or for a file in the page form [its source's](#a-file-in-the-page-form) |
| 4 | The track with that key at stem 0 and that count of frames, a deleted one among them. None: a new track, with a new uid and the time now |
| 5 | The file's row. The same audio at the same path keeps its `id`; other audio there is a new row, last in order. Of a track that was there, every file whose row would be new, or would say other `facts`, is left as it was and waits for step 7, and the track's rows that are gone wait with it: a scan stopped before then has kept nothing of any of them, and the next sees the whole change again |
| 6 | Its facts, that is the texts, the rating, the picture, the points and the grid, but for [what is a person's](#what-is-a-persons): taken here when the track is new. Its count of plays, always |
| 7 | What a scan found of a track that was there is [settled](#whose-facts-a-track-has) when a root's walk has ended, and at the scan's end |

Tags that do not hold together (`Facts.unread`) give a new track what they hold before the fault, and change nothing of one
that is there: the file's row keeps the `facts` it had. Writing `track.facts` alone takes no new `rev`,
so a file touched and not changed is no edit to sync.

Whoever writes a tag into a file first compares its size and time with its row. As the row has them:
the row is written anew with the tag. Otherwise somebody else changed the file since, and the row is
left, so that the next scan reads it.

#### Whose facts a track has

The rows of what is [gone](#when-a-file-is-gone) go when the scan ends, stopped or not, but for a
track with files that wait (step 5), and not before: until then a file met under a new name stands beside its old row. In turn:

| | A track that was there | Settled |
|---|---|---|
| 1 | A file at its own path held the track's `facts` and says others now: a retag, and taken. Not when another file of the track, at a new path or at one whose row said something else, now says the track's: that one was moved, and another was put in its place. Of two such retags, the lowest `id`'s | when the walk of its root has ended, whether or not a folder failed |
| 2 | One of its files says the track's `facts`: nothing changes | |
| 3 | None does: those of the file whose `facts` changed last are taken (`facts_rev`, then the lowest `id`), read again for it. A file touched, or with a count written into it, has not changed them. Files with no `facts` are not asked | at the end of a [whole scan](#when-a-track-is-forgotten) |

A file read again only because `reader` was raised, at the size and time its row has, is no retag.
Where its row held the track's `facts`, `track.facts` follows to the new number. The local library
takes what the new reader reads as well; a drive's does not, as its row may be newer than its file. A
number changed by the reader alone does not move `facts_rev`.

Known and left: a file moved into a folder that fails, or to a root walked later, while a copy is given
its old name, gives the track that copy's facts, though what is a person's stays. A raised reader at
home takes a file's value again over one that sync brought. Tracks a drive found in folders of its
own take what a new reader reads only once their file changes.

| What happened | Follows |
|---|---|
| Moved, renamed, two names swapped, or taken to another root | only `file` rows change. The key's track has its points, plays and lists. The file says what it said, so the track's facts are of it still, with copies or none, and with another time on another disk |
| Retagged | the same key, so the same track, and its facts by step 7, an old copy beside it or none. Moved as well between two scans: at the end of a whole one |
| Other audio under the old name | the file is that audio's track's. The old track has one file fewer |
| A track's state | worked out from its files, never stored or sent by sync: it plays; or it does not, by its files' `refusal`; or the roots of all that could play are away; or it is missing, with no file at all. A file with its key brings a missing one back, at any path |
| A key that is a deleted track's | the file is that track's and makes no new one. A person brings it back. So its row stays while a file has its key, longer than [sync.md](sync.md) keeps a deletion now |

#### Two files of one track

Shown once. A copy found later changes nothing that is shown.

| | From |
|---|---|
| Facts | the file they were taken from, present or not, so an unplugged disk changes none. A copy's own cue points are not shown while that one is there |
| When that one goes | the track keeps what it had until a whole scan has ended. Before that nobody knows that it did not just move. One file that cannot be read, or a disk that is away, holds this up, so the desktop names what kept a scan from being whole |
| What it plays from | the first whose root is present and which has no `refusal`: one with its `facts`, then by `id`, the order they were found in |
| Count of plays | the highest any of them told, as a count only rises ([C16](../library-plan.md#decisions)) |

#### What is a person's

| | Recorded | A file read again |
|---|---|---|
| A track's field | its bit in `track.edited`, set when a person sets the field, to nothing as well | sets only the fields whose bit is clear |
| A point, a grid | `origin`. A file's point that a person moves, names or clears is theirs from then on; cleared, it is their row with `deleted` set, kept as long as its track | replaces the file's own and leaves theirs. A file's point the file no longer has is deleted; one in a slot of theirs is not taken |
| Plays | rows of `play`. What files told of is `file_plays`, and `play_count` is the two together | when its tag says `n`, more than `play_count`: `file_plays` rises by the difference. Fewer, or as many: nothing. So a count this library wrote into the file is not counted again |

What this asks of sync is in [sync.md's gaps](sync.md#gaps): without it a file's fact read by one
library could overwrite a person's in another.

#### When a file is gone

Only when its folder was read to its end and it was not in it, or when a folder above was, and the
one below it was not in that. So a folder finished before a scan was stopped counts, and the rest of
that scan does not. A root that is away, or a folder that could not be read, makes nothing gone.

| A root | Is present when |
|---|---|
| On a volume with an id | the volume at its path has the id its row holds, so an empty mount point is a root that is away. Asked again after each folder's listing, before a row of it goes: a disk pulled in the middle of a scan leaves an empty folder that reads well |
| A drive's own | its library is open, asked again in the same way |
| On a volume with none, as some network shares are | this scan has met a file at a path and version its rows held before the scan, which an empty mount point does not have. Until it has, nothing there is gone, so what is gone is settled when its walk ends. Where every file was changed at once nothing is, until the next scan. One whose rows are none has nothing to be gone, and is present when it opens |

A folder on another volume than its root's is not walked into, and that is said: a person who wants
it adds it as a root, with an id of its own to be away by. A root the person removes loses its files'
rows at once.

#### When a track is forgotten

A **whole scan** found every root of the library present and read each to its end, with no folder and
no file failing. At its end a track goes, with its `track_file` rows, points and grid, when it is not
deleted, has no file, and holds **nothing of a person's**: no bit in `edited`; no point or grid of
`origin` 1, one cleared among them; no row of `play`; no place in a playlist, one taken out but still
kept for sync among them. A filter view's rows are not a person's, and go first. Any other track with
no file is kept, as missing.

| | |
|---|---|
| Why a whole scan | a file moved to a root not yet read, or to a place where its read failed, would come back as a new track. So a library with a disk that is seldom plugged in forgets only in a scan made with it there, and its dead entries wait until then |
| Why at all | a file scanned while it is copied has another key each time, and would leave a track each time |
| A prepared drive | not before its [log](../library-development.md#the-drives-log) was read to its end and folded in: a play in it keeps its track |
| Sync | is not told: the rows are removed, not marked `deleted`. A track a drive still has comes back only if something of it changes there |
| A folder the person removes | they are told first how many tracks have no other file and that those with nothing of theirs will be forgotten; going on is their leave. Refused, the folder stays |
| What is lost | its uid and when it was added. A file moved during the scan, from a folder not yet read to one already read, can lose these too, as it is met in neither; and one moved to a share with no id that had no file before and is away |

#### A file in the page form

Known by its [mark](audio-form.md). Its own key names the copy, so what it was made from is kept in
`converted`, by whoever made it: after the file is whole it is read (`read`), and its `converted` row
is committed before or with its `file` row. Two sources with the same samples, a WAV and a FLAC of it,
make copies of one key, so a copy's key may have two rows.

| | |
|---|---|
| Its row | `form` 1. `audio_key` is its source's by `converted`, else its own; `rate_hz` and `frames` its source's, by the mark; the rest as the file lies |
| A file as it is, put on a drive | the desktop writes `facts` of the file as it lies there in both rows, so the first scan takes nothing again, and a title changed at home since is not undone by the older file |
| Of two sources | the one whose version the mark names (`source_version`). Where both have it, or neither, the file has no row until the drive was read to its end and the rows of what is gone have gone: then the first by `source_key` whose track has no file here, else the first. The two have the same samples |
| Its facts | with a `converted` row, a track that is there takes none of it, count and `quality` among them: a copy's texts may be cut, and it carries no rating and no count ([audio-form.md](audio-form.md)). The track's row came with it from the desktop |
| A scan of the drive | at the known version, step 1: nothing. Moved or renamed on the drive, it is read, its own key is in `converted`, and it is its source's track again |
| With no `converted` row, found in some folder | it is its own source, as [audio-form.md](audio-form.md#what-this-changes-elsewhere) has it, of `quality` 0. On a computer that has the source too, those are two tracks |
| When its `file` row goes | its `converted` row stays, two keys and a version, so a copy put back is known. A copy made again by a later converter may have another key, and its row beside it |

#### Stem sets

None in the first library: every track is stem 0 alone, nothing makes a set, and no scan joins files
into one. `track_file` can hold one. How a set is made and undone, what becomes of the track of a file
that joins one, and one key for stems that are silent throughout are written before anything makes a
set, after O3 ([open.md](../open.md)). Files silent throughout and of one length are one track.

#### Beside a store of columns

With 28 (a), [the store](store.md) holds the tracks. `file` and `converted` stay SQLite's: they are
what a scan knows, are written as it goes, and hold files that are no track's.

| | |
|---|---|
| The store's row | the track's fields, `edited` and `facts`, its key, and a copy of the root, path, `form`, `refusal` and audio's place of the file it plays from |
| Who reads which | a deck, the store alone. The desktop finds a path in `file`, by the key; the copy is for a deck |
| `track_file` | not a table while every track is stem 0 alone: the key and `analysis` are the store's columns |
| `point`, `grid` | SQLite's, with `origin`; `track` there is the track's uid |
| A track changed since the store was written | a row of `track_pending`, whole, as it now stands. Written in the transaction that writes the `file` row or the point that goes with it, by a scan and by a person's edit alike. So a crash before the store is written loses no track and no retag, though step 1 passes the file over from then on |
| Counts | `track_count`, SQLite's alone, written with the plays. The store has a copy to sort by. Step 6 compares a file's count with this one, never with the store's; a count that rises makes no pending row |
| A key's track (step 4) | `track_pending` by its index; else the store's keys and frames, held in memory for a scan, 0.7 MB for 43,669 tracks |
| Every rule above | reads a track as it stands: its pending row, else the store's. A pending row that says the track is gone hides the store's |
| The store written | takes in the pending rows up to the number it began with, and the commit that names it removes those not changed since. A point may name a track that is only pending |
| A track forgotten | its points, its grid, its count and a pending row that says it is gone, in one transaction |
| A first scan | is all pending rows, so a store is written every some thousand of them; how many is measured |
| A file moved by hand on a prepared drive | a deck finds nothing at the store's path and refuses that track by name, until the desktop has read the drive |

```sql
CREATE TABLE track_pending (
    number           INTEGER PRIMARY KEY AUTOINCREMENT, -- the change's: a track changed again takes a new one,
                                             -- and none is given twice, as a store being written goes by it
    uid              INTEGER NOT NULL UNIQUE,
    gone             INTEGER NOT NULL DEFAULT 0 CHECK (gone IN (0, 1)), -- forgotten: not in the next store
    audio_key        INTEGER NOT NULL,       -- `track_file`'s, of stem 0
    analysis         INTEGER NOT NULL DEFAULT 0,
    -- the rest as `track` has them; no sort keys, as the store keeps orders
    kind             INTEGER NOT NULL DEFAULT 0,
    title            TEXT    NOT NULL DEFAULT '',
    artist           TEXT    NOT NULL DEFAULT '',
    album            TEXT    NOT NULL DEFAULT '',
    genre            TEXT    NOT NULL DEFAULT '',
    label            TEXT    NOT NULL DEFAULT '',
    remixer          TEXT    NOT NULL DEFAULT '',
    comment          TEXT    NOT NULL DEFAULT '',
    year             INTEGER,
    tempo_micro_bpm  INTEGER,
    key              INTEGER,
    gain_mdb         INTEGER,
    frames           INTEGER NOT NULL,
    rate_hz          INTEGER NOT NULL,
    colour           INTEGER,
    rating           INTEGER NOT NULL DEFAULT 0 CHECK (rating BETWEEN 0 AND 5),
    added_ms         INTEGER,
    content          INTEGER NOT NULL DEFAULT 0,
    quality          INTEGER NOT NULL DEFAULT 0,
    variation_group  INTEGER,
    variation_kind   INTEGER NOT NULL DEFAULT 0,
    variation_label  TEXT,
    variation_rank   INTEGER NOT NULL DEFAULT 0,
    variation_pinned INTEGER NOT NULL DEFAULT 0 CHECK (variation_pinned IN (0, 1)),
    edited           INTEGER NOT NULL DEFAULT 0,
    artwork          INTEGER,
    facts            INTEGER,
    deleted          INTEGER NOT NULL DEFAULT 0 CHECK (deleted IN (0, 1)),
    rev              INTEGER NOT NULL
);
CREATE INDEX track_pending_audio_key ON track_pending (audio_key);

CREATE TABLE track_count (
    track           INTEGER PRIMARY KEY,     -- its uid
    file_plays      INTEGER NOT NULL DEFAULT 0,
    play_count      INTEGER NOT NULL DEFAULT 0,
    last_played_rev INTEGER,
    last_played_ms  INTEGER,
    rotation        INTEGER NOT NULL DEFAULT 0 CHECK (rotation BETWEEN 0 AND 3)
);
```

#### What another answer changes

| Question | Answered otherwise |
|---|---|
| 54, what makes an MP3 the same track: (b), the whole file | an MP3's region is the whole file. A retag then is "other audio under the old name": a new track, and the old one missing or forgotten. Whoever writes a tag into an MP3 moves its track's key in the same transaction as its row. No table changes |
| 55, a track gone with nothing of a person's: (b), kept | [forgetting](#when-a-track-is-forgotten) goes, and the desktop needs a way to remove missing tracks by hand. `edited` and `origin` stay: a retag needs them |
| 28, the track list: (b), packed in our container | the store's place alone. (c), all in the database: the tables as above, and nothing [beside them](#beside-a-store-of-columns) |
| 29, what the first library holds: (b), all of it | a tag or a note on a track is a person's too, and keeps it |
| 34, AAC: (b), before prepared drives | a key over an `.m4a`'s packets, which lie in several places: `region_offset` and `region_bytes` do not hold them. To be defined before such a row is stored |
| 32 and 34a, what a deck writes: (b), into the library, or its own count | nothing in the tables. A play or a cue a deck wrote is a row, a person's, and there is no log to fold before a track is forgotten |
| 53, 50 | nothing |
| Two copies shown as two rows (not yet a numbered question) | the most: a track is then a file, `track_file` names a file again, and a move has to be told from a copy by pairing a file gone with one come. This section would be written again |

## What waits

Built now is only what holds under every answer, but for `File` and `fileRow`, which change if the
proposal above is taken. What each answer changes of a store is [above](#what-another-answer-changes).

| Question | Changes here |
|---|---|
| 28 and 29, how the track list is stored and what the first library holds | nothing built |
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

With a store, over a made-up tree in memory and a database in memory. Each is a test's name:

| | |
|---|---|
| Which track | "a file moved, renamed, swapped with another or taken to another root is the same track", for each kind of file; "other audio under a known name is another track, and the first keeps its points"; "a file of a deleted track makes no new one" |
| Two files | "a copy found later changes nothing shown"; "the file a track's facts are of, renamed, is still that one", with the copy met before it and after, both in the folder renamed, their names swapped, and a copy, known or not, given its name, each also with the scan stopped at every step; "a file retagged is taken with a copy beside it, and one touched is not"; "a reader raised, every number another, moves no track to another file", with copies in either order and on a drive; "when it goes the next is read at the end of a whole scan, and until then nothing changes"; "a track plays from the first file that is present and not refused" |
| A person's | "a retag changes each field but those a person set", over every `TrackField`; "a file's points are replaced and a person's stay, a cleared one too"; "a count told by a file is taken once, and one this library wrote there is not counted again"; "tags that do not hold together change nothing of a track that is there, with a copy beside it too"; "a tag written into a file changed since its scan leaves the change to be read" |
| Gone | "a file is gone only when its folder was read to its end", with the scan stopped after every read in turn; "a root away, an empty mount point and a folder that fails make nothing gone"; "a volume pulled after any listing makes nothing gone"; "a volume with no id makes nothing gone until a file known before the scan is met"; "a folder on another volume is not walked into" |
| Forgotten | "a track with no file is forgotten only after a whole scan", with each root in turn away, failing or unread, and with one file's read failing or the file changed while it is read; "a drive's log not folded in forgets nothing"; "each thing of a person's keeps a track", one test a kind; "a track forgotten sends nothing to sync" |
| The page form | "a converted file moved on its drive, or read by a newer reader, is its source's track and changes nothing of it"; "of two sources with the same samples, each copy moved is its own source's"; "one with no row for its source is its own" |
| Rows | "a refused file has a row with its word and is not opened again"; "a row of an older reader is read again"; "a scan that finds nothing changed writes nothing": the library's `rev` as it was |
| `facts` | vectors made apart from the Zig code; "a file's facts are the same moved, touched or with a count written into it, and others for each field changed" |
| The tables | the searches for a key's track, a track's files and a root's paths scan nothing; the one for tracks to forget reads each track once; each `CHECK` refuses; the types tied to the tables |
| A crash | "stopped after any write, the next scan ends as one never stopped", with the tables as they are; and with a store of columns beside them, stopped before, while and after one is written, and with the newest pending row changed while it is |
| All of it together | "whatever is done to a tree, every track is where a plain model says": changed at random and scanned, with scans stopped, roots away and folders failing, the seed printed |

## Order of work

1. `read` and `trackRow`: done. The desktop's scan and table can be built on them.
2. `fileRow`, an MP3's channels and the schema's test: done. Nothing calls `fileRow` before the store does.
3. With the store, phase 4: an MP3's region with vectors and the FLAC of a header alone; the schema's change with its types and tests; then one step of a scan as above, and what is gone and forgotten.

## Not in this piece

A picture is found by `audio.picture` when it is shown. Sort names (`TSOT` and the like) are not read,
so a list sorts by the text shown ([sort-key.md](sort-key.md#what-the-key-is-made-from) wants them).
Tags at an MP3's end are not read ([tags.md](tags.md#gaps)).
