# A deck's tempo

Status: Built.
Source: `src/deck/model.zig` (`Tempo`, `setTempo`, `slid`, `ranged`, `onTempo`, `stepOf`), `src/control.zig`.

A deck has one tempo, in parts a million of the track's own speed. The slider's place, the reset, the range and
the lock each change it by one function, `setTempo`. Where the slider stands is made a share of its travel by
[the controls](control.md), and a tempo by the deck.

## Implements

| Definition | Here |
|---|---|
| spec:deck/tempo#slide-writes "the slider's share of the range" | `slid`, by `control.tempo.over` |
| spec:deck/tempo#slide-catches, spec:deck/tempo#never-jumps | `slid`, while `Tempo.caught` is false: what two readings ask, compared with the tempo |
| spec:deck/tempo#slide-locked "Where it stands is remembered" | `Tempo.slider`, written whatever the lock |
| spec:deck/tempo#starts "unlocked and caught" | `Tempo`'s defaults |
| spec:deck/tempo#range-steps | `tempo_range`, by `control.tempo.next` |
| spec:deck/tempo#range-caught, spec:deck/tempo#range-not-caught, spec:deck/tempo#range-locked | `ranged` |
| spec:deck/tempo#range-kept "changes the tempo as" | `tempo_range_kept`, by the same `ranged`. A place past the last range is passed over |
| spec:deck/tempo#range-shown-from-deck "never a second copy" | `View.range`: a program sends the slider's place and holds no range |
| spec:deck/tempo#reset, spec:deck/tempo#reset-unlocks, spec:deck/tempo#lock, spec:deck/tempo#unlock | `tempo_reset`, by the lock and the deck's `shift` |
| spec:deck/tempo#stands-caught "it is caught at once" | `onTempo` |
| spec:deck/tempo#at-once | `setTempo`: a playing motor at the old tempo's step, either way, is at the new one's |
| spec:deck/tempo#own-speed-exact "plays the track's frames as they are" | `stepOf(0)` is exactly `unit` |
| spec:deck/tempo#limits "between stopped and twice the track's speed" | `stepOf`, by `tempo_limit_ppm` |
| spec:deck/tempo#pitch-follows | the one step a block is made at ([sinc.md](sinc.md)) |
| spec:deck/sync#slider-rests | `follows`: a deck with a clock has that one's tempo ([deck-follow.md](deck-follow.md)) |
| spec:deck/tempo#load-keeps | the event `load` leaves `Deck.tempo` |

## Interfaces

| Part of `Tempo` | Is |
|---|---|
| `ppm` | the tempo |
| `range` | its range's place in `control.tempo.ranges_ppm`. The ranges are the options of the settings' row `tempo.range`, and a deck begins at the row's default |
| `locked`, `caught` | the lock; whether the slider sets the tempo |
| `slider` | the last place it was read at, in parts a million of its travel. None until it is first read |

## Behaviour

Whether a slider has met the tempo is asked of what it asks, never of where it stands: a reading asks the tempo
itself, or this one and the last ask either side of it. A change of range is judged in the same way, by what the
one place asks over the old range and over the new.

## Limits and budgets

A tempo is an `i32`, held to `tempo_limit_ppm` before it is made a step, so the arithmetic has a bound whatever was
sent. `stepOf` is in whole numbers.

## How it is checked

| Tests in `src/deck/model.zig` | Hold |
|---|---|
| "a tempo of 0 is exactly the track's own step" | `stepOf`, and its limit |
| "the slider writes the tempo while unlocked and caught" and "a slider that stands on the tempo has caught it" | the lock, the reset and the catch |
| "the slider is a place", "a change of range that takes what the slider asks past a tempo it has not caught catches it" and "a change of range moves no tempo the slider does not write" | the range |
| "with a start time, a change of the tempo while playing is at once" and "a change of the tempo on a deck playing in reverse is at once" | `setTempo` |
| `src/deck/heard.zig`, "a tempo a tenth up moves a tenth further a sample" | what is heard |

## Open

| Open | Decides it |
|---|---|
| Whether a slider left alone, off its middle, ever reads another place. The XDJ-XZ's controller says a change only past 24 of the slider's 16,368 readings, so its noise is not seen while it stays inside that. One that did would have to be caught again after an unlock | the changes it says, counted on the unit with the slider left alone |
| Key lock | [deck-rest.md](deck-rest.md#key-lock) |
