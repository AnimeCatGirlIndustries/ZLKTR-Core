# A deck's cue point, hot cues and pads

Status: Built.
Source: `src/deck/model.zig` (`pressCue`, `letGoCue`, `pressHot`, `letGoHot`, `letGoPads`, `onBeat`, `waitFor`, `standing`, `made`), `src/deck/sent.zig` (`PadMode`).

What the cue point's press and a pad do to a deck, and how a press waits for its beat.

## Implements

| Definition | Here |
|---|---|
| spec:deck/cue#back, spec:deck/cue#sound, spec:deck/cue#mark, spec:deck/cue#mark-under-hand, spec:deck/cue#mark-coasting, spec:deck/cue#back-under-hand, spec:deck/cue#back-spun, spec:deck/cue#nothing | `pressCue` |
| spec:deck/cue#sound-ends, spec:deck/cue#sound-hand, spec:deck/cue#link-lost | `letGoCue`, by `Pressed.cue_up`, which is also said when the link stops answering |
| spec:deck/cue#at-a-load | `Playing`'s default |
| spec:deck/cue#hot-cue-takes, spec:deck/cue#call-takes, spec:deck/cue#ends-the-rest | the move's rows ([deck.md](deck.md#the-move)) |
| spec:deck/cue#not-on-a-beat "the whole frame nearest where the deck is" | `pressCue` takes `here` and not `onBeat` |
| spec:deck/hot-cue#sets, spec:deck/hot-cue#plays, spec:deck/hot-cue#sounds, spec:deck/hot-cue#under-a-hand, spec:deck/hot-cue#while-it-turns, spec:deck/hot-cue#clears, spec:deck/hot-cue#clear-refused, spec:deck/hot-cue#refused | `pressHot` |
| spec:deck/hot-cue#one-sounds "One action sounds a stopped deck at a time" | `Holds`' one `preview`, and its key |
| spec:deck/hot-cue#loop-by-place | the move's rows for a hot cue |
| spec:deck/hot-cue#past-the-end "played from the last frame" | `pressHot`, which holds the point to the track |
| spec:deck/hot-cue#of-its-track | the marks emptied at a load ([marks.md](marks.md#a-decks-own)) |
| spec:deck/pads#mode-hot-cues, spec:deck/pads#mode-loops, spec:deck/pads#mode-slip-loops, spec:deck/pads#mode-jumps | the command `pad`, by `Deck.pads`: the one place that knows what a pad is |
| spec:deck/pads#each-deck, spec:deck/pads#same-mode | `Deck.pads` |
| spec:deck/pads#mode-let-go "lets go of every pad the deck has kept up, first" | `letGoPads`, before the mode is written |
| spec:deck/quantize#point-on-beat, spec:deck/quantize#needs-beats | `onBeat`, by `Grid.beatNear` |
| spec:deck/quantize#jump-waits, spec:deck/quantize#at-once | `waitFor`, by `Grid.beatFrom` |
| spec:deck/quantize#near-the-start, spec:deck/quantize#brings-with-it | `step`, and `made` ([a jump that waits](#a-jump-that-waits)) |
| spec:deck/quantize#one-waits | `Playing.waiting`, which has room for one |
| spec:deck/quantize#made-early, spec:deck/quantize#ended | `standing`, looked at as each block begins; the move's column for a jump that waits; and what ends one with no move: `pressCue`, a pad's let-go, a search begun, the loop's own calls ([deck-loops.md](deck-loops.md)), and another run of a track that can no longer be read |

## Interfaces

| Type | Is |
|---|---|
| `sent.PadMode` | the four modes. `beats(pad)` is the length of a loop's pad and `jump(pad)` the jump of a jump's, each as a power of two of beats |
| `sent.pads` | how many pads there are: one a hot cue |
| `Waiting` | a jump that waits: the beat's frame, the frame it is to land on, the frame where the deck was last found, and whether it is a hot cue's or `reloop`'s |
| `Key` | the key that keeps something up: the cue point's, a hot cue's with its number, or a slip loop's with its length |

| Pad, from 0 | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 |
|---|---|---|---|---|---|---|---|---|
| A loop, in beats | 1/4 | 1/2 | 1 | 2 | 4 | 8 | 16 | 32 |
| A jump, in beats | 1 back | 1 on | 2 back | 2 on | 4 back | 4 on | 8 back | 8 on |

## Behaviour

### The place after a press

The cue point marked on a stopped deck puts the deck on that whole frame, so its next press finds the deck exactly
on its cue point and sounds from it. Under a hand the hold's anchor is moved with it.

A pad's let-go in any mode is asked of `Holds`, by the key, and not of the mode. So a let-go that comes after
another mode was chosen finds nothing.

### A jump that waits

The wait is looked at twice in a block's step: as the block begins, for what ends it or has it made early, and once
the step is known, for the beat.

- The jump is made at the start of the block that would reach the beat, to the point less the frames still to go.
  The beat then lands on the point to the frame. `Stepped.taken` says the cut.
- Where that place would be before the track's first frame, or before the first frame there is, it is made by the
  first block at or past the beat, as far past the point.
- A block that finds the deck behind where the last one found it makes the jump at once: something took the deck
  back.
- One made early is made before the platter is read, so a hold goes on from the point. One made on its beat is made once
  the step is known.

## Limits and budgets

A `Waiting` is 16 bytes, and 24 of the deck's with whether there is one and whether quantize is on. A press looks up the grid once.

## How it is checked

| Tests | Hold |
|---|---|
| `src/deck/heard.zig`: "CUE held on the cue point sounds from it each time", "a hot cue is at once, and with QUANTIZE the sample that would have been the beat is the point" | what is heard |
| `src/deck/model.zig`: from "CUE on a playing deck goes back to the cue point" to "a load sets the cue point to the track's first frame" | the cue point |
| the same: from "a hot cue not set is set where the deck is" to "a hot cue under a hand" | the hot cues |
| the same: "the pads' mode is the deck's" and "released lets go every pad the deck took as held" | the pads |
| the same: "with QUANTIZE on a point set is on the grid's nearest beat", "a hot cue played on a playing deck with QUANTIZE on waits for its beat", "one jump waits at a time", "a jump that waits is looked at again each block", "a point nearer the track's start than the frames still to go", "what ends a jump that waits beside its beat" | quantize |

## Open

| Open | Decides it |
|---|---|
| Whether a hot cue played with slip on leaves the cue point where it was | the owner, by ear |
| A hot cue's name and colour: `Points` has no place for them | [points.md](points.md) |
