# A device's `ctl`, parsed

[`src/ctl.zig`](../../src/ctl.zig): the commands another device writes to a device's `ctl`
([tree.md](tree.md#ctl)), parsed here so every device that serves the tree reads one
grammar. Pure: a line in, a view of it out; one pass over the line, nothing allocated.

## Interfaces

| Function | Takes | Gives |
|---|---|---|
| `parsePlayed(text)` | what one `Twrite` to `ctl` carried | a `Played`, a view into `text`, or `Malformed` |
| `Played.names()` | a `file` play | its path's names, in order |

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
| `<path>` | the rest of the line: names separated by `/`, none empty, none `.` or `..`, none beginning with a dot, UTF-8 with no zero byte. So nothing outside the library's `audio/` can be named. Spaces are a name's own: no quoting is needed |
| `track <uid>` | nothing after the uid |
| A holder's answer | the whole line taken, or a refusal: never a short count. The client asks on after a short count, so a holder that took part of a line would be sent the rest as a second command |

What a holder does with a play, and the answers, are [tree.md](tree.md#ctl)'s and the plan's;
`not_kept` is `Refusal`'s 163 ([model.md](model.md#refusals)).

## What counts as a play

`writePlayed(out, played)` writes a play as the one line `parsePlayed` reads back to the
same play: uids in lower case and one newline at its end. A path the grammar refuses is
`Malformed` and nothing is written, so no writer sends what a reader would not take.
`playedBytes(played)` is the line's length, for a writer's buffer. Every device that reports
a play writes its line by this.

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
written, a buffer one byte short refused. The rule of what
counts: 29.999 s and 30 s, heard in parts, heard none, no mixer read.

## Gaps

| Gap |
|---|
| No holder answers `played` yet: the desktop's waits on its library and L15 (ninep-plan.md, P3a), a deck's on serving the tree from its disk thread (P3b) |
