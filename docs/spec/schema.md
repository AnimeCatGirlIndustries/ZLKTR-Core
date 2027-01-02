# The schema module: what the deck holds it to

**Built: a [trial](#the-trial)**, which has only what a scan and a track's pictures need. The rest is proposed. A first module that made, opened and checked a library's file was
taken out with SQLite, as no program used it; what it taught is in [Learnt](#learnt). Which other tables
there are waits for [the library's questions](library.md#questions-for-the-owner). The tables are [tables.md](tables.md) and [schema.sql](schema.sql). These are the
constraints the database module gave on 2026-11-21, agreed with Library/Disk; the API is written to
them. The disk thread made every call on the deck then; [now](#the-thread-that-calls-it) a thread of
the library's own is to.

## The trial

The module `zlktr_library` ([`src/library.zig`](../../src/library.zig)), with SQLite built from [its source](../../third_party/sqlite/README.md). No program uses it yet.

Until the owner has approved the [tables](tables.md#to-settle-before-the-tables-are-fixed) a library made is a trial. Its version, from 1,000,001 on, says so. When its form changes it is made again from the files and never carried over. It has no points, grids of a person's, lists, songs or counts.

| The database, `library.db` | |
|---|---|
| `library`, one row | the library's uid; the [store](store.md#the-columns-built) in use by its number, with its length and hash; the number of the [small waveforms' file](waveform-sizes.md#the-small-ones-together); a count that is raised where what was read is to be on the disk for certain |
| `root` | a folder whose files are in the library: its uid, its path on the computer, the name it is served under. Number 0 is the drive that the library is on |
| `file` | what a scan asks of a file that it meets, in one read: its length, its time, the number of what read it, its audio's key, its track |
| `pending` | a track that changed since the store was written: the track whole, as the store's row is to be, or that it is gone. Its number is never given twice |

Every library is opened with one set of [settings](#threads-and-files), a computer's own too, and a commit is on the disk when it is back. So no row is lost to a power cut, and a place in a file that was let go by one commit can be written over after it.

| Beside it, in the same folder | |
|---|---|
| `tracks-<n>.arrow` | the store, `n` its generation |
| `pack-<nnnn>.zpk` | the [packs](pack.md), from 0001 |
| `waveforms-<n>.small` | the small waveforms |
| `writer.lock` | empty. The program that writes holds an exclusive lock on it, which the system lets go when that program ends. A second writer is refused, `Held` |

`Keeper` writes them, on its program's one writing thread:

| | |
|---|---|
| `open` | gives the keeper and the library's `Rows`: the store read whole, its length and hash held to the row that names it, with each change in its place. A file of these names that nothing names is removed |
| `Rows` | a copy, which any thread may read: the tracks in the order of their uids. 43,669 tracks are the store's own bytes and a record each |
| `put(row, reader)` | takes in what was read of a file, inside a batch of the caller's, and gives the track the pictures that the library has of its sound. Says where they are, or that there are none and they are to be made. What the caller's row says of them counts for nothing. A place may have lost what it had: what then reads as null is made again |
| `keep(key, pictures)` | writes what was made of a **sound**, syncs it, and only then names it, in one commit, in every track that has the sound, each as it then is in the library. So a track that was read again, moved or removed while its pictures were made is not brought back as it was. `Gone` where no track has the sound any more, and nothing is written |
| `rows()` | the tracks as they now are. After an error a program has what it has from here |
| `settle(articles)` | the store written anew with every change, [as its page has it](store.md#the-track-store-beside-sqlite), and the files that are then named by nothing removed. Nothing where no track changed |
| `readSmall`, `readEntry` | one of them, or null where the place has not that sound's |
| Written over | only what neither the store in use nor a change names: a small waveform's place, and a pack behind its last entry. Room between entries is not won back; a pack is removed when nothing names it |
| Two tracks of one audio | share their pictures, and get new ones together |
| After an error | each track has the pictures that it had or those that it was to have, all of them whole. A commit that fails at its last step may have been made all the same, and a power cut may turn it: so what either state names is not written over, and no file of it removed, until another commit has gone well |
| The journal | is never removed. The first commit of a program, and the first after an error, writes over its head once more and syncs that before anything else: the disk may have it as it was, still to be rolled back, and the pages of the next commit in the same file would be taken for its own. One that is rolled back as a library is opened is kept too |
| A file that cannot be removed | stays until the next time, and is no error |
| A damaged database | `Unreadable`: each value is held to its kind and its bounds as it is read, and a change whose number does not rise ends the reading |
| A store that is not there, or not as it was written | `StoreDamaged`, and one of another form `AnotherForm`: the database is removed, and a new one made, whose first `open` removes the rest |
| A track that no store can have | a text that is not UTF-8, a path that is not well formed, stars that are not 1 to 5, or a number past its column: refused as it comes in, `InvalidRow`, with nothing of it written, so that it does not stop the others |

Tested with one write, new name, removal or sync after the other failing, of the files and of SQLite's own, once and for good, a failed sync losing what it was for or not, and then the power gone: with nothing there of what was not synced, with all of it but the first page of SQLite's files, and, in 1,500 runs, with any part of it. Each track has its old pictures or its new ones, the database is whole, and the next opening goes on. And with 1,500 databases damaged at one to four places.
And with 4,000 histories of commits, openings and power cuts in any order, each of which may fail.
The disk of these tests is a model. A page of 4 KiB is there whole or not at all, and a removed file's room is not given to another while the disk still has its name. SQLite does not say when it could not bring the journal's own name onto the disk: a power cut in the very first commit after that leaves a database half written. That is so for a library that came without its journal, and for one just made until a keeper was opened on it, which syncs the folder. A pull is not tried, nor a stick, nor the unit. On Windows a folder's names are not known to be on the disk: its sync is not tried there.

## Two modules

| Module | Holds | Imported by |
|---|---|---|
| `library` | create a library's file at the schema version this build knows; open one, check its identity and version; the fixed set of prepared statements; a write batch | the deck, the desktop |
| `library_admin` | migration, `VACUUM`, index builds after creation, filter evaluation, rotation, text search | the desktop only |

Creating is in `library` because recovery makes a library on a drive that
has none ([drive-library.md](drive-library.md)). The running player makes none. It creates at the one
version the build knows and never migrates: a file at another version is refused as
`unknown_schema`.

Two modules and not one whose second half the deck "does not call": the boundary is then
checkable, since the deck's build does not contain the code. Both are apart from the type
layer, which links no C.

## The thread that calls it

The owner: "the library thread should certainly be it's own thing". So on a deck SQLite runs on a
thread of its own. That takes the place of the disk thread in the rules here that were written before
it. Proposed with it; the deck agreed to the
thread and to its terms on drives and writes:

| | |
|---|---|
| A call is handed over | `submit` answers flying, full or refused; `turn` does one bounded piece, a statement's step or one commit; `take` gives a finished one's result. A caller never waits |
| Its memory | the asker's, untouched from `submit` to the result. A fixed table of calls in flight |
| Rows leave | as capped copies or values, never as a view into SQLite's memory |
| The disk thread still owns a drive's life | a database is opened only on a drive it has said is mounted, and closed when it says so, before any unmount. A pulled drive is the kernel's error on a call, told as the drive gone and not tried again |
| A write | only when the disk thread says that no load reads that drive |
| Given up | an asker's calls can be let go; a library that closes answers what is in flight |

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
| A **connection** is used from one thread at a time; the module itself holds no global state, so a process may hold several connections on several threads | the deck's SQLite is built single-threaded and it has one; the desktop's has one thread that writes its library and hands copies of the rows to the others |
| Open takes a path and opens exactly that file: no temporary files, never memory-mapped on the deck, an optional VFS name passed through | a page fault after a pulled stick is `SIGBUS`; the VFS name lets the deck later route I/O through its ring with no change of API |
| A connection's settings are set by open, by one function for every program, a drive's library and a computer's own alike: `journal_mode=PERSIST`, a journal size limit, `synchronous=FULL`, `fullfsync=ON`, `foreign_keys=ON`; the cache size and the file's growth step are the caller's | one way to open one; a caller sets none of these itself |
| Open checks `application_id` and `user_version` and refuses an unknown version by name (`unknown_schema`) | the deck never migrates |
| On the deck, open never writes, except the rollback of a hot journal, which SQLite forces. That is reported as its own outcome; on a read-only stick it is a refusal | |
| One database file a library, `.zlktr/library.db` on a drive | Drive layout ([drive.md](drive.md)): what can be made again from the audio lies in [packs](pack.md), and the [store](store.md) says where in them |

## Bounded work

| Rule | |
|---|---|
| A query is a prepared statement the **caller** steps, one row a step, into the caller's record: prepare and bind once, step, reset. No call loops over rows | the disk thread puts its page reads between steps |
| Each statement states its worst case in device reads a step, cold: one index descent and at most one table lookup | a step may never skip an unbounded number of rows through table pages. A hidden-row predicate is evaluated in a covering index, or with a cap on rows examined |
| Keyset only: from a key, along the sort's index, with a limit. No offset, no sort without an index | |
| A screen from a cursor `(value, id)` is two ranges, each one descent: `column = ? AND id > ?`, then `column > ?` | one row-value range, `(column, id) > (?, ?)`, is sought by the column alone and passes over every row of the cursor's value; for a rating that is thousands of index entries. Rows whose column is NULL need a range of their own ([tables.md](tables.md#gaps)) |
| A screen that comes back short returns the last key **examined**, not the last returned, and whether the range ended | the caller resumes where the examination stopped |
| What a screen holds is a `Listing`: the track and what is worked out as it is read | played this session, how many tracks its song has, how many notes, whether it has a row waveform |
| The capped copy of a `Listing` is a type of its own, made here from a table of caps the caller gives at compile time: fixed arrays of bytes, a length and a cut flag a text, and no slice | a deck's screen is published to another thread, and a slice into SQLite's memory dies at the next step. The caps are the deck's, a machine fact: proposed by the deck at title 128, artist 96, album 96, remixer 64, label 64, genre 32, version 32 bytes; a comment is not read for a screen |
| A statement fills the capped copy straight from its columns | no view is made first, and nothing is copied twice |
| `EXPLAIN QUERY PLAN` for every statement is a test, failing on a scan or a temporary B-tree | |
| A fixed set of statements, prepared at open and finalized at close. No SQL text from a caller at run time | |
| A write batch is one call that commits one transaction and returns what was written and its outcome. Its cost is stated as the pages it may dirty; its size is capped by the caller | the deck schedules the whole call |

## The SQLite build

Agreed between the desktop and the database module, 2026-11-21.

| Topic | |
|---|---|
| One amalgamation version for every program | 3.54.1 |
| Identical in every program: the options that change what SQL means or what a file holds | double-quoted strings off, `LIKE` not matching blobs, the foreign-key default, large files (the deck is 32-bit and a file may be several GiB), the greatest page size |
| Each program's own: options that change neither | threading, the allocator, temporary storage, WAL in or out (no library is in it; the deck refuses a WAL-mode file by name), memory mapping, extensions, shared cache, automatic start, memory statistics |
| Incremental blob I/O compiled in | assets read at an offset |
| One set of declarations for SQLite, here | no program keeps a second copy |

## What a drive's file may hold

Agreed with the desktop, so that every program and the standard `sqlite3` tool can open a
drive's file.

| Rule | Because |
|---|---|
| No object of an optional module: no FTS5, JSON, R-tree or other virtual table, and no trigger | a program built without the module could not open the file. A desktop's full-text index lives in a file of its own |
| No `ANALYZE`: no `sqlite_stat` tables | a plan must not depend on statistics one program wrote. A query that needs steering says `INDEXED BY` in the shared text |
| One function of `library` creates a library's file and fixes its page size, UTF-8, `auto_vacuum`, `application_id` and `user_version` | one way to make one, the deck's and the desktop's alike |
| One function of `library` opens a library, whoever writes, the desktop included: `PERSIST` with its size limit, `synchronous=FULL`, `fullfsync=ON` (on macOS a plain fsync leaves the bytes in the drive's own cache; with SQLite's own VFS it changes nothing elsewhere), `foreign_keys=ON`, the same growth step | one way to open one. It must handle the rollback of a hot journal at mount, which is a write; on a read-only stick that is a refusal by name |

## Sorting text: a sort key

Agreed between the desktop and the database module, in place of a collation. A
collation of our own would order titles rightly and leave the standard tools unable to use
or safely write those indexes.

| Rule | |
|---|---|
| Each sorted text column has a key column beside it: `title_key`, `artist_key`, `album_key`, `genre_key` | filled by whoever writes the row |
| One function here makes a key from text; its version is a value in `meta` | the fold: case, accents, width, numbers, leading articles |
| Each key is indexed `(key, id)`, binary, and **replaces** the `NOCASE` index; the text columns lose `COLLATE NOCASE` and their indexes | the keyset cursor is `(key, id)`; any tool reads and writes the index |
| A change of the fold means the desktop rewrites the keys. The deck never does | |

The fold is this library's to specify, with test vectors, small enough for the deck
([sort-key.md](sort-key.md)). It is built with no version and no list of the DJ's own articles. They are for stored keys, are proposed here, and come with them. The [store](store.md#the-columns-built) keeps no keys, and a deck searches [the texts](track-list.md#what-is-typed). The desktop reviews it from the DJ's side, the deck's
database position for the deck's cost.

**The articles travel with the keys.** The list of them is in the file's `meta`, beside the fold's
version: it made the keys, so it goes where they go. It is one text, its articles separated by spaces ("the die der les"), each folded
as a text is (steps 2 to 4), so one with a period or an apostrophe loses it. At most 16 articles and
256 bytes of text in all, to be read into a fixed field at open; a file with more is refused by name,
as an unknown version of the fold is. Two drives made with different lists order differently. When
the DJ changes the list the desktop rewrites a drive's keys, as for a new version of the fold; a deck
never does.

**Stored text is always valid.** A row with no key would fall out of every sorted view, so the writer
repairs a text before it stores it: each byte that is not UTF-8 becomes U+FFFD.

What the deck can carry, from the database module:

| Limit | |
|---|---|
| Tables | at most 32 KiB of constants, built at compile time |
| Work | constant a code point: a table lookup, never a search. No allocation; output into the caller's buffer |
| Outside the tables | a code point folds to itself, so CJK needs no table |
| A key | at most 64 bytes, cut at a code point's boundary. Titles alike in their first 64 folded bytes sort by id |
| Input | any valid UTF-8. Invalid UTF-8 is refused, never guessed at |
| Vectors, at least | a title cut inside a character at 64 bytes; a fullwidth digit; a leading article as a sort tag and as text; a combining accent against a precomposed one |

## What the deck's stick costs

Measured on the unit by the database module; they bound what a write batch may be.

| | |
|---|---|
| A commit | about 4 ms a page written |
| A sync | 3.6 ms |
| Eight plays with their tracks' counts | 205 ms |
| Eight plays alone | 81 ms |
| A stall behind any write | 1 to 6 s |

Decided in the deck, and binding on how the deck calls this module, not on its API: a stick is
written only while every loaded lane holds enough audio resident ahead, so the
worst write and a page fit inside what is guaranteed ahead (the deck's `spec/storage.md`). Agreed
by the desktop (2026-11-22), as the database position proposed: on a drive a counted play
writes its `play` row alone, and a track's `play_count` and `last_played_rev` are worked
out from `play` in a lull or by the desktop.

## Refusals it brings

Words `Refusal` gets with the module, each with a number not used before: a schema version this
build does not know, a file that is no library's (not SQLite's, or with another `application_id`), and
a fold version this build does not have.

## Learnt

From the module that was taken out, in tests on a Mac; nothing ran on the unit.

| | |
|---|---|
| A file that is no library, or is of another version | is refused after its first read, so a hot journal beside it has been rolled back by then, whoever's it is. SQLite writes one byte into an empty file on a Mac's FAT or exFAT as it opens it for writing |
| `fullfsync` | is set before the first read, as that may roll a hot journal back |
| Three syncs stay a plain fsync on macOS whatever is set | a hot journal's own before it is played back, the directory's, and that one byte's. A later full sync carries the last two to the drive before the database is written. The first matters only for a journal left on the same Mac by a program that did not ask for full syncs: a power cut during its rollback could leave the database half restored |
| A hot journal rolled back at open | is `ReadOnly` on a connection opened for reading, and silent on one opened for writing. It is to be an outcome of its own |
| A drive in WAL mode | on a build without WAL is refused as no database; a build with it turns the file to `PERSIST` at open, which is a write. It is to have a word of its own |

## To measure

A second thread's reads of a stick that the disk thread reads too. Whether `sqlite3_deserialize` works in
the deck's build, which is assumed. The open's cost on the unit, a drive's page size against its journal limit and growth step,
`auto_vacuum`'s choice, and the signing key and articles read at open.
