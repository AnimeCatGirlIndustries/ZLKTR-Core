# The library database: its tables

**Proposed, and not built.** It waits for the owner's answers to
[the library's questions](library.md#questions-for-the-owner), 9 above all. Two newer proposals
change parts of it: [import.md](import.md#with-a-store), what a scan keeps, and
[store.md](store.md), the tracks as a file of columns.

The definition is [schema.sql](schema.sql), version 1. This says what the tables mean and why they
have this shape. The module that is to create, open and query the file, and what the deck holds it
to, is [schema.md](schema.md).

Reviewed once by the disk subsystem (2026-11-21): no wall clock on the deck,
filters materialised for it, the audio key pinned, two colours a point, and which writes the
deck makes while a set plays.

## One file a library

| Term | Is |
|---|---|
| Library | one set of audio files and the one database that describes them: a **drive** (a stick or disk, carried between computers and decks) or the **local** library of one computer |
| A drive's database | `.zlktr/library.db` on the drive, beside what else is ours there ([drive.md](drive.md)). One root: the drive. It is the library's one database: what can be made again from the audio lies in a container of our own under `.zlktr`, which the `asset` table points into (O10) |
| The local database | in the application's data directory (macOS: `~/Library/Application Support/zlktr/library.db`). Several roots: the folders the DJ added, on any volume |
| Same schema | both are this schema at the same `user_version`. The desktop opens a drive's file with the deck's rules, not its own |

A library is written by whoever holds its drive. A drive is in a computer or in a deck,
never both, so a drive's database has one writer at a time by construction and never merges
with itself. Changes cross between libraries [by their `rev`](library.md#7-two-libraries-kept-alike).

A library on another device is read through that device's tree ([tree.md](tree.md)): for
browsing, its whole `library.db` is read as a file and opened read-only
([wire.md](wire.md#records)); what is written to it crosses as records.

`LibraryKind.remote` retains its reserved number. A `file` row is a description and never a promise of
bytes, on every kind ([below](#a-library-with-no-audio)).

### A library with no audio

The server holds a library of kind `remote`: its rows and its files' checksums, and no
file. So nothing in the model may assume that a library's audio can be read where its
rows are:

| Rule | |
|---|---|
| A `File` row is a description, not a promise of bytes | `audio_key` and the content hash identify it; whether its bytes are reachable is the holder's state, not the row's |
| A track is named by library and track `uid`, never by a path | already the rule for a drive in another device |
| What needs audio (a load, a preview, analysis, a transfer's source) is refused by a library that has none | by name |
| What needs no audio works alike on every kind | lists, tags, sessions, plays, notes, sync of rows, matching by `audio_key` |

## Opening and writing

How each kind is opened (journal, synchronous, growth) is [schema.md](schema.md#threads-and-files).
Why: exFAT has no journal and a drive can be pulled at any moment, and WAL needs shared
memory and two more files; the local library is on a journalled disk.

| | A drive | The local library |
|---|---|---|
| Who writes | on the deck, [the library's thread](schema.md#the-thread-that-calls-it) only, in small batches every few seconds and at eject. On the desktop, one writer connection | one writer connection |
| Never while a set plays | a schema change, `VACUUM`, an index build | |

The deck never migrates: a `user_version` it does not know, newer or older, is refused as
`unknown_schema` and the stick plays from its files with no library. Migrating a drive is the
desktop's; it refuses a newer version and migrates an older one.

### What the deck writes while a set plays

These transactions and no others, each small and batched, and only when the deck's rule for
writing a stick allows ([schema.md](schema.md#what-the-decks-stick-costs)):

| Write | Touches |
|---|---|
| A play begun or ended | one `play` row; the `session` row at its first play |
| A point set or cleared | `point` rows of one track |
| A grid edit | the grid's asset: its bytes in the container and its `asset` row (O10; the container's form is not yet specified) |

A counted play writes its `play` row alone. A track's `play_count`, `last_played_rev` and
`last_played_ms` are worked out from `play` in a lull or by the desktop (agreed by the
desktop and the database module, 2026-11-22). Everything else (tracks added, lists,
tags, filters worked out, rotation, a scan) is written by the desktop, or by the deck only
when nothing plays. A list changed on a deck ([profiles.md](profiles.md)) is the exception proposed: its `list`
and `list_track` rows are written by [that rule](profiles.md#what-is-on-the-drive), while a set plays too.

A transaction made while playing overwrites blocks already allocated: the file is grown
ahead in fixed steps (`SQLITE_FCNTL_CHUNK_SIZE`) with free pages kept inside it.

## The tables

| Table | A row is | Notes |
|---|---|---|
| `meta` | one value | the scanner's version; the sort key's fold version and articles ([schema.md](schema.md#sorting-text-a-sort-key)) |
| `library` | this library (`is_self`), and each library it has synced with | a peer's row holds how far each side has the other's changes. The self row carries the library's public signing key (`sign_alg`, `sign_key`): written by the desktop that prepares the drive, never by the deck, read at mount, replaced or cleared at any time ([device-keys.md](device-keys.md#a-librarys-key)). A key the deck cannot use (too long, an algorithm it does not know) comes back from the open as no usable key, with its reason; a library with no usable key plays and browses, and what needs the key is refused by name |
| `root` | a place this library's files are | `host_ref` is what the host needs to reopen the folder (a security-scoped bookmark on macOS) and never leaves the computer |
| `file` | one audio file | its `path` is bytes, as the file system gave them ([open.md](../open.md), O26). `region_offset` and `region_bytes` are its audio region, what its audio key was made of ([audio-key.md](audio-key.md)), so a load needs no parse of the container to find it; `artwork` names the jog's artwork by its asset's `content_hash` ([drive.md](drive.md#a-tracks-artwork-for-a-decks-jog)) |
| `track` | what a deck loads and a row shows | `kind`: stem set or deck program (provisional, O3) |
| `track_file` | stem *n* of a track | a plain file is stem 0 alone; a stem set has up to 8 (provisional, O3) |
| `point` | the cue, a hot cue, a loop | at most 17: the cue, 8 hot cues and 8 loops. Two colours: `swatch`, an index into the palette (0 to 15, the role `swatch_<n>`), and `colour`, what the source gave, which a palette change re-maps from. Across libraries a point is (its track's `uid`, `kind`, `slot`): a cleared slot is that key's tombstone |
| `row_waveform` | the browser's waveform of a row, 256 columns | a column is [model.md](model.md#waveforms)'s |
| `list`, `list_track` | the side bar's tree; a playlist's tracks | `kind` is folder, playlist or filter. A filter view is a `list` with an expression, and its matches as last worked out in `list_track` |
| `tag`, `track_tag` | a DJ's own label on tracks | the desktop's proposal, not approved policy (O8). Two names equal under the fold's tables alone (case, accents, width: step 2 of [sort-key.md](sort-key.md#the-fold-in-order), no article dropped and no number rewritten) are one tag: the writer refuses the second. "The Warmup" and "Warmup", "Set 01" and "Set 1", are two tags. Two libraries' such names are joined, not refused |
| `device` | a controller or computer this library has met | a controller's uid is derived from its factory values ([units.md](units.md#a-controllers-uid)); no address or serial is stored |
| `session` | one sitting at the decks | |
| `play` | a track played in a session, and how | |
| `note` | a note on a track, session, play or list | |
| `rev_writer` | one transaction: its `rev` and the device that committed it | written once a commit by whoever commits; it names each row's writer, and is kept as tombstones are |
| `asset` | where one asset's bytes are | its `kind`, the `audio_key` it belongs to, its `part` (a detail waveform's chunk number, else 0), the file it lies in (relative to `.zlktr`), the offset and the length of its whole entry, header and body, its layout's `version` and its `content_hash`, the XxHash64 of the body its entry's header holds. Never merged by sync: each library writes rows for its own packs. The packs are [proposed](library.md#6-what-is-kept-beside-the-database) |

Not in the database: settings (`deck.conf` at a drive's root), the bytes of an asset (in the
container; the database holds where they are), and
whether a device or a library is connected now, which is state held in memory
([device-state.md](device-state.md#devices-and-libraries)).

## What identifies what

| Thing | Identity | Why |
|---|---|---|
| A file's audio | `audio_key` ([audio-key.md](audio-key.md)) | survives a move, a rename and a retag; names the analysis |
| A track, list, tag, session, play, note, device, library | `uid`, 64 random bits ([units.md](units.md#identities)) | the same row in every library it is copied to |
| A row inside one file | `id` | joins and keyset paging; never sent anywhere |

**A reference is named for what it refers to.** `file.root`, `track_file.track` and
`.file`, `point.track`, `list.parent`, `list_track.list` and `.track`, `track_tag.track`
and `.tag`, `session.device`, `play.session` and `.track` hold the referred row's `id` in
this file. A row in memory, or sent as a record, names the same
row by its `uid`, and a file by its `audio_key`: whoever reads it makes the join. One column
holds a uid itself: `note.target`, since a note may arrive before what it is on.

That a stem set's stems are one length is the writer's rule and not a `CHECK`; the deck
refuses a set that breaks it. A track that two libraries scanned independently has two
`uid`s and one `audio_key`: sync joins them on stem 0's key and the copy adopts the source's
`uid` ([library.md](library.md#7-two-libraries-kept-alike)).

## Stored numbers

What a column that holds a kind holds. A number, once a drive has been written with it, is never
given another meaning.

| Enum | Cases |
|---|---|
| `LibraryKind` | local 0, drive 1, remote 2 (a server's: rows and checksums, no audio) |
| `ItemKind` (provisional) | stem_set 0, deck_program 1 |
| `Container` | wav 0, aiff 1, flac 2, mp3 3, m4a 4 |
| `Encoding` | pcm 0, flac 1, mp3 2, aac 3, alac 4 |
| `Analysis` | none 0, partial 1, complete 2 |
| `PointKind` | cue 0, hot_cue 1, loop 2 |
| `GridState` | none 0, tempo 1, grid 2 |
| `ListKind` | folder 0, playlist 1, filter 2 |
| `NoteTarget` | track 0, session 1, play 2, list 3 |
| `DeviceKind` | as [`model.device`](../../src/model/device.zig) has it, the one enum of these in code |
| `Content` | unknown 0, clean 1, explicit 2 |
| `VariationKind` | original 0, remix 1, edit 2, instrumental 3, acapella 4, stems 5, other 6. The order is the rank's |
| `Rotation` | cold 0, one to three 1 to 3 |
| `OnAirBasis` | none 0, fader_up 1, direct 2 (no mixer between the deck and the outputs: a deck that plays is heard). Stored beside `heard_ms`, so that a fuller basis later does not change what an old play meant |
| `KeyAlgorithm` | ed25519 1. A library with no key stores neither it nor a key |
| `SortColumn` | title 0, artist 1, album 2, genre 3, tempo 4, key 5, rating 6, added 7, play_count 8, last_played 9. A sort is one of these and a direction |

### Numbers

| Number | Value | |
|---|---|---|
| `application_id` | 0x5A4C4B54, "ZLKT" | SQLite's |
| `user_version` | 1 | SQLite's; a device refuses, by name, a version it does not know |
| Page size | 4,096 | measured best on the unit |
| `auto_vacuum` | 0, none | provisional: a drive's free pages stay in its file, so a write while a set plays takes no space and moves no page |
| A drive's `journal_size_limit` | 4 MiB | provisional, a guess |
| `transaction_rows` | 256 | provisional: to measure on the unit |
| `list_position_step` | 1,024 | how far apart positions are on insert |
| `quality` | lossless: 1,000,000 + bits a sample * 1,000 + the rate in kHz; else its bit rate in kbit/s, which for an MP3 is the mean from its first frame to the file's end, at most 320 | any lossless file above any lossy one |
| A library's public key | at most 64 bytes | |

## Changes and their writers

Every table a peer takes changes of has its own `rev` and `deleted`, with an index on `rev`:
`point`, `list_track`, `track_tag` and `track_file` among them, so "what changed since" is one range of an index in each and a cleared point
or a removed stem crosses as a delete. A list has changed since a peer's rev when one of its
`list_track` rows has, so a track added to a list during a set rewrites no `list` row.

| Rule | |
|---|---|
| A transaction writes at most `transaction_rows` rows | in every library a deck may read and by every writer, the local library's included. PROVISIONAL, to measure on the unit: it is the least a device may state for its answers, so an answer that never splits a rev fits every device |
| Each transaction is whole on its own | what a row names (file before track, track before point and track_file, list before list_track) is committed in the same transaction or an earlier one, so a reader stopping between any two sees nothing dangling |
| Its writer is one `rev_writer` row | not a column on every row |

## Tracks, variations, ratings, rotation

| Column | Holds |
|---|---|
| `rating` | 0 unrated, 1 to 5 stars |
| `play_count`, `last_played_rev`, `last_played_ms` | worked out from `play` (above): the count of the track's rows with `counted = 1`, the `rev` of the latest, and its wall time where one is known. They exist so the browser sorts along an index; "last played" sorts by `last_played_rev`, which needs no clock. A sync that brings plays in works them out again |
| `rotation` | flames, 0 to 3, as last worked out by a device with a clock (below) |
| `content` | unknown, clean or explicit |
| `quality` | how good the audio's encoding is (`File.quality`, from stem 0's `file` row at scan; the formula is [below](#numbers)) |
| `title_key`, `artist_key`, `album_key`, `genre_key` | the sort keys of the four sorted text columns, written with the text ([schema.md](schema.md#sorting-text-a-sort-key)) |

### Variations

a variation is another form of one piece: a remix, a set
with stems, a clean or an explicit version, an instrumental, the same recording in a better
or worse encoding. Each is a track of its own, with its own files, points, rating and plays.
The forms of one piece share a `variation_group`; there is no parent.

| Column | Holds |
|---|---|
| `variation_group` | the group's uid; NULL for a track with no variations |
| `variation_kind` | `VariationKind`. Clean and explicit are not kinds: they are `content` |
| `variation_label` | what the DJ calls it: "Club Mix", "Radio Edit" |
| `variation_rank` | its place in its group, 0 first: the member a row stands for when variations are hidden |
| `variation_pinned` | the DJ chose this member to lead |

**The poorly encoded copy never leads.** The desktop writes the rank whenever a group or a
file in it changes: a pinned member; then by kind, in the enum's order; then by `quality`,
best first; then the older `added_ms`. Grouping is the DJ's act, on the desktop, which may
propose groups and never groups by itself. What hiding selects is
[below](#hiding).

### Hiding

What the DJ has switched off in the browser, a set sent with a query.
Nothing is deleted or changed by it. Each is a predicate along the sort's index. It is to be
held as a setting, `browse.hide`, so that it travels with the drive: [the settings
table](settings.md) has no such row yet, and no kind that holds a set.

| Case | Hides | Predicate |
|---|---|---|
| `played` | tracks with a counted play in the running session | on the deck, a set held in memory for the session |
| `variations` | every member of a variation group but the best-ranked one still showing | `variation_rank = 0` |
| `explicit` | tracks marked explicit: "clean only" | `content <> explicit` |
| `variations` and `explicit` | a group whose best member is explicit shows its best clean one | not explicit, and no member of its group that is not explicit has a lower rank: one short range of `track_variation` a row |

### Rotation

**Rotation** is how often a track has been played lately: counted plays in a window ending
now, against three thresholds, both settings (`rotation.window_days`, `rotation.flames`).
"Now" needs a clock, so the desktop works rotation out from `play` and writes it whenever it
writes a drive; the deck shows the column as it finds it.

What makes a play count is one setting (`play.counts_after_s`, proposed 30 s of `heard_ms`,
or of `played_ms` when the basis is `none`). Played shading is a palette role and a setting.

## Sessions and plays

**The deck has no wall clock.** A session has one wall-time anchor, `started_ms`, NULL when
the deck wrote it, and every time inside it is in milliseconds since it began, on the
deck's own clock (`u32`, 49 days; held at its end, never wrapped). The
anchor is filled when a clock is known: by the desktop at connect while the session still
runs, or left NULL for a session that ended before any computer saw it, which keeps its
order (by `rev`), its length and every play's place.

A session begins at the first load after the deck starts or after a session ended, and ends
when the DJ ends it or at eject of its last drive. One left open by a power cut has no
`length_ms`; its end is its last play's.

A play row is written when a track is loaded and completed when it is unloaded:

| Column | Says |
|---|---|
| `loaded_at_ms`, `started_at_ms`, `ended_at_ms` | when, from the session's beginning |
| `played_ms`, `heard_ms`, `heard_basis` | for how long it moved, for how long it was heard, and what "heard" was judged by (`OnAirBasis`; `none` when nothing was, and then `heard_ms` is NULL) |
| `from_frame`, `to_frame` | which part of it |
| `tempo_micro_bpm`, `key_shift` | at what tempo and key |
| `counted` | whether it met the rule |
| `deck` | the deck's index on the device that played it |

**Two drives, one session.** A play is written to the library its track is in; the `session`
row, with the same `uid`, is written to each library that gets a play. Sync unions plays by
`uid` under one session in the desktop's local library, so a drive carries the history of
its own tracks and nothing dangles when the other drive is absent.

## Lists and filter views

A folder holds lists; a playlist holds `list_track` rows in an order the DJ set; a filter
view holds an expression ([below](#the-filter-grammar)) and shows what matches.

`list_track.position` values are spaced `list_position_step` apart on
insert, so a move writes one row; a list is renumbered only when a gap runs out, in one
transaction.

Proposed with [profiles](profiles.md#an-edit), and to settle with question 9:

| | |
|---|---|
| An entry | needs a uid of its own, and an id for its place. A list needs one for its name and one for its place. None is in [schema.sql](schema.sql) |
| `position` | is where the entry stands in this library and no more. The place's id says whether two sides mean the same move |
| A file on another drive | may be named by an entry, and has no row of `track` in this library, which `list_track.track` requires |
| A removed row | stays, marked `deleted`, among the last 65,536 removed from its list ([an edit](profiles.md#an-edit)): what an edit that comes late needs |
| A prepare playlist | is a file of its own on the drive and no row, so a drive with no library has one |

The desktop evaluates a filter live. For a drive it works the matches out when it writes the
drive and stores them as `list_track` rows, with the library's `rev` in
`list.materialised_rev`: the deck shows a filter view as a playlist and evaluates nothing
while decks play, and says so when `materialised_rev` is behind. Text search on the deck is
by prefix along a sort key's index, for which no function is written ([schema.md](schema.md#sorting-text-a-sort-key)).

### The filter grammar

A filter view's text ([above](#lists-and-filter-views)). One grammar, one
parser, in Core; not written.

```
filter  = term { ("and" | "or") term }
term    = ["not"] ( field op value | field value ".." value | "tag" ":" name | "in" ":" list-name | "(" filter ")" )
field   = title | artist | album | genre | label | bpm | key | rating | year | added | plays | last_played | rotation | kind
op      = "=" | "!=" | "<" | "<=" | ">" | ">=" | "~"          # "~" is contains
```

`bpm 122..128 and rating >= 4 and not tag:warmup` parses to a tree of `Filter.Node` (a
tagged union: `compare`, `range`, `tag`, `in_list`, `not`, `all`, `any`), which one
function turns into a `WHERE` clause with its parameters and the index it runs along. A
`bpm` is typed in beats a minute and read into `MicroBpm` with integer arithmetic and no
float, as a tag's tempo is ([tags.md](tags.md)): digits, an optional point and up to six
decimals, so `bpm 122.5..124` parses. The desktop evaluates a filter live; a deck reads its matches
as rows ([above](#lists-and-filter-views)).

## Limits

| Quantity | Value | Source |
|---|---|---|
| The library this is sized for | 43,669 tracks | the deck's measure |
| SQLite's memory on the deck | one fixed buffer, 16 MiB as a first guess | the same |
| A browser query | one screen of rows from a key along one index; never a sort | [schema.md](schema.md#bounded-work); checked on [schema.sql](schema.sql) with `EXPLAIN QUERY PLAN` (below) |
| Row waveforms | 1 KiB a track: 45 MB at that size | |
| Indexes on `track` | twelve | **to measure** |

The plans were checked by a test when the schema was written: a screen along each of the ten sorts,
either way, from a cursor, with tombstones, explicit tracks and all but the first variation
hidden, searches its index and neither scans nor builds a temporary B-tree; and "what changed
since" searches the `rev` index of each table that has one. The sort indexes hold `deleted`,
`content` and `variation_rank` after `(column, id)`, so a hidden row is passed over in
the index without its table page. A screen from a cursor is two ranges, each one descent: the
rest of the cursor's value (`column = ? AND id > ?`), then the values after it (`column > ?`).
A single row-value range `(column, id) > (?, ?)` also plans as a search, but SQLite seeks it
by the column alone and passes over every row of the cursor's value first, which for a
rating is thousands of index entries.

## To settle with question 9

What reading [schema.sql](schema.sql) against a library of 43,669 made-up tracks showed. None is in it yet.

| | Proposed |
|---|---|
| The first version | `meta`, `library` (its own row), `root`, `file`, `track`, `track_file`, `point`, `grid`, `list`, `list_track`, `device`, `session`, `play`, `rev_writer`, `asset`. Tags, notes, filter views and the peers' rows are added later. `track`'s variation columns stay, as the sort indexes cover `variation_rank` |
| The version | in two parts: a reader opens its own major at any minor, and a minor only adds. With one number, every change would make a prepared drive one with no library on each deck not yet updated |
| `row_waveform` | goes: 57 MiB. A row's 256 columns are made from the overview's 1,024 |
| `asset` | one row for a track's detail, not one a chunk, and its pack by number: 135,374 rows and 10 MiB, for 1,620,120 and 149. The database is then 50.4 MiB, not 246.3 |
| A person's grid | a `grid` table, synced by `rev` as a point is, over the analysed one. A deck's grid edit writes its row |
| `file.content_hash` | INTEGER, as `asset`'s is |
| `play_count`, `last_played_*`, `rotation` | written with no new `rev` and never sent: worked out, they would make every track played look changed |
| Peers | a table of their own: in `library`, `rev` means two things |
| `file.path` | a BLOB, if [O26](../open.md)'s test shows names that are not UTF-8. Held to `constants.files.path_bytes` by its writer, and refused past it |
| `track.key`, `track.kind` | none, and one case, until O7 and O3 are answered |
| The twelve indexes | 9 MiB at least, and a write's cost with them on the unit is not measured. Each kept or cut by that |
| A deck's scan that makes a library | left out of the first version, which needs the owner's word, as [the answer](library.md#the-owners-answers) was yes. A desktop makes them |

## Gaps

| Gap |
|---|
| Not measured on the unit: the time to open it, a batched write's cost with twelve indexes on `track`, and hidden rows skipped along a sort's index |
| Search by text beyond a prefix: FTS5 is the desktop's, in a file of its own ([schema.md](schema.md#what-a-drives-file-may-hold)); the deck searches by prefix |
| The filter grammar's bounds: the longest expression, the deepest tree, and whether `~` can run along an index, which it cannot on a deck |
| `AssetKind`'s cases and numbers, which the `asset` table's `kind` holds, come with the packs' code. An entry whose bytes do not pass its own check is absent |
| `file` and `tag` have a `rev` and no index on it, so "what changed since" in them is a scan; `library`'s `rev` means something else |
| A row whose sorted column is NULL (no tempo, key, added time or play) is in no range of `column > ?`: the browser's statements must read those rows in a range of their own (`column IS NULL AND id > ?`), first or last |
| What a scan needs of `file`, `track`, `track_file`, `point` and `root` is proposed in [import.md](import.md#the-tables), with one new table, and two more beside a store of columns: a file gone has no row, a track keeps its audio's key, and what a person set is told from what a file said. With it a transaction's order is track before file or beside it, `region_offset` and `region_bytes` of a converted file are not what its key was made of, and `quality` is not taken from one. Not in [schema.sql](schema.sql) until it is agreed |
| Artwork: the jog's form is [drive.md](drive.md#a-tracks-artwork-for-a-decks-jog); larger art for the desktop is not placed |
| How the desktop proposes variation groups, and whether a file's tags say clean or explicit |
| The signing key's cap of 64 bytes holds Ed25519 and nothing post-quantum; a larger algorithm is a schema version. A stick cannot show that its key was invalidated, so a deck with no network honours it until a desktop rewrites the stick |
| What a library's key signs, and whether a peer's `library` row keeps the peer's key |
| A key column holds a 64-byte cut of the fold; the writer must fill it, and a file written by a program that does not leaves rows that sort first |
