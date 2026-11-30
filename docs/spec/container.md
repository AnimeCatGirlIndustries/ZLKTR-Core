# The container: what can be made again, in packs under `.zlktr/`

**Proposed, not agreed**: Colin has not read it (2026-11-29), and nothing is built on it until he has or a library session of his takes it up ([design.md](../design.md#how-a-piece-arrives), step 1: documents only; plan
step 24). Colin's decision of 2026-11-29 ([open.md](../open.md), O9, O10): one database file
a library; assets a table pointing to a file; a container format of our own for the
analysis, the beat grid and the like; all of it under `.zlktr`. This plan proposes the layout,
the container's bytes, how an asset is replaced, who writes it and how it is checked. The
assets table itself is [tables.md](tables.md)'s (kind, audio key, path relative to
`.zlktr/`, offset and length inside the file, version, content hash); this spec relies on
those columns and adds none. It takes the place of plan step 12, held on this decision.

The deck's costs it is weighed against ([review-shared-specs.md](../review-shared-specs.md)):
about 4 ms a page written on the unit's stick (D7, D23); a directory read about 65 ms
(D29, measured); the deck never walks a drive unasked; a file is written whole and survives
a pull (D28); nothing allocates on a stick while its lanes play (D9).

## The layout under `.zlktr/`

| Path | Is | Written by |
|---|---|---|
| `library.db`, `library.db-journal` | the database and its kept journal ([drive.md](drive.md#what-a-drive-holds)); the assets table is in it | its one writer at a time |
| `pack-<nnnn>.zpk` | a **pack**: a container file holding entries of any kind, for any track; `<nnnn>` four decimal digits from `0000`. A few a library, each at most `pack_max_bytes` | the desktop creates, grows and compacts; a deck may grow an existing pack under its rule and appends into space already grown, and never makes a pack |
| `incoming/` | as [drive.md](drive.md#what-a-drive-holds) states; unchanged | |

Flat: no `analysis/` and no subdirectory of packs. A mount reads `.zlktr/` once (it already
does, for `incoming/` and the `.part`/`.new` repair) and opens each file by name from that
one listing.

| Choice | Weighed | So |
|---|---|---|
| One file an audio key | 43,669 files for the library sized for. exFAT finds a name by scanning its directory, so each open scans a directory of hundreds of thousands of entries; a whole-file write a track is three renames and three directory syncs, each a page or more | **no** |
| One file a kind | five files today, but a kind's file grows without bound (the detail waveforms 5.9 GiB, arith.) and a compaction of one kind rewrites all of it | **no** |
| A few packs of bounded size, any kind in any pack | the directory holds a handful of names; a pack is grown ahead in fixed steps so a deck's write during a set allocates no cluster and changes no directory entry; a compaction rewrites one pack, at most `pack_max_bytes`; the assets table already names a file, an offset and a length, so nothing finds an entry but the table | **yes** |
| Detail waveforms in packs of their own | they are five sixths of the bytes and the one kind a deck can always work out again; a desktop preparing a small drive could leave them out or delete those packs alone | proposed as a writer's choice, not a rule (Q3) |

Proposed constants, in `constants.drive` with the code: `pack_prefix = "pack-"`,
`pack_suffix = ".zpk"`, `pack_max_bytes = 1 GiB`, `pack_grow_bytes = 16 MiB`,
`entry_align_bytes = 4096`. Each figure is a first one (Q4).

### What a Mac leaves on the drive

When macOS writes to an exFAT drive it leaves an AppleDouble file `._<name>` beside what it
writes, and `.DS_Store`, `.Trashes`, `.fseventsd` and `.Spotlight-V100` at the root. So
`.zlktr/` collects `._library.db`, `._pack-0000.zpk` and the like whenever a Mac touches it.

| Rule | Because |
|---|---|
| Inside `.zlktr/`, a deck's open, its `incoming/` cleanup, any repair at mount and any count of packs ignore every name beginning `._` and the name `.DS_Store`: never read as ours, never a reason to refuse a drive, never counted, never removed | the desktop suppresses them where macOS allows and marks the drive not to be indexed, but a Finder copy by hand still makes them; a drive a Mac touched must mount as one it did not |

The rule is a drive's, stated in [drive.md](drive.md#what-a-drive-holds); a pack's name
never begins with a dot, so the two cannot meet.

## A pack's bytes

A pack is a header and then entries, each starting on an `entry_align_bytes` boundary. An
entry is reached only by the assets table's offset and length; it also describes itself, so
that a reader checks it got what the row promised and a tool checks a pack with no database.
Every field is little endian, written field by field in this order, no padding
([wire.md](wire.md#records)).

### The header, at offset 0 (one aligned block)

| Field | Type | |
|---|---|---|
| `length` | u32 | bytes of the header's fields (32 today); a reader skips to it, a field is added only at the end |
| `magic` | [8]u8 | `zlktrpk\0` |
| `version` | u16 | the pack's layout: 1. A reader refuses another `unsupported_version` and treats every entry in it as absent |
| `number` | u16 | the `<nnnn>` of its name, so a renamed pack is seen |
| `library` | u64 | the library's `uid` ([tables.md](tables.md)), so a pack copied from another drive is seen |
| `created_ms` | u64 | `WallMs` when made; for a reader of the drive by hand |

The rest of the first block is zero. Entries begin at `entry_align_bytes`.

### An entry

| Field | Type | |
|---|---|---|
| `length` | u32 | bytes of the whole entry, header and body: the row's `length` |
| `magic` | u32 | `zent` (`0x746e657a`), so a misaddressed row is seen at once |
| `header_length` | u16 | bytes before the body: 36 today. A field is added only before the body's start, at the header's end |
| `kind` | u16 | `AssetKind`, below |
| `version` | u16 | of that kind's body layout: the row's `version` |
| `flags` | u16 | the kind's own; unknown bits ignored |
| `key` | u64 | the audio key; for the jog artwork, the artwork's hash |
| `part` | u32 | a detail waveform's chunk number; 0 for every other kind |
| `hash` | u64 | XxHash64, seed 0, of the body alone: the row's content hash |

Then the body, `length - header_length` bytes. Space after an entry up to the next aligned
offset is not read.

### The kinds at first

`AssetKind`, a stored enum ([design.md](../design.md#cases-and-data)): never renumbered,
unknown numbers skipped as absent. A body that is a structure is a record in core's style
(its own `u32` length first, so a later version adds at its end); a body that is an array or
foreign bytes is those bytes alone.

| # | Kind | Key, part | Body (version 1) | Bounds a reader checks |
|---|---|---|---|---|
| 1 | `overview` | audio key, 0 | 1,024 `waveform.Column`s, 4 bytes each, in order ([model.md](model.md#waveforms)). `flags` bit 0: peaks only, the bands zero (what a deck fills from the pages it reads) | exactly 4,096 bytes |
| 2 | `detail` | audio key, chunk *n* | the rows `n * detail_chunk_rows` onward, `Column`s, at the file's own rate over 100 (`detailRowFrames`). `flags` bit 0: peaks only | a multiple of 4, at most `detail_chunk_rows * 4`; shorter only for the track's last chunk |
| 3 | `grid` | audio key, 0 | a record: `length` u32; `state` u8 (`GridState`); then for `tempo` a `tail` u64 (`BeatFrames`); for `grid` `count` u16, `tail` u64, `bar_beat` u32, `count` frames u64, then `count` beats u32. `none` stores nothing more: analysed and found to have no beats (a load's `Why` is never stored) | `count` 1 to `max_anchors`; `Grid.holds(file.frames)` ([model.md](model.md#the-grid)) |
| 4 | `jog_artwork` | the artwork's hash (XxHash64 of the JPEG), 0 | the JPEG's bytes ([drive.md](drive.md#a-tracks-artwork-for-a-decks-jog)) | at most 32 KiB; the jog form's header check |
| 5 | `sample_index` | audio key, 0 | a record: `length` u32; `count` u32; then `count` pairs of frame u64 and byte offset u64, each the first frame a compressed frame decodes and where that frame begins in the file. For MP3 and AAC; FLAC needs none | `count` at most `sample_index_max`, 2,048 (Q6); frames and offsets strictly increasing; the last offset inside `file.size_bytes` |

Sizes with headers: an overview is 4,132 bytes and two aligned blocks, two pages written, so
about 8 ms (arith.); a detail chunk the same; a grid at most 3.1 KiB, one block; a sample
index a few KiB.

## Reading

The disk thread reads `length` bytes at the row's `offset` in the file the row's `path`
names, into the caller's buffer, through the reader of
[design.md](../design.md#side-effects). The code here is pure:

| Function (proposed, `src/container.zig`) | Lifetime |
|---|---|
| `Entry.decode(bytes) Error!Entry` | a **view** of `bytes`: the header's fields as values, `body` a slice of `bytes`, valid while `bytes` is |
| `Entry.check(entry, row) Error!void` | length, kind, version, key, part and hash against the row; then the kind's bounds above |
| `encode(header, body, out) error{NoSpace}!usize` | into the caller's buffer, padded to the next aligned offset; no allocation |
| `grid.decode(body, out: *Grid)` | into the caller's placed `Grid` (3 KiB, never on a small stack) |

| Failure | Refusal | Then |
|---|---|---|
| fewer bytes than asked, a `length` or `magic` that disagrees | `malformed` | the asset is absent: what can be made again is made again (by the desktop, or the deck as it reads) |
| a version this build does not know | `unsupported_version` | absent; nothing is written over it |
| the hash differs | `hash_mismatch` | absent |

One bound for every call: a header's fixed fields and one pass over a body of at most 32 KiB
and a record's 8 bytes (the largest kinds); nothing loops on a count read from the drive past its kind's maximum.

## Writing and replacing

A pack is the second exception to "a file is written whole"
([drive.md](drive.md#what-a-drive-holds)), as the database is the first, with its own rule:

| Rule | Because |
|---|---|
| An entry is only ever written past a pack's **live end**: the greatest `offset + length` of any row naming that pack, rounded up to an aligned offset. Nothing below it is written again | a pull mid-write damages only bytes no row names |
| The entry is written, the pack synced, and only then the row committed (inserted, or updated to the new offset, length, version and hash) | the row is the one moment the asset exists; a row never names an unsynced entry |
| A pull before the commit leaves bytes past the live end that no row names; the next write overwrites them. No repair is needed | |
| Writing into a pack never changes its size: a pack is grown ahead by `pack_grow_bytes` of zeros, written whole (never by `ftruncate` or `fallocate`, so the file's valid data length follows the written bytes), with its directory entry synced, and only when no load is reading that drive (a deck plays a track from memory once loaded; what a write delays is a load. A deck that later streams from a drive also keeps its `write_ahead_ms` resident first) | a deck's write during a set allocates no cluster and touches no directory entry, the cost the write rule bounds |
| A new pack is made by the drive's sequence (`.part`, `.new`, rename over, each synced) with its header and its first grown step | a pack exists whole or not at all |
| Replacing an asset is writing its new entry and pointing the row at it. The old entry becomes dead space; it is never written over in place | the old bytes stay valid until the commit, so a reader sees one or the other |
| Dead space is reclaimed only by the desktop, by **compaction**, and only on a drive mounted on the desktop, never over 9P while the drive is in a deck (a pack is up to a GiB through a deck's disk thread): a pack's live entries copied into a new pack written whole; the rows moved to it in batches under D21's cap, each batch committed on its own, readers taking either location as valid since the old pack is untouched until it is deleted; the old pack deleted only after the last batch commits. A cut compaction leaves an unnamed new pack, deleted at the next open. Compaction, and the drive preparation it belongs to, leaves grown free space in the newest pack (`constants.drive.pack_reserve`, to measure) before the drive goes back to a deck, so a deck's fills during a set have room (from the desktop's review) | compaction rewrites up to a GiB: a desktop's work, never a deck's. A deck never compacts, and never deletes a pack |
| A pack no row names after a compaction or a crash is deleted by the desktop at its next open of the drive; a deck ignores it | |

## Who writes what

| Writer | Writes | When |
|---|---|---|
| The desktop | every kind, from the audio and its tags; packs made, grown, compacted; an asset replaced when its analysis is newer, a deck's peaks-only waveform among them | whenever it holds the drive |
| A deck, as it reads a file | a missing `overview` or `detail` chunk it filled from the pages it read (peaks only, flagged), and a `sample_index` it had to scan for an MP3 with none (xzii's design, its `docs/components/deck/spec/storage.md`: peaks filled as pages are published) | only under its write rule while lanes play, into space a pack already has; with no grown space left, it keeps nothing and writes nothing: it is made again next time |
| A deck, by the DJ | a `grid` edited at the deck (tables.md's "A grid edit") | under its write rule, as a point set is; where it lives is Q1 |
| Sync | entries the receiver lacks, verified by their hash, appended to its own packs with rows | as a file transfer: not while a load reads that drive (D9) |

A deck never writes an entry another device's row names, never makes a pack, grows one only
while no load reads that drive, and never writes into a pack whose `library` is not its
drive's library. With no pack, or no grown space in the newest, it writes nothing and keeps
what it made in memory for the load. A deck's first build writes the overview and the detail
it makes at a load (flagged peaks only) and no sample index: it decodes a track whole from its
start and never seeks.

A detail chunk a deck fills is made from the audio as the deck converted it to its engine's
rate, so its rows are a hundredth of a second of that audio, 441 frames at 44,100 Hz, not
the file's frames over 100; a hundred rows a second either way, so they line up in time, and
the desktop replaces them (flagged peaks only).

## How it is checked

| Check | |
|---|---|
| Vectors | `src/container/testdata/entries.txt` in the text form of [design.md](../design.md#vectors): one entry of each kind at version 1, a pack header, and named damaged entries (short, wrong magic, wrong hash, a grid that does not hold, an index out of order), each with the refusal it gives |
| Made by | `tools/container_vectors.py`, run with `uv run`, written apart from the Zig code: a second implementation of the layout, named in the file's header |
| A pack checked by hand | a tool beside it (`tools/pack_check.py`) that opens a drive's `library.db` read-only, reads every row's entry and checks it, and lists dead space and packs no row names. A desktop's own check of a drive can be the same |
| The deck's 32-bit build | the codec's tests run in the ARMv7 container, as every piece's do |

## Gaps

| Gap |
|---|
| Nothing is measured: an entry's read and write on the unit's stick, a grow step beside playing lanes, a pull during an append. The ms figures are arithmetic from 4 ms a page |
| ~~The modified-time cost~~ measured on the deck's kernel (Linux 7.3 exFAT, the emulator, `zlktr-xz`'s files session, 2026-11-29, by the block layer's count of sectors written): a 4 KiB write inside a grown pack, then `fsync` or `fdatasync`, wrote 8 sectors, its own 4 KiB, and nothing more at `syncfs`; no directory entry was written and the modified time did not move, with the deck's mount and with `lazytime` alike. `lazytime` is not needed. One sector at the unmount, thought to be the volume's dirty flag (inferred). Not measured: the same on a real stick on the unit, and the grow step's own cost |
| The `.part`/`.new` repair is still `deck.conf`'s alone ([drive.md](drive.md#gaps)); a pack's names join it once the mount's one listing of `.zlktr/` is specified |
| The assets table is in [schema.sql](schema.sql) (plan step 9) with `part`, the whole entry's length and the body's XxHash64 as an integer, as this spec has them. The pack header's `library` field and the rounding of the live end are this spec's alone, not the table's |
| Glyph blocks (xzii's container plan) and a synthesis layer's transients are not kinds yet; each comes as a new `AssetKind` with its layout |
| Larger artwork for the desktop's screens has no kind |
| The open questions for Colin follow |

## Reviewed

| Who | Said |
|---|---|
| The deck, `zlktr-xz`'s files session (2026-11-29) | agrees with Q1 and Q7 (the overview and detail, not the sample index in its first build); the growth rule worded by what is read, not what is held; growth never by `ftruncate`; the modified-time cost to measure; a deck's detail rows at its engine's rate; a deck grows an existing pack but never makes one, and writes nothing with no grown space. All taken above |
| The desktop (2026-11-29) | agrees with the recommendation on every question (Q1 to Q7); refines compaction as above (batches under D21, never over 9P, a free reserve left for a deck); asset rows describe a library's own packs and behave as `file` and `root` do for sync: never merged, never carried by `changes` as content, the receiver taking entries it lacks by hash and writing its own rows; a compaction's new revs on asset rows mean nothing to a peer. On Q1, a DJ's edited grid merges as a point does: changed on one side, that side; on both, the local library's, the drive's kept in the conflict list |

## Open questions for Colin

| | Question | Recommendation |
|---|---|---|
| Q1 | The beat grid: your words put it in the container, but a DJ's edited grid cannot be made again, and the deck writes it during a set. An asset in a pack, or a row of `library.db` with `rev` and `deleted` as a point has? | the analysed grid an asset (kind 3, made again by any analysis); a DJ's edit a row of `library.db`, synced by `rev`, backed up with the database, and winning over the asset where present. A pack then holds nothing that cannot be made again, so a damaged or dropped pack loses nothing |
| Q2 | Packs of a bounded size holding any kind, rather than a file a track or a file a kind | yes, as above: a handful of names in one directory, writes during a set into space already grown |
| Q3 | Detail waveforms in packs of their own, so a desktop may leave them off a small drive and a deck fills them as it reads | a writer's choice, allowed but not required |
| Q4 | The first figures: 1 GiB a pack, grown 16 MiB at a time, entries aligned to 4 KiB | take them as first figures, in `constants.drive`, to measure on the unit |
| Q5 | Who reclaims dead space, and when | the desktop alone, compacting a pack when its live bytes fall under half; a deck never compacts or deletes |
| Q6 | The largest sample index a deck reads (`sample_index_max`) and its spacing | a pair for every MP3 frame (1,152 samples) is about 220 KB for six minutes at 44,100 Hz; one every 32 frames (about 0.84 s) is about 7 KB. Recommend at most 2,048 pairs (32 KiB, the largest body read), every 32 compressed frames or wider so a long file fits (32 frames covers about 28 minutes at 44,100 Hz), the deck decoding forward from the pair before the frame asked for. An index would also let a deck load an MP3 with no Xing or Info tag (its frame count then known), which it refuses today |
| Q7 | Whether a deck writes what it fills (peaks-only waveforms, a scanned index) at all, or only holds it in memory for the load | write it, under its write rule into grown space, flagged peaks only, as xzii's container plan proposed (K5); the desktop replaces it with a full one |
