# timing: a time signature, and a clock anyone can work a beat out of

[`src/timing.zig`](../../src/timing.zig), [`src/timing/`](../../src/timing). Musical time
as values: what a bar is, which beat a clock is on at any moment, and how the machine's
audio clock lies against its processor's. Pure, integers only: no function here takes a
float, reads a clock or allocates. A grid holds its bars by it; nothing uses the clock
yet. What it is for, and what comes after it, is the umbrella's `docs/development/timing-plan.md`.

| File | Holds |
|---|---|
| `timing/signature.zig` | `Signature`, `Place`, `One`, `Bar`: a bar, a place in it, and who says where it begins |
| `timing/sections.zig` | `Section`, `Sections`: where a track's signatures begin |
| `timing/clock.zig` | `ClockFrames`, `Moment`, `Clock`: a tempo and a beat at a moment, and the bars from it |
| `timing/relation.zig` | `Relation`, `Line`, `StreamPlace`: the audio clock against the processor's, and where each stream is on it |

## Units

| Type | Is |
|---|---|
| `ClockFrames` | the machine's audio clock in frames, from the program's start and never reset: 64 bits, and a type of its own, since it is no place in a track and no stream's count |
| `Moment` | a clock frame and 2^-32 parts of the way to the next |
| `units.Beats` | a musical position in micro-beats |
| `units.BeatFrames` | a tempo, frames a beat in 32.32 |
| `units.MonoNs` | the processor's clock |

## A signature

A beat is what a grid and a clock count, and a tempo is beats a minute. A signature groups
beats and changes no tempo.

| Field | Is | 4/4 | 6/8 in two | 7/8 |
|---|---|---|---|---|
| `count` | the units in a bar, the upper number | 4 | 6 | 7 |
| `unit` | the note a unit is, the lower number | 4 | 8 | 8 |
| `units_a_beat` | how many units one counted beat is | 1 | 3 | 2 |
| `groups` | how they are felt, each group's size in order | none | 3, 3 | 2, 2, 3 |
| `bar()` | the bar's length in beats | 4 | 2 | 3.5 |

`holds()` is the one check: a count of 1 to 32, a unit that is a note down to a 32nd, a bar
of a whole number of micro-beats, and groups that add up to the bar or none. The other
functions are for one that holds.

`place(in_bar)` says which unit and which beat a place in the bar is in, each with the part
gone by in 2^-16. The two differ where a beat is more than one unit. In a bar that is no
whole number of beats the last beat is cut short.

`Bar` is where in the bars a beat is, of a track or of a clock: the bar's number, the place
in it, the signature in force and `One`, who says where the bars begin: a person set it, a
file, a library or a clock's sender states it, an analysis found it, or nothing says it and
beat 0 is taken. A beat pulse is drawn from it alone.

## A track's bars

A grid holds `Sections`, 1 to 16 of them (a first value), in the order they begin. Each is
24 bytes, in the form it is stored in, little endian, and has no padding but the bytes
named.

| Field | Is |
|---|---|
| `from` | where its first bar begins, in micro-beats of the grid, signed |
| `signature` | `count`, `unit`, `units_a_beat` and 8 of `groups`, a byte each |
| `one` | who says so, a byte: 0 set, 1 stated, 2 found, 3 taken |
| `sure` | how sure an analysis is of a one it found, of 255; 0 for any other |
| `reserved` | 3 bytes, 0 |

| Case | |
|---|---|
| Nothing says where the bars are | one section, taken: 4/4 from beat 0 as the grid numbers it |
| Before the first section | the first is carried back, its bars numbered below 0 |
| A section that begins before the bar before it is whole | cuts that bar short. It begins a bar |
| More than 16 | `Sections.of` refuses them, `TooMany`. What is kept where one source or several give more is [library.md](library.md#what-is-found-in-a-tracks-audio)'s |
| The track's frames are moved, or its first anchors lost, as in a file that begins later | the sections stay as they are and are at the same sound, as they are counted in beats |

`Sections.holds()` is the one check, of stored bytes too, made by `Grid.holds`: it refuses a
`one` that is none of the four, and reserved bytes that are not 0. `barAt(beat)` is for
sections that hold. Which sections a track has, of a person's, a library's and the analysis's, is
[library.md](library.md#what-is-found-in-a-tracks-audio)'s.

## A clock

A `Clock` is a tempo and a beat at a moment, so whoever holds one can say the beat at any
moment. Nothing ticks between threads, and a reading missed loses nothing.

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
| `barAt(moment)` | which bar from `bar_from`, and the place in it |

A change of tempo puts its origin at the nearest 2^-32 of a frame, so it moves no beat that
the clock still has right by more than 2^-33 of one. A beat that falls on a frame to the
last part may so be told one micro-beat early after a change.

## Two clocks

The audio clock and the processor's are two oscillators. Each stream of a device says the
frames it had played at its last period's end and when that was; `Relation` fits a line
through a window of those ends, all the time.

| Rule | |
|---|---|
| One rate | the streams of a machine run on one audio clock, so the ends of those that are placed give one slope together. A rate more than a thousandth from the one the program gave is no device's: it is not taken, and the last one stays |
| A place for each stream | the clock frame its first frame is: a whole number, found from its first `lock` ends. `place(stream, number)` gives it for that stream's number alone, and with it how far the measure was from the whole number |
| How it is found | against the ends of the stream the line is taken from, in the same stretch of time, so what makes both late together is in neither. An end further than `reject_ns` from the middle of the stream's own is left out, and of the rest the earliest eighth and the latest. Where there is no such stream, or fewer than half of `lock` ends of it were read in that stretch, it is found by the line |
| It is measured again | after each `lock` ends. Two measures together that are more than 5/8 of a frame from it put it where the second says, and `update` answers `moved`: whoever follows by it is brought in again. So a place found while the stamps were late is put right, and one that a steady lateness gave, which is within half a frame, stays. One stream alone that is later than it was by 5/8 of a frame (14 us) or more for two measures is moved while that lasts, and back after it |
| The line | `line`, a value to publish: a clock frame, its time, and a frame's length in 2^-32 of a nanosecond. It is taken from one stream that is placed, and passes to another only when that one ends or begins again |
| With no stream | the clock goes on by the line as it was; before any, by the rate the program gave |
| An end further than `reject_ns` from its stream's line | left out. After `lock` of them together the stream is begun again |
| A stream that stood, or was late for a time, as it began | so loses a wrong place in the same way, or has it put right, and is at its own within 500 ends after: 1.5 s |
| A stream that stood for less than `reject_ns` | is measured at its new place, as above. Where it is the one the line is taken from, the others are |
| An end read twice | one end, whether it was taken or left out |

| The program gives | |
|---|---|
| `streams`, `window`, `lock`, `reject_ns` | its decks, and how many ends the fit holds, how many place a stream, and how far is too far |
| a stream's number | another each time its device is begun |
| `begin`, before any stream | the clock's first frame. A stream that had already begun by then is given no place |
| an end of 0 frames | nothing: no period has ended, and it is not looked at |

The whole number is right while one stream's stamps are not later than the other's, as a
rule, by near half a frame, which is 11.3 us at 44,100 Hz. With 64 ends each 0 to 15 us
late, every one of 400 tries was right with the second 8 us later, 398 at 9 us, and 261 at
11 us. Beyond that the place is a frame out. How far the measure was from the whole number
says when it is near; nothing here can see it once it is past. Of 12,000 tries with the
stamps up to 2 ms late for stretches at random as the second began, or with the second
standing for up to 31 ms, and neither steadily later than the other, none was at a wrong
place 500 ends after. With the second steadily later too, a place a frame out measures
nearer to right and may take longer: at 8 us up to some thousands of ends. A scatter that
differs between the streams by 100 us and more, which is far past what was measured, moves a
place back and forth.

## How it is checked

| In | Holds |
|---|---|
| `signature.zig` | bars in 4/4, 3/4, 6/8 and 7/8; what is no signature; the unit and the beat of a place; every unit of a bar as long as the next to a micro-beat |
| `sections.zig` | the stored bytes; what is no list of sections; every unit of bars in 4/4, 3/4, 6/8 and 7/8; a track that changes signature in mid-bar; before the first section; a beat no track has. In `model/grid.zig`: a frame's place in the bars, and a grid whose first stretch gives way |
| `clock.zig` | a beat's moment and a moment's beat on both sides of the origin, and both against values worked in fractions, up to a hundred days of frames; the first moment of a beat, at a tempo that divides nothing; a change of tempo, a second one, and one in the place of the last; one change at a time; ten thousand changes, each inside 2^-33 of a frame; bars of 7/8 before and after the one |
| `relation.zig` | the second stream placed to the frame at ten distances from the first, with stamps 0 to 15 us late; the same with one end of its first far out, with four, with both streams later together, steadily or for a time, and with a stop before its place is known; a wrong place put right, where the stream is steadily later too, and one half a frame late never moved; two measures with a time unmeasured between them; the line of a stream that was moved; a short stop of either stream; few ends of the other to go by; the measure's distance from the whole number; a stream not placed, or that has played nothing, moves nothing; a rate that is no device's; the rate to a part in ten million; a time to its frame and back, the last time there is too; no stream, and the line passed from one to the other, when it ends and when it begins again; a late end, read once or often; a clock that stood; a stream a week old |

The ends are made by the tests, with the scatter measured on the unit when nothing was
rendered, but for one end 30 us off. The unit's own ends are not in the repository.

## Open

| |
|---|
| Whether the stamps place two streams to the frame on a unit: the plan's measurement 1 |
| The board the clocks are published on, and the rules of a master and its followers |
