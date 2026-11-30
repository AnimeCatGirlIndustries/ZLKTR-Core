# The schema module: what the deck holds it to

Step 9 of [plan.md](../plan.md), which says what of it is built; [In code](#in-code) below says
where. The tables are [tables.md](tables.md) and [schema.sql](schema.sql). These are the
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
| One database file a library, `.zlktr/library.db` on a drive | Colin, 2026-11-29 ([open.md](../open.md), O9 and O10): what can be made again from the audio lies in a container of our own, which the `asset` table points into |

## Bounded work

| Rule | |
|---|---|
| A query is a prepared statement the **caller** steps, one row a step, into the caller's record: prepare and bind once, step, reset. No call loops over rows | the disk thread puts its page reads between steps |
| Each statement states its worst case in device reads a step, cold: one index descent and at most one table lookup | a step may never skip an unbounded number of rows through table pages. A hidden-row predicate is evaluated in a covering index, or with a cap on rows examined |
| Keyset only: from a key, along the sort's index, with a limit. No offset, no sort without an index | |
| A screen from a cursor `(value, id)` is two ranges, each one descent: `column = ? AND id > ?`, then `column > ?` | one row-value range, `(column, id) > (?, ?)`, is sought by the column alone and passes over every row of the cursor's value; for a rating that is thousands of index entries. Rows whose column is NULL need a range of their own ([tables.md](tables.md#gaps)) |
| A screen that comes back short returns the last key **examined**, not the last returned, and whether the range ended | the caller resumes where the examination stopped |
| What a screen holds is `model.library.Listing`: the track and what is worked out as it is read | played this session, how many variations and notes, whether it has a row waveform |
| The capped copy of a `Listing` is a type of its own, made here from a table of caps the caller gives at compile time: fixed arrays of bytes, a length and a cut flag a text, and no slice | a deck's screen is published to another thread, and a slice into SQLite's memory dies at the next step. The caps are the deck's, a machine fact: proposed by xzii at title 128, artist 96, album 96, remixer 64, label 64, genre 32, variation label 32 bytes; a comment is not read for a screen |
| A statement fills the capped copy straight from its columns | no view is made first, and nothing is copied twice |
| `EXPLAIN QUERY PLAN` for every statement is a test, failing on a scan or a temporary B-tree | |
| A fixed set of statements, prepared at open and finalized at close. No SQL text from a caller at run time | |
| A write batch is one call that commits one transaction and returns what was written and its outcome. Its cost is stated as the pages it may dirty; its size is capped by the caller | the deck schedules the whole call |

## The fold in `meta`

| Key | Value | |
|---|---|---|
| `fold_version` (`constants.schema.meta_fold_version`) | an integer: the version of the fold that made the keys | written by `create` as `constants.sort_key.version` |
| `fold_articles` (`constants.schema.meta_fold_articles`) | a text: the articles the fold dropped, separated by spaces ([sort-key.md](sort-key.md#the-articles-travel-with-the-keys)) | written by `create` from what its caller gives, English `the` by default; checked with `sortkey.Articles.parse` first, refused `unknown_fold` over its caps and `malformed` when not UTF-8 |

Open reads both into the open library, which holds the parsed articles. The fold is
**known** when `fold_version` is this build's and the articles parse; a missing
`fold_articles` is English `the`. Otherwise it is **unknown**, and the library still opens
and sorts by the keys it holds: what needs new text folded (a typed prefix, a track written)
is refused `unknown_fold`.

## The fixed statements

Every text is built at compile time (`src/library/statements.zig`) and prepared at open into
one set, finalized at close: a statement for each range of each sort either way (10 columns,
2 directions, 2 ranges, and a range of NULLs for the 4 columns that may be NULL: 48), the
bounded range of a typed prefix for each of the 4 text sorts, and one a write. Every text
binds its parameters by the same numbers: `?1` the value, `?2` the id, `?3` explicit hidden,
`?4` variations hidden, `?5` a prefix's bound past its range.

| What a step costs, cold | |
|---|---|
| The range | one descent of the sort's index; a hidden row (a tombstone, `content`, `variation_rank`) is judged in the index, before its table page is read |
| The row | one table lookup |
| What is worked out | a descent of `track_variation` and a lookup a member of its group (other members, tombstones not counted); a descent of `note_target` and a lookup a note (notes, tombstones not counted); a lookup of `row_waveform` by its key |
| Variations and explicit both hidden | for a row not first in its group, a descent of `track_variation` and a lookup a member ranked above it |

## The browse

| Rule | |
|---|---|
| The order of a sort, ascending | the rows with a value by `(value, id)`; then, for tempo, key, added and last played, the rows with none, by `id` |
| Descending | the exact reverse: the rows with no value first, by `id` descending, then the values |
| A cursor | after a row: its value and id, or its id among the rows with no value; or the start. A value the caller holds between screens; it borrows nothing |
| The start | ascending, the values above an integer below every one a column holds (`INT64_MIN`), which every BLOB is above; descending, the values below a BLOB of 65 `FF` bytes, longer than any key and above every integer |
| From a cursor | at most three ranges in order, each one descent: `col = ? AND id > ?`, `col > ?`, `col IS NULL AND id > ?` (descending mirrors) |
| A typed prefix | ascending only, along a text sort: each of `sortkey.prefix`'s ranges is its first key (`col = first AND id > ?`) then the keys up to its bound (`col > first AND col < past`, or `col > first` where none is past). A cursor in a search names its range too |
| Hidden | `explicit` and `variations` are parameters of every text; `played` is not read here: the running session's plays are the caller's to hold, and to skip as it steps. `played_this_session` reads false |
| A step | `next` takes one row, or ends one range and descends into the next; the caller reads the row as a view (`listing`) or a capped copy (`copy`). `Screen(caps, rows).fill` loops at most `rows` steps, for a caller that puts nothing between them |
| The capped copy | `Capped(caps)`: `Listing` with the row's id, each text a fixed array, a length and a cut flag, cut at a UTF-8 boundary; `comment` is not read for a screen (the view's is empty). `cut()` says whether any text was cut |
| One browse a library | a browse uses the library's statements and holds bytes they are bound to: placed, not moved until `finish` |

## The write batch

| Rule | |
|---|---|
| One call, one transaction | `write(library, device, edits)`: `BEGIN IMMEDIATE`, the edits, the self row's counter, one `rev_writer` row, `COMMIT`; any failure rolls all of it back |
| The cap | at most `constants.schema.transaction_rows` edits, refused `batch_too_large` before anything is written. The rows counted are those that carry the rev, one an edit, which is what a `changes` answer holds; the self row's counter and the `rev_writer` row are its bookkeeping and are not counted |
| The rev | the self row's `rev` and one: stamped on every row written or tombstoned, set as the self row's, and the `rev_writer` row's |
| The writer | the device's uid, its `device` row looked up in the same transaction, so a batch may write that row first |
| Rows named by uid | as sync names them ([sync-records.md](sync-records.md#a-rows-key)): a point by its track's uid, kind and slot, a list's row by the list's uid and position, a track's stem by its track's uid and the stem, its file by the file's row id. A uid the library does not hold is refused `invalid_row`, as is any value the schema's constraints refuse |
| The edits | a device; a track, whole, by its uid, its four keys folded with the library's articles (`unknown_fold` when its fold is unknown, `malformed` for text not UTF-8); a track's tombstone; a point set or cleared; a stem set or removed; a list's row set or removed; a tag on a track set or removed; a session; a play, begun or ended |
| A tombstone | `deleted = 1` with the batch's rev, where the row exists and is not one already; an edit that writes the row again brings it back |
| What comes back | the rev and the rows changed. An empty batch writes nothing and answers the rev now |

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
[schema.sql](schema.sql), at any page size, and follows the
schema as it moves. This module's tests take a copy with its generator.

## In code

In the module `zlktr_library` (`src/library.zig`), never reached from `src/root.zig`:

| File | Holds |
|---|---|
| `src/library/schema.zig` | the schema's one text, version 1; [schema.sql](schema.sql) is a copy, byte for byte, which a test embeds and compares (the build hands the module the file, since a module cannot reach outside `src/`). Its tests: the text sets `constants.schema`'s `application_id` and version; it makes eighteen tables and no trigger, virtual table or statistics; and the plans of a screen along each sort and of "what changed since" in each table with a `rev` index ([tables.md](tables.md#limits)) |
| `src/library/connection.zig` | `create(path, vfs, kind, identity)`: refuses a file that holds a database (`NotEmpty`); fixes `page_size` 4096, `encoding` UTF-8 and `auto_vacuum` from `constants.schema`; sets the kind's connection settings; runs the schema and writes the self `library` row (rev 0) and `meta`'s fold in one transaction; and returns the connection open. `openDrive(path, options, drive)`: checks `application_id` and `user_version` before anything is set, then `PERSIST` with `constants.schema.drive_journal_limit_bytes`, `synchronous=FULL`, `foreign_keys=ON`, `mmap_size=0`, and the caller's cache (KiB) and growth step (`SQLITE_FCNTL_CHUNK_SIZE`). `openLocal(path, options)`: the same check, then `WAL` (checked to have taken), `synchronous=NORMAL`, `foreign_keys=ON`. Options: read-write or read-only, and a VFS name passed through. Every failure is one of a closed `Error`; `refusal` names it (`not_a_library` is the word for a wrong `application_id` or a file that is not SQLite's) |
| `src/library/sqlite.zig` | beside the declarations: `openVfs`, which keeps the result code of a failed open, `execScript`, `bindNull`, `columnIsNull` and `changes` |
| `src/library/statements.zig` | the fixed set's texts and `Statements`, which prepares and finalizes them. Its tests: the plan of every range of every sort either way, of every prefix's bounded range, of what a row works out, and of every write, searching and never scanning or building a temporary B-tree |
| `src/library/open.zig` | `Library`, placed: `open(connection)` reads the fold from `meta` and prepares the set; `close`. Its tests: the fold and articles a library was made with; another version, none, or a list over its caps an unknown fold that still opens; no articles row English `the`; articles refused at `create` |
| `src/library/browse.zig` | `Browse` (`sorted`, `search`, `next`, `listing`, `copy`, `cursor`, `finish`), `Cursor`, `Caps`, `Capped`, `Screen`. Its tests: a sort read screen by screen at several screen sizes either way; NULLs last ascending and first descending; ties across screens; each hiding and both; the view, and the capped copy cut inside a character; typed prefixes (an article, an accent, a number of two or three digits, the empty text, nothing found) at two screen sizes; an unknown fold and text not UTF-8 refused |
| `src/library/batch.zig` | `write`, `Edit`, `Written`. Its tests: the rev stamped and its `rev_writer` row; a point moved and cleared; stems, list rows and tags set and tombstoned; a track brought back; a session and a play begun and ended; the cap refused, and taken at its limit; a missing uid, a stem out of range and text not UTF-8 roll the batch back; an unknown fold refuses a track |

Its tests use files under the test's own
temporary directory: made and reopened, for writing and for reading; a second `create`
refused; noise, an empty file, another program's database and a library of version 0 and
of version 2 refused by name; a missing file; a VFS that does not exist; and `openLocal`
refused in this repository's build, which has no WAL, as the deck's has none.

## Gaps

| Gap |
|---|
| Not built: `library_admin` (migration, `VACUUM`, index builds, filter evaluation, rotation, text search), the desktop's |
| A hidden row is judged in the index, but a step passes over any number of hidden entries with no cap on those examined: their cost is index pages, not table pages, and is not bounded. A screen's "last key examined" is the last row returned |
| What a row works out costs a lookup a member of its group and a note on it, not one lookup a step; neither is capped |
| `played` is not hidden here and `played_this_session` is not read: on the deck the session's plays are a set in memory; the desktop has no statement for it |
| A typed prefix is searched ascending only |
| A key longer than `constants.sort_key.max_bytes`, written by another program, makes its row `Unreadable` to a browse, which cannot hold it as a cursor |
| The write batch has no edit for a `file`, `root`, `list`, `tag`, `note`, `asset` or `row_waveform` row, nor for the self row's signing key; a play once ended is not kept from being written again; a point's shape is not checked against `Point.valid` |
| An edit's references by uid cost a descent each; not measured on the unit, nor a batch at the cap with thirteen indexes on `track` |
| The rollback of a hot journal at open is not reported as its own outcome: on a connection opened for reading it is `ReadOnly`; on one opened for writing it happens silently |
| A drive in WAL mode opened on a build without WAL (the deck's) is refused `not_a_library`, not by a word of its own; a build with WAL turns it to `PERSIST` at open, which is a write. The deck's review asks for a word (D22) |
| `openLocal` has run only to its refusal: this repository's tests build SQLite without WAL. A test in a build with WAL is the desktop's or a second test binary's |
| Open does not read the library's signing key |
| Nothing has run on the unit: the open's cost (now with the set prepared), a drive's page size against its journal limit and growth step, and `auto_vacuum`'s choice are PROVISIONAL in `constants.schema` |
