# The library: the plan

**A plan, documents only** ([design.md](design.md#how-a-piece-arrives), step 1). Written
2026-11-29 by the library session Colin started, on the branch `library`. It takes up what
[plan.md](plan.md) holds for such a session: step 9's rest (the database module) and step 24
(the container), with the schema they stand on. Nothing in `src/` changes until Colin has
answered [the questions](#for-colin) that bear on it.

Colin's brief (2026-11-29): the components around the library and database shared by the
desktop and the controller; the schema discussed and ironed out; keys, file packing and the
controller's limits behind an interface that allows platform-specific handling; "pretty bone
stock"; "async, non blocking, and portable".

Figures marked (arith.) are arithmetic from the specs. The database's sizes are
[measured](#measured) on a host, with made-up rows; nothing is measured on the unit.

## What is settled, and what is not

| | State |
|---|---|
| One database file a library; assets a table pointing to a file; what can be made again in a container of our own; all under `.zlktr` | Colin's ([open.md](open.md), O9, O10) |
| SQLite 3.54.1 from source, the shared options, `create`, `openDrive`, `openLocal`, the identity and version check | built ([spec/schema.md](spec/schema.md#in-code)) |
| The audio key (but for an MP3's region), `Uid`, `Rev`, the sort key's fold, the record codec's writer and reader | built |
| Every table, column and index ([spec/tables.md](spec/tables.md), [spec/schema.sql](spec/schema.sql)) | sessions' proposals; Colin has read none |
| The container's layout and write rule ([spec/container.md](spec/container.md)), Q1 to Q7 | proposed; reviewed by the deck and the desktop, not by Colin |
| The statements, the browse, the write batch | a worker's branch, `worktree-agent-a0033703655238d84` (fdbdcb2), kept and not merged: synchronous, with choices nobody approved. Released to this session by core |
| How the deck reads and writes a library ([zlktr-xz's library.md](../../zlktr-xz/docs/components/deck/spec/library.md)) | proposed there, built on by nothing |

## The parts and the seams

Four layers. A platform supplies the two seams and nothing else.

| Layer | Holds | Links | Platform's part |
|---|---|---|---|
| 1. Types and codecs, in `zlktr_core` | the rows (`model.library`), the identities and keys, the sort key, the records, and new: the container's codec (`src/container.zig`: a pack's header, an entry, each kind's body) and `AssetKind` | nothing | none: bytes in, values out |
| 2. Sequences, in `zlktr_core` | new: what must happen in what order, as machines that say the next effect and take its result, with no I/O of their own: an entry appended (write past the live end, sync, then the row), an entry read and checked, a pack grown, a pack compacted (the desktop's) | nothing | turns each effect into its own file call |
| 3. The database, in `zlktr_library` | the schema, open and create, the fixed statements, the browse with its capped copy, the write batch; `library_admin` beside it for the desktop | SQLite | **seam 1, storage**: where SQLite's bytes go |
| 4. The service, in `zlktr_library` | new: the database as ops handed over and results taken later. One owner; nobody else calls SQLite | | **seam 2, the owner**: which thread or task turns it |

### Seam 1: storage

| Storage | Is | Used by |
|---|---|---|
| SQLite's own file layer | stock: the unix and Windows VFS as SQLite ships them, by a path | the desktop; the deck's stick, in options A and D below |
| A buffer in memory | stock: `sqlite3_deserialize` over the caller's bytes, read-only, no file and no VFS of ours | a reading deck's copy of a peer's `library.db` (O36); a browser page opening a library from bytes ([spec/server.md](spec/server.md#asked-of-this-library)); tests |
| A storage type of the platform's | one VFS written here, generic at compile time over a Zig type with `readAt`, `writeAt`, `sync`, `size`, `truncate`: the platform writes that type and never SQLite's C structures | the deck's stick through its ring, in options B and C; a page reading by HTTP range, later |

The packs and the audio need no seam of ours: they are files read and written at offsets
through what each platform already has (the deck's `Files`, the desktop's `std.Io`), driven
by layer 2.

### Seam 2: the owner, and what "non-blocking" means

SQLite's calls return when their I/O is done; it has no way to pause a statement and resume
it. So a library is non-blocking **for its callers**, by construction: one owner holds the
connection and every other thread hands it an op and takes a result later.

| Rule of the service | |
|---|---|
| `submit(op, who)` answers `flying`, `full` or `refused`; `turn()` does one bounded unit of work (one statement's step, or one commit); `take()` gives a finished op's result | the shape of the deck's `Files` and of `ninep.Client`: a caller never waits |
| An op's memory (what it binds, the buffer its rows go into) is the asker's, untouched from `submit` to its result | no allocation, no copy through a queue |
| A fixed table of ops in flight, sized at compile time; what does not fit is `full` | constant memory |
| Rows leave only as capped copies or as values | a view into SQLite's memory never leaves the owner |
| An asker's ops can be given up (`abandon(who)`); a library closing answers what is in flight | a pulled drive |

Whether I/O waits **inside** `turn` is the owner's property, and the API is the same either
way:

| | The deck's owner | Stock | Costs |
|---|---|---|---|
| A | a library thread of its own, blocking file calls only there; the disk thread tells it to close a leaving drive and counts it in `quiet` | yes | one more thread and stack; "only the disk thread touches a stick" becomes two |
| B | the disk thread, through the generic VFS: a page not resident fails the step, the op is parked, the ring reads the page, the step runs again | least | a page cache beside SQLite's; writes buffered and replayed in order |
| C | the disk thread, SQLite on a stack of its own: the VFS submits to the ring and switches back to the thread's loop | SQLite's semantics, yes | a context switch in assembly for ARM; a second stack |
| D | the disk thread, blocking, bounded by one descent and one lookup a step (the deck's spec today) | yes | a stall of 1 to 6 s behind any write ([spec/schema.md](spec/schema.md#what-the-decks-stick-costs)) holds the loader and the peer's link |

Recommended: **A**, as the plainest thing that blocks nobody and changes nothing in SQLite;
B or C can replace it later behind the same service. It is the deck's to answer first
([between sessions](#between-sessions), B1). The desktop turns each library's service on a thread of its own, started through its
`std.Io` ([reviewed](#reviewed)); a page from a worker.

## Keys

| Key | Is | Open |
|---|---|---|
| `uid` | 64 random bits, drawn by the caller: this library reads no source of randomness | stored in SQLite's signed INTEGER by its bits: to say in the spec. Whether 0 is reserved |
| `id` | a row's rowid; never leaves its file | |
| `audio_key` | XxHash64 over the region's length and three windows ([spec/audio-key.md](spec/audio-key.md)) | **an MP3's region is not defined**, so no MP3 has a key (C5). Not unique by design: an index, never a constraint |
| `file.content_hash` | XxHash64 of the whole file, for a transfer ([spec/sync-records.md](spec/sync-records.md)) | a BLOB in `file`, an INTEGER in `asset`: one type (S6) |
| An asset's key | (`kind`, `audio_key`, `part`); the jog's artwork by the JPEG's own hash | S2 |
| `*_key` | the sort key, with its fold's version and articles in `meta` | the `meta` key names are the worker's choice |
| `rev` | the library's change counter; `rev_writer` names each commit's device | S7 |
| The signing key | a public key on the library's own row | what it signs, and the sealing key (O31), are open and bind nothing in version 1 while the columns may be NULL |

## The schema: what a first reading finds

Each is a proposal for the sitting with Colin (C1), not a decision.

| | Finding | Proposed |
|---|---|---|
| S1 | `row_waveform` is in the database, 57 MiB at the sized library, against O10 and D13(a) ([review-shared-specs.md](review-shared-specs.md)) | no stored row waveform: a row's 256 columns are made from the overview's 1,024 by one function here; the table goes |
| S2 | `asset` has a row a detail chunk: 35 a six-minute track, 1,620,120 rows and 149 MiB at the sized library, each repeating the pack's name as text. The database is then 246 MiB against the reading deck's 64 MiB (D13) | one detail entry a track, its chunks reached by arithmetic inside it; `pack` an integer in place of `path`: 135,374 rows, 10 MiB, and the database 50 MiB. A deck that fills a detail then writes it whole or not at all, which changes Q7: the deck's to confirm (B1) |
| S3 | A DJ's edited grid has no place: the container holds only what can be made again (Q1) | a `grid` table, synced by `rev` as a point is, winning over the analysed asset |
| S4 | Any change of `user_version` makes a prepared drive a drive with no library on every deck not yet updated, and the reverse | a version of two parts: a deck opens its own major at any minor; a minor only adds (a table, an index, a nullable column). With the desktop's three rules ([reviewed](#reviewed)) |
| S5 | `file.path` is TEXT, and a path is bytes never normalised (O26) | settle with O26's test; a BLOB if a name can hold bytes that are not UTF-8 |
| S6 | `file.content_hash` BLOB, `asset.content_hash` INTEGER | INTEGER in both |
| S7 | `play_count`, `last_played_*` and `rotation` are worked out, but writing them stamps `rev`, so every track played looks changed to a sync (D6) | written without a new `rev`; never carried by sync |
| S8 | `library` holds this library and its peers in one table, `rev` meaning two things | a `peer` table of its own |
| S9 | `file` and `tag` have a `rev` and no index on it ([spec/tables.md](spec/tables.md#gaps)) | index them, or say why not |
| S10 | `track.key` and `track.kind` rest on O7 and O3, undecided; a stored case is never renumbered | NULL and one case until decided; no number stored that a decision could move |
| S11 | Twelve indexes on `track`, ten of them five-column sorts: 9 MiB of the file with keys of 8 to 40 bytes, more at the 64-byte cap. A write's cost with them on the unit is unmeasured | keep or cut each at the sitting; the cost of a track's write is the deck's to measure |
| S12 | `file.path` has no cap and a deck's slot is 1,024 bytes (D7); a path cannot be cut | a cap as a format fact, refused by the writer |
| S13 | Eighteen tables at once, tags, notes, variations and filter views among them (O8 is unanswered) | with S4 in place, a smaller version 1 and the rest as minors, or all of it now: Colin's (C1) |

## The container: what a first reading finds

| | Finding | Proposed |
|---|---|---|
| K1 | An overview or a detail chunk is 4,132 bytes with its header, at 4 KiB alignment: two blocks. The packs are then 12.2 GiB at the sized library, and 6.6 GiB with one detail entry a track | with S2, a track's detail wastes under one block. The overview's two blocks (341 MiB against 171, arith.) are kept for the alignment's safety, or the alignment is argued again |
| K2 | A read is bounded by "a body of at most 32 KiB"; one detail entry a track is about 145 KB | the entry's head holds a hash a chunk; a deck reads and checks one chunk |
| K3 | The spec's append, read, grow and compact rules are prose each writer must follow | layer 2's machines: one code for every writer |

## The order of work

Each step is a branch handed to core with what ran: `zig fmt --check`, `zig build`, the
deck's 32-bit tests in the ARMv7 container.

| | Step | Shows it works | Needs |
|---|---|---|---|
| L0 | This plan, read by core, the deck and the desktop | | |
| L1 | **Built**: `tools/library_size.py`, written fresh from today's `schema.sql`: a library of 43,669 tracks of made-up rows, and the bytes of its parts as proposed and with S1 and S2 | [measured](#measured) | nothing: `tools/` only |
| L2 | The schema, version 1, as Colin settles it: `schema.sql`, `schema.zig`, `tables.md`, the rows in `model.library`, the constants | the plan tests; the fixture's size inside a stated budget, as a test | C1, C3, C6 |
| L3 | Keys: an MP3's region, the hash's one type, `uid` in SQLite | vectors made apart from the code | C5 |
| L4 | The container's codec and `AssetKind` (layer 1) | vectors by `tools/container_vectors.py`; `tools/pack_check.py` | C2 |
| L5 | The container's machines (layer 2) | host tests against a file in memory: a pull at every effect of an append leaves every row's entry whole | L4; B2 |
| L6 | The database: statements, browse and capped copy, the write batch, read again from fdbdcb2 against the settled tables | the plan of every statement; the worker's tests, carried | L2 |
| L7 | The service, and storage in memory by `sqlite3_deserialize` | host tests with two threads; the deck's build with its one buffer | L6; B1 |
| L8 | The deck's storage, whichever of A to D | in zlktr-xz's emulator, then on the unit | B1; C4 |
| L9 | `library_admin`: migration, compaction, filters worked out, rotation, the snapshot | the desktop's `check-schema`; a drive it made opened by the deck's build | L6, L5 |
| L10 | The page's surface: plain functions over bytes, for WebAssembly | the `wasm32-wasi` build's tests | L7 |

L4 and L5 wait on no schema decision but S2's shape of the asset row.

## Measured

`uv run --no-project python tools/library_size.py docs/spec/schema.sql <dir>`, 2026-11-30, on
a host: Python's SQLite 3.50.4, pages of 4,096 bytes, 43,669 tracks. Each track has a file, a
row, stem 0, four points, an overview, a grid and 362 s of detail; ten tracks share an
artwork. The rows are made up and short (a title of 8 to 40 bytes); a real library's are
longer. Bytes are the file's growth as each part is loaded.

| | As proposed | With S1 and S2 |
|---|---|---|
| The rows | 40.1 MiB | 40.1 MiB |
| `row_waveform` | 57.0 MiB | none |
| `asset` | 149.2 MiB, 1,620,120 rows | 10.3 MiB, 135,374 rows |
| The database | **246.3 MiB** | **50.4 MiB** |
| Its packs on the drive | 12.2 GiB | 6.6 GiB |

Not in it: lists, sessions, plays, tags and notes, which grow with use; the unit's time to
open either file.

## For Colin

| | Question | Recommended |
|---|---|---|
| C1 | The schema, read together: which tables are in version 1, and S1 to S13 | a sitting over L1's measures, a group of tables at a time: files and tracks; points and the grid; lists; sessions and plays; assets; then tags, notes and variations |
| C2 | The container: Q1 to Q7 of [spec/container.md](spec/container.md#open-questions-for-colin), with K1 to K3 | the spec's recommendations, with one detail entry a track |
| C3 | The row waveform out of the database (S1) | yes |
| C4 | The deck's owner: A, B, C or D | A, once the deck has answered |
| C5 | An MP3's audio region ([spec/audio.md](spec/audio.md#open)): a key's definition is yours | as proposed there, with vectors, before any drive holds an MP3's row |
| C6 | The version's two parts (S4) | yes, before version 1 is written to any drive |
| C7 | Whether a deck ever makes a library: O13 says yes, the deck's spec says not in its first build | not in the first build; `create` stays in the module the deck links |
| C8 | O43, a reading deck's copy of a whole `library.db`: it bounds the database's size and has no session | a budget stated now from L1 (the deck's reservation is 64 MiB), held by a test |

## Between sessions

| | With | Question |
|---|---|---|
| B1 | zlktr-xz's disk and library line | A to D; whether the deserialized copy fits its reservation. Asked 2026-11-29 |
| B2 | the same | whether the deck takes layer 2's machines or only the pure codec. Asked 2026-11-29 |
| B3 | zlktr-desktop | the service's shape under its `std.Io`; `library_admin`'s list: answered ([reviewed](#reviewed)). The page's surface is still to ask |
| B4 | both | the API is agreed before it is fixed (O14); `create`'s signature changes when the self row and the fold are written by it |

## Reviewed

| Who | Said |
|---|---|
| zlktr-core (2026-11-29) | the direction is right; the 4,132-byte entry is a real miss in container.md; fdbdcb2 is this session's to take or leave, with its unapproved choices (NULLs' order, the sentinels, the `meta` key names, the cap's count, rows named by uid, `create`'s signature, refusals 139 and 162) open; nothing else is in flight in these files |
| zlktr-desktop (2026-11-30), on the service | it fits its one owner and mailboxes. The owner is a **thread**, never a task on an evented loop, since a SQLite call waits in a system call; one service a library open, the local one and each drive, with nothing assuming one library a process; readers of the local library are services of their own over read-only connections, which holds only under WAL (local, never a drive); layer 3's synchronous statements stay public, for its command-line program, its tests and long jobs |
| the same, on `library_admin` | beyond migration, `VACUUM`, index builds, rotation and text search: tombstones pruned once every known peer holds their rev; every `*_key` made again when the fold's version changes; the counts and `variation_rank` worked out from plays; undated sessions dated; the signing key replaced; packs no row names deleted, and the newest grown to leave a deck's reserve; a drive checked (`quick_check`, every asset row's entry); filter views worked out into rows. Never `ANALYZE` on a drive |
| the same, on S1 and S2 | neither hurts it. With S1 a screen's overviews (about thirty entries) are read in one op, not thirty. S2 changes Q7 for a deck: check with zlktr-xz |
| the same, on S4 | agreed, before version 1 reaches a drive, with three rules, since a writer at a lower minor keeps writing: an addition stays correct when rows around it are written by a writer that does not know it (no trigger, nothing derived that an older writer leaves stale, a new table's rows cascading or harmless as orphans); `rev_writer` records the writer's minor with its device, so the desktop repairs exactly the revs a lower minor wrote; a drive is migrated up only by the desktop holding it, never down, and a higher major is refused `unknown_schema` |
| zlktr-xz's disk and library line | asked 2026-11-29 (B1, B2); not yet answered |

## Gaps

| Gap |
|---|
| Measured on a host only, and only the database's size. Not measured: a step's cost on the unit, a commit's, an entry's read and write, the time to open a 50 MiB file |
| `sqlite3_deserialize` in the deck's build (one thread, one buffer, no automatic start) is assumed to work, not shown |
| Option A's cost on the unit, a second thread reading a stick the disk thread also reads, is unknown; so are B's and C's |
| The service's ops are not listed: they follow the statements (L6) and what the deck's screen and the desktop's `query` need |
| Sync's merge, the tree's files and the device state are outside this plan; the write batch and "what changed since" are the parts of them it builds |
| O3, O7, O8, O26 and O43 are open and each touches a column |
