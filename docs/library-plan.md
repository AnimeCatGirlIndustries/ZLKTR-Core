# Library design and open decisions

What is built is in [plan.md](plan.md). The Arrow catalogue and library operations below are design proposals.

| Area | State |
|---|---|
| Proposals | the track store as an Arrow file ([spec/store.md](spec/store.md)); the write path of a track's state, database first and then the file's tag as a whole count ([below](#a-tracks-state-written-in-one-place)), agreed with the 9P session's `played`; the service's ops as the desktop drafted them and the deck read them ([below](#the-services-ops-as-first-drafted)) |
| Constraints | the [answered decisions](#answered) C4, C10, C14, C15 and C17, and the play rule (heard 30 s in total, once: [ninep-plan.md](ninep-plan.md#what-counts-as-a-play)) |
| Open decisions | **C9** whether the store is the catalogue of tracks, and whether "in our container" means an entry of a pack or a file of its own under `.zlktr` (store.md marks both): these gate the store's reader and writer. **C1** the schema's sitting, now over what SQLite keeps beside the store, and **C6** the version's two parts, before any drive is written. **C2** the container's Q1 to Q7 with the detail extent agreed with the deck (K2). **C5** an MP3's audio region: no MP3 has an audio key until it is defined. **C7**, **C8**, **C16**, **C18** |
| Next, once C9 is answered | the store's reader in `zlktr_core` (core asked: every offset and length from Arrow's footer checked against the entry, no count from the file driving a loop past a constant, vectors for a truncated footer and a lying offset; `unsupported_store` the next free number in its group); its writer; vectors by pyarrow, `uv run --with pyarrow`; then the rows a scan keeps ([import.md](spec/import.md#with-a-store)) and the tag writer, in the phases of [library development](library-development.md#order-of-work) |
| Kept, not merged | prototype `library-wip`: statements, browse and write batch over the tables as first proposed, synchronous. Much of it is moot if C9 is taken as proposed; its internals may serve the lists and history. Refusal 162 is held for its `batch_too_large` (core's `refusal.zig` says so); `create`'s signature change in it was never told to a consumer |
| Readings | where Serato keeps a play count, and `tags.texts` run over 3,320 real files: stated whole, with the date, the tools and every number, in [spec/tags.md](spec/tags.md#what-a-library-serato-made-shows). The database's sizes and the Arrow file's are in [Measured](#measured) |

## O47: a track’s row as columns

C9 determines whether the track store replaces the corresponding SQLite tables or accompanies them.



| Reading | Is | This plan takes it |
|---|---|---|
| The catalogue as columns | the rows that describe tracks (what `track` and `track_file` hold, and of each track's file its place) leave SQLite for a store laid out a column at a time: every title together, every tempo together. SQLite keeps what changes as a set plays and what a DJ arranges: lists and their rows, which name tracks by uid; sessions and plays; devices; filters | yes: "a la polars" is a frame of rows by columns, "playlists just have the references" puts tracks outside the database, and it answers what was asked, a library a controller can browse without holding it |
| A file of columns a track | each track's analysis (waveforms, grid) as its own columnar file | no: that is the container's packs under another name, and one file a track is what [spec/container.md](spec/container.md) weighed and refused for exFAT's directories |

The proposal, on the first reading. Its form is undesigned; this is the shape to argue with.

| | Proposed | Because |
|---|---|---|
| The store | one file a library under `.zlktr`, a header and then columns: a column of numbers is its width a track, a column of text an offset a track and the text's bytes. A track is a row's number in it; its uid is a column | a value is reached by arithmetic: one read at a computed offset, no tree, no page cache, no decoder, through the `readAt` every reader here takes |
| The sorts | each of the browser's orders is a column of its own: the tracks' numbers in that order. A page is a run of that column and then each row's values | a page costs the same wherever it is; a typed prefix is a binary search of the order, folding as it goes, with no key stored |
| A track's assets | where its overview, detail and grid lie in the packs (a pack, an offset, a length) are columns | the `asset` table and S2 go |
| Who writes it | **the desktop alone, whole**, as a new file that a row then names ([store.md](spec/store.md#where-it-lies-and-how-it-is-replaced)); a deck never does | a deck's writes while a set plays are plays, sessions, points: all SQLite's, as today. What is prepared and large is read-only on a deck; what is live and small is transactional |
| A track edited between two writings of the store | a row of SQLite, the track whole as it now stands ([import.md](spec/import.md#beside-a-store-of-columns)). The desktop alone lays these over the columns, and folds them in when it next writes the store | a rating changed on a desktop must not rewrite the store at once |
| Hidden rows | `deleted`, `content` and `variation_rank` are one-byte or two-byte columns, read whole into memory (44 KB each at the sized library) and judged as a page is walked | no covering index is needed |
| Over the network | a deck reads a peer's store as it reads a peer's file: the columns of a page, at offsets, over 9P. Its small columns it may hold; the text it reads as it shows it | a reading deck's copy of a whole `library.db` and its reservation shrink to the lists and the history |
| The format | columns of our own, laid out as Arrow lays a column (values, offsets and bytes, a validity bit where a value may be absent), with a tool here that writes an Arrow file from a store for Polars to read. Not Parquet, whose pages need a decoder and memory a deck has not | a deck reads it with no library; a person still opens it in Polars. Whether the store should itself be an Arrow file is C10 |

Counted with `tools/library_size.py` from the same made-up rows, and written nowhere: the
store is 17.0 MiB at 43,669 tracks (numbers 7.4, at 178 bytes a track with the assets'
places; seven columns of text 7.9; ten sorts 1.7), against 50.5 MiB as rows of SQLite. Four
points a track left in the database are 6.5 MiB more.

What it changes here, if taken:

| | |
|---|---|
| The schema | `track`, `track_file`, `asset` and `row_waveform` are not tables; `file` stays, as what a scan knows ([import.md](spec/import.md#beside-a-store-of-columns)); twelve indexes go. S1, S2, S7 and S11 dissolve; S5, S6, S9 and S12 stay with `file`; S4's version of two parts now covers two files; S3's `grid` table, the points and the lists stay, naming a track by its uid |
| The layers | the store's codec joins layer 1 and its reads layer 2, with no SQLite: `page`, `find` and most of `track` become reads of columns, which a deck's disk thread makes itself. The service and its owner (option A) are then for lists and history alone, and browsing waits on no library thread |
| Sync | "what changed since" for tracks is the edits' rows and, once a store holds them, a rev for each track in it; sync's merge is still the desktop's |
| Import | its output is a row of columns, not a row of a table; which track a file is, is [import.md](spec/import.md#with-a-store)'s; the tags' reading is as it was |
| What is lost | a join in SQL between a list and its tracks' fields, so a playlist sorted by anything but its own order is the reader's work (already unbounded on a deck); one transaction over both, so the store is written first and SQLite names the store it goes with, as a pack's entry and its row |

### The store as an Arrow file

Use a standard Arrow file. The placement decision is open. See [store](spec/store.md).

### A track's state written in one place

Each device manages the library it holds. The holder records play counts and handles file updates.

| Read as | |
|---|---|
| One write path | a track's changed state (a play counted, and what else a device changes) is one act that updates the audio file's own tags and every database that holds the track, in a stated order, so the three cannot be left telling different stories by a caller that wrote only one. It is the tag writer's sequence, grown: layer 2, no I/O of its own |
| Who runs it | the device working with the library: a desktop on its own, a controller on its stick. A controller playing from another device's library over 9P asks that device, which runs it: a write in the tree, which today refuses every write from a deck, and is the tree's to add ([spec/tree.md](spec/tree.md)) |
| A deck then writes into an audio file | in place, a few bytes, under its write rule (never while a load reads that drive). Never a file rewritten whole on a deck: where the bytes do not fit in place the file's tag is left, the database holds the count, and a desktop writes the file when it next holds the drive |
| The order | the database first, then the file: the play's row and the library's count in one transaction, which is when a play is kept; the file's tag after, at once where the device's rule allows and later where it does not. The tag is written as the library's count for the track, a whole number and never one more, so a write deferred, repeated or lost comes right at the next. Agreed with the 9P session, whose `played` asks for it over the wire ([ninep-plan.md](ninep-plan.md#a-play-written-back-to-the-library-it-came-from)), 2026-12-04 |
| A library with no rows | a folder a desktop serves: the count is the file's tag alone, and a play is kept only when the tag is written, never in memory, so that an answer of success always means it is durable: a tag write that must wait answers `busy`, and the player asks again (the 9P session's rule, [ninep-plan.md](ninep-plan.md#a-play-written-back-to-the-library-it-came-from)). A play's uid is remembered only while the holder runs, so one asked again after the holder restarted is counted twice. Where the number can never be written in place and the holder is a deck, which writes no file whole, the answer is `not_kept`: do not ask again |
| The file that was played | a play asked by path carries the file's version as the player saw it; a file replaced since is not counted in its tag |
| When the tag may be written | a counter's own bytes written over at the same length: at any time, nothing moving. Everything else (a number that grows into the tag's padding, a counter added, a tag that grows, the file whole) only while no connection holds the file open, and on a deck while no load reads that drive: a player's offsets come from the header it read, and a load walks the tag's frames. The desktop's rule, by way of the 9P session, narrowed here (2026-12-04) |
| "A meta file" | read as the store and the databases together, not a new file; **to confirm** |
| Sync | not designed here: "simple dumb" for now, his to open later. Nothing in this plan builds a merge |

### A track's fields

Tag extraction and rating ranges are specified in [tags](spec/tags.md).

## The parts and the seams

Four layers. A platform supplies the two seams and nothing else.

| Layer | Holds | Links | Platform's part |
|---|---|---|---|
| 1. Types and codecs, in `zlktr_core` | the rows (`model.library`), the identities and keys, the sort key, the records, and new: the container's codec (`src/container.zig`: a pack's header, an entry, each kind's body) and `AssetKind` | nothing | none: bytes in, values out |
| 2. Sequences, in `zlktr_core` | new: what must happen in what order, as machines that say the next effect and take its result, with no I/O of their own: an entry appended, an entry read and checked, a pack grown, a pack compacted (the desktop's). The effects are four: read at an offset into the caller's buffer, write at an offset from it, sync the pack, commit the row. Whether an append or a growth may happen now is the caller's to say, never the machine's; and no machine assumes one thread carries out every effect (on a deck a pack's bytes are the disk thread's and the row's commit the library thread's) | nothing | turns each effect into its own file call or library op |
| 3. The database, in `zlktr_library` | the schema, open and create, the fixed statements, the browse with its capped copy, the write batch; `library_admin` beside it for the desktop | SQLite | **seam 1, storage**: where SQLite's bytes go |
| 4. The service, in `zlktr_library` | new: the database as ops handed over and results taken later. One owner; nobody else calls SQLite | | **seam 2, the owner**: which thread or task turns it |

### Seam 1: storage

| Storage | Is | Used by |
|---|---|---|
| SQLite's own file layer | stock: the unix and Windows VFS as SQLite ships them, by a path | the desktop; the deck's stick, in options A and D below |
| A buffer in memory | stock: `sqlite3_deserialize` over the caller's bytes, read-only, no file and no VFS of ours | a reading deck's copy of a peer's `library.db`; a browser page opening a library from bytes ([spec/device-keys.md](spec/schema.md)); tests |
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

Recommended: **A**, as the plainest thing that blocks nobody and changes nothing in SQLite.
The deck agrees (zlktr-xz's disk and library line, 2026-11-30): A for its first build, B
acceptable later behind the same service, C and D out. D because the disk thread also pumps
the peer's link and the other drive's load, and a read can wait behind the stick's own
writeback; C because its assembly and second stack would be code only the deck runs. A is
taken on the deck's terms:

| Term | |
|---|---|
| The disk thread still owns a drive's life | the library thread opens a database only on a drive the disk thread has said is mounted, and closes it when told (an eject, the stop, a drive leaving), counted in `quiet` before any unmount |
| A pull is the kernel's error on a call | told as the drive gone; never tried again |
| Never memory-mapped; SQLite's one buffer reserved at start | |
| A write only while no load reads that drive | the disk thread says when, as it does for `deck.conf` |
| Default class, on a core away from the deck and audio threads | a core and a class in the deck's board data, asked for when it is built |
| Results reach the asker by a ring, as values or capped copies | never a slice into SQLite's memory |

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
| The signing key | a public key on the library's own row | what it signs, and the sealing key, are open and bind nothing in version 1 while the columns may be NULL |

## The schema: what a first reading finds

Each is a proposal for review (C1), not a decision.

| | Finding | Proposed |
|---|---|---|
| S1 | `row_waveform` is in the database, 57 MiB at the sized library, against O10 and D13(a) ([review-shared-specs.md](review-shared-specs.md)) | no stored row waveform: a row's 256 columns are made from the overview's 1,024 by one function here; the table goes |
| S2 | `asset` has a row a detail chunk: 35 a six-minute track, 1,620,120 rows and 149 MiB at the sized library, each repeating the pack's name as text. The database is then 246 MiB; the one figure for a reading deck's copy is 64 MiB, the deck's (D13), and no reservation is built or recorded in zlktr-xz | one detail entry a track, its chunks reached by arithmetic inside it (K2); `pack` an integer in place of `path`: 135,374 rows, 10 MiB, and the database 50 MiB |
| S3 | A DJ's edited grid has no place: the container holds only what can be made again (Q1) | a `grid` table, synced by `rev` as a point is, winning over the analysed asset |
| S4 | Any change of `user_version` makes a prepared drive a drive with no library on every deck not yet updated, and the reverse | a version of two parts: a deck opens its own major at any minor; a minor only adds (a table, an index, a nullable column). With the desktop's three rules ([reviewed](#decisions)) |
| S5 | `file.path` is TEXT, and a path is bytes never normalised (O26) | settle with O26's test; a BLOB if a name can hold bytes that are not UTF-8 |
| S6 | `file.content_hash` BLOB, `asset.content_hash` INTEGER | INTEGER in both |
| S7 | `play_count`, `last_played_*` and `rotation` are worked out, but writing them stamps `rev`, so every track played looks changed to a sync | written without a new `rev`; never carried by sync |
| S8 | `library` holds this library and its peers in one table, `rev` meaning two things | a `peer` table of its own |
| S9 | `file` and `tag` have a `rev` and no index on it ([spec/tables.md](spec/tables.md#gaps)) | index them, or say why not |
| S10 | `track.key` and `track.kind` rest on O7 and O3, undecided; a stored case is never renumbered | NULL and one case until decided; no number stored that a decision could move |
| S11 | Twelve indexes on `track`, ten of them five-column sorts: 9 MiB of the file with keys of 8 to 40 bytes, more at the 64-byte cap. A write's cost with them on the unit is unmeasured | keep or cut each at the sitting; the cost of a track's write is the deck's to measure |
| S12 | no writer holds `file.path` to a cap and a deck's slot is 1,024 bytes; a path cannot be cut | the format's cap, `constants.files.path_bytes`, refused by the writer |
| S13 | Eighteen tables at once, tags, notes, variations and filter views among them (O8 is unanswered) | with S4 in place, a smaller version 1 and the rest as minors, or all of it now: the owner's (C1). A smaller one, as a suggestion: `meta`, `library` (the self row), `root`, `file`, `track`, `track_file`, `point`, `grid`, `list`, `list_track`, `device`, `session`, `play`, `rev_writer`, `asset`; `tag`, `track_tag`, `note` and the peers' rows as minors. `track`'s variation columns stay, since the sort indexes cover `variation_rank` and an index reshaped is not an addition |

## The container: what a first reading finds

| | Finding | Proposed |
|---|---|---|
| K1 | An overview or a detail chunk is 4,132 bytes with its header, at 4 KiB alignment: two blocks. The packs are then 12.2 GiB at the sized library, and 6.6 GiB with one detail entry a track | with S2, a track's detail wastes under one block. The overview's two blocks (341 MiB against 171, arith.) are kept for the alignment's safety, or the alignment is argued again |
| K2 | One detail entry a track cannot be checked whole by a deck: a hash over the whole body means reading 144 KB at six minutes to show ten seconds; and written whole it is one long write where a chunk at a time fits the disk thread's idle turns (the deck, 2026-11-30) | a detail entry is an **extent**, agreed with the deck (2026-11-30): a head block (the entry's header, the chunks' count and the rows a chunk), written, synced, and then its row committed, as the rule has it, which reserves one block a chunk in space the pack already has; then each chunk in its own 4 KiB block, 1,022 rows and an 8-byte hash, written whole once, in any order, with no commit, the pack synced after a run of them. **The hash covers, with the rows, the audio key, the chunk's index and the entry's kind, version and flags**, each checked against the row and the head, and never the extent's offset, so a compaction copies chunks as they are: bytes past a live end may hold a pulled append's chunks with good hashes of their own, and without this a new extent laid over them would take another track's waveform as its own (the deck's finding). A chunk that does not pass is absent and made again: zeros never written, a torn block, a read racing a write. The head's count and rows are checked against the row and the track's frames at every read. One row a track; a pull tears one chunk at most. the owner's with C2 |
| K3 | The spec's append, read, grow and compact rules are prose each writer must follow | layer 2's machines: one code for every writer |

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

An Arrow file of that shape, written by pyarrow with made-up values (62 columns, one record batch), is 16.9 MiB; its footer is 3,240 bytes and its batch's message 3,176, which is what a deck parses at open. Counted by the same tool for O47, from the same rows, with no store written: a track's row
as columns is 17.0 MiB (the numbers 7.4, the text 7.9, ten sorts 1.7), and the points left in
the database 6.5 MiB.

A page along a sort, read by the desktop (2026-12-03), a throwaway: the
variant's file with `track_title` as schema.sql has it, Python's SQLite 3.50.4 on an M1, the
file cached, read-only, in the two-range form of [spec/tables.md](spec/tables.md#limits),
both ranges planned as searches of the index; the times include Python's making of rows.

| | Median | 99th | Worst |
|---|---|---|---|
| 64 rows a page | 128 us | 179 us | 237 us |
| 32 rows a page | 78 us | 109 us | 1,143 us, once in 1,365 pages |

The whole library walked in 683 pages of 64 took 88.5 ms; a count along the index 1.5 ms.
Not exercised: a column of few values (a rating), where the cursor's own value is the long
range, since every made-up title differs; a cold file; the unit.

## The service's ops, as first drafted

Proposed window operations.
With the deck's line to read before any is.

| Op | Binds | Gives back | For | Bounded |
|---|---|---|---|---|
| `facts` | | the library's uid, kind, rev and schema version | both | yes |
| `page` | a view (the library, or a list's uid); a sort and its direction; a cursor (value, id) or the start; a count up to a cap | capped copies of the browse's columns, and the cursor after the last | both | yes |
| `find` | a view; a sort; typed text | the cursor of the first row whose key begins with it | both | yes |
| `track` | a track's uid | the row whole, its files, points and grid | both | yes, by the tables' caps |
| `lists` | a parent list or the top; a cursor; a count up to a cap | capped copies of list rows | both | yes |
| `overviews` | up to a screen of tracks | each one's overview, in one op | both | yes |
| `files` | a root; a cursor by path; a count up to a cap | each file row's path, size, modified time and audio key | a scan | yes |
| `write` | a batch of rows | the rev it made, and the tables and lists it touched | both | yes, by the batch's cap |
| `changed` | a rev | the library's rev now, and the tables and lists touched since | both | yes |
| `seek` | a view; a sort; a row's ordinal | the cursor at that ordinal | a window's scroll bar | **no**: walks the index |
| `count` | a view | the rows it shows | a window's scroll bar | **no**: walks the index |

| Weighed here | |
|---|---|
| `seek` and `count` | a native table addresses rows by ordinal and wants a total. Not ops of the shared service: statements of `library_admin`, the desktop's module, with their plans tested as every statement's are, called off the window's thread. A deck that wants a total gets a capped count, when it asks |
| `page` either way from a cursor | yes: a screen scrolled up is the reverse sort from the same cursor |
| `overviews` | reads packs, not the database: the service gives each asset's place and layer 2 reads it, so the op is the owner's two steps, not one statement |
| Full text | not shared: the desktop's own index in a file of its own ([spec/schema.md](spec/schema.md#what-a-drives-file-may-hold)) |

The deck's read (zlktr-xz's disk and library line, 2026-12-03), taken as changes to the draft:

| Change | Because |
|---|---|
| Every op names its library by a handle; `open` and `close` are ops | a deck has up to three open at once (two drives, a peer's copy in memory); a service holds a fixed table of libraries, one on a desktop's service or several. `open` takes a drive's path or the buffer of a peer's copy and gives the handle and `facts`, or a refusal by name; `close` is an eject's and a leaving drive's step, done before any unmount, an eject's owed writes a last `write` before it |
| `track`'s result is capped and carries the file's path on that drive, the audio key, the points, the grid and the artwork asset's place | it is LOAD by a row: the loader then opens the path as any file's. Several lookups in one op, with a stated bound, not one statement |
| A `page` row is fixed fields with caps in bytes, and carries its overview asset's place | a deck copies rows across threads; the place costs one more lookup a row, bounded by the page |
| `overviews` is the desktop's own, not shared | under option A it would span two threads in one op: a deck's disk thread reads and checks a screen's packs itself, from the places its page holds |
| `changed`'s lists are capped; over the cap it says everything | a deck then asks again for what it shows |
| `files` is the desktop's | a deck never scans |
| A peer's library is the same ops over the copy's handle, read-only | stale is its `facts`' rev against the peer's, and the file fetched again |

The deck's own caps, machine facts given at compile time and never constants here: 32 rows a
`page` and a `lists` (its screen shows 8), 4 ops in flight, 16 rows a `write`, a page row's
title and artist 64 bytes each. A path's 4,096 bytes is a format fact,
`constants.files.path_bytes`.

## Decisions

### Answered

The owner's answers, kept with their words. The open questions follow.

| | Question | Answer |
|---|---|---|
| C4 | Which thread owns the deck's library | 2026-12-04: "the library thread should certainly be it's own thing". Option A ([seam 2](#seam-2-the-owner-and-what-non-blocking-means)): the deck's SQLite runs on a thread of its own |
| C10 | The store's format: columns of our own that a tool turns into an Arrow file, or the store itself an Arrow file | 2026-12-04: "we can use a vanilla arrow file in our container format". The store is an Arrow file as Arrow defines one, kept in the container ([above](#the-store-as-an-arrow-file)) |
| C14 | A rating read from a file's tags | 2026-12-04: "0/null is unrated. 57 one star, 114 two, etc. The ranges sound correct as well." Built: 1 to 57, 58 to 114, 115 to 174, 175 to 229, 230 to 255 ([spec/tags.md](spec/tags.md)) |
| C15 | A play count a file's tags state | 2026-12-03, relayed: "play should be synced to the file, and seeded on import. We are going to set up a conversion tool, but that should use seratos values for instance." An import seeds a track's count from its file's tag, the count is written back to the file as it changes, and a conversion tool takes its values from Serato's own data. C16 and C18 are what it leaves open |
| C17 | Who writes into an audio file, and when | 2026-12-04: "for now we should just have each device manage the library they are working with. If the controller has a 9p drive mounted and playing files, the play count should be updated." Whichever device is working with a library writes it, a controller among them, and through 9P where the library is another device's ([above](#a-tracks-state-written-in-one-place)) |

### Open

| | Question | Recommended |
|---|---|---|
| C1 | The schema, read together: which tables are in version 1, and S1 to S13 | a sitting over the [measured](#measured) sizes, a group of tables at a time: files and tracks; points and the grid; lists; sessions and plays; assets; then tags, notes and variations |
| C2 | The container: Q1 to Q7 of [spec/container.md](spec/container.md#open-questions-for-the-owner), with K1 to K3 | the spec's recommendations, with one detail entry a track |
| C3 | The row waveform out of the database (S1) | yes |
| C5 | An MP3's audio region ([spec/audio.md](spec/audio.md#open)): a key's definition is yours | as proposed there, with vectors, before any drive holds an MP3's row |
| C6 | The version's two parts (S4) | yes, before version 1 is written to any drive |
| C7 | Whether a deck ever makes a library: the page size is fixed as a format fact so that it may, the deck's spec says not in its first build | not in the first build; `create` stays in the module the deck links |
| C8 | O43, a reading deck's copy of a whole `library.db`: it bounds the database's size and has no session. The deck cannot confirm 64 MiB: most of its memory is the audio arena | a size for that copy, yours or that session's; then a budget for the database stated from the [measured](#measured) sizes and held by a test |

Since O47:

| | Question | Recommended |
|---|---|---|
| C9 | Which reading of your columnar store: the catalogue of tracks as columns with SQLite keeping lists, history and filters; or a columnar file for each track's own data | the first, as [above](#o47-a-tracks-row-as-columns) |
| C11 | Who writes the store: the desktop alone, whole | yes: a deck never writes it, and never makes a library (C7). Edits between writings are rows of SQLite that the desktop alone reads over it ([library development](library-development.md#the-track-store-beside-sqlite)) |
| C12 | Points and a DJ's grid: rows of SQLite, since a deck writes them as a set plays; or columns too | SQLite: they are what a deck edits |


| C16 | Which wins when a file's count and the library's differ, and whether a rating is written to the file | **Partly answered**: sync is "simple dumb syncing" for now and is taken up later, so no rule of who wins is fixed. Meanwhile a count only rises is this plan's working rule, which his Serato library bears out. A rating to the file: not said |
| C18 | What is written: the standard places, or fields of our own | not said. Source files can hold Serato's own field (`SERATO_PLAYCOUNT`) and no standard counter, so the working choice is to write the field that is there, and Serato's where Serato wrote one |

## Gaps

| Gap |
|---|
| Measured on a host only, and only the database's size. Not measured: a step's cost on the unit, a commit's, an entry's read and write, the time to open a 50 MiB file |
| `sqlite3_deserialize` in the deck's build (one thread, one buffer, no automatic start) is assumed to work, not shown |
| Option A's cost on the unit, a second thread reading a stick the disk thread also reads, is unknown; so is B's |
| The service's ops are not listed: they follow the statements and what the deck's screen and the desktop's `query` need |
| Sync's merge, the tree's files and the device state are outside this plan; the write batch and "what changed since" are the parts of them it builds |
| O3, O7, O8, O26 and O43 are open and each touches a column |
