# The library in a web page

Status: Proposed.
Source: none yet.

The library's code and its database, built for WebAssembly and run in a web page's worker, so that a page shows and edits a library by the same rules as a desktop. This page has
what Core builds and what the page's own program gives it. Where the files are kept, how a library is fetched and sent, and the pages are the
[server's](../../../zlktr-server/docs/README.md). The steps are in [the plan](../plan.md#the-library-in-a-web-page).

## Implements

None. What a library is, its [tables](tables.md) and its [database](schema.md) are their own pages'.

## Interfaces

### The artifact

| | |
|---|---|
| Made by | `zig build web`: one file, `zlktr_web.wasm`, for `wasm32-wasi` as a reactor, ReleaseSmall |
| Its root | `src/web/`, a module of its own which `src/root.zig` never reaches, as it links C |
| SQLite | one copy of its source, 3.54.1, for every program that has the library. The options that differ for a page are each program's own: threads, memory, temporary files, the log written ahead, the system under it. None changes what a statement means or what is in a file |
| Imports | the file calls below, and nothing else: no clock, no random bytes, no call of WASI |
| The table of what it exports | `Abi.zig`, which imports nothing. The root is checked against it as it compiles, and the artifact's own list of imports and exports after |
| For the page | TypeScript made from that table and from the layout of [the records](records.md), and checked against their vectors. None is written by hand |

### What the page gives it

| Call | Does |
|---|---|
| `open(name, flags)` | a file by its name, as a number. None is temporary: those stay in memory |
| `read(file, ptr, len, offset)`, `write(…)` | at an offset, which is an `f64`, exact to 2⁵³. What a short read lacks is filled with zeros here |
| `size(file)`, `truncate(file, size)`, `close(file)` | |
| `exists(name)`, `delete(name)` | |

Each call has ended when it returns. A lock does nothing, as one worker has the files. A time that a record carries is an argument of the call that makes it.

### What it exports

| Call | Does |
|---|---|
| `zlktr_abi_version()` | the version, from `build.zig.zon`. A page refuses an artifact that it was not made for |
| `_initialize()`, then `zlktr_start()` | the reactor's start, then SQLite's, with its memory |
| `zlktr_in_ptr()`, `zlktr_in_cap()` | the one region that the page writes a request in: a name, an edit's arguments, a batch |
| `zlktr_out_ptr()`, `zlktr_out_len()` | the one result |
| `zlktr_open_replica(name)` | a library that was fetched whole. It is a third kind of opening, beside a drive's and a computer's own |
| `zlktr_lists(cursor, limit)`, `zlktr_list_tracks(list, cursor, limit)` | rows after a key, as records in the result, with the last key looked at and whether that was the end |
| `zlktr_edit_…`: make, rename, move, add, remove, reorder | begins the edit that waits, or adds to it. Sort keys and places are worked out here |
| `zlktr_batch()` | the edit that waits, as one batch of changes, in the result |
| `zlktr_commit()`, `zlktr_rollback()` | that edit kept, or undone |
| `zlktr_apply(batch)` | a batch that was fetched, put in. Only while no edit waits |

Each gives a code of one closed set, which is only ever added to. None gives text to be read.

## Behaviour

| | |
|---|---|
| A copy and at most one edit | the page's copy is the library as the server has it, and one edit in a transaction left open. So it never joins two changes: that is a desktop's |
| An edit refused, as the library has moved on | it is undone, what came since is put in, and the same edit is made again from its arguments |
| How long a view lasts | the result, until the next call into the module; the request, until the call that reads it returns |
| Memory | SQLite has one block of a fixed size, and no allocator is under it. So the module's memory does not grow, and the page's view of it stays good. The page looks at that before it uses one |

### Sealed files

A library is [sealed](link.md) before it leaves a computer, with ChaCha20-Poly1305, and opened in the page by this module, never by the page's own code.

| | |
|---|---|
| A snapshot | each of the database's pages is sealed by itself. Its nonce is made of the page's number and the snapshot's generation, so one can be fetched and checked without the rest |
| A batch | is sealed whole, as it is put in whole |
| Where a page is opened | in the file layer, as it is read |

## Limits and budgets

| Limit | Value |
|---|---|
| SQLite's memory | 8 MiB |
| The module's memory as it starts | 24 MiB in the trial, still to be tuned |

A trial of the target with a narrow table of 43,669 tracks read a page of 20 rows in 0.3 ms, on an Apple M1 under Node with its files in memory, and 14 reads of the file, in an artifact of 693,172 bytes, or 291,834 compressed. Freestanding WebAssembly does not do: Zig has no C library for it, which
SQLite's source needs. As a reactor, `wasm32-wasi` leaves no import of WASI's. How the trial was made is the server's.

## How it is checked

None yet. To come: the same root tested as an ordinary program, its file calls written in Zig; the artifact's imports and exports against the table; a library opened in the real artifact under Node, by one
script with no dependencies; each statement's plan; a batch made in the artifact put into a desktop's library, and the other way.

## Open

| Open | Settled by |
|---|---|
| The key that a page opens a sealed library with, and with it whether the page's copy is kept sealed. The key that signs for a library cannot encrypt, and is on one desktop | this library and the server |
| How a replica is opened: `journal_mode=PERSIST`, as a drive's, and `synchronous=NORMAL`, as one that is lost is fetched again | the desktop and the deck program, whose database has the same source |
| SQLite's options in a page | the same |
| What a change carries | [two libraries kept alike](library.md#7-two-libraries-kept-alike) |
| Several tabs: a file is one worker's alone. Proposed: one tab has the copy, and the others say that it is open elsewhere | the server's page |
| What sealing costs a page, for each 4 KiB read, and in the artifact's size | measured at the first step |
| Pages read by ranges: 14 reads for one page of rows, one after another over a network, are too slow with nothing read ahead or kept | measured at the last step |
| How the artifact is published. Put off while the server is a development build, which makes its own from a checkout. An image `FROM scratch` that holds the one file is the likely form | the owner |
| Who writes the first step. Offered: the server's line of work writes it on a branch of this repository and hands it over | the owner |
