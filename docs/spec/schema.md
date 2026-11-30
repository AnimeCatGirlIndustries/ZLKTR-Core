# The schema module: what the deck holds it to

**Requirements; nothing here is in code.** Step 9 of [plan.md](../plan.md). The tables are
[tables.md](tables.md) and [schema.sql](schema.sql). These are the
constraints xzii's database position gave on 2026-11-21, agreed with Library/Disk, whose
disk thread makes every call on the deck; the API is written to them.

## Two modules

| Module | Holds | Imported by |
|---|---|---|
| `library` | create a library's file at the schema version this build knows; open one, check its identity and version; the fixed set of prepared statements; a write batch | the deck, the desktop, the website |
| `library_admin` | migration, `VACUUM`, index builds after creation, filter evaluation, rotation, text search | the desktop only |

Creating is in `library` because a scan on the deck may create a library on a stick that
has none (Colin, 2026-11-22, relayed by xzii's database position). It creates at the one
version the build knows and never migrates: a file at another version is refused as
`unknown_schema`, as before.

Two modules and not one whose second half the deck "does not call": the boundary is then
checkable, since the deck's build does not contain the code. Both are apart from the type
layer, which links no C.

## Memory and start

| Rule | |
|---|---|
| The caller configures and starts SQLite; this module never calls `sqlite3_config` or `sqlite3_initialize` | the deck gives SQLite one buffer reserved at start (`memsys5`) and builds with no automatic start; the desktop does as it likes |
| No allocation through any Zig allocator | results go into the caller's buffers or fixed-size records |
| A row is read in one of two forms, the caller's choice a statement | |
| The **view**: every text whole, borrowed from the statement, valid until its next step or reset | the desktop's: text is never cut for it |
| The **capped copy**: each text copied into a caller's field with a stated cap in bytes, cut at a UTF-8 boundary, the record saying which were cut | the deck's: its rows cross threads and hold no slice |
| A record marked cut is never the source of a write or of a sync | a cut title written back would destroy the title |
| Every SQLite error comes back as one of a closed set | never a string a caller parses; `SQLITE_NOMEM` is `out_of_memory` |

## Threads and files

| Rule | |
|---|---|
| A **connection** is used from one thread at a time; the module itself holds no global state, so a process may hold several connections on several threads | the deck's SQLite is built single-threaded and it has one; the desktop's is thread-safe, with a writer and readers on the local library and a drive beside it |
| Open takes a path and opens exactly that file: no temporary files, never memory-mapped on the deck, an optional VFS name passed through | a page fault after a pulled stick is `SIGBUS`; the VFS name lets the deck later route I/O through its ring with no change of API |
| A drive's connection settings are set by open, by one function both programs use: `journal_mode=PERSIST`, a journal size limit, `synchronous=FULL`, `foreign_keys=ON`; the cache size and the file's growth step are the caller's | one way to open a drive |
| A local library has its own open, beside the drive's: `WAL`, `synchronous=NORMAL`, `foreign_keys=ON` | one way to open each kind of library; a caller sets none of these itself |
| Open checks `application_id` and `user_version` and refuses an unknown version by name (`unknown_schema`) | the deck never migrates |
| On the deck, open never writes, except the rollback of a hot journal, which SQLite forces. That is reported as its own outcome; on a read-only stick it is a refusal | |
| One file a library or two (`library.db` and `assets.db`): one connection with the second attached, or two connections. Both must work | the container plan ([open.md](../open.md), O10); xzii's measure picks |

## Bounded work

| Rule | |
|---|---|
| A query is a prepared statement the **caller** steps, one row a step, into the caller's record: prepare and bind once, step, reset. No call loops over rows | the disk thread puts its page reads between steps |
| Each statement states its worst case in device reads a step, cold: one index descent and at most one table lookup | a step may never skip an unbounded number of rows through table pages. A hidden-row predicate is evaluated in a covering index, or with a cap on rows examined |
| Keyset only: from a key, along the sort's index, with a limit. No offset, no sort without an index | |
| A screen that comes back short returns the last key **examined**, not the last returned, and whether the range ended | the caller resumes where the examination stopped |
| What a screen holds is `model.library.Listing`: the track and what is worked out as it is read | played this session, how many variations and notes, whether it has a row waveform |
| The capped copy of a `Listing` is a type of its own, made here from a table of caps the caller gives at compile time: fixed arrays of bytes, a length and a cut flag a text, and no slice | a deck's screen is published to another thread, and a slice into SQLite's memory dies at the next step. The caps are the deck's, a machine fact: proposed by xzii at title 128, artist 96, album 96, remixer 64, label 64, genre 32, variation label 32 bytes; a comment is not read for a screen |
| A statement fills the capped copy straight from its columns | no view is made first, and nothing is copied twice |
| `EXPLAIN QUERY PLAN` for every statement is a test, failing on a scan or a temporary B-tree | |
| A fixed set of statements, prepared at open and finalized at close. No SQL text from a caller at run time | |
| A write batch is one call that commits one transaction and returns what was written and its outcome. Its cost is stated as the pages it may dirty; its size is capped by the caller | the deck schedules the whole call |

## The SQLite build

Built: `third_party/sqlite` (3.54.1, the archive's hash checked against sqlite.org's), compiled
into the module `zlktr_library` by `build.zig`, whose `sqlite_shared_flags` are the options
every program uses alike and whose `sqlite_test_flags` are this repository's own (one thread,
one buffer, no WAL, no mapping, as the deck builds it). The declarations are
`src/library/sqlite.zig`. A program that builds through this repository's `build.zig` takes
`zlktr_library`; one that builds the module itself (as `zlktr-xz` does `zlktr_core`) compiles
`sqlite3.c` with `sqlite_shared_flags` and options of its own.


Agreed between the desktop and xzii's database position, 2026-11-21.

| Topic | |
|---|---|
| One amalgamation version for every program | 3.54.1 |
| Identical in every program: the options that change what SQL means or what a file holds | double-quoted strings off, `LIKE` not matching blobs, the foreign-key default, large files (the deck is 32-bit and a file may be several GiB), the greatest page size |
| Each program's own: options that change neither | threading, the allocator, temporary storage, WAL in or out (a drive is never WAL; the deck refuses a WAL-mode file by name), memory mapping, extensions, shared cache, automatic start, memory statistics |
| Incremental blob I/O compiled in | assets read at an offset |
| One set of declarations for SQLite, here | xzii's hand-written ones and its copy of the source move into this module whole when it lands, and xzii keeps no second copy |

## What a drive's file may hold

Agreed with the desktop, so that every program and the standard `sqlite3` tool can open a
drive's file.

| Rule | Because |
|---|---|
| No object of an optional module: no FTS5, JSON, R-tree or other virtual table, and no trigger | a program built without the module could not open the file. A desktop's full-text index lives in a file of its own |
| No `ANALYZE`: no `sqlite_stat` tables | a plan must not depend on statistics one program wrote. A query that needs steering says `INDEXED BY` in the shared text |
| One function of `library` creates a library's file and fixes its page size, UTF-8, `auto_vacuum`, `application_id` and `user_version` | one way to make one, the deck's and the desktop's alike |
| One function of `library` opens a drive, whoever writes, the desktop included: `PERSIST` with its size limit, `synchronous=FULL`, `foreign_keys=ON`, the same growth step | one way to open one. It must handle the rollback of a hot journal at mount, which is a write; on a read-only stick that is a refusal by name |

## Sorting text: a sort key

Agreed between the desktop and xzii's database position, in place of a collation. A
collation of our own would order titles rightly and leave the standard tools unable to use
or safely write those indexes.

| Rule | |
|---|---|
| Each sorted text column has a key column beside it: `title_key`, `artist_key`, `album_key`, `genre_key` | filled by whoever writes the row |
| One function here makes a key from text; its version is a value in `meta` | the fold: case, accents, width, numbers, leading articles |
| Each key is indexed `(key, id)`, binary, and **replaces** the `NOCASE` index; the text columns lose `COLLATE NOCASE` and their indexes | the keyset cursor is `(key, id)`; any tool reads and writes the index |
| A prefix search folds what was typed with the same function | |
| A deck whose fold version differs from the file's refuses prefix search by name; sorting still works | the keys are in the file; only folding new text needs the matching function |
| A change of the fold means the desktop rewrites the keys. The deck never does | |

The fold is this library's to specify, with test vectors, small enough for the deck
([plan.md](../plan.md), step 13). The desktop reviews it from the DJ's side, xzii's
database position for the deck's cost.

What the deck can carry, from xzii's database position:

| Limit | |
|---|---|
| Tables | at most 32 KiB of constants, built at compile time |
| Work | constant a code point: a table lookup, never a search. No allocation; output into the caller's buffer |
| Outside the tables | a code point folds to itself, so CJK needs no table |
| A key | at most 64 bytes, cut at a code point's boundary. Titles alike in their first 64 folded bytes sort by id |
| A typed prefix | folded by the same function and cut at the same length |
| Input | any valid UTF-8, not only what a deck's keyboard makes: a query also arrives from another device. Invalid UTF-8 is refused, never guessed at |
| Another fold version | prefix search refused as `unknown_fold` |
| Vectors, at least | a title cut inside a character at 64 bytes; a fullwidth digit; a leading article as a sort tag and as text; a combining accent against a precomposed one |

## What the deck's stick costs

Measured on the unit by xzii's database position; they bound what a write batch may be.

| | |
|---|---|
| A commit | about 4 ms a page written |
| A sync | 3.6 ms |
| Eight plays with their tracks' counts | 205 ms |
| Eight plays alone | 81 ms |
| A stall behind any write | 1 to 6 s |

Decided in xzii, and binding on how the deck calls this module, not on its API: a stick is
written only while every loaded lane holds `write_ahead_ms` of audio resident ahead, so the
worst write and a page fit inside what is guaranteed ahead (xzii's `spec/storage.md`); a scan pauses while the stick's lanes play unless asked again. Agreed
by the desktop (2026-11-22), as the database position proposed: on a drive a counted play
writes its `play` row alone, and a track's `play_count` and `last_played_rev` are worked
out from `play` in a lull or by the desktop.

## Fixtures

xzii's `tools/bench/make_library.py` builds a library of *N* tracks from
[schema.sql](schema.sql), with assets as rows, in one file or two, at any page size, and follows the
schema as it moves. This module's tests take a copy with its generator.

## Gaps

| Gap |
|---|
| The fold is drafted and accepted by both reviewers, and not built ([sort-key.md](sort-key.md); [plan.md](../plan.md), step 13) |
| It waits on: the schema settled, the container decision (O10), and xzii's C toolchain for the deck |
