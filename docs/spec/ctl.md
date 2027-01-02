# A line written to `ctl`

Status: Built.
Source: `src/ctl.zig`.

The commands one machine writes to another's `ctl` ([tree-rest.md](tree-rest.md#commands)), read and written here
so that every machine has one grammar. There is one: [a play sent](../../../docs/specs/link/play-sent.md).

## Implements

| Definition | Here |
|---|---|
| spec:link/play-sent#path "No name in it is empty, `.` or `..`, or begins with a dot" | a path a volume takes (`files.op.wellFormed`) that is not the root, is UTF-8 and has no hidden name (`listing.hidden`). So nothing outside the library's `audio` can be named |
| spec:link/play-sent#one-command "Two lines in a write, or a part of one, are refused `malformed`" | nothing is put together from two writes, so each answer is for exactly one play |

## Interfaces

| Call | Gives |
|---|---|
| `parsePlayed(text)` | from what one write carried, a `Played`, a view into `text`; or `Malformed` |
| `writePlayed(out, played)` | the line that `parsePlayed` reads back to the same play: uids in small letters, one line feed at its end. `Malformed` for a path the grammar refuses, and `NoSpaceLeft` for an `out` too short, with nothing written for either |
| `reportable(path)` | whether a play of the file there has a line: a path of the grammar with no line feed in it |
| `playedBytes(played)`, `played_bytes_most` | a line's length, its line feed counted; the longest of any play |

```zig
pub const Played = struct {
    library: Uid,
    play: Uid,
    what: union(enum) {
        file: struct { version: u32, path: []const u8 }, // the file's stamp, its path under audio/
        track: Uid,
    },
};
```

## Behaviour

A holder takes the whole line or refuses it, and never answers a short count: a client asks on after
one, and the rest of the line would come as a second command.

## Limits and budgets

One pass over the line, nothing allocated.

## How it is checked

[`src/testdata/ctl_played.txt`](../../src/testdata/ctl_played.txt), written by hand from the grammar:
lines that are right, and over twenty that are not. The tests beside the code add what a text file
cannot hold, a zero byte and bytes that are no UTF-8; and write each play back, with a path the
grammar refuses, one at its longest and a buffer one byte short.

## Open

None.
