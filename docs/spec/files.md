# files: an act on a file as a value, what is in flight, a file written whole, a folder's names

[`src/files.zig`](../../src/files.zig), [`src/listing.zig`](../../src/listing.zig). An act
on a file as a value (`Op`) and its result (`Done`), whatever holds the file; the table of
what is in flight (`Flights`); a file written whole, and read back, by the rule every writer
of a drive follows ([drive.md](drive.md#what-a-drive-holds)), as machines that name
the next op and are told its result; and a folder's names in order, bounded,
taken from a listing in any order ([ninep.md](ninep.md#a-directorys-entries)). Nothing here
makes a call: whoever performs an op (the deck's ring, the desktop's own I/O) hands it over and
feeds back what came of it.

| File | Holds |
|---|---|
| `src/files.zig` | the map: one line a file |
| `files/op.zig` | `Volume`, `File`, `Path`, `root`, `name_bytes`, `path_bytes`, `isName`, `wellFormed`, `versionOf`, `Access`, `Op`, `list_least`, `Opened`, `Done`, `Fault` |
| `files/flights.zig` | `Shape`, `Id`, `Flights(Who, shape)` |
| `files/peer.zig` | `Shape`, `Held`, `Submit`, `Result`, `Peer(Id, shape)`, `faultOf`: another device's session asked these ops ([ninep.md](ninep.md#a-session-as-a-volume)) |
| `files/whole.zig` | `Outcome`, `Write`, `Read`, `name_most` |
| `listing.zig` | beside `Entry`, `next`, `put`: `Shape` and `Window(shape)`, a folder's names [kept](#a-folder-kept-while-it-is-shown) |

| Caller | For |
|---|---|
| `zlktr-xz`, `src/deck/files/Files.zig` (the ring) and every thread that asks a file | `Op` and `Done` asked and answered on the ring; `Flights` its table, a volume's ops held to a count, a leaving volume's found, the overdue given up; `files.peer` for a desktop's files beside the drives' |
| `zlktr-xz`, `src/deck/disk/preferences.zig` | `whole.Write` and `whole.Read` for `deck.conf` |
| `zlktr-xz`, `src/deck/disk/browser.zig` | `listing.Window` for the names of the folder shown, its pages read from there: the navigator's machine, its sources, its generation and the choice it hands the loader stay the deck's |
| the desktop | `whole.Write` and `whole.Read` for what it writes to a stick (drive.md's rule: "every writer follows it, a desktop writing a drive included"), run on its own I/O through `Op` and `Done`; `listing.Window` where it comes to show a drive's folders |

## Interfaces

Every type is a value; nothing allocates, nothing does I/O. An op's memory (a path, the bytes
written, the buffer read into) is its asker's, touched by nobody else from the op handed over
to its result.

| Type | Is | Kind |
|---|---|---|
| `Volume` | where files are: an index into its performer's table of volumes, `enum(u8)` with `of(i)`, `index()` | value |
| `File` | a file held open: `slot: u16`, `generation: u16`, so one since closed and its slot given to another is known | value |
| `Path`, `root`, `name_bytes`, `path_bytes` | `[:0]const u8`, names separated by `/` from the volume's root; the root is `""`; a name is at most 765 bytes (exFAT's 255 UTF-16 units as UTF-8) and a path at most 4,096, both `constants.files`'. The caps are on the text: a system may refuse to open a path within them. By the platforms' headers, not measured: Linux takes 4,095 bytes in one call and macOS 1,023, each counting the volume's own place before the path, so a Mac that serves a folder answers an open of a path past its system's limit with the system's error | |
| `wellFormed(path)` | whether a path is one asked of a volume: the root, or at most `path_bytes` of names with none empty, none `.` or `..`, none holding a zero byte and none past `name_bytes`. The one rule for a path: the 9P client's and a `ctl` line's are this and what their wire adds ([ninep.md](ninep.md), [ctl.md](ctl.md)) | |
| `Access` | `read`; `write_new` (made, or emptied); `write` (a file there already, written where it is, neither made nor emptied: another device's `ctl`, to write a command to; a program may refuse it of its drives); `directory` (held to sync its names); `device` (a block device's node read as its bytes: the deck's first sector of a stick) | value |
| `Op` | `open { volume, path, access }`; `read { file, offset, into }`, short only at the file's end; `list { file, into }`, whole entries in `listing`'s form from where the last list ended, none at the end, `into` at least `list_least`; `write { file, offset, bytes }`, all or a fault; `sync`; `close`, the file let go whatever the result; `remove { volume, path }` | value; its slices borrowed |
| `Done` | `opened { file, bytes, version }`, the version `versionOf`'s or another device's qid's, 32 bits; `read: u32`; `listed: u32`; `wrote`; `ok`; `failed: Fault` | value |
| `Fault` | `gone`, the volume left; `late`, given up at its deadline; `not_found`; `not_a_file`; `no_space`; `read_only`; `refused`; `failing` | value |
| `Shape`, `Id` | `flights: u16`, `volumes: u8`; an entry's name, `slot: u16`, `generation: u16`, 32 bits so that it rides in a ring request's word | value |
| `Flights(Who, shape)` | every op handed over and not yet answered: each `Flight` its asker (`Who`), its op, its volume, its deadline in the monotonic clock's nanoseconds, and the performer's own count of bytes moved, step and fault; how many are in flight in all and for each volume, and each volume's limit. `begin`, `get`, `end`, `overdue(now)`, `leaving(volume)`, `soonest` | value, placed once |
| `whole.Write`, `whole.Read` | the machines: `init(volume, name, bytes or into)`; `next() ?Op`, the op to ask, null while one is out or at the end; `done(Done)`; `outcome`. A `Write` puts `bytes` under `name` in the volume's root by drive.md's rule: a copy (`.copy`), `.ready`, the file, then both removed, the directory synced before and after each. Where a write that did not end left both, its copy stands behind the file and none is made. A `Read` reads the copy into `into` where both are there, else the file; it writes nothing | value; the name and the bytes borrowed until it ends |

| Function | Does | Effects |
|---|---|---|
| `isName(text) bool` | whether a text is one name of a path: not empty, `.` or `..`, no `/` or zero byte in it, at most `name_bytes`. For what takes one name: a listing's entry, a walk's | none |
| `wellFormed(path) bool` | the rule in the table above: so a path cannot be absolute or climb out of its volume, on a drive and on another device alike | none |
| `versionOf(seconds: i64) u32` | a file's version from its modification time in whole seconds since 1970, rounded down: 0 for a time before, the largest number for one past 32 bits. The one rule for a listing's entry, an open and a qid. Its limits are below | none |

What a version does not show:

| Case | What follows |
|---|---|
| A file written twice within a second, or given its old time back | it keeps its version. Comparing the length beside it, which an open and a listing both give, finds the change where the length is another |
| A file of the same length written within that second | nothing here finds it. On a drive the whole time would (exFAT keeps it to 10 ms), which `Opened` does not carry: to be added when the residents need it ([deck-transport.md](deck-transport.md), `source`). On another device it stays unseen, since 9P carries seconds |
| A file of the same length given its old time back | no time finds it |
| Files written by a device whose clock starts at 1970 | on exFAT each is stamped with its earliest time, 1 January 1980, so they have one version. A version names no file: the library's scan, not built, is to compare a row's path, length and time (`mtime_ms`) with the file's. A row's version is `versionOf` of that time in seconds, rounded down |

A window keeps whatever its caller hands it: what is not shown (the deck passes over a name
beginning `.`, a Mac's `._name` files among them) is the caller's to leave out before `add`.

## What the rules ask, and how it meets them

| Rule ([design.md](../design.md)) | Here |
|---|---|
| std only, no I/O, no allocation | they import `std` and this library's `listing`, `peer` its 9P link too; the machines name ops and are told results |
| A machine's numbers as compile-time parameters | `Flights`' and a window's shapes and a name's bytes are compile-time; the deck's are its `config` |
| Only what a second program needs | the desktop writes a stick by the same rule (`whole`), so it needs the machines and the vocabulary they speak; `Flights` is the table any performer of those ops keeps; the window is where a drive's folders are shown |

## What stays in the program

`zlktr-xz` keeps its ring and what performs every op (`files/Files.zig`, a drive's ops on the
kernel and a peer's through `files.peer`, its socket on the ring), a drive's listing written
into `listing`'s form (`files/dir.zig`, its helper thread), which volume is which (`disk/io.zig`), the navigator's
machine (its sources, its generation, its epoch, the choice handed to the loader, the hidden
names), and the view its page is made over.

## Open

- `Access.device` is the deck's (a stick's first sector, under the kernel's directory of
  nodes): the desktop never asks it. It stays in the one vocabulary so that the deck's ring
  has one `Op`.
- The navigator stays the deck's. The page it shows and its rows are types of this library,
  which the scene draws ([browser.md](browser.md#a-row-and-a-page)).

## A folder kept while it is shown

`listing.Window(shape)`: the names nearest a boundary, as many as its memory holds, and read
by the page from there: one path for a small folder and a large one. The deck uses it; its
time on the unit is not measured (Work a turn, below).

| | |
|---|---|
| Shape | compile-time: `entries`, the most names held; `text`, the bytes their names share; `batch`, the most names of one listing buffer; `slack`, the most text of one; `name_bytes`, the longest name. For the deck 4,096, 256 KiB, 336 (more than the 327 entries of a one-byte name that fit a 16 KiB buffer), 16 KiB and Core's 765, 327 KiB in all: a choice, not measured. A small shape is as good: the names either side of one file |
| Holds | each entry's place and length in the text, and whether it is a folder, in order; and room to merge a batch and to close the text up. No size and no version: nothing that shows a folder reads them, and LOAD opens the file by its path |
| `begin(boundary, backwards)` | begun again, for the names after the boundary, before it, or from the start (`""`). False, and nothing changed, for a boundary longer than a name holds |
| `add(entry)` | one entry of a listing buffer, its name copied. One beyond the boundary the wrong way is passed over, and so is one farther than the farthest held once names were left out. False for a name longer than a name holds |
| `merge()` | at each buffer's end: the names added are put in order by themselves and moved into the window in one pass, of a name come twice the first kept. Past `entries` the names farthest from the boundary are let go, and `overflow` says that names were left out. `add` merges by itself when the batch is full |
| Text full | what was added is merged, the farthest names are let go until `slack` bytes are free, and the holes are closed: at most once in a buffer. A name come twice takes text until then, so a folder that lists one twice may be let go of a little early |
| `row(i)` | the i-th name in order and whether it is a folder, a view into the window until the next `add`: the rows shown are read so, with no op |
| `before(i)`, `after(i)` | whether names lie before the i-th, or from the i-th on, in the window or left out of it |
| `whole()`, `count` | once the last buffer is merged, whether the window is all of the folder, and then how many names it has, less any `add` refused |

The navigator lists a folder once into its window and turns pages inside it. At the
window's edge, where names were left out, it lists again from the edge's name. So a folder
of up to 4,096 names of 64 bytes costs one listing however it is paged, and a larger one a
listing for each window, never for each page. Going back over that edge lists again too.

| Rule | |
|---|---|
| The window is made again | at a folder entered or left, at `refresh`, and when its source leaves or comes back. A page turn is a new generation as it is today, so a stale row still names nothing |
| It may be older than the folder | another device may change its folder while it is shown. A file gone by its LOAD is refused `open_failed`; `refresh` shows what is there. A listing at the window's edge that finds nothing beyond it, the folder having shrunk, is followed by one from the folder's start |
| A name that is no name | an empty one, one that holds `/`, or one `wellFormed` refuses: passed over and counted, and the rest is shown. The view carries the count. A drive's listing gives an entry of an empty name for a name it cannot carry (one that is not UTF-8, or too long), so it is counted too. Bytes that are no entry fail the folder, and a name that is not 9P's text (a zero byte, bytes that are not UTF-8) makes its entry one. `put` and `codec.encodeStat` write none, so a device built on this Core sends none; one built on a Core before that rule may, and its folder then fails until its pin moves. The desktop leaves such a name out of what it serves and gives no entry for it, so the count is a drive's bad names and not a desktop's |
| The view's state | `reading`, `ready`, or `failed` with its `Fault`, one value, so a failure is never shown without its reason. The words are the screen's |
| Where the page stands | the first row's index and the folder's `total`, both only where the window is whole: "33 to 64 of 900", and a scroll mark's place. A folder larger than the window has neither, since what lies before it is not counted |
| The folder's ends | not here. Going to the first and the last name comes with the keys that ask it (the deck's proposed HOME and END), and brings `begin` a start from the folder's end, which a folder larger than the window needs for its last names |
| The order | one function, by bytes as today, until the owner chooses; [proposed](#the-order-of-a-folders-rows-proposed). A window taken under one order is never read under another |
| Work a turn | one listing buffer (16 KiB, about 150 short names): the names ordered among themselves, each found its place by at most 13 compares, and the window's index, 32 KiB, moved once, or twice when names are let go at its front. At most once in a buffer the text is full: one merge more, and the text closed up, 4,096 numbers sorted and 256 KiB moved. So at most five moves of the index and one of the text. On a deck it runs on the disk thread, beside the loader's pages, which are held to `turn_budget_us`, 5 ms; nothing holds this to a time. While it runs, a load, a refill and the waveform after a jump wait; the audio is another thread's, from pages in memory. How long it takes on the unit is open, and to be read there with a full window: too long is answered by a smaller window or the closing up spread over turns. On an Apple M1 the longest buffer, the text closed up in it, was 0.4 ms (names of 60 bytes, 2026-12-27), which says nothing of the unit |

### The order of a folder's rows, proposed

**Waits for the owner, question 53; not built.** Written for the recommended answer: folders first,
then tracks, each as a person reads them.

| Compared in turn | |
|---|---|
| 1. Kind | a folder before a file |
| 2. The name's [sort key](sort-key.md) | as bytes, 64 at most, made with no article dropped: a list of folders shows names, so `The Wall` is under T here, though a library's list has the title under W. A file's key is made of its name without its last extension, so `Song.wav` is before `Song 2.wav`; a folder's of its whole name |
| 3. The name | its bytes, so that no two rows are equal and a page's edge is one place |

| Settled by the key | |
|---|---|
| Capitals | with small letters: `apple`, `Zebra` |
| Numbers | by their size: `2 Song`, `10 Song`. `1.5` counts as 15, as the key drops a period |
| Accented letters | as the letter without the accent, in every language: `é` with `e`, `ö` with `o`, `å` with `a`, `ø` with `o`, `ł` with `l`; `ß` as `ss`, `æ` as `ae`. `Emile` and `Émile` stand together, `Emile` first by its bytes. One written as a letter and a separate accent, as some disks store it, is in the same place |
| Other scripts | after Latin: Greek, Cyrillic, kana (both kinds together), then Chinese characters and Hangul by their numbers in Unicode |
| Punctuation a name begins with | passed over: `(Old) Set` is under O, `_new` under N, `#1` with the numbers. A name of nothing else stands by it. A symbol is not punctuation: `$`, `+`, `=` and `~` stay, by their numbers in Unicode, `$` before the digits and `~` after `z` |
| Long names | two alike in 64 bytes of key stand by their bytes, so there `10` is before `2` |

| What it asks of the window | |
|---|---|
| The boundary | a name and whether it is a folder; the deck keeps both for a page's edge |
| Memory | each name's key is kept beside it, as making one again at each of 13 compares would not fit a turn. 4,096 names of 64 bytes then take 512 KiB of text, not 256: the shape is the deck's to choose, by a reading on the unit |
| A name that is not UTF-8 | has no key, and is no name here already |
| Next and previous track | by the same function, so they go as the screen shows |
| Who orders | whoever shows the folder. A desktop's listing comes in any order, so nothing on the wire changes, nor on a drive |

Tests: each line above as a pair of names in order; a folder of every kind of name in random order,
its pages equal to those of a plain sort by the three rules, forwards and back, under and over the
window's limits; a page's edge that is a folder, and one that is a file of the same name.

With (b), folders and tracks mixed, the first rule goes and the boundary stays a name. With (c)
nothing changes.

### How the window is checked

Checked by: every page of a generated folder read from a window equal
to the same page of its names sorted, whatever the listing's order, for folders under, at and over
both limits, forwards and back; the count of listings asked for each walk; names that are
no names among good ones; a file gone between the listing and its LOAD.

To measure on the unit, with a drive holding a folder of 4,000 files: the time of one
listing cold and warm, how much of it is the `statx` of each entry, and the longest turn
of a listing while the other deck loads. The kernel's record
already says whether a name is a folder, so a listing that asks no facts is the next step
if they are most of it; it changes `list`'s contract and is not proposed here.

| Side | Has |
|---|---|
| The deck, `disk/browser.zig` | the window, and the [page](browser.md#a-row-and-a-page) made of it: the state with its fault, the count passed over, the first row's index and the folder's total |
| `scene.browser` | the page, as it draws it. The words for each fault are in one place in the scene, each saying what a person can do where there is something to do |
| Desktop | nothing today. It takes the window where it comes to show a drive's folders |
