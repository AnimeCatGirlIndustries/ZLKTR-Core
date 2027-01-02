# The places every tree is made of

Status: Built.
Source: `src/ninep/tree.zig`.

The places of the tree that a machine serves, as values, and the one rule for each thing a server says of
them. The player and the desktop both serve them so. Each program keeps its own nodes, its files below
`audio/`, and when it answers. What is to join them is in [tree-rest.md](tree-rest.md).

## Implements

| Definition | Here |
|---|---|
| spec:link/machines-files#library "16 hexadecimal digits in small letters" | `names`, `parseAudio` |
| spec:link/machines-files#root "the folder it is served under" | the first name of what `parseAudio` gives |
| spec:link/machines-files#left-out "A name that begins with a dot" | `step` answers it `no_such_file`, below `audio/` too |
| spec:link/machines-files#read-only "Nothing in the tree can be written" | `opensToRead`, and for `ctl` alone `opensToWrite` |

```
/
  device                 the machine's own record (records.md)
  lib/<library>/audio/   the desktop's library; the program's below here
  ctl                    commands (ctl.md)
```

## Interfaces

| Call | Does |
|---|---|
| `Tree{ lib, library, ctl }` | what a program serves now. The player: `device` alone. The desktop: all, with a library once it serves one |
| `step(at, name, root)` | one name walked: a `place`, `below` for a name under `audio/` that may be looked up, `no_such_file` or `not_a_directory` |
| `stat(place, device_bytes, text)` | a place's stat, its name copied into `text`. Null when it does not fit, or for a library not served |
| `read(place, device_bytes, offset, into)` | a directory's read, but `audio/`'s: whole entries, and 0 at the end alone. Or `Malformed` |
| `qid(place)` | the same in every program |
| `opensToRead(mode)`, `opensToWrite(mode)` | whether an open asks for that and nothing more |
| `parseAudio(path)` | `lib/<library>/audio/<path>` taken apart: the library's uid, and the path with its root's name first. A view. Null for any other path |

## Behaviour

### A walk

`step` asks in this order:

1. From `device` or `ctl` any name is `not_a_directory`, `..` too.
2. `..` is the place above, or the same at the root a client attached to.
3. A name that is no file's name, or is hidden, is `no_such_file`.

It is told `audio` for all that lies below it. There the program answers `..` and a name from a file.

### What a client is answered

| | |
|---|---|
| A qid's number | a place's is its number and 1. A file's has its top bit set, so none is a place's. Two files' may be equal: a client tells files apart by their paths |
| A walk past a file | `not_a_directory` for the first name, a short walk for a later one |
| A stat | its mode is `0o555` for a directory, `0o444` for `device` and `0o222` for `ctl`. Its times are 0 and its owners empty |
| An open to write, to empty or to remove at its close | `read_only`, but that `ctl` is opened to write and for nothing else |
| A directory's read | [whole entries](ninep.md#a-directorys-read). A folder read from the disk as it is asked is read from 0, or from where its last read ended |
| The stamp of a place | 0, of `device` too, though its record changes: it is read anew each time |

### A path

- `parseAudio` takes one spelling alone: a path [a volume would take](files.md), its library in small
  letters, and something after `audio/`.
- The whole, from `lib/`, is at most `constants.files.path_bytes`, which leaves 4,069 bytes for
  `<root>/<path>`. A file with a longer one is not served, and never served cut.
- A path is a name for the wire and not what a file is: a root's name may be given to another later. So
  who holds the library turns the name into the root's uid as it takes a path, and who holds another's
  path keeps it with the file's stamp.

## Limits and budgets

A call is a fixed few steps and takes no memory. A listing is written into a buffer on the stack, sized
from the longest names the places have.

## How it is checked

The tests beside the code hold each of these, but for the three the programs answer: a walk that ends
short (both programs' tests), where a folder's next read begins (the desktop's), and a file's top bit,
which no test has. The two programs are run against each other by the umbrella's `tools/test desktop-deck`.

## Open

| Open | Settled by |
|---|---|
| A tree with more than one library: a place would say which it is in, and `qid`, `step` and the root with it | [a player's drives served](drives-served.md#the-players-drives-seen-from-the-desktop) |
| A test that a file's number has its top bit set | the next change to a program's tree |
