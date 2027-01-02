# A clock that anyone can work a beat out of

Status: Built.
Source: `src/timing/clock.zig`.

A tempo and a beat at a moment, so whoever holds one can say the beat at any moment. Nothing ticks
between threads, and a reading missed loses nothing. Whole numbers only. No program uses it yet.

## Implements

| Definition | Here |
|---|---|
| spec:conventions#frames-a-beat, spec:conventions#beats, spec:conventions#integers | `tempo`, `beat`, and every answer |
| spec:conventions#bar, spec:conventions#the-one | `signature`, `bar_from` and `one` |

## Interfaces

| Unit | Is |
|---|---|
| `ClockFrames` | the machine's audio clock in frames, from the program's start and never reset: 64 bits, and a type of its own, since it is no place in a track and no stream's count |
| `Moment` | a clock frame and 2^-32 parts of the way to the next |
| `units.Beats` | a musical position in micro-beats |
| `units.BeatFrames` | a tempo, frames a beat in 32.32 |

| Field | Is |
|---|---|
| `generation` | moves with every change |
| `origin`, `beat` | a moment, and the whole micro-beat that falls on it |
| `tempo`, `before` | the tempo from the origin on, and the one up to it. The changes before the last are not kept, so a beat is right back to the change before the last |
| `playing` | its transport |
| `signature`, `bar_from` | its bars, and the one: where a bar begins, which need not be on a beat |
| `one` | who says so: set by a person, stated, found by an analysis, or taken |

| Function | Gives |
|---|---|
| `beatAt(moment)` | the last whole micro-beat reached, on either side of the origin |
| `momentOf(beat)` | the first moment at which the clock has reached it; null before the audio clock began |
| `retempo(from, tempo)` | the clock with another tempo from the first whole micro-beat at or after `from`, its beat unbroken; null while an earlier change is still to come |
| `pending(moment)` | whether its last change is still to come |
| `tempoAt(moment)` | the tempo then, by whether the last change is still to come |
| `barAt(moment)` | which bar from `bar_from`, and the place in it |
| `countAt(moment, every)` | the number of the last bar, or of the last of so many equal parts of a beat, that has begun |
| `momentOfCount(count, every)` | the first moment of that bar or part; null before the audio clock began, or past what is counted |

## Behaviour

A change of tempo puts its origin at the nearest 2^-32 of a frame, so it moves no beat that the clock
still has right by more than 2^-33 of one. A beat that falls on a frame to the last part may so be told
one micro-beat early after a change.

A light, a MIDI tick or an effect is found by `countAt`: one who keeps the last number it acted on, and
acts on what is past it, does so once for each, however its own turns fall and through changes of tempo.
A MIDI clock's tick is a part of 24, which is no whole number of micro-beats, and the count is exact all
the same.

That is for a clock whose beat runs on. Where a deck puts
[its clock on its track](master.md#what-a-deck-owes-the-rules) a count can move by half a beat's parts,
or by a bar; and where the master changes hands out of the beat, its parts of a beat by as much. What is
past the number is then acted on a little early, and after a move back nothing is until the count has
come up to it. When the master changes hands its bars are another deck's, with other numbers; and when a
clock's signature changes, every bar before is counted at the new length. So a reader of bars takes its
number afresh when `signature` changes, and a reader of the master's when `state.master` does too.

## Limits and budgets

Every call is a few sums and no search. Nothing is allocated, and no clock is read.

## How it is checked

The tests beside the code:

- a beat's moment and a moment's beat on both sides of the origin, and both against values worked in
  fractions, up to a hundred days of frames
- the first moment of a beat, at a tempo that divides nothing
- a change of tempo, a second one, and one in the place of the last
- one change at a time
- ten thousand changes, each inside 2^-33 of a frame
- bars of 7/8 before and after the one
- bars and parts of a beat counted, and the first moment of each
- 24 ticks a beat, each once, over twenty thousand turns of any length

## Open

| Open | Settled by |
|---|---|
| What keeps the machine's own clock: its tempo set, tapped, started and stopped | the thread that calls [`turn`](master.md) |
