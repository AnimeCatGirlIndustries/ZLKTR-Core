# files: an act on a file as a value, what is in flight, a file written whole, a page of a directory

Plan step 33. [`src/files.zig`](../../src/files.zig), [`src/listing.zig`](../../src/listing.zig). The files' vocabulary and the navigator's paging of `zlktr-xz`, moved: an act
on a file as a value (`Op`) and its result (`Done`), whatever holds the file; the table of
what is in flight (`Flights`); a file written whole, and read back, by the rule every writer
of a drive follows ([drive.md](drive.md#what-a-drive-holds)), as machines that name
the next op and are told its result; and a page of a directory's entries, sorted and bounded,
taken from a listing in any order ([ninep.md](ninep.md#a-directorys-entries)). Nothing here
makes a call: whoever performs an op (the deck's ring, the desktop's own I/O) hands it over and
feeds back what came of it.

| File | Holds |
|---|---|
| `src/files.zig` | the map: one line a file |
| `files/op.zig` | `Volume`, `File`, `Path`, `root`, `name_bytes`, `path_bytes`, `wellFormed`, `Access`, `Op`, `list_least`, `Opened`, `Done`, `Fault` |
| `files/flights.zig` | `Shape`, `Id`, `Flights(Who, shape)` |
| `files/whole.zig` | `Outcome`, `Write`, `Read`, `name_most` |
| `listing.zig` | beside `Entry`, `next`, `put`: `Name(bytes)`, `Page(rows, name_bytes)` and its `Row`, a page of entries |

| Caller | For |
|---|---|
| `zlktr-xz`, `src/deck/files/Files.zig` (the ring) and every thread that asks a file | `Op` and `Done` asked and answered on the ring; `Flights` its table, a volume's ops held to a count, a leaving volume's found, the overdue given up |
| `zlktr-xz`, `src/deck/disk/preferences.zig` | `whole.Write` and `whole.Read` for `deck.conf` |
| `zlktr-xz`, `src/deck/disk/browser.zig` | `listing.Page` for a directory's page: the navigator's machine, its sources, its generation and the choice it hands the loader stay the deck's |
| the desktop | `whole.Write` and `whole.Read` for what it writes to a stick (drive.md's rule: "every writer follows it, a desktop writing a drive included"), run on its own I/O through `Op` and `Done`; `listing.Page` for a stick's folders where it shows them |

## Interfaces

Every type is a value; nothing allocates, nothing does I/O. An op's memory (a path, the bytes
written, the buffer read into) is its asker's, touched by nobody else from the op handed over
to its result.

| Type | Is | Kind |
|---|---|---|
| `Volume` | where files are: an index into its performer's table of volumes, `enum(u8)` with `of(i)`, `index()` | value |
| `File` | a file held open: `slot: u16`, `generation: u16`, so one since closed and its slot given to another is known | value |
| `Path`, `root`, `name_bytes`, `path_bytes` | `[:0]const u8`, names separated by `/` from the volume's root; the root is `""`; a name is at most 765 bytes (exFAT's 255 UTF-16 units as UTF-8) and a path at most 4,096, both `constants.files`'. The caps are on the text: a system may refuse to open a path within them. By the platforms' headers, not measured: Linux takes 4,095 bytes in one call and macOS 1,023, each counting the volume's own place before the path, so a Mac that serves a folder holds and sends a path up to the cap and answers an open of one past its system's limit with the system's error | |
| `wellFormed(path)` | whether a path is one asked of a volume: the root, or at most `path_bytes` of names with none empty, none `.` or `..`, none holding a zero byte and none past `name_bytes`. The one rule for a path: the 9P client's and a `ctl` line's are this and what their wire adds ([ninep.md](ninep.md), [ctl.md](ctl.md)) | |
| `Access` | `read`; `write_new` (made, or emptied); `write` (a file there already, written where it is, neither made nor emptied: another device's `ctl`, to write a command to; a program may refuse it of its drives); `directory` (held to sync its names); `device` (a block device's node read as its bytes: the deck's first sector of a stick) | value |
| `Op` | `open { volume, path, access }`; `read { file, offset, into }`, short only at the file's end; `list { file, into }`, whole entries in `listing`'s form from where the last list ended, none at the end, `into` at least `list_least`; `write { file, offset, bytes }`, all or a fault; `sync`; `close`, the file let go whatever the result; `rename { volume, from, to }`, over whatever has `to`; `remove { volume, path }` | value; its slices borrowed |
| `Done` | `opened { file, bytes, version }`; `read: u32`; `listed: u32`; `wrote`; `ok`; `failed: Fault` | value |
| `Fault` | `gone`, the volume left; `late`, given up at its deadline; `not_found`; `not_a_file`; `no_space`; `read_only`; `refused`; `failing` | value |
| `Shape`, `Id` | `flights: u16`, `volumes: u8`; an entry's name, `slot: u16`, `generation: u16`, 32 bits so that it rides in a ring request's word | value |
| `Flights(Who, shape)` | every op handed over and not yet answered: each `Flight` its asker (`Who`), its op, its volume, its deadline in the monotonic clock's nanoseconds, and the performer's own count of bytes moved, step and fault; how many are in flight in all and for each volume, and each volume's limit. `begin`, `get`, `end`, `overdue(now)`, `leaving(volume)`, `soonest` | value, placed once |
| `whole.Write`, `whole.Read` | the machines: `init(volume, name, bytes or into)`; `next() ?Op`, the op to ask, null while one is out or at the end; `done(Done)`; `outcome`. A `Write` puts `bytes` under `name` in the volume's root by drive.md's rule (`.part`, synced and closed; renamed to `.new`, the directory synced; renamed over the file, the directory synced); a `Read` first removes a part file and gives a staged file the file's name, then reads it whole into `into` | value; the name and the bytes borrowed until it ends |
| `listing.Name(bytes)` | a name held in a value: at most `bytes`; `of(text)`, null for a longer text; `slice()` | value |
| `Page(...).Row` | `name: Name(name_bytes)`, `directory: bool`, `bytes: u64` | value |
| `listing.Page(rows, name_bytes)` | a page of a directory being taken: `begin(boundary, backwards) ?Page`, the entries after a name, or before it, or from the start (`""`), null for a boundary longer than a name holds; `take(entry) bool`, an entry from a listing in any order: one before or at the boundary is passed over, one already held is passed over, else it goes in name order and the page keeps its `rows` nearest the boundary; false for a name longer than a name holds, which is passed over; then `count`, `rowsSlice()`, and `before()` and `after()`, whether entries lie beyond the page either way | value |

| Function | Does | Effects |
|---|---|---|
| `wellFormed(path) bool` | the rule in the table above: so a path cannot be absolute or climb out of its volume, on a drive and on another device alike | none |
| `Page.take` | as above: the page's work for one entry, a pass over at most `rows` held names | changes only the page |

A page keeps whatever its caller hands it: what is not shown (the deck passes over a name
beginning `.`, a Mac's `._name` files among them) is the caller's to leave out before `take`.

## What the rules ask, and how it meets them

| Rule ([design.md](../design.md)) | Here |
|---|---|
| std only, no I/O, no allocation | they import `std` and this library's `listing`; the machines name ops and are told results |
| A machine's numbers as compile-time parameters | `Flights`' shape, a page's rows and a name's bytes are compile-time; the deck's are its `config` |
| Only what a second program needs | the desktop writes a stick by the same rule (`whole`), so it needs the machines and the vocabulary they speak; `Flights` is the table any performer of those ops keeps; the page is where a stick's folders are shown |

## What stays in the program

`zlktr-xz` keeps its ring and what performs every op (`files/Files.zig`, a drive's ops on the
kernel and a peer's over core's 9P link), a drive's listing written into `listing`'s form
(`files/dir.zig`, its helper thread), which volume is which (`disk/io.zig`), the navigator's
machine (its sources, its generation, its epoch, the choice handed to the loader, the hidden
names), and the view the screen draws. Its `files/op.zig`, `files/Flights.zig`,
`disk/whole.zig` and the page logic of `disk/browser.zig` are deleted in the change that
adopts this.

| Tests that move | From |
|---|---|
| a path's rule; the ops' and results' forms | `files/op.zig` |
| the table: begun, got, ended, a stale id reaching nothing, a volume's count and limit, the overdue, a leaving volume's flights, the soonest deadline | `files/Flights.zig` |
| a file written whole and read back, every step, a fault at each, a part file and a staged file found at a read | `disk/whole.zig` |
| a page: in name order whatever the listing's order, bounded to its nearest rows, after and before a name, a name held twice passed over, `before` and `after` | `disk/browser.zig`'s page tests, moved to the page; its machine's tests stay |

## Open

- `Access.device` is the deck's (a stick's first sector, under the kernel's directory of
  nodes): the desktop never asks it. It stays in the one vocabulary so that the deck's ring
  has one `Op`.
- The navigator's view (`zlktr-xz`'s `browser.View`: its sources, its path, its state) stays
  the deck's: whether the screen takes a core type for it is the screen model's question
  (`zlktr-xz`'s screen.md, "Portability"), not this plan's.
