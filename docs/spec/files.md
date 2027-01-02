# Files

Status: Built.
Source: `src/files.zig`, `src/files/op.zig`, `src/files/flights.zig`, `src/files/peer.zig`, `src/files/whole.zig`.

An act on a file as a value, whatever holds the file: a drive, a computer's disk or another machine.
The table of what is in flight; a file written whole and read back. Nothing here makes a call:
whoever performs an op hands it over and feeds back what came of it, so what reads a file does not
know which of them it is on. A folder's names in order are [listing.md](listing.md)'s.

## Implements

| Definition | Here |
|---|---|
| spec:drive/layout#path "None is empty, `.` or `..`, or has a zero byte in it" | `op.wellFormed`, the one rule for a path. The 9P client ([ninep-client.md](ninep-client.md)) and a [`ctl` line](ctl.md) add what their wire asks |
| spec:drive/layout#written-whole "In this order: the copy is written; the flag is made; the file is removed, then made again and written; the flag is removed; the copy is removed" | `whole.Write` |
| spec:drive/layout#over-a-cut-save "the copy is left as it is and the save begins at the file's removal" | `whole.Write`, which looks for both first |
| spec:drive/layout#read-back "Where the flag and the copy are both there, the copy is read" | `whole.Read` |
| spec:drive/layout#nothing-renamed "Nothing of ZLKTR's is renamed on a drive" | there is no op that renames |
| spec:link/machines-files#stamp "the time it was last modified" | `op.versionOf`, the one rule for an entry of a folder, an open and a qid. The code calls a stamp a version |

## Interfaces

| Type | Is |
|---|---|
| `Volume` | where files are: an index into its performer's table |
| `File` | a file held open: a place in a table and the count it was opened under, so one closed since, its place given to another, is known |
| `Path`, `root` | names with `/` between them, ended by a zero; the root is the empty one |
| `isName(text)`, `wellFormed(path)` | whether a text is one name of a path, and whether a path is one that is asked of a volume |
| `Access` | `read`; `write_new`, made or emptied; `write`, a file there already, written where it is; `directory`, held to sync its names; `device`, a block device's node read as its bytes |
| `Op` | `open`, `read`, `list`, `write`, `sync`, `close`, `remove` |
| `Done` | `opened` with the file's length and stamp, `read`, `listed`, `wrote`, `ok`, or `failed` and a `Fault` |
| `Fault` | `gone`, the volume left; `late`; `not_found`; `not_a_file`; `no_space`; `read_only`; `refused`; `failing` |
| `Flights(Who, shape)` | every op handed over and not yet answered |
| `Peer(Id, shape)` | another machine's 9P session asked the same ops ([peer-files.md](peer-files.md)) |
| `whole.Write`, `whole.Read` | machines: `next()` names the op to ask, null at the end; `done()` takes its result; `outcome` says how it ended |

An op's memory, a path, the bytes written or the buffer read into, is its asker's, and nobody else
touches it from the op handed over to its result.

## Behaviour

### An op

| Op | |
|---|---|
| `read` | short only at the file's end |
| `list` | whole entries, in [listing's form](ninep.md#a-directorys-read), from where the last list ended, in no order; none at the folder's end. The buffer holds at least `op.list_least`, one entry of the longest name |
| `write` | all of its bytes, or a fault |
| `close` | the file is let go, whatever the result |

### In flight

An entry of `Flights` has who asked, its op, its volume and its deadline on the monotonic clock. Its
`Id` is 32 bits, so that it rides in the word of a kernel's request, and a result that comes for an
entry since ended reaches nothing. Each volume has a limit of its own, so one slow drive does not
take every place. `begin` answers `full` and keeps nothing: whoever asked asks again. `overdue` and
`leaving` name each op once; it is given up, and its place is free only when its result has come.

### A file written whole

| | |
|---|---|
| A write's fault | ends it, with what is open closed first. The bytes read back are then those before, those of the save that failed, or the new ones, and never a part |
| After a sync that failed | the caller writes nothing more to the drive until it has been out and in |
| A read of the copy | `copied` is set: the caller writes the same bytes again to finish the save, but not where they fill its buffer, as the file may be longer |
| A file longer than the buffer | reads as the buffer's length, which the caller takes for one too long |

### What a stamp does not show

| Case | What follows |
|---|---|
| A file written twice within a second, or given its old time back | it keeps its stamp. The length beside it, which an open and a listing both give, finds the change where that is another |
| One of the same length written within that second | nothing here finds it |
| Files written by a machine whose clock starts at 1970 | on exFAT each has its earliest time, 1 January 1980, so all have one stamp. A stamp names no file |

## Limits and budgets

| | |
|---|---|
| A name | `constants.files.name_bytes`, 765: 255 characters of exFAT at three bytes each |
| A path | `constants.files.path_bytes`, 4,096, on the text alone. A system may refuse to open a shorter one: by their headers Linux takes 4,095 bytes and macOS 1,023 in one call, the volume's own place counted |
| A file written whole | its name at most `whole.name_most`, 64 bytes, in the volume's root |
| `Flights` | a fixed table. Each call is one pass over it, or constant work |

Nothing allocates.

## How it is checked

The tests beside each file. `whole.zig` cuts a save at every op, over every state of the folder that
may have reached the drive, and saves again over what it left. `flights.zig` answers ops late, twice
and out of order. `peer.zig` runs a session against a server of values.

## Open

| Open | Settled by |
|---|---|
| exFAT keeps a time to 10 ms, which `Opened` does not carry | the first program that has to tell two files of one length written in one second ([the track cache](track-cache.md#the-key)) |
