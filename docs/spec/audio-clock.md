# The audio clock against the processor's

Status: Built.
Source: `src/timing/relation.zig`.

The audio clock and the processor's are two oscillators. Each stream of a device says the frames it had
played at its last period's end and when that was; `Relation` fits a line through a window of those
ends, all the time. No program uses it yet.

## Implements

None: it is what the others are built on.

## Interfaces

| Call | Is |
|---|---|
| `Relation(shape).begin(now, rate)` | before any stream: the clock's first frame, and the rate that the program gives. A stream that had already begun by then is given no place |
| `update(which, number, edge)` | a period's end read from a stream: the frames it had played, and when, as `units.MonoNs`, the processor's clock. Answers what became of it, `moved` among them |
| `end(which)` | a stream is over |
| `place(which, number)` | the clock frame that the stream's first frame is, for that stream's number alone, and how far the measure was from the whole number |
| `audio()` | all of it as a value to publish: the line, and each stream's number and place |
| `Line.momentAt(ns)`, `timeAt(moment)` | a time as a moment of the audio clock, and back |

| The program gives | |
|---|---|
| `streams`, `window`, `lock`, `reject_ns` | its decks, and how many ends the fit holds, how many place a stream, and how far is too far |
| a stream's number | another each time its device is begun |
| an end of 0 frames | nothing: no period has ended, and it is not looked at |

## Behaviour

| Rule | |
|---|---|
| One rate | the streams of a machine run on one audio clock, so the ends of those that are placed give one slope together. A rate more than a thousandth from the one the program gave is no device's: it is not taken, and the last one stays |
| A place for each stream | the clock frame its first frame is: a whole number, found from its first `lock` ends |
| How it is found | against the ends of the stream the line is taken from, in the same stretch of time, so what makes both late together is in neither. An end further than `reject_ns` from the middle of the stream's own is left out, and of the rest the earliest eighth and the latest. Where there is no such stream, or fewer than half of `lock` ends of it were read in that stretch, it is found by the line |
| It is measured again | after each `lock` ends. Two measures together that are more than 5/8 of a frame from it put it where the second says, and `update` answers `moved`: whoever follows by it is brought in again. So a place found while the stamps were late is put right, and one that a steady lateness gave, which is within half a frame, stays. One stream alone that is later than it was by 5/8 of a frame (14 us) or more for two measures is moved while that lasts, and back after it |
| The line | `line`, a value to publish: a clock frame, its time, and a frame's length in 2^-32 of a nanosecond. It is taken from one stream that is placed, and passes to another only when that one ends or begins again |
| With no stream | the clock goes on by the line as it was; before any, by the rate the program gave |
| An end further than `reject_ns` from its stream's line | left out. After `lock` of them together the stream is begun again |
| A stream that stood, or was late for a time, as it began | so loses a wrong place in the same way, or has it put right, and is at its own within 500 ends after: 1.5 s |
| A stream that stood for less than `reject_ns` | is measured at its new place, as above. Where it is the one the line is taken from, the others are |
| An end read twice | one end, whether it was taken or left out |

## Limits and budgets

Whole numbers only. No clock is read, and nothing waits or is allocated. A period's end is a constant
amount of work, whatever the window; one in `lock` sorts as many ends of two streams.

The whole number is right while one stream's stamps are not later than the other's, as a rule, by near
half a frame, which is 11.3 us at 44,100 Hz. With 64 ends each 0 to 15 us late, every one of 400 tries
was right with the second 8 us later, 398 at 9 us, and 261 at 11 us. Beyond that the place is a frame
out. How far the measure was from the whole number says when it is near; nothing here can see it once it
is past. Of 12,000 tries with the stamps up to 2 ms late for stretches at random as the second began, or
with the second standing for up to 31 ms, and neither steadily later than the other, none was at a wrong
place 500 ends after. With the second steadily later too, a place a frame out measures nearer to right
and may take longer: at 8 us up to some thousands of ends. A scatter that differs between the streams by
100 us and more, which is far past what was measured, moves a place back and forth.

## How it is checked

The tests beside the code. Their ends are made by the tests, with the scatter measured on the unit when
nothing was rendered, but for one end 30 us off. The unit's own ends are not in the repository.

- the second stream placed to the frame at ten distances from the first, with stamps 0 to 15 us late
- the same with one end of its first far out, with four, with both streams later together, steadily or
  for a time, and with a stop before its place is known
- a wrong place put right, where the stream is steadily later too, and one half a frame late never moved
- two measures with a time unmeasured between them
- the line of a stream that was moved
- a short stop of either stream
- few ends of the other to go by
- the measure's distance from the whole number
- a stream not placed, or that has played nothing, moves nothing
- a rate that is no device's
- the rate to a part in ten million
- a time to its frame and back, the last time there is too
- no stream, and the line passed from one to the other, when it ends and when it begins again
- a late end, read once or often
- a clock that stood
- a stream a week old

## Open

| Open | Settled by |
|---|---|
| Whether the stamps place two streams to the frame on a unit | measurement 1 of [the plan](../../../docs/development/timing-plan.md) |
