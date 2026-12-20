# The library, 9P and the file path across the projects: an audit, and the work it proposes

**A reading and a proposal, documents only.** Nothing in `src/` of any project was changed
for it. The owner asked (2026-12-16) for one session to take the library and its database,
9P, the metadata's storage format and the workflow of files on the XDJ-XZ, to see where all
of it stands across the projects, to find what is written twice and what is vestigial, and
to arrive at "a single library, with data types defined once and used consistently in the
API we provide". This is that reading. It was taken on 2026-12-16 by that session, by
reading the code and not the documents, at `zlktr-core` `632f4e2`, `zlktr-xz` `bedd34a` and
`zlktr-desktop` `20cfde1` (both consumers' `core.lock` naming that core). Core's and the
desktop's local checks passed there (core: 658 tests); `zlktr-xz`'s were not run, and
nothing was measured. A line reference is to those commits.

It is on a branch `wip/…` and is not merged: the owner has not read it. Where it disagrees
with another document here, that document is the stale one only where this one says so.

Paths: `core:` is this repository's `src/`, `xz:` is `zlktr-xz`'s `src/deck/`, `dt:` is
`zlktr-desktop`.

## Where this stands, for whoever picks it up

| | State |
|---|---|
| Built by this session | nothing. No branch of any project holds code of its |
| Written | this document |
| Taken over | the library ([library-plan.md](library-plan.md)), 9P ([ninep-plan.md](ninep-plan.md)), and in `zlktr-xz` the Disk and library and the Network lines of its board. Those rows on the board were not yet marked with a session: a session that continues this takes them in its first commit there |
| Hand-overs received | from the sessions that held the library, 9P, the 9P and network audit, and the deck's disk and library line: each reported nothing off its repository's `origin`, and no decision of the owner's that is not already written in [library-plan.md](library-plan.md), [ninep-plan.md](ninep-plan.md) or [open.md](open.md) |
| Agreed with the session planning the deck's controls and screen refactor | the browser's and the library's behaviour, the listing and its scene are this line's; how a control or a touch reaches them, and the step that holds the selection, are that one's. Its navigation takes a page through an interface, [below](#the-browsers-page-as-the-controls-take-it), and keeps today's `browser.View` behind one adapter until the row type here lands |
| Waiting on the owner | [the questions](#for-the-owner) |
| Next, needing no answer | [the consolidation](#the-consolidation-in-order), core first |

## The topology

```
                    zlktr-core: no I/O, no allocation, no clock
  ninep: codec, pairing (CPace), pairs, server, client, opening, link, seal
  discovery, mdns, listing, files.{op,flights,whole}, ctl, record, model.device
  audio.{header,pcm,flac,convert,waveform,picture}, tags, serato, audio_key, sortkey
  model.{library,points,grid,marks,waveform}, settings, config_file, ids, units, refusal
  zlktr_library (its own module, links SQLite): the schema's text, create, open

  THE DECK (zlktr-xz)                              THE DESKTOP (zlktr-desktop)
  net thread: 9P server, TCP 564, 2 connections     tasks on std.Io
    tree: "/" and "device", read-only                9P server, TCP 5640, 8 connections
    Pairs(4) in memory; shows the code                 tree: /device, /lib/<16 hex>/audio/<path>,
    discovery over its own sockets                      read-only; one shared folder, any file
  disk thread: Files (drives on io_uring,             9P client: pair by code, list, fetch
    a peer through link.Client), the navigator,      Pairs(4) in memory
    the loader, the arena's pages, waveforms         desktop.conf; no scan, no library, no database
  helper thread: mount, getdents, statx
  controls and draw threads read published values
  deck (audio) threads read arena pages by atomics
```

The deck shows a code; the desktop connects to it and pairs; both keep the one key; the deck
then connects to the desktop and resumes with it. The deck has no way to pair outward.

A file on the unit: a stick's uevent or a found desktop, then the navigator (`xz:disk/browser.zig`)
lists through `Files` into core's `listing.Page`, published as `browser.View`; LOAD names a
`Chosen{source, path}`; the loader (`xz:disk/Loader.zig`) reads it, parses with core's `audio`,
finds the picture and Serato's marks with core's `tags` and `model.marks`, decodes and converts
with core's code, fills the arena and builds core's waveforms, and publishes what a lane holds.
A peer's file takes the same code but for the volume and the root (`"lib"`).

## What is there, and what is not

| | State, read from the code |
|---|---|
| The library's database | SQLite 3.54.1, the schema's text (18 tables, equal to `spec/schema.sql` by a test), `create`, `openDrive`, `openLocal`, the identity and version check. **No code reads or writes a row of any table.** No statements, reader, batch, migration or `library_admin` on `main`; a synchronous draft is the branch `library-wip` (`fdbdcb2`) |
| The rows as types | `core:model/library.zig`'s `Library`, `Root`, `File`, `Track`, `Stem`, `List`, `Tag`, `Session`, `Play`, `Listing`, `Note` are imported by nothing in any project; only `Point.Where` has a user. The schema's text and these types are two definitions with no test tying a column to a field |
| The consumers | neither `zlktr-xz` nor `zlktr-desktop` imports `zlktr_library`, `model.library`, `sortkey`, `audio_key` or `tags.texts`. The desktop's build takes only core's `src` at `src/root.zig` (`dt:build/core.zig`), so it cannot link the database module as it stands |
| The container and the track store | documents only ([spec/container.md](spec/container.md), [spec/store.md](spec/store.md)): no codec, no `AssetKind`, no vectors, no tools |
| A grid or an analysis kept | nowhere. `Grid` and `Marks` are made in memory from Serato's tags at a load |
| 9P's machines | one copy, here, and sound: every project runs core's codec, pairing, seal, client, server and link |
| What is served | the deck: the root and `device`. The desktop: `device` and a folder's files. Neither serves `ctl`, a database or anything writable; [spec/tree.md](spec/tree.md)'s "every device, the same tree" is a draft the code does not meet |
| Writes over 9P | the client has `write` only: no `create`, `remove` or `wstat`. Both hosts refuse every write `read_only` |
| A play reported | the deck's side is in `zlktr-xz` (`xz:net/plays.zig`, `threads/Disk.zig`, `disk/Loader.zig`) and only a machine test sends one; no holder serves a `ctl` to take it |
| The file browser on the unit | built: sources, folders, pages, LOAD, eject. A row is a name and `DIR` or `FILE` |
| A track's text on any screen | none: no title, artist, tempo, key or length is shown anywhere, on either program |
| The desktop's library | none: one folder served raw, its "library" a hash of the folder's path made at each start |

## One thing defined several times

Each row is a concept with more than one definition, and the single definition proposed.

| Concept | Definitions today | Proposed |
|---|---|---|
| A uid as 16 hex digits | made or parsed by hand in `core:ctl.zig`, `ninep/server.zig`, `ninep/opening.zig`, `discovery.zig` (twice), `xz:net/plays.zig`, `xz:disk/Loader.zig`, and about a dozen places in `dt:src/app` | `ids.Uid.text` and `ids.Uid.parse`, as `AudioKey.text` already is |
| A file's version | `files.op.Opened.version` u64; `listing.Entry.version` u32; `ctl.Played`'s u32. A drive's open gives the modified time in nanoseconds, its listing the time in seconds cut to 32 bits, the desktop's qid the seconds clamped: the same file has two versions on one deck | one function from a file's times and size to one width, here; every producer calls it |
| A path and a name | `files.op.wellFormed` (a name to 765 bytes, bytes not UTF-8 allowed, a leading `.` allowed); `ctl`'s own rule (UTF-8, no leading `.`, no cap); the desktop's (`dt:src/app/net/Serve.zig`: 1,024 in all); the deck's cap of 4,096 (`xz:config.zig`); `file.path` TEXT in the schema though a path is bytes ([open.md](open.md), O26) | `wellFormed` the one rule, one cap in `constants`, `ctl` and the desktop calling it |
| A hidden name | a leading `.` judged in `xz:disk/browser.zig`, `dt:src/app/net/Serve.zig` (twice) and `core:ctl.zig`; `listing.Page` leaves it to its caller | `listing.hidden(name)` |
| The served tree's names | `lib`, `audio` and the 16-hex library built in `dt:src/app/net/Serve.zig` and parsed back as text in `xz:disk/browser.zig` and `xz:disk/Loader.zig`; a third copy in the desktop's test controller | constants and one builder and parser of such a path, here |
| The root and `device` of a served tree | `xz:net/tree.zig`, `dt:src/app/net/Serve.zig`, `dt:src/app/net/testing.zig`: the qid, stat, walk, open and read of a fixed node, and the `Device` record's filling, three times. A `device` file's qid differs between the products, and the two judge an open's mode differently | a host of fixed nodes here, given a table at compile time, that a program's host embeds; the record filled from what the program gives and core's constants. `zlktr-xz`'s board already names it as the next piece to move |
| A listing's entry as sent | `listing.put` on the deck's drive; the desktop encodes its own stat to carry a qid's path and time | `listing.put`, with those fields if they are wanted |
| The pairing glue of a host | forwarding to `Pairs` with the time and the random bytes, in `xz:net/tree.zig` with `threads/Net.zig`, `dt:src/app/net/Serve.zig` and its test controller | `link.Server` takes `Pairs` itself |
| Reaching a peer and resuming | `xz:threads/Disk.zig` (nine fields) and `dt:src/app/net/Outward.zig` | one machine here: none, connecting, opening, attached, waiting; the program makes the connection |
| A session seen as a volume | `xz:files/Files.zig`'s peer half; `dt:src/app/net/Remote.zig` | one piece here over `link.Client` and `files.op`; `zlktr-xz`'s net spec names it for core |
| A refusal turned into a fault or a word | `xz:files/Files.zig`, `dt:src/app/net/Outward.zig`; `xz:disk/volume.zig`'s own `Refusal` beside `core.Refusal`, which has its cases; the words made in `core:scene/decks.zig` and again on the desktop | one mapping and one table of words here; the drive's refusals `core.Refusal`'s |
| Text of a fixed size | `listing.Name`; `xz:disk/lane.zig` `Name`, `xz:disk/volume.zig` `Name`, `xz:disk/browser.zig` `Path`; `dt:src/app/State.zig` `Text` | `listing.Name`, with a constructor that cuts at a character |
| A browser's row | `listing.Page.Row`, copied to `xz:disk/browser.zig` `Row` (to cut a name to 64 bytes), copied to `scene.browser.Row`; `model.library.Listing` shares the word and nothing else | one row type here that a listing and a library's page both fill ([below](#the-browsers-page-as-the-controls-take-it)) |
| A drive's state in words | the INFO tab's table (`xz:threads/screen_model.zig`) and the browser's three kinds (`core:scene/browser.zig`), which shows a checking, mounting, leaving, refused or stuck drive as `EMPTY` | one table from one enum |
| Numbers of the wire | `msize` 64 KiB (the deck), 128 KiB (the desktop's server), 1 MiB (`constants.ninep.msize_asked`, the desktop's client alone); the ports 564 and 5640, neither in `constants`; the keys' capacity 4 and discovery's shape, each written twice | `constants` |
| A `played` line | parsed here (`ctl.zig`), written by the deck (`xz:net/plays.zig`), whose only check is to call the parser | `ctl.writePlayed` beside the parser |
| The settings' file | core's `config_file` and `settings` on the deck; the desktop's own parser of the same form with the opposite rule for a bad line (`dt:src/app/Store.zig`) | core's codec with a table of the desktop's, once a row can hold text |
| An offset and a length | `audio_key.Region`, `audio_key.Window`, `tags.Span`, and [spec/store.md](spec/store.md)'s proposed `Span` | one |
| Audio's facts | `audio.Header` with `pcm.Info`, `flac.Info`, `mp3.Info` against `model.library.File` with `enums.Container` and `Encoding`: the first cannot make the second (no WAV from AIFF, no channel count, no bitrate) | with import (L11): the header gives what the row needs |

Portable logic kept in the deck by its imports alone, to move here with those as parameters:
the navigator (`xz:disk/browser.zig`, held by `board`'s sockets), the settings' keeper
(`xz:disk/preferences.zig`), the loader's decoding (`xz:disk/decode.zig`, held by a clock and
one number), and what a load says (`xz:disk/lane.zig`).

## Vestigial

| | |
|---|---|
| Reached only by a test | the deck's play report, whole (`Request.played`, `Disk.counted`, `Loader.played`, `net/plays.zig`); in the desktop `Remote.readPath`, `Remote.close`, and `Remote.uname` with no caller at all |
| Exports here with no caller in any project | the `model.library` rows but `Point`; `model.waveform.Overview` and `Row`; `constants.waveform.detail_chunk_rows`; `AudioKey.text` and `shard` (the layout before the container); `units.BeatNs` and `FrameNs`; `enums.Hide`, `Hidden`, `KeyAlgorithm`, `OnAir`; `ninep.header`'s `decodeReadReply`, `decodeTwriteHeader`, `encodeTwriteHeader`, `decodeHeader`; `Client.restart`; `mdns.Message.decode`; `Play.counts`; `Device.decode`; `Peer.binding`; `constants.drive.directory`, `database`, `incoming_directory`. Some wait for the library and are not for deleting: each is to be given its caller or removed when the library's shape is settled |
| Written and never read | `browser.Row.bytes`, `browser.View.fault` (the screen says one sentence for every fault), `Device`'s `tree_version`, `schema_version`, `batch_rows`, `changes_rows`, `write_ahead_ms` (0 on both products) |
| A draft against tables that may go | `library-wip`: about 2,000 lines over `file`, `track`, `track_file` and `asset` |
| Stale here | [spec/wire.md](spec/wire.md) (the seal and the record are built; a read's data is copied); [spec/tree.md](spec/tree.md) line 22; [spec/ninep.md](spec/ninep.md)'s "eleven bytes" read and its "to measure" list; [ninep-plan.md](ninep-plan.md)'s "Where this stands" (retired sessions, a deleted branch) and its gaps saying nothing is sealed or measured; [spec/device-state.md](spec/device-state.md)'s "nothing here is in code"; [spec/model.md](spec/model.md)'s "Not here yet"; [design.md](design.md)'s layout; [plan.md](plan.md) steps 20 and 26; [open.md](open.md)'s W13 (it landed) and its word that `library-wip` is not on `origin` |
| Stale elsewhere | `zlktr-xz`: its board's `Peer.forget`, its `device` and core-`main` rows, the play row's "not built"; its library spec's "What the deck needs" and `config.library`; its screen spec's "once core has it". `zlktr-desktop`: its architecture's scan, library thread and track list in the present tense; its net spec's `played` grammar |
| Whether a thing is built | said in six documents here, against [README.md](README.md)'s rule that only [plan.md](plan.md) says it; the schema's findings in three (tables.md, review-shared-specs.md, library-plan.md); the owner's questions in three (open.md, library-plan.md, container.md) |

## Specs that disagree

| | |
|---|---|
| The catalogue | [spec/store.md](spec/store.md) removes `file`, `track`, `track_file` and `asset`; [spec/container.md](spec/container.md) and the schema in code rest on them. The store is "named by one row" of a table it does not name |
| The store's numbers | its profile is unsigned whole numbers; `gain_mdb` and a wall time are signed |
| Sort keys | stored as `*_key` columns (schema.md, sort-key.md); not stored, folded at a search (store.md) |
| A detail chunk | 1,024 rows (`constants`), up to 4,096 bytes (container.md), 1,022 rows and a hash in a 4 KiB block (library-plan K2, agreed with the deck) |
| An edited grid | the grid's asset (tables.md); a `grid` table (library-plan S3); a `grid` row (sync-records.md). The schema has none |
| `list_track` | keyed by list and track in sync-records.md, by list and position in the schema: a track twice in a list cannot be sent |
| A play's rule | a setting in tables.md; a constant in code, by the owner's word |
| A deck's capped text | title 128 and artist 96 (schema.md); 64 each (library-plan) |

## Real time

No deck thread calls into `Files`, the loader, the navigator, the mounter or the network: it
reads the arena's pages by atomics and one published value a load. The network and disk
threads are of the default class on the program's cores, with no allocation and no lock
found in their path. What was found:

| | |
|---|---|
| A random source that fails | `xz:threads/Net.zig` and `Disk.zig` try again for ever on any error, holding a core |
| Work before proof | each `Tauth` costs a scalar multiplication on the network thread from a host that has proved nothing; bounded by two connections and the proving time |
| The seal on the disk thread | the thread that fills the arena pays it for every page from a peer, and copies what [spec/wire.md](spec/wire.md) says is not copied |
| A page turned | the navigator lists the whole directory again for each page, on the helper, behind a stick that takes one op at a time; a load of the same stick waits behind it |
| An assert | `Files.put` asserts its queue has room |
| A peer that stalls | holds a lane for the drive's 10 s; the deck's sockets have no keepalive, the desktop no read deadline |
| A server of one | the deck's server answers one request a connection: a limit the day it serves `lib` or `ctl` |
| The desktop | blocking calls on the owner's task (opening the share, saving, the networks each second); a directory's whole listing allocated a fid; a version by seconds alone |

## Gaps

| For | Missing |
|---|---|
| A prepared stick, end to end | an MP3's audio key (C5); readers for M4A, ID3v1 and APE; import from a header and tags to rows (L11) and what it needs (a key's number from its text, a rating's case, a Serato cue's colour and name, which are read and dropped); a scan's reconciliation (L12); every statement; the container; the store; a tag writer (L15); the test of a path's bytes between macOS and the deck's exFAT (O26), before any real drive is written |
| The unit against the desktop | no test meets the real server: the desktop's tests run against a controller of their own whose tree and capacity are not the deck's. The one sitting at the unit was at older commits and took no number (ninep-plan H5) |
| Several peers | one peer volume and one link on the deck; only a desktop is reached; no pairing outward |
| Keys across a restart | kept in memory on both sides; no record, place or forgetting designed |
| IPv6 | core is ready; both programs open IPv4 sockets alone |
| The library over 9P | no `query`, `changes`, `apply` or `library.db` on either host; no record but `Device` |
| The page (WebAssembly) | the module's tests compile for `wasm32-wasi`; no surface, no open from bytes |
| The browser on the unit | no order but bytes (folders among files, case kept); every file listed, an unplayable one found at LOAD; no track's text; no search and no way to type; a drive's states shown as `EMPTY`; no full, read-only or unchecked drive read at all; the peer's `<16 hex>/audio` levels walked by hand |

## The browser's page, as the controls take it

Stated to the session planning the controls' refactor, and taken by it as the shape its
navigation is built against; not fixed until the owner answers C9.

| | |
|---|---|
| A page | a generation; a state (loading, ready, failed, with the fault or refusal itself); a count where it is known; whether there is a page before and after. A library's page is a cursor by key, so no total and no ordinal beyond the page |
| A row | a kind (source, folder, file, list, track); a name to show; a token to hand back for enter or LOAD; columns a track fills and a file leaves empty (artist, tempo, key, length, an overview's place); the actions it offers (enter, load, eject, later others) |
| A source's row | its drive's state as one enum |
| Memory | rows of a fixed size, the caps given at compile time; nothing borrowed across threads. The controls keep the generation, the selection and the scroll, never the page by value |

## The consolidation, in order

Each is a branch here first, then the consumers adopting it and deleting their copy in the
change that moves `core.lock`. None waits on the owner.

| | Piece | Deletes |
|---|---|---|
| A1 | `Uid.text` and `parse`; `ctl.writePlayed`; `listing.hidden`; one path rule and cap; the wire's numbers in `constants` | the hand-made copies listed above |
| A2 | one file version | the three widths |
| A3 | the served tree's names, and the host of fixed nodes with the `Device` record filled | `xz:net/tree.zig`'s and the desktop's and its test controller's copies; then the desktop's tests can meet a tree that is the deck's |
| A4 | `link.Server` taking `Pairs`; `link.Client`'s initialisation as a function (the desktop sets its fields by hand) | the glue |
| A5 | the reach, and a session as a volume | the peer half of `Files`, `Outward`'s policy |
| A6 | the navigator here, over its sources; a listing kept across pages; the row type and the drive's one table | `xz:disk/browser.zig`'s machine, `browser.Row`, the two word tables |
| A7 | the stale documents above put right, and build state said once | |

Then, on the owner's answers: the store's reader and writer (C9), the schema's sitting (C1,
C6), import, the scan, and the statements, as [library-plan.md](library-plan.md) orders them.

## For the owner

| | Question | Recommended |
|---|---|---|
| 1 | C9 of [library-plan.md](library-plan.md): is the Arrow store the whole catalogue of tracks, and is it an entry of a pack or a file of its own under `.zlktr` | the catalogue; a file of its own, so that any Arrow reader opens it by its path |
| 2 | The play report on `zlktr-xz`'s `main` ([open.md](open.md), W13): it stays, or its six commits are reverted | stay, since both ends of it are wanted; it is dead code until a holder serves `ctl` and the controls meter a play |
| 3 | `zlktr-server` has no remote and is in no umbrella: its library, sync and web client specs and its WebAssembly spike are on one disk. The old project is the same, and six of its notes (container, database, remote, stick, streaming, drag) are cited by name from here | a repository for each, or the notes brought here before the old project is retired |
| 4 | Whether the consolidation above goes ahead before 1 is answered | yes |
