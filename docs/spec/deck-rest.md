# What a deck is still to do

Status: Proposed.
Source: none yet.

What is designed for the model of a deck and not built. Each part joins the page of its function when it is.

## Implements

| Definition | Here |
|---|---|
| spec:deck/track-search#next, spec:deck/track-search#previous, spec:deck/track-search#to-the-start, spec:deck/track-search#keeps-playing, spec:deck/track-search#its-own-points, spec:deck/track-search#waits | [another track](#another-track) |
| spec:deck/track-search#repeats | the same: a key's hold, timed as [a deck's others](deck.md#what-is-kept-up) |

## Interfaces

| Part | Is |
|---|---|
| A displacement | one value, whatever made it: `by`, a signed distance in 2^-32 of a frame put on the place at a block's start, or `to`, a place; and whether the motor's sound goes on between two of them. A move through the track, a search, a jump of beats and a touch on a strip would each make one. It is kept to the track, goes round a loop that the deck is in, and is made by [the move](deck.md#the-move) |
| `switched` | an event: the deck's track is another one that is in memory, with the cue point, the loop and the points it was left with |
| The effects "track before", "track after", "marks changed" and "heard" | what a deck says to whoever holds the tracks. A deck knows no list |

## Behaviour

### More rows of the move

| Why | The cue point | The loop | Slip | The platter is told | The cut |
|---|---|---|---|---|---|
| a move through the track by the jog, which today is `platter` and leaves nothing | stays | left | ends where the deck is | yes | `jump` |
| a strip touched | stays | left | ends | yes | `jump` |
| another track | its own | its own | ends | yes | `replaced` |

### Another track

`track-next` asks for the track after, and `track-previous` for the one before, or the start of the deck's own when it is
more than 2 s in. What answers is whoever holds the tracks in memory, from the two neighbours that it has and from
nothing else. A list is never asked on a key's path: after each change the holder asks for the new neighbours, which in
a library may take a query.

The switch is made when the neighbour is in memory. A key's repeats past one that waits are dropped. Back to the track's
own start needs no list and always works.

### A strip touched

A touch is a `to` at the frame of the column touched. It is taken while the deck is stopped or its record is held. It is
as fine as the overview, 1,024 columns.

### A search's speed

While a search is kept up the jog's speed picks how fast it goes and the jog's way picks its way. Bands at 0.15, 0.5,
1.0, 1.8 and 2.3 of the record's speed give six levels, from the one that is built to about 135 times the record's
speed. A band is taken when it is seen twice running. A jog that moved and now rests is the first level. Every number is
a first value.

While a loop's end is the jog's, the search's keys are left to it. Whether they should move the end by steps is open.

### A loop made in reverse

| Case | Proposed | Built |
|---|---|---|
| A loop made on a deck in reverse | it ends where the deck is: `loop-in` marks its end and `loop-out` its start, and a loop of beats is the beats behind the deck | as on a deck that goes forward. One made ahead of the deck does not put it in the loop at the press and says no cut: the next block's walk takes it in from the loop's end |
| One resized | its end stays and its start moves | its start stays |
| A jump with quantize on | waits for the next beat the way the deck goes | at once |

### A pause with slip

With slip on, play stops what is heard, and the place underneath goes on.

### Key lock

The tempo changed and the pitch kept: a state of each deck, turned over by its key, shown in its view and kept as a
setting of the deck.

| A block is made by | When | Its pitch |
|---|---|---|
| the resampler, as today | key lock is off; or the platter is held, nudged, spun or moves the deck through its track; or the motor starts, brakes or turns | goes with the step |
| a stretcher | key lock is on, the platter is free and the motor is at the tempo | the track's own |

From one to the other is a fade of a stated length, so a hand is heard at once.

## Limits and budgets

What a stretcher costs a turn is measured on the unit before its key is bound. Each part here that touches a block's or a
load's cost is measured before and after.

## How it is checked

None yet.

## Open

| Open | Decides it |
|---|---|
| Whether the widest range is refused with key lock on. Proposed: past 16% until the stretcher is measured at it | the measurement |
| A tap's beats and the far tap are to be settings, 4 beats and 20 s by default. Whether 16 beats is better is open | the owner, on the unit |
| Whether a strip may be touched while a deck plays | the owner |
| Key lock, and a search by the jog, have no definition yet | [the index](../../../docs/specs/README.md) |
