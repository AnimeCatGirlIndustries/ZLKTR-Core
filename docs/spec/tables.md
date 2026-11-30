# The library database: its tables

**Proposed, not agreed** (2026-11-29). Colin has drawn up no specifics of the schema: what is
his is O9 and O10's shape only ([open.md](../open.md)). The tables, columns and indexes here
are sessions' proposals, held until he reads them or a library session he starts takes them
up. Nothing further is built on them meanwhile. The SQLite build, `create`, `openDrive`,
`openLocal` and the identity and version check need no table decision.

Moved from the desktop's `docs/spec/schema.md` at b721e81 ([open.md](../open.md), O14).
**Version 1.** The definition is [schema.sql](schema.sql), the same text as
`src/library/schema.zig`, which `library.create` runs; whether anything reads or writes its
rows yet is [plan.md](../plan.md)'s, step 9. This says what the tables mean and why they have this shape. The
types a row is read into are [model.md](model.md)'s; the module that creates, opens and
queries the file, and what the deck holds it to, is [schema.md](schema.md).

Reviewed once by xzii's Library/Disk position (2026-11-21): no wall clock on the deck,
filters materialised for it, the audio key pinned, two colours a point, and which writes the
deck makes while a set plays.

## One file a library

| Term | Is |
|---|---|
| Library | one set of audio files and the one database that describes them: a **drive** (a stick or disk, carried between computers and decks) or the **local** library of one computer |
| A drive's database | `.zlktr/library.db` on the drive, beside what else is ours there ([drive.md](drive.md); `constants.drive`, O9). One root: the drive. It is the library's one database: what can be made again from the audio lies in a container of our own under `.zlktr`, which the `asset` table points into (O10) |
| The local database | in the application's data directory (macOS: `~/Library/Application Support/zlktr/library.db`). Several roots: the folders the DJ added, on any volume |
| Same schema | both are this schema at the same `user_version`. The desktop opens a drive's file with the deck's rules, not its own |

A library is written by whoever holds its drive. A drive is in a computer or in a deck,
never both, so a drive's database has one writer at a time by construction and never merges
with itself. Changes cross between libraries by [sync](sync.md).

A library on another device is read through that device's tree ([tree.md](tree.md)): for
browsing, its whole `library.db` is read as a file and opened read-only
([wire.md](wire.md#records), O36); what is written to it crosses as records.

The server keeps a library as objects it never opens and holds no row of its own
([server.md](server.md)). `LibraryKind.remote` keeps its number; what it names is restated
when the server's forms are designed. A `file` row is a description and never a promise of
bytes, on every kind ([model.md](model.md#a-library-with-no-audio)).

## Opening and writing

How each kind is opened (journal, synchronous, growth) is [schema.md](schema.md#threads-and-files).
Why: exFAT has no journal and a drive can be pulled at any moment, and WAL needs shared
memory and two more files; the local library is on a journalled disk.

| | A drive | The local library |
|---|---|---|
| Who writes | on the deck, the disk thread only, in small batches every few seconds and at eject. On the desktop, one writer connection | one writer connection |
| Never while a set plays | a schema change, `VACUUM`, an index build | |

The deck never migrates: a `user_version` it does not know, newer or older, is refused as
`unknown_schema` and the stick plays from its files with no library. Migrating a drive is the
desktop's; it refuses a newer version and migrates an older one.

### What the deck writes while a set plays

These transactions and no others, each small and batched, and only when xzii's rule for
writing a stick allows ([schema.md](schema.md#what-the-decks-stick-costs)):

| Write | Touches |
|---|---|
| A play begun or ended | one `play` row; the `session` row at its first play |
| A point set or cleared | `point` rows of one track |
| A grid edit | the grid's asset: its bytes in the container and its `asset` row (O10; the container's form is not yet specified) |

A counted play writes its `play` row alone. A track's `play_count`, `last_played_rev` and
`last_played_ms` are worked out from `play` in a lull or by the desktop (agreed by the
desktop and xzii's database position, 2026-11-22). Everything else (tracks added, lists,
tags, filters worked out, rotation, a scan) is written by the desktop, or by the deck only
when nothing plays.

A transaction made while playing overwrites blocks already allocated: the file is grown
ahead in fixed steps (`SQLITE_FCNTL_CHUNK_SIZE`) with free pages kept inside it.

## The tables

| Table | A row is | Notes |
|---|---|---|
| `meta` | one value | the scanner's version; the sort key's fold version and articles ([sort-key.md](sort-key.md)) |
| `library` | this library (`is_self`), and each library it has synced with | a peer's row holds how far each side has the other's changes. The self row carries the library's public signing key (`sign_alg`, `sign_key`): written by the desktop that prepares the drive, never by the deck, read at mount, replaced or cleared at any time ([server.md](server.md#a-librarys-key)). A key the deck cannot use (too long, an algorithm it does not know) comes back from the open as no usable key, with its reason; a library with no usable key plays and browses, and what needs the key is refused `no_key` |
| `root` | a place this library's files are | `host_ref` is what the host needs to reopen the folder (a security-scoped bookmark on macOS) and never leaves the computer |
| `file` | one audio file | its `path` is bytes, as the file system gave them ([open.md](../open.md), O26). `region_offset` and `region_bytes` are its audio region, what its audio key was made of ([audio-key.md](audio-key.md)), so a load needs no parse of the container to find it; `artwork` names the jog's artwork by its asset's `content_hash` ([drive.md](drive.md#a-tracks-artwork-for-a-decks-jog)) |
| `track` | what a deck loads and a row shows | `kind`: stem set or deck program (provisional, O3) |
| `track_file` | stem *n* of a track | a plain file is stem 0 alone; a stem set has up to `constants.stems.max` |
| `point` | the cue, a hot cue, a loop | at most the 26 `Point.valid` allows. Two colours: `swatch`, an index into the palette, and `colour`, what the source gave, which a palette change re-maps from. Across libraries a point is (its track's `uid`, `kind`, `slot`): a cleared slot is that key's tombstone |
| `row_waveform` | the browser's 256-column waveform | [model.md](model.md#waveforms) |
| `list`, `list_track` | the side bar's tree; a playlist's tracks | `kind` is folder, playlist or filter. A filter view is a `list` with an expression, and its matches as last worked out in `list_track` |
| `tag`, `track_tag` | a DJ's own label on tracks | the desktop's proposal, not Colin's decision (O8). Two names equal under the fold's tables alone (case, accents, width: step 2 of [sort-key.md](sort-key.md#the-fold-in-order), no article dropped and no number rewritten) are one tag: the writer refuses the second. "The Warmup" and "Warmup", "Set 01" and "Set 1", are two tags. Sync joins such names rather than refusing them ([sync.md](sync.md#merge-rules)) |
| `device` | a controller or computer this library has met | a controller's uid is derived from its factory values ([units.md](units.md#a-controllers-uid)); no address or serial is stored |
| `session` | one sitting at the decks | |
| `play` | a track played in a session, and how | |
| `note` | a note on a track, session, play or list | |
| `rev_writer` | one transaction: its `rev` and the device that committed it | written once a commit by whoever commits; a `changes` answer joins it to name each row's writer ([sync-records.md](sync-records.md)), and it is kept as tombstones are |
| `asset` | where one asset's bytes are | its `kind`, the `audio_key` it belongs to, its `part` (a detail waveform's chunk number, else 0), the file it lies in (relative to `.zlktr`), the offset and the length of its whole entry, header and body, its layout's `version` and its `content_hash`, the XxHash64 of the body its entry's header holds. Never merged by sync: each library writes rows for its own packs. The packs are [container.md](container.md)'s |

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
this file. A row read into [model.md](model.md)'s types, or sent as a record, names the same
row by its `uid`, and a file by its `audio_key`: whoever reads it makes the join. One column
holds a uid itself: `note.target`, since a note may arrive before what it is on.

That a stem set's stems are one length is the writer's rule and not a `CHECK`; the deck
refuses a set that breaks it. A track that two libraries scanned independently has two
`uid`s and one `audio_key`: sync joins them on stem 0's key and the copy adopts the source's
`uid` ([sync.md](sync.md#matching)).

## Changes and their writers

Every table a peer takes changes of has its own `rev` and `deleted`, with an index on `rev`:
`point`, `list_track`, `track_tag` and `track_file` among them (the deck's review, D1, accepted
by the desktop), so "what changed since" is one range of an index in each and a cleared point
or a removed stem crosses as a delete. A list has changed since a peer's rev when one of its
`list_track` rows has, so a track added to a list during a set rewrites no `list` row.

| Rule | |
|---|---|
| A transaction writes at most `constants.schema.transaction_rows` rows | in every library a deck may read and by every writer, the local library's included (D21). PROVISIONAL, to measure on the unit: it is the least `changes_rows` a device may state, so an answer that never splits a rev fits every device |
| Each transaction is whole on its own | what a row names (file before track, track before point and track_file, list before list_track) is committed in the same transaction or an earlier one, so a reader stopping between any two sees nothing dangling |
| Its writer is one `rev_writer` row | not a column on every row (D22) |

## Tracks, variations, ratings, rotation

| Column | Holds |
|---|---|
| `rating` | 0 unrated, 1 to 5 stars |
| `play_count`, `last_played_rev`, `last_played_ms` | worked out from `play` (above): the count of the track's rows with `counted = 1`, the `rev` of the latest, and its wall time where one is known. They exist so the browser sorts along an index; "last played" sorts by `last_played_rev`, which needs no clock. A sync that brings plays in works them out again |
| `rotation` | flames, 0 to 3, as last worked out by a device with a clock (below) |
| `content` | unknown, clean or explicit |
| `quality` | how good the audio's encoding is (`File.quality`, from stem 0's `file` row at scan; the formula's numbers in `constants.schema`) |
| `title_key`, `artist_key`, `album_key`, `genre_key` | the sort keys of the four sorted text columns, written with the text ([schema.md](schema.md#sorting-text-a-sort-key)) |

### Variations

Decided by Colin (2026-11-21): a variation is another form of one piece: a remix, a set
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
[model.md](model.md#hiding).

**Rotation** is how often a track has been played lately: counted plays in a window ending
now, against three thresholds, both settings (`rotation.window_days`, `rotation.flames`).
"Now" needs a clock, so the desktop works rotation out from `play` and writes it whenever it
writes a drive; the deck shows the column as it finds it.

What makes a play count is one setting (`play.counts_after_s`, proposed 30 s of `heard_ms`,
or of `played_ms` when the basis is `none`). Played shading is a palette role and a setting.

## Sessions and plays

**The deck has no wall clock.** A session has one wall-time anchor, `started_ms`, NULL when
the deck wrote it, and every time inside it is a `SessionMs` ([units.md](units.md#time)). The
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
view holds an expression ([model.md](model.md#the-filter-grammar)) and shows what matches.

`list_track.position` values are spaced `constants.schema.list_position_step` apart on
insert, so a move writes one row; a list is renumbered only when a gap runs out, in one
transaction.

The desktop evaluates a filter live. For a drive it works the matches out when it writes the
drive and stores them as `list_track` rows, with the library's `rev` in
`list.materialised_rev`: the deck shows a filter view as a playlist and evaluates nothing
while decks play, and says so when `materialised_rev` is behind. Text search on the deck is
by prefix along a sort key's index ([sort-key.md](sort-key.md)).

## Limits

| Quantity | Value | Source |
|---|---|---|
| The library this is sized for | 43,669 tracks | xzii's measure |
| SQLite's memory on the deck | one fixed buffer, 16 MiB as a first guess | the same |
| A browser query | one screen of rows from a key along one index; never a sort | [schema.md](schema.md#bounded-work); checked on [schema.sql](schema.sql) with `EXPLAIN QUERY PLAN` (below) |
| Row waveforms | 1 KiB a track: 45 MB at that size | |
| Indexes on `track` | twelve | **to measure** |

A test of `src/library/schema.zig` holds the plans: a screen along each of the ten sorts,
either way, from a cursor, with tombstones, explicit tracks and all but the first variation
hidden, searches its index and neither scans nor builds a temporary B-tree; and "what changed
since" searches the `rev` index of each table that has one. The sort indexes hold `deleted`,
`content` and `variation_rank` after `(column, id)` (D3), so a hidden row is passed over in
the index without its table page. A screen from a cursor is two ranges, each one descent: the
rest of the cursor's value (`column = ? AND id > ?`), then the values after it (`column > ?`).
A single row-value range `(column, id) > (?, ?)` also plans as a search, but SQLite seeks it
by the column alone and passes over every row of the cursor's value first, which for a
rating is thousands of index entries.

## Gaps

| Gap |
|---|
| Not measured: the database's size at 43,669 tracks, the time to open it on the unit, a batched write's cost with twelve indexes on `track`, and hidden rows skipped along a sort's index |
| Search by text beyond a prefix: FTS5 is the desktop's, in a file of its own ([schema.md](schema.md#what-a-drives-file-may-hold)); the deck searches by prefix |
| `AssetKind`'s cases and numbers, which the `asset` table's `kind` holds, come with the container's code ([container.md](container.md), proposed, Q1 to Q7 with Colin). How a library knows an asset's bytes are gone is the container's check (`Entry.check`) |
| `file` and `tag` have a `rev` and no index on it, so "what changed since" in them is a scan; `library`'s `rev` means something else |
| A row whose sorted column is NULL (no tempo, key, added time or play) is in no range of `column > ?`: the browser's statements must read those rows in a range of their own (`column IS NULL AND id > ?`), first or last |
| `model.library.File` has no field yet for the audio region or the artwork |
| Artwork: the jog's form is [drive.md](drive.md#a-tracks-artwork-for-a-decks-jog); larger art for the desktop is not placed |
| How the desktop proposes variation groups, and whether a file's tags say clean or explicit |
| The signing key's cap of 64 bytes holds Ed25519 and nothing post-quantum; a larger algorithm is a schema version. A stick cannot show that its key was invalidated, so a deck with no network honours it until a desktop rewrites the stick |
| What a library's key signs, and whether a peer's `library` row keeps the peer's key |
| A key column holds a 64-byte cut of the fold; the writer must fill it, and a file written by a program that does not leaves rows that sort first |
