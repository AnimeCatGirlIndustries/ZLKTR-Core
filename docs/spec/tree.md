# The device tree: one 9P tree a device serves

The device API uses a 9P2000 file tree. See the [codec](ninep.md), [model](model.md) and [device state](device-state.md).

**Proposed, but for three nodes.** Built: `device` on the desktop and on the deck, and
`lib/<library uid>/audio/<root>/<path>` on the desktop, read only (`<root>` with
the desktop's next change: until then it serves one folder, at `audio/` itself). Core parses
and writes `ctl`'s `played` line ([ctl.md](ctl.md)) and no device serves `ctl`. Every other node, the three
kinds of file as a rule for them, and the deck's rules below describe what is to be built:
read each present tense here as the proposal.

## The protocol

| Topic | |
|---|---|
| Dialect | 9P2000, the original, all thirteen requests and nothing added ([wire.md](wire.md#9p2000)). Its error is a string, so a refusal travels by its word |
| Pairing | `Tauth` carries CPace; an attach that is not paired fails `not_paired` ([ninep.md](ninep.md#pairing)) |
| Sealing | every message from `Tattach` on crosses inside a sealed record ([ninep.md](ninep.md#the-seal)) |
| Not used | `remove` outside `incoming/`; `Twstat` is refused everywhere (its word is to choose); links, modes and owners mean nothing and are fixed |
| Transport | TCP. `msize` never below `constants.ninep.msize_min`; what each device asks for is its own ([wire.md](wire.md#9p2000)) |
| Who serves | every device, the same tree. The desktop is a client of a deck; a deck may be a client of another device. Ports and advertised endpoints are [discovery.md](discovery.md#scope)'s (draft, O35) |
| Discovery | automatic local discovery and service announcements, with the shared record and lifetime contract in [discovery.md](discovery.md) (draft, O35). Application traffic remains on TCP/9P |
| Version | `version` negotiates `9P2000`; `device` gives the tree's version and the schema's. A client refuses a device it cannot speak to, by name |

## Three kinds of file

Every file in the tree is one of these.

| Kind | Is used by | Example |
|---|---|---|
| **Value** | read it: the current value, whole, from offset 0 | `device`, `state` |
| **Request** | open it, write one request, read the answer on the same fid, clunk. Each open is its own conversation | `query`, `changes`, `apply` |
| **Bytes** | read at an offset, write at an offset: an ordinary file | `audio/...`, `library.db` |

Two files are neither: `ctl` (write a command a line) and `events` (a read waits until there
is something to return).

A value or an answer holds **records** ([wire.md](wire.md#records)). Commands and settings
are text, one a line. An error is 9P's own `error` reply whose string is a `Refusal`'s word
([model.md](model.md#refusals)).

## On the deck

Checked with the disk subsystem, which owns the disk thread.

| Rule | Because |
|---|---|
| The server is a thread of its own, not the disk thread: it accepts connections, runs the connection machine, reads the published tables for `state` and `events`, and hands the disk thread requests (a chunk to write, a query, a file to read) | the disk thread stays the one thing that touches a stick and the database |
| `ctl`'s `load`, `unload` and `preview` go where the same act from the screen goes (the controller, then the disk thread), never straight to the disk thread ([device-state.md](device-state.md#a-remote-command)) | two askers would race for a lane |
| `query` and `changes` run on the disk thread under the browser's own bound: one screen along an index a request, and a cap on rows examined | a query with much hidden must not hold the thread |
| A screen may come back short, with the cursor to continue from | the cap above, the deck's, **to measure** |
| Rows written to `apply` go in batches of at most the deck's `batch_rows`, read from `device`, each one commit the disk thread schedules; a larger batch fails `batch_too_large` and the sender splits it | a commit is one stretch the disk thread cannot break off |
| `library.db` is read whole and consistent: a deck reads it between its own commits, checked by SQLite's change counter | [wire.md](wire.md#records) |
| `clock` sets no system clock: the deck keeps the offset from its monotonic clock and dates the running session's anchor once | |

## The tree

```
/
  device                 value    Device: uid, kind, name, program, tree version, schema version, batch_rows
  state                  value    the device's state (device-state.md)
  events                 stream   a read returns the events since the last; with none, it waits
  ctl                    command  one command a line (below)
  settings               bytes    the settings in force as deck.conf text; a write stages a configuration
  jobs                   value    one record a job: kind, state (waiting, running, done, failed), done and to do, first error
  lib/
    <library uid>/
      info               value    LibraryState (model.md)
      library.db         bytes    the library's database, read whole for browsing; read only
      query              request  rows, a track, lists, sessions, plays, matches (below)
      changes            request  write "since <rev>"; read the rows written after it
      apply              request  write a batch of rows; read what conflicted and the rev taken up to
      audio/<root>/<path>  bytes  the library's audio files, by their root's name and their
                                  path below it (A path to an audio file, below); read only.
                                  As they are, or converted to a deck's page form under
                                  the same name (audio-form.md)
      analysis/<hh>/<key>.anl  bytes   analysis files, until the container decision (O10)
      incoming/<name>    bytes    files being sent to this library (below)
```

An attach names the device's tree, or a library's uid as text for that library's directory
([ninep.md](ninep.md#the-server-machine)). Nothing outside a library's roots can be named,
and nothing in the tree is the host's own file system.

### A path to an audio file

`lib/<library>/audio/<root>/<path>`. The desktop serves its library so: a library there has
several roots, the folders a person added.

| Part | Is |
|---|---|
| `<library>` | the library's uid, drawn once and kept with it: another computer that is given the library serves it by the same |
| `<root>` | the root's name, its folder in the listing of `audio/`: given when the root is added and kept, so neither a restart, a disk's return nor another root's coming or going changes it. A name by `files.op.isName`, not hidden, valid UTF-8, that no other root of the library has. A library of one root has the folder too: without it a second root would change every path |
| `<path>` | the file's path below the root, as the file system gives it, `/` between names |

The whole of it, from `lib/`, is held to `constants.files.path_bytes`, since that is what a client
holds a path in: 4,069 bytes are left for `<root>/<path>`. A file whose path is longer is not
served and is never served cut.

The path is a name for the wire, not what a file is. A root removed leaves its name free, and
another added later may take it: the same path is then another file. So who holds the library
turns the name into the root's uid as it takes a path, and a store keeps the root's uid and the path
below it, as a `file` row does ([tables.md](tables.md)).

Who holds a path of another device's keeps it with the file's version. For a file without a row in the
library, one found there at another version is said to be changed, never taken for the one that was
meant. A track with a row is known by its row, not by its path: what writes a tag into its file, a
play count among them, moves the version and leaves it the same track. Proposed, with the rows.

### `ctl`

One command a line; the write succeeds or fails with the refusal's word.

| Command | Does |
|---|---|
| `load <deck> <library> <track>` | as a load from the deck's own screen. Succeeds when the load is *opened*; readiness arrives as a `deck` event. Refusals as [device-state.md](device-state.md#a-remote-command) lists them, or the disk thread's own |
| `unload <deck>` | takes the item off |
| `preview <deck> <library> <track> <frame>` | plays it on the deck's utility lane; refused `heard` on a deck that is heard |
| `eject <library>` | asked of a library: its decks unloaded, writes flushed, unmounted; succeeds when it may be pulled |
| `scan <library>` | a job: walk the roots, index what is new, find what is gone ([import.md](import.md#what-a-scan-found)) |
| `commit <library> <name> <hash>` | a file in `incoming/` is whole: verified, synced, moved into place (below). The one way to commit |
| `cancel <job>` | |
| `clock <ms>` | the wall time now, from a device that has a clock: the deck has none, and dates its running session from this |
| `played <library> <play> file <version> <path>`, `played <library> <play> track <uid>` | parsed by core ([ctl.md](ctl.md)); no holder answers it yet ([ninep-plan.md](../ninep-plan.md#a-play-written-back-to-the-library-it-came-from)): a play that counted, of the file at that path under the library's `audio/` (the rest of the line) whose qid version the player saw, or of that track. `<play>` is the uid the player made for it: the same play asked again is counted once (where the library has no database, only until this device restarts). One command a write. Succeeds once the play is kept; this device writes the count into its databases, then the file's tags, by its own rule ([library-plan.md](../library-plan.md#a-tracks-state-written-in-one-place)). Refused `not_kept` (this device cannot keep it: do not ask again), `no_such_library`, `unknown_item` (no such file, or its version differs), `read_only`, `busy` (ask again later) or `malformed`. The count's path, not a play's history: the play's other fields stay empty |

Nothing here plays, cues or moves a deck's lanes: transport stays in the DJ's hands at the
unit. `played` reports a play that happened elsewhere; it plays nothing. A controller locked by a venue gates some of these ([lock.md](lock.md)).

### `events`

A read returns every event since that fid's last read, as records; with none it waits, so a
client keeps one read outstanding. Each is a tagged union: `library` (appeared, scanning
*n*, ready, read-only, refused, gone, and its `library_rev`), `deck` (its state), `play`
(begun, ended), `job` (progress), `fault` (raised, cleared), `settings`. A reader that falls
too far behind is sent `resync` and reads `state` again. Deck state is sent at most once a
frame and only when it changed; position a few times a second while playing.

### `query`

One request a conversation, as a line of text; the answer is records.

| Request | Answer |
|---|---|
| `rows list=<uid> sort=<column> [desc] [hide=played,variations,explicit] [after=<cursor>] [limit=<n>] [q=<prefix>]` | a screen of `Listing`s, the last key examined and whether the range ended. Keyset, as the database is read; no offsets, no totals |
| `track <uid>` | the `Track`, its stems and files, points, tags, notes, and the tracks of its variation group |
| `lists` | the tree: folders, playlists, filter views |
| `waveforms <uid>...` | the row waveform of each |
| `sessions [after=<cursor>]` | sessions, newest first |
| `plays session=<uid>` or `plays track=<uid>` | plays in order, each with its timing |
| `match <audio key>...` | which of these the library holds, and under which `uid` |

`hide` is what the DJ has switched off ([model.md](model.md#hiding)); `q` is a prefix folded
by the sort key ([sort-key.md](sort-key.md)). On a deck a query is one request to the disk
thread, bounded as every query there is; one that would starve a playing deck fails `busy`.

## The fixed places, defined once

[`src/ninep/tree.zig`](../../src/ninep/tree.zig): the places every tree is made of, as values. No
I/O, no lock, no allocation, and no host: each program keeps its own nodes, its files below
`audio/` and when it answers. The deck and the desktop serve them so, and so do two hosts of their
tests: the desktop's controller (`zlktr-desktop`'s `src/app/net/testing.zig`) and the deck's
desktop in its machine tests (`zlktr-xz`'s `tests/machine/drive/desktop.zig`). The host of the
deck's `tests/system/deck/peer_test.zig` has a root and nodes of its own and takes nothing here.

```zig
pub const names = struct { ... };               // root "/", device "device", lib "lib", audio "audio"
/// Grows at its end alone, so a place keeps its qid's number.
pub const Place = enum(u8) { root, device, lib, library, audio };

/// What a program serves of them. The deck: `device` alone. A desktop: all.
pub const Tree = struct {
    lib: bool,                  // whether `lib/` is there
    library: ?[Uid.text_bytes]u8, // the one library served now; none while nothing is shared

    pub fn step(tree, at: Place, name, root: Place) Step;  // one name walked, `..` too
    /// Its name, qid, mode and length. The name is copied into `text`; null when it does
    /// not fit, or for a library when none is served. `device_bytes` is the `device`
    /// record's length now.
    pub fn stat(tree, place: Place, device_bytes: u32, text: []u8) ?Stat;
    /// A directory's read, but `audio`'s: whole entries put at the start of `into`, and
    /// how many bytes. 0 is the end alone. Keeps nothing between two reads. Never asked of
    /// `device` or `audio`, whose reads are the program's: asserted.
    pub fn read(tree, place: Place, device_bytes: u32, offset: u64, into: []u8) error{Malformed}!usize;
};
pub const Step = union(enum) { place: Place, below, no_such_file, not_a_directory };
pub fn qid(place: Place) Qid;                    // the same in every program; version 0
pub fn opensToRead(mode: u8) bool;
pub const Audio = struct { library: Uid, path: []const u8 };
pub fn parseAudio(path) ?Audio;                  // lib/<library>/audio/<path>, its root's name first
```

`step` asks in this order. From `device` any name is `not_a_directory`, `..` too. `..` is the
place above, or the same place at the root attached to; below the top of `audio/` it is the
program's, which knows the folder it is in. Then a name that is not `files.op.isName`, or is
hidden, is `no_such_file`, below `audio/` too. So `below` is a name under `audio/` that may be
looked up, and looking it up is the program's own. `step` is told `audio` for the whole of what
lies below it, so the program asks it neither for `..` below the top nor for a name from a file
there, which the program answers `not_a_directory`.

A stat's mode is `dir | 0o555`, or `0o444` for `device`; both times are 0 and the three owner texts
are empty, as every program gives them today.

`read` takes an offset where an entry starts, or the end; any other is `Malformed`, as is an
`into` with no room for the next entry. That is `codec.wholeStats`'s rule
([ninep.md](ninep.md#a-directorys-entries)), which `read` asks. `read` writes the listing into a buffer of its own, whose size is a
constant beside it, from the longest names the places can have.

`parseAudio` is null unless the path is `files.op.wellFormed`, the library is sixteen hexadecimal
digits in lower case, as a uid is written, and something follows `audio/`. So a path has one spelling, and the uid written back is
the directory's name. Its `path` is a view of the text it was given, and it copies nothing.

These five have version 0, `device` too although its record changes: it is read anew each time. A
place added later may have a version of its own (a prepare playlist's would be its revision). One
library is served at a time, whatever number of folders it is made of. A second one is not designed
here: a place would have to say which library it is in, and with it `qid`, `step` and the root a
client attached to.

| What a client is answered | |
|---|---|
| A qid's `path` | a place's number and 1. A file's under `audio/` has its top bit set, so none equals a place's. Two files' may be equal, as they are hashes of their paths: no client of ours tells files apart by it, but by their paths |
| A walk past `device` | `not_a_directory` for the first name, a short walk for a later one, `..` too: 9P walks from a directory alone |
| `..` at the root a client attached to | stays there |
| An open's mode | reading, or executing, which reads the file and no more. Any other is refused `read_only`, one that also asks to empty the file or to remove it at its close too |
| A directory's read | whole entries, and nothing at the end alone. With no room for the next entry, or from an offset that is neither an entry's start nor the end, it is refused `malformed`. A folder read from the disk as it is asked, as the desktop's `audio/` and those below it, is read from 0 or from where its last read ended alone, and any other offset is refused `malformed`, an earlier entry's start too. Core's client asks for no other |
| A library's digits in a path | sixteen in lower case. A deck reports no play from a directory named otherwise |

A listing's entry as sent is one function too. `listing.stat(entry, path)` gives the stat, its
times the entry's version, which is the file's time in seconds. The desktop sends it with its
path's number; `listing.put` writes it with 0 for the path, as in the deck's own listing of a
drive, where nothing asks for it.

Core's tests hold each of these but the three that are the program's. A walk that ends short is
held by the desktop's tests and the deck's; where a folder read from the disk goes on from, by the
desktop's; that a file's qid has its top bit set, by no test. That no client of ours asks for an
open or a directory's read refused here is read from both clients. The
deck's client is tested against the desktop's real server, in the desktop's tests. The
desktop's client against the deck's server is not, and is open: [phase
6](../library-development.md#order-of-work) has it.

## Sending files to a library

The sender writes; the device that holds the drive stores. On a deck the bytes reach the
stick only through its disk thread.

| Step | |
|---|---|
| 1 | `create` `lib/<library>/incoming/<name>` and `write` it in order. The holder writes it under the drive's own `incoming/`, so the rename to come never crosses file systems |
| | A `write` is answered only when the disk thread has taken the chunk: the sender is paced by the stick. A chunk is no larger than `msize`, one is in the disk thread's hands at a time, taken between page reads |
| | The hash is computed as the bytes are written, never by reading the file back |
| 2 | `ctl`: `commit <library> <name> <hash>`, on the connection that wrote the file. The holder compares the hash, syncs, and renames the file into place; a mismatch fails `hash_mismatch` and the file is gone. `commit` answers once synced, which may take a set: the reader sets no deadline on it |
| | A file left in `incoming/` by a dropped connection or a pulled stick is removed at the next mount |
| 3 | The file's rows go in a batch to `apply` after the files they name are in place; a row naming a file not there fails `file_not_in_place` |

`<name>` is the path the file will have in the library. A sync interrupted restarts at the
first file not committed. Progress is a `job` event from the holder.

## Sync

Between two libraries ([sync.md](sync.md)). The desktop drives it and merges; a deck never
starts one and never merges.

| File | |
|---|---|
| `changes` | write `since <rev>`; read the rows written after it, grouped by table, with deletes, and the library's `rev` now |
| `apply` | write a batch already merged by the desktop; read the `rev` it was taken up to. On a deck this is appended, not merged; it answers once synced |
| `query`: `match` | joins tracks the two libraries scanned independently |

An edit is rows written to `apply`: a track's fields, its points, a list and its tracks, a
note, a tag. Each carries the `rev` the client last saw for the row; a row changed since
fails `changed` and the answer carries the row as it is.

## Gaps

| Gap |
|---|
| Nothing is built or measured past the connection machine: what a `rows` query costs behind a playing deck, a file written to a stick over the network while decks play |
| Each file's record layout comes with the record codec and its vectors |
| `batch_too_large`, `file_not_in_place` and `Twstat`'s word are not yet cases of `Refusal` |
| Whether a load from the network needs consent at the deck |
| If the container plan stands (O10), `analysis/` becomes `asset/<kind>/<key>`, a bytes file backed by a row; a large asset never rides in an `apply` batch |
| The controller lock's commands' grammar ([lock.md](lock.md)) |
| `incoming/<name>`: `<name>` is the file's path in the library (`Artist/Album/file.flac`), and a `Tcreate` makes one name in one directory. Either the path is flattened to one name, or the holder makes the directories under `incoming/`: to decide with the desktop and `zlktr-xz` before the client's writing requests (found by the desktop, 2026-11-22) |
