# A device's `ctl`, parsed and written

[`src/ctl.zig`](../../src/ctl.zig): the commands another device writes to a device's `ctl`
([tree.md](tree.md#ctl)), parsed and written here so every device that serves the tree reads
one grammar and a device that reports to one can write it. Pure: a line in and a view of it
out, or a value in and its line out; work bounded by the line's length, nothing allocated.

## Interfaces

| Function | Takes | Gives |
|---|---|---|
| `parsePlayed(text)` | what one `Twrite` to `ctl` carried | a `Played`, a view into `text`, or `Malformed` |
| `Played.names()` | a `file` play | its path's names, in order |
| `writePlayed(out, played)` | a buffer and a play | the play's line, a slice of `out`: the one `parsePlayed` reads back to the same play, uids in lower case, one newline at its end. `Malformed`, with nothing written, for a path the grammar refuses, so no writer sends what a reader would not take. `NoSpaceLeft`, with nothing written, when `out` is shorter than the line |
| `playedBytes(played)` | a play | its line's length, the newline counted: what `out` must hold |

```zig
pub const Played = struct {
    library: Uid,
    play: Uid,     // the player's uid for the play: asked again, counted once
    what: union(enum) {
        file: struct { version: u32, path: []const u8 },  // under the library's audio/
        track: Uid,
    },
};
```

## `played`

`played <library> <play> file <version> <path>`, or `played <library> <play> track <uid>`
([ninep-plan.md](../ninep-plan.md#a-play-written-back-to-the-library-it-came-from)).

| Part | Rule |
|---|---|
| A write | one command, with at most one newline, at its end. Two commands in a write, or a part of one, is `Malformed`, never put together, so each answer is exactly one play |
| Fields | separated by one space; an empty field is `Malformed` |
| `<library>`, `<play>`, `<uid>` | a `Uid` as text ([units](units.md#identities)): sixteen hexadecimal digits |
| `<version>` | the file's qid version as the player saw it at its open: a decimal `u32`, no leading zero |
| `<path>` | the rest of the line: a path a volume takes ([files.md](files.md)'s `wellFormed`: names separated by `/`, none empty, none `.` or `..`, no zero byte, a name at most 765 bytes and the path at most 4,096) that is not the root, is UTF-8 and has no name beginning with a dot. So nothing outside the library's `audio/` can be named. Spaces are a name's own: no quoting is needed |
| `track <uid>` | nothing after the uid |
| A holder's answer | the whole line taken, or a refusal: never a short count. The client asks on after a short count, so a holder that took part of a line would be sent the rest as a second command |

What a holder does with a play, and the answers, are [tree.md](tree.md#ctl)'s and the plan's;
`not_kept` is `Refusal`'s 163 ([model.md](model.md#refusals)).

## What counts as a play

`model.library.Play.counts(played_ms, heard_ms)`: a load counts once it has been heard for
`constants.play.counted_heard_ms` (30 s) in total, heard by its `heard_basis`. The caller sums what was heard in parts. A device that reads no mixer has
`heard_ms` null and goes by `played_ms`, how long the track moved, so a track playing muted
counts there.

## How it is checked

Vectors as data, written by hand from the grammar: [`src/testdata/ctl_played.txt`](../../src/testdata/ctl_played.txt),
six lines that parse (a newline at the end, a path of three names with spaces, text beyond
ASCII, the largest version, a track, uids in upper and mixed case) and over twenty that are `Malformed`. Beside them in
the tests: a path's names in order; a zero byte and bytes that are no UTF-8; each line that
parses written back as its own fields in lower case, a path the grammar refuses not
written (a newline at a path's end, a name past 765 bytes and a path past 4,096 among them, the last two refused by the reader too and a path at the cap taken), a buffer one byte short refused for a file
and for a track. The rule of what
counts: 29.999 s and 30 s, heard in parts, heard none, no mixer read.

## Gaps

| Gap |
|---|
| No holder answers `played` yet: the desktop's waits on its library and the tag writer ([ninep-plan.md](../ninep-plan.md#what-the-holder-does)), a deck's on serving the tree from its disk thread |
