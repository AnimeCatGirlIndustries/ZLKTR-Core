# Plays

Status: Built.
Source: `src/plays.zig`, `src/plays/`.

When a load counts as a play, the report of it to the machine that holds its file, and what that
machine answers and keeps. What a play is, is
[defined](../../../docs/specs/library/plays.md) for every program alike, and so is
[what two machines say of one](../../../docs/specs/link/play-sent.md). The line that crosses is [ctl.md](ctl.md)'s.

## Implements

| Definition | Here |
|---|---|
| spec:library/plays#heard-in-all "A load counts as a play once its track has been heard for 30 s in all" | `Meter`, and `constants.play.counted_heard_ms` |
| spec:library/plays#no-mixer "Where no mixer says whether a channel is on air, a deck that plays is heard" | `on_air` is null |
| spec:library/plays#stall "counts at most 200 ms for that while" | `constants.play.gap_most_ms` |
| spec:link/play-sent#again-by-its-uid "A play with no answer is told again by the same uid" | `Reports`. The wait is its caller's `retry_ms` |
| spec:link/play-sent#gives-way "Where the line is full, the first in it is lost for a new one" | `Reports.add`, which counts it in `dropped` |
| spec:link/play-sent#kept-already "a play of that uid kept" | `answer`, which asks the definition's questions in its order |

## Interfaces

| Call | Who | |
|---|---|---|
| `Meter.tick(load, now, playing, on_air)` | the thread that looks at the deck, one meter a deck | `load` is the caller's number for the load the deck itself says it holds. `playing`: its track is being played; a hand that turns a stopped one is no play |
| `Meter.due()`, `taken()` | the same | the load to report, given for as long as the deck holds it, until the caller says that it is taken. So a full queue delays a play and never makes two |
| `Reports(.{ .most, .retry_ms })` | the one thread that asks files of another machine | placed once: an op it gives borrows its storage |
| `add`, `reached`, `waiting`, `due`, `next`, `asked`, `done` | the same | a play added, its path copied; the machine reached now; the [op](files.md) to ask next, and its result |
| `kept.answer(played, library, known, version)` | the machine that holds the file | the decision alone: `keep`, `kept` or `refused` and why. The caller says whether the play's uid is known, and the stamp of the file there now |
| `kept.Entry.write`, `kept.Log.next` | a holder with no database | a play as a line of its log, and the lines read back |

All are values. Nothing makes a call, reads a clock or allocates.

## Behaviour

### A report

A play is asked of its holder in three ops: `ctl` opened to write, the line written in one message,
the file closed. The write's answer is the holder's, however the close went.

| The op's fault | The play |
|---|---|
| `late`, `failing` (`busy` is one) | goes behind the others, and nothing is asked of any machine for `retry_ms` |
| `gone`: the session ended first | keeps its place, and is asked again when that machine is next reached, with no wait |
| any other | is forgotten |

`add` refuses a path that the line cannot carry: [`ctl.reportable`](ctl.md#interfaces).

### The log

Text, a play a line:

`<milliseconds since 1970> <device> <play> <root> <stamp> <path>`

| | |
|---|---|
| The file | by the uid of its root and the path below it, as the name a root is served by may be another's later |
| `Entry.write` | none for a path that names no file or has a line feed in it, and none for a time before 1970 |
| `Log.next` | the entries in order. A whole line that is no entry is passed over, and counted in `wrong` |
| A line cut short | is no entry. The log ends at `Log.whole`, and the caller cuts the file there before it adds to it, or the next line would be lost with it |
| A write or a sync that failed | the caller cuts the file back to where the entry began before it answers `busy`, as the play is told again and the line would stand twice. A file that cannot be cut back takes no more entries until it is |
| A uid in two entries | one play, the first entry: a cut may fail, or the power go before it |

Writing the count into a file's own tag would move its stamp under the deck that plays it, so the
log is apart from the files.

## Limits and budgets

| | |
|---|---|
| `Meter.tick` | constant work, for a thread that looks at a deck some hundred times a second |
| `Reports` | `most` plays, each with a path of `constants.files.path_bytes`. Its moves are of whole plays: for a thread with no deadline |
| A line of the log | at most `Entry.bytes_most`, some 150 bytes for a usual path: 100,000 plays are about 15 MB |
| The plays known | the caller's to hold, 8 bytes each. Every uid is needed: a play is told again for as long as its player runs |

## How it is checked

The tests beside each file, over values for the clock and the holder. `meter.zig`: time heard in
parts, on headphones, with the deck stopped, over a stall and across loads. `reports.zig`: each
answer, a session that ends at each op, a play never taken among others, a full line. `kept.zig`: each
answer, and a log cut at every byte.

## Open

| Open | Settled by |
|---|---|
| A play of a file on a drive is kept by nobody | the drive's log, proposed in [drive.md](drive.md#the-drives-log-proposed) |
| A play named by a track's uid is refused `unknown_item`: no program has rows | the library's storage |
| A player serves no library, so another player has nobody to tell of a play from a drive in it | the player's tree ([tree-rest.md](tree-rest.md)) |
| The log is for a machine with no database, which is to hold the plays in its place | the same |
