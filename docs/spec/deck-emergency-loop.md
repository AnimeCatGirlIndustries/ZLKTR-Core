# A track of which no more will come

Status: Built.
Source: `src/deck/model.zig` (`There`, `Remains`, `inRun`, `astray`, `waitsElsewhere`, `outgrown`, `putInside`, `keptThere`).

What a deck does when its track's drive or file is gone: it plays what there is, and loops at the end of it. The
model is built. No program sends the event yet.

## Implements

| Definition | Here |
|---|---|
| spec:deck/emergency-loop#when-made, spec:deck/emergency-loop#slow-is-not-lost | the event `remains`, which a program sends once no more will come, and not for what is late |
| spec:deck/emergency-loop#whole-needs-none | an end that is the track's own makes no loop (`keptThere`) |
| spec:deck/emergency-loop#last-beats, spec:deck/emergency-loop#fewer-beats, spec:deck/emergency-loop#no-beats, spec:deck/emergency-loop#backwards | `Remains.of`: the loop at each end, worked out when the frames or the grid are told |
| spec:deck/emergency-loop#plays-there-first, spec:deck/emergency-loop#stopped-waits | `keptThere`, in the block that would reach the end |
| spec:deck/emergency-loop#near-end-rests | the same: a block of no step, up to a block before the end |
| spec:deck/emergency-loop#loop-already, spec:deck/emergency-loop#loop-reaches-out | `outgrown` |
| spec:deck/emergency-loop#jump-to-sound, spec:deck/emergency-loop#jump-at-once | `inRun`, `waitsElsewhere` |
| spec:deck/emergency-loop#no-jump-out | `astray`: `Refused.unreadable`, of a stopped deck that stands there already too. A search's key is up all the same |
| spec:deck/emergency-loop#cue-still-stops | `astray` lets the cue point's press by |
| spec:deck/emergency-loop#put-inside | `putInside`, a cut said as `reloop` |
| spec:deck/emergency-loop#search-kept-up | the skip's ends, by `Bounds` |
| spec:deck/emergency-loop#underneath | the place underneath, in `step` |
| spec:deck/emergency-loop#left, spec:deck/emergency-loop#not-kept | it is `Playing.loop`, as any loop, and no point of the track |

## Interfaces

| Type | Is |
|---|---|
| `There` | what a program sends: the runs of frames that are there, each without a gap and with a gap between any two. At most `There.most`, which is one for the deck's place, its cue point, its loop, each hot cue and each stored loop |
| `Remains` | the deck's own, in `Playing.remains`: the run that the deck is in, or the nearest to one that stands in none, with the loop at each end |

What a program owes:

- Two runs that touch are sent as one.
- At an end that is not the track's own it leaves out as many frames as the resampler's filter reaches,
  `kernel.reach_max`, 64 at the most, since a block between two frames or at another speed reads that far past its
  last place.
- The event is for the load that the deck holds. None, in place of runs, says that the track can be read again.

Runs that are none of the track's are left out, and with no other the event changes nothing. The runs are kept with the
track's marks, and a load clears them.

## Behaviour

Each block, in this order: a loop that would take the deck outside is left where it would go round or at the end of what
there is, whichever is first; a deck that stands outside is put inside, by whole lengths of the beats at that end; and a
block that would reach the end makes the loop there. So nothing outside is read.

- After an event that put the deck in another run, that run is the deck's. Slip ends there, and so does a jump that
  waits for a beat of the run it left.
- A grid that comes late makes the two loops anew. One that plays already stays as it is.
- The place underneath goes round the loop at the end as well. At the other end it waits for the motor to turn round.
- The loops' beats are the grid's. Where the tempo does not change between, a deck put inside is on the beat it was on.

## Limits and budgets

24 bytes of the deck's for `Remains`; 19 runs with the marks. An end is looked at once a block.

## How it is checked

| Tests | Hold |
|---|---|
| `src/deck/model.zig`: from "a playing deck whose track can no longer be read plays what there is" to "a loop that reaches past the end of what there is is left in the block that comes to that end" | each rule above, in both directions, with slip, a wait, a search and several runs |
| `src/deck/heard.zig`, "whatever a deck is sent, in any order" | that a playing deck is always in what there is, and that no end but its track's stops it |

## Open

| Open | Decides it |
|---|---|
| A program that sends the event | the player's program, with the order in which [the track cache](track-needs.md#what-is-read-first) fills |
| That a deck's loop is this one is not said in its view | a screen that shows it |
