# A deck's search

Status: Built.
Source: `src/deck/model.zig` (`scanBegin`, `scanLeaves`, `searchTap`, `trackBack`, `skipBy`, `searchEnds`, and the skip in `step`), `src/control/search.zig`.

A tap, a far tap, a search kept up, and back to the track's start. The deck holds the keys and times them. Every number is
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
| spec:deck/search#jog-searches "the jog is the search's" | `settle`: `Deck.searched` begun and ended with `Holds.scanning`; a reply then moves no platter |
| spec:deck/search#jog-way, spec:deck/search#jog-speed "to 17.9 s at 2.3 of the record's speed" | `skipBy`, by `scan_most_ms`, `jog_most_ppm` and `jog_least_ppm` ([the jog's part](#the-jogs-part)) |
| spec:deck/search#jog-after | `searchEnds` |
| spec:deck/search#play-meanwhile | `pressPlay`, which says no cut in one |
| spec:deck/search#at-the-end, spec:deck/search#at-the-start | the skip in `step` |
| spec:deck/track-search#to-the-start, spec:deck/track-search#start-keeps, spec:deck/track-search#start-refused | `trackBack` ([the track's start](#the-tracks-start)) |
| spec:deck/search#let-go | `search_up` ends the hold, and with the last key's the jog is given back (`searchEnds`) |
| spec:deck/search#empty-or-moved, spec:deck/search#while-adjusting | `Refused.no_track`, `Refused.moved` |

## Interfaces

The commands `search` and `search_up`, each with its way, and `Holds`' `search_forward` and `search_back`. Each key is
held and timed alone. `Holds.scanning` says whether one searches. `Deck.searched` is the jog while one does, whichever
key it is: the counts it turned and the blocks heard since the last skip, or since the search began, and the way it last
turned, null until it has. Where the deck's own run off an end of the track ends the search, in a block, the jog is given
back with the deck's next event, and `searched` is null from then.

## Behaviour

A key refused on an empty deck is not held. One that begins no search, because the deck is moved through its track or the
jog has a loop's end, is down all the same, and its let-go is then no tap. A wake says one refusal: of a hold of
`loop_in` refused in the same wake, that one, and of `four_beat`'s, the search's.

### A skip

The blocks heard since the last skip are counted in `searched`, and the count goes on where one key's search passes to
the other's. After 46 of them, 133 ms in blocks of 128 at
44,100 frames a second and rounded up, the next block begins at the new place: 6.57 s on, or 7.03 s back, or
further by [the jog's part](#the-jogs-part), with the part of a frame kept. A skip that would pass an end is put on the track's first or last frame with no part of one. The
search is then over for both keys, each hold standing with its value 0, and the same block is made as the deck then is. At the end it
is at rest from its first frame.

Of a track that can no longer be read the ends are those of what there is, and a deck put there plays on
([deck-emergency-loop.md](deck-emergency-loop.md)).

### The jog's part

A skip reads what the jog has turned since the last one, added up from its replies: a reply that only says where the jog
stands, the link's first or the one after a loss, adds none. Its counts over those a jog at the record's speed moves in the
same blocks are its speed, in parts a million. What it turned each way is taken together, so a hand that turned and came back has not
turned.

| The speed | The skip's way | Its length |
|---|---|---|
| under `jog_least_ppm` | the way the jog last turned in this search, or the key's | that way's own, 6.57 s or 7.03 s |
| from there to `jog_most_ppm` | the way it turned | that way's own and, by the speed's share of `jog_most_ppm`, the rest of the way to `scan_most_ms` |
| over `jog_most_ppm` | the same | `scan_most_ms` |

The jog's top is not felt. The platter is `free` and coasting for as long as the search has the jog, and then as after a
move through the track (`Platter.resumed`): held where the deck is with a hand on the top, and else free, its turning on
ignored. A search that ends by itself at an end of the track gives the jog back in that block, and the block is made as
the platter then is.

A loop made while the deck searches lasts until the next skip, so LOOP IN or LOOP OUT kept up on it takes the jog for no
end of it.

### The track's start

`track_back` puts a deck that is more than `track_start_ms` into its track on the first frame, by the move's row `scan`.
It plays on from there, or stands there, as it did; one in reverse is at its end. Nearer the start the track before
would be next. A deck has no list, so it is refused there, and on an empty deck, in a move through the track, and while
the jog has a loop's end. A track that can no longer be read and whose start is not in memory is refused as `unreadable`.
A stopped deck is still there from its next block, one that braked to a stop too, and what was heard of it is cut.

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
| the same: "in a search the jog picks the way and the length of a skip" and "a search has the jog" | the jog's part |
| the same: from "TRACK SEARCH back puts a deck" to the tests of it that follow | the track's start |

## Open

| Open | Decides it |
|---|---|
| Every number: a first value | trying each on the unit |
| The keys that move a loop's end; the numbers as settings | [deck-rest.md](deck-rest.md#a-loops-end-by-the-search-keys) |
