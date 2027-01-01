# Plays

[`src/plays.zig`](../../src/plays.zig): when a load counts as a play, the report of it to the
device that holds its file, and what that device answers and keeps. Every device uses it, so a
play means one thing. Nothing here makes a call, reads a clock or allocates.

## When a load counts

Once, when it has been heard for 30 s in total (`constants.play.counted_heard_ms`).

| `Meter`, one a deck | |
|---|---|
| `tick(load, now, playing, on_air)` | the deck as it is now. `load` is the caller's number for the load the deck itself says it holds. `playing`: its track is being played; a hand turning a paused one is no play. `on_air`: its channel is heard, so cueing on headphones is not; null where no mixer says, and a track being played then counts |
| Time credited | what is so at a tick is taken to have been so since the last one, for at most `constants.play.gap_most_ms` (200 ms) |
| Another load, or none | begins at nothing, and one not yet reported is gone |
| `due()`, `taken()` | the load to report, given for as long as the deck holds the load, until the caller says it is taken, then never again. So a full ring delays a play and never makes two |

## The report

The player asks the device that holds the file, which does the writing
([C17](../library-plan.md#answered)). What crosses is a play, not a count: a count sent is lost
when two decks play one track, and doubled when an answer is lost. A play has a uid its player
draws, by which one asked again is known.

`Reports(.{ .most, .retry_ms })` holds the plays not yet answered in a line, in the order they
came but for one told "not now". Each is kept with the device its file was read from and is asked
of that device alone, in three ops: its `ctl` opened to write, [the line](ctl.md) written in one
message, the file closed.

| The holder's answer | The player |
|---|---|
| the whole line taken | forgets the play: it is kept there |
| `busy`, or the op late or failed | asks again after `retry_ms`, behind the plays already waiting: one that is never taken holds up no other. Nothing is asked of any device in that wait |
| the session ended first | asks again, by the same uid, when that device is next reached. Not over a session opened by [a drive's access key](device-keys.md#what-it-opens) (proposed), which has no `ctl` |
| any other refusal, or no `ctl` at all | forgets it: asking again changes nothing |

With every place held the first in line gives way and is counted: after a "not now" that need not
be the oldest. Plays not yet answered are in memory alone: a restart of the player loses them.

## The holder

Any paired device may report plays over its sealed connection; the line can do nothing but add one.
`ctl` is one of [the fixed places](tree.md#the-fixed-places-defined-once), and is opened to write
alone.

`answer(played, library, known, version)` is the decision, asked in this order:

| | Answer |
|---|---|
| A play of that uid is kept | success, whatever has become of the file since: the first answer may have been lost long ago |
| Another library | `no_such_library` |
| No file at the path, or its version is not the one the player saw | `unknown_item`: a file put in its place is another track. So a file whose tags were written between its load and its count loses that one play |
| A play named by a track's row | `unknown_item`, while no program has rows |
| Else | to be kept: success once it is on the disk, `busy` when it could not be put there |

Success always means kept, never held in memory. Reports are decided one at a time: one that comes
while another of its uid is being put on the disk waits for that, and is then known.

### The log

Proposed for the desktop's use, until a library's database holds plays: a text file of its own, a
play a line.

`<milliseconds since 1970> <device> <play> <root> <version> <path>`

| | |
|---|---|
| The file | by the uid of the folder served and the path below it, as the name a folder is served by may be another's later |
| `Entry.write` | the line with its newline, at most `Entry.bytes_most`. None for a path with a newline in it |
| `Log.next` | the entries in order. A whole line that is no entry is passed over and counted in `wrong` |
| A line cut short | is no entry. The log ends at `Log.whole`, and the caller cuts the file there before it adds to it, or the next line would be lost with it |
| A write or a sync that failed | the file is cut back to where the entry began, then `busy` is answered: the player asks again, and the line would stand twice. A file that cannot be cut back takes no more entries until it is |
| A uid in two entries | one play, the first entry: a cut may fail, or the power go before it |
| Its size | about 150 bytes a play, so 100,000 plays are some 15 MB. A player asks again for as long as it runs, with no limit, so every uid is known: 8 bytes a play |
| A track's count | what its file's tag says, and the plays in the log for the file |

No audio file is written. Writing the count into a file's tag moves the file's version under the
deck that is playing it; when and by whom it is written waits on the owner
([C15](../library-plan.md#answered), [the drive's log](../library-development.md#the-drives-log)).

## How it is checked

The tests beside each file, a clock and a holder made of values. The meter: time heard in parts,
on headphones, with the deck stopped, over a stall, and across loads. The reports: each answer, a
session ending at each op, a play never taken among others, a full list. The log: cut at every byte.

## Gaps

| Gap |
|---|
| No program uses this yet. Next: the deck's meter and report, then the desktop's `ctl` and log |
| A play from a drive in the deck makes nothing: who writes it there is the owner's question |
| The desktop gives a folder a new uid each time it is added: one removed and added again has none of the plays its files had in the log, though their lines stay |
| A deck that holds a library does not serve it, so another deck cannot report to it |
