# A deck's search

Status: Built.
Source: `src/deck/model.zig` (`scanBegin`, `scanLeaves`, `searchTap`, and the skip in `step`), `src/control/search.zig`.

A tap, a far tap, and a search kept up. The deck holds the keys and times them. Every number is
`control.search.Numbers`, one definition for every program.

## Implements

| Definition | Here |
|---|---|
| spec:deck/search#tap-beats, spec:deck/search#tap-no-grid, spec:deck/search#tap-step, spec:deck/search#tap-far | `searchTap`, by `tap_beats`, `tap_no_grid_ms`, `steps_a_second`, `large_ms`, and the deck's `shift` as the key comes up |
| spec:deck/search#at-the-let-go | the command `search` only begins a hold. `search_up` is the tap |
| spec:deck/search#track-ends, spec:deck/search#tap-loop, spec:deck/search#loop-past-track | `jumpBy`, which a jump of beats goes by too |
| spec:deck/search#step-loop | `searchTap`, for a stopped deck |
| spec:deck/search#tap-at-once, spec:deck/search#cue-stays, spec:deck/search#tap-away | the move's row `jump` ([deck.md](deck.md#the-move)) |
| spec:deck/search#kept-time "330 ms" | `hold_ms`, by the wake |
| spec:deck/search#heard-and-skips "133 ms at the tempo's speed, forward" | `step`, by `scan_heard_ms`, `scan_forward_ms` and `scan_back_ms` ([a skip](#a-skip)) |
| spec:deck/search#a-new-place, spec:deck/search#start-settles | `scanBegin` and `scanLeaves`; the move's row `scan`; the motor at what it wants ([deck-step.md](deck-step.md#the-motor)) |
| spec:deck/search#both-ways "the way on is taken" | `Holds.scanSlot` |
| spec:deck/search#jumps-meanwhile | `waitFor` |
| spec:deck/search#hand-meanwhile | `step`: the count of blocks goes on only while the platter is `free` or `nudge` |
| spec:deck/search#play-meanwhile | `pressPlay`, which says no cut in one |
| spec:deck/search#at-the-end, spec:deck/search#at-the-start | the skip in `step` |
| spec:deck/search#let-go | `search_up` ends the hold and does nothing else |
| spec:deck/search#empty-or-moved, spec:deck/search#while-adjusting | `Refused.search` |

## Interfaces

The commands `search` and `search_up`, each with its way, and `Holds`' `search_forward` and `search_back`. Each key is
held and timed alone. `Holds.scanning` says whether one searches.

## Behaviour

A key refused on an empty deck is not held. One that begins no search, because the deck is moved through its track or the
jog has a loop's end, is down all the same, and its let-go is then no tap. A wake says one refusal: of a hold of
`loop_in` refused in the same wake, that one, and of `four_beat`'s, the search's.

### A skip

The blocks heard since the last skip are counted in the hold's own value. After 46 of them, 133 ms in blocks of 128 at
44,100 frames a second and rounded up, the next block begins at the new place: 6.57 s on, or 7.03 s back, with the
part of a frame kept. A skip that would pass an end is put on the track's first or last frame with no part of one. The
search is then over, the hold standing with its value 0, and the same block is made as the deck then is. At the end it
is at rest from its first frame.

Of a track that can no longer be read the ends are those of what there is, and a deck put there plays on
([deck-emergency-loop.md](deck-emergency-loop.md)).

## Limits and budgets

A press and a let-go that are taken in one turn are a tap. The time is a difference in 14 bits of ms, so a key down
for more than 16.384 s on a deck that was told no wake in its first 330 ms reads as a tap. A deck that waits is told
every turn's wake.

## How it is checked

| Tests | Hold |
|---|---|
| `src/deck/heard.zig`, "a SEARCH key held plays on, then skips its way by its distance" | what is heard |
| `src/deck/model.zig`: from "a SEARCH key tapped on a playing deck" to "a paused step leaves the loop by the end the deck's direction wraps at" | a tap |
| the same: from "a SEARCH key held its time scans a playing deck" to "a scan has the motor at its step at once" | a search kept up |

## Open

| Open | Decides it |
|---|---|
| Every number: a first value | trying each on the unit |
| The jog that picks a search's speed; the keys that move a loop's end; the numbers as settings | [deck-rest.md](deck-rest.md#a-searchs-speed) |
