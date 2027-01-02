# A deck's loops

Status: Built.
Source: `src/deck/model.zig` (`Loop`, `loopOut`, `reloop`, `beatLoop`, `loopInHeld`, `resize`, `intoLoop`, `loopStore`, `loopDelete`, `loopCall`, `beatJump`, `jumpBy`, `settle`, `moveEnd`).

A deck's own loop, the loops its track stores, and a jump of beats, which moves a loop that plays. The grid gives
every length in beats ([grid.md](grid.md)).

## Implements

| Definition | Here |
|---|---|
| spec:deck/loop#in-starts, spec:deck/loop#in-keeps, spec:deck/loop#restart, spec:deck/loop#restart-not-looping | the command `loop_in`, by the deck's `shift` |
| spec:deck/loop#out-loops, spec:deck/loop#out-keeps, spec:deck/loop#out-refused | `loopOut` |
| spec:deck/loop#reloop-leaves, spec:deck/loop#reloop-plays, spec:deck/loop#reloop-refused | `reloop` |
| spec:deck/loop#load-clears | `Playing`'s default |
| spec:deck/loop#beats-make, spec:deck/loop#beats-leave, spec:deck/loop#four-makes | `beatLoop` |
| spec:deck/loop#beats-tempo-alone, spec:deck/loop#beats-no-grid, spec:deck/loop#beats-past-end "never cut short" | `loopOfBeats`, by `Grid.loopOf` |
| spec:deck/loop#four-doubles, spec:deck/loop#halves, spec:deck/loop#resize-on-grid, spec:deck/loop#resize-while-playing, spec:deck/loop#halve-least, spec:deck/loop#double-past-end | `resize` |
| spec:deck/loop#halve-not-looping | the command `four_beat`, whatever `shift` is |
| spec:deck/loop#halve-places "its place past the start, less whole lengths of the new loop" | `intoLoop`, by `sinc.position.round` |
| spec:deck/loop#of-beats-by-length | `beatsOfLoop`, by `Grid.expOf`: nothing remembers how a loop was made |
| spec:deck/loop#in-kept-four, spec:deck/loop#in-kept-looping | `loopInHeld` |
| spec:deck/loop#four-kept-eight, spec:deck/loop#four-kept-left | the event `wake`, and the hold `four_beat` |
| spec:deck/loop#kept-once | `holdAt` ([deck.md](deck.md#what-is-kept-up)) |
| spec:deck/loop#q-point-on-beat, spec:deck/loop#q-end-behind, spec:deck/loop#q-start-ahead, spec:deck/loop#q-out-refused | `onBeat`, then `intoLoop` |
| spec:deck/loop#q-reloop-waits | `waitFor` ([deck-points.md](deck-points.md#a-jump-that-waits)) |
| spec:deck/loop#q-loop-ends-wait | `loopOut`, `beatLoop`, `loopInHeld` and `slipLoop`, which end it themselves; for `reloop`'s, the event `loop_in` too |
| spec:deck/loop#adjust-which, spec:deck/loop#adjust-platter | `Holds.adjust`, `settle` |
| spec:deck/loop#adjust-rate, spec:deck/loop#adjust-heard, spec:deck/loop#adjust-past-deck, spec:deck/loop#adjust-limits "not owed afterwards" | `moveEnd` ([an end moved by the jog](#an-end-moved-by-the-jog)) |
| spec:deck/loop#store, spec:deck/loop#store-refused | `loopStore` |
| spec:deck/loop#call, spec:deck/loop#call-refused, spec:deck/loop#call-under-hand, spec:deck/loop#stored-of-track | `loopCall` |
| spec:deck/loop#delete, spec:deck/loop#delete-refused | `loopDelete` |
| spec:deck/loop#cue-keeps, spec:deck/loop#hot-cue-leaves, spec:deck/loop#jump-moves | the move's column for the loop ([deck.md](deck.md#the-move)) |
| spec:deck/beat-jump#far, spec:deck/beat-jump#track-ends, spec:deck/beat-jump#loop-moves, spec:deck/beat-jump#no-grid, spec:deck/beat-jump#loop-past-track, spec:deck/beat-jump#moved-or-empty | `beatJump` and `jumpBy`, by `Grid.frameOn` |
| spec:deck/beat-jump#at-once, spec:deck/beat-jump#replaces-waiting, spec:deck/beat-jump#away | the move's row `jump` |

## Interfaces

| `Loop` | Is |
|---|---|
| `none` | no loop |
| `started` | a start, and no end |
| `set` | a loop that is not played |
| `looping` | a loop that is. A block goes round this one alone (`Loop.played`) |

A loop's ends are whole frames, `in < out` and `out` no more than the track's length. `LoopView` is a loop as it is
shown. A loop of beats is asked by a power of two of beats, `exp`: -2 is a quarter of a beat and 5 is 32.

## Behaviour

### A loop of beats, by its length

A loop is one of beats when the grid's loop of a power of two of beats from its start, from a 64th of a beat to 65,536
beats, ends within a frame of its end. It is resized by asking the grid for the new number of beats and not by its
frames: doubled by its frames seven times, a quarter of a beat at 128 beats a minute would end 4 frames past 32
beats.

### An end moved by the jog

While a loop key is down on a looping deck `Playing.adjusting` says which end is the jog's. The platter is then `free`
and is given nothing of the jog, and the tracker keeps the touch for afterwards. The end moves by a hold's own
measure, `Platter.count_frames` a count, and is the whole frame nearest to where the counts put it. What is over, less
than half a frame, is kept for the next turn. At a limit nothing past it is kept.

It ends when both keys are up or the deck no longer loops, and the platter takes the jog by `resumed`. Counts that
the platter made while its link was away are no part of it.

## Limits and budgets

Eight stored loops, `points.loops`. Every length is of the deck's frames, in 32 bits; the grid's arithmetic is 128.

## How it is checked

| Tests | Hold |
|---|---|
| `src/deck/heard.zig`: "a loop of a beat goes round with no frame lost or said twice", "a jump of a beat and a SEARCH key's tap of four" | what is heard |
| `src/deck/model.zig`: from "IN, then OUT past it" to "SHIFT and IN while looping", and "a loop's start moved forwards past the deck" | a loop by its ends, and its ends moved |
| the same: from "a loop of beats is from where the deck is" to "a loop halved under a hand", and "a loop of beats made on a beat behind the deck" | loops of beats, and their sizes |
| the same: "the deck times its own holds", "a hold is of its own press" | what is kept up |
| the same: "MEMORY keeps the deck's loop", "CALL goes to the stored loop", "a jump of beats" | stored loops, and the jump |

## Open

| Open | Decides it |
|---|---|
| Whether a start moved past the deck takes the deck to it, as an end moved back does. Then a looping deck would always be inside its loop | the owner, by ear |
| A bar. A file's grid states no bar's first beat, so a loop and a jump are counted in beats | [the analysis](scan.md), or a person |
| The keys of a loop on a deck in reverse | [deck-rest.md](deck-rest.md#a-loop-made-in-reverse) |
