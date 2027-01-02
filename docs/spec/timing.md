# timing: a time signature, and a clock anyone can work a beat out of

[`src/timing.zig`](../../src/timing.zig), [`src/timing/`](../../src/timing). Musical time
as values: what a bar is, which beat a clock is on at any moment, and how the machine's
audio clock lies against its processor's, with a board by which threads give each other
their clocks. Integers only: no function here takes a float, reads a clock, waits or
allocates. A grid holds its bars by it; no program uses the clocks or the board yet. What it is for, and what comes after it, is the umbrella's `docs/development/timing-plan.md`.

| File | Holds |
|---|---|
| `timing/signature.zig` | `Signature`, `Place`, `One`, `Bar`: a bar, a place in it, and who says where it begins |
| `timing/sections.zig` | `Section`, `Sections`: where a track's signatures begin |
| `timing/clock.zig` | `ClockFrames`, `Moment`, `Clock`: a tempo and a beat at a moment, and the bars from it |
| `timing/relation.zig` | `Relation`, `Line`, `StreamPlace`, `Audio`: the audio clock against the processor's, and where each stream is on it |
| `timing/follow.zig` | `Follows`, `Name`, `Deck`, `Follower`: which deck is master, and which clock each follower follows |
| `timing/board.zig` | `Board`: the clocks side by side, for the threads that write and read them |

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
beat 0 is taken. [A beat pulse](scene.md#the-beat-pulse) is drawn
from it and how far the sound goes in one refresh.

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
| `tempoAt(moment)` | the tempo then, by whether the last change is still to come |
| `barAt(moment)` | which bar from `bar_from`, and the place in it |
| `countAt(moment, every)` | the number of the last bar, or of the last of so many equal parts of a beat, that has begun |
| `momentOfCount(count, every)` | the first moment of that bar or part; null before the audio clock began, or past what is counted |

A change of tempo puts its origin at the nearest 2^-32 of a frame, so it moves no beat that
the clock still has right by more than 2^-33 of one. A beat that falls on a frame to the
last part may so be told one micro-beat early after a change.

A light, a MIDI tick or an effect is found by `countAt`: one who keeps the last number it
acted on, and acts on what is past it, does so once for each, however its own turns fall
and through changes of tempo. A MIDI clock's tick is a part of 24, which is no whole number
of micro-beats, and the count is exact all the same.

That is for a clock whose beat runs on. Where a deck puts its clock on its track (below) a
count can move by half a beat's parts, or by a bar; and where the master changes hands out of
the beat, its parts of a beat by as much. What is past the number is then acted on a little
early, and after a move back nothing is until the count has come up to it. When the master
changes hands its bars are another deck's, with other numbers; and when a clock's signature
changes, every bar before is counted at the new length. So a reader of bars takes its number
afresh when `signature` changes, and a reader of the master's when `state.master` does too.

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

`audio()` is all of this as a value to publish: the line, and each stream's number and
place.

## The master and who follows

`Follows(shape)` holds the rules. The `shape` says how many decks a program has, how many
ports a MIDI clock can come in on and go out on, and whether it has Link. One thread, the
timing thread, calls `turn` with what everyone asks, each deck's own clock and the moment.
It changes `state`, a value to publish, which nothing else writes, and answers whether it
did. What is asked is a standing value and not a message, so none can be missed.

| A clock's name | Is |
|---|---|
| `global` | the machine's own. It is always there: the timing thread publishes it before its first turn |
| `master` | the clock of the deck that is master. It is none of its own |
| `link`, `midi` and its port | from outside. The timing thread gives `turn` what it hears of them, and `state.outside` says whether each is there, absent, or lost: gone without an end, which is a fault until it is there again |
| `deck` and its number | a deck's own. It is read, and is no clock to choose |

| Who is master | |
|---|---|
| A deck can lead | while it plays a track with beats and has published a clock that holds |
| The first that can | is master. Of two in one turn, the first by number |
| MASTER pressed on a deck that can lead | it is master. Of two pressed in one turn, the later by number |
| MASTER pressed on one that cannot | refused, counted, and not kept for when it can |
| The master can lead no more, and another can | the other is master. It is not given back unasked |
| The master can lead no more, and none can | it stays the master, and `leads` is false: there is no such clock to follow |
| Its count, when it changes hands | runs on, to the nearest beat. Its beats are the new deck's own, so `shift`, what is added to that deck's count, is a whole number of beats. With both in the beat nothing moves. Its bars are the new deck's. Where the old one has no clock left, `shift` stays |

| Who follows what | |
|---|---|
| A follower | a deck, a MIDI port out, the Link session, the mixer. Each asks for a clock or for none, and has the one the state gives it |
| The master | does not follow itself. What it asked for stays, and has its effect when another is master. It may follow any other clock |
| A clock that is not there | is followed by nobody, and stays chosen |
| A circle | refused. There is one that can be: Link follows the master while a deck follows Link. Any deck counts as the master in it, since any can come to be it, so no change of hands closes one |
| A clock the program has not, and `deck` | refused |
| What is refused | is counted once, and the follower keeps what it had. `asked` beside `given` shows it. It is given as soon as it may be, in the same turn where another lets go |
| A deck that is refused | asks from then for what it was given, which turns its SYNC off where that was nothing: a press is answered when it is made, and not minutes later. Link's choice and a MIDI port's are settings, and stand |
| `followed` | someone follows the master and would be moved with it: a deck that plays, a MIDI port out, or Link. The mixer does not count, as it is told the beat again |

`follows` and `deckFollows` give the clock a follower is to follow now, or none. They are not
for the lights: SYNC's is lit where a deck was given a clock, there or not, the master's own
too, and MASTER's on `state.master`.

What a deck owes the rules, as the one who writes its clock:

| A deck's clock | |
|---|---|
| On its track | is at the place the deck's distance from a clock is measured from: where its motor is and not what is heard in slip, and in a loop as if it had not looped. So two decks in the beat stay so, whichever of them loops and takes the master |
| While nobody follows it: it is not the master, or `followed` is false | is kept on its track. So a deck that comes to be master has its clock on its track already, and `shift` is worked out from that. In reverse or a scratch the count goes back with the track |
| While it is the master and `followed` | runs on, whatever its track does. Its beat moves only where the deck itself follows another clock, as Link, and that moves. Who follows it is then brought in, as by any clock that moves |
| When it is put on its track | its beat moves to the nearest at which it is right, by half a beat at most, and `bar_from` to the nearest at which its bars are, by less than a bar. So a jump moves neither number by what the deck jumped. `shift` is not worked out again, and need not be |
| When the deck stops | stays as it was with `playing` false, and is put on its track as the deck starts |

## A deck kept to a clock

`join` says what a deck that follows does in its next block: at what speed it goes, and, where
it is put elsewhere, from which place. Both are worked out anew for each block from the clock,
the block's first moment, the track's grid and the deck's place, so nothing adds up. It is
pure, and holds of a deck what `Kept` says, in 80 bytes. It is for a deck that goes
forward with no hand on it and whose track has beats; the deck asks it of no other. It says
nothing where the clock's tempo needs more than twice the track's own speed: the deck does not
follow then, and is brought in when it can again. It knows neither the track's end nor a loop,
so a place it gives that is past one is the deck's to deal with.

| `Kept` | Is |
|---|---|
| `factor` | the deck's tempo as a share of the clock's: half, the same or double. `Factor.of` gives the one whose speed is nearest a given one, the track's own or the deck's, as a ratio, of those of at most twice the track's own, and none where there is none |
| `offset` | how far from the beat it is kept, set by `nudged` from where a hand has left it |
| `looped` | how far the returns of its loop have taken it back, added up by `returned` in 2^-16 of a micro-beat and dropped by `left` |
| `how` | in the beat, sliding, or waiting for a beat of the clock. It begins as not looked at, and is so again where the deck is found more than 1/32 of a beat off |

| The deck is | Its next block |
|---|---|
| in the beat | at the speed at which its beats are as long as the clock's, half as long or twice, to 2^-32 of a frame a frame. That is one number while neither tempo changes. Within half a frame of its place nothing is added |
| up to 1/32 of a beat off, and within 1 part in 1,000 of the clock's tempo | the same and a small change of speed: what would close the distance in 4,096 frames, 2 in a hundred at the most, which comes and goes over 2,048. At another tempo it is brought in as from further off, but for that no jump moves it: it takes the tempo and then closes the distance so |
| further off, and slides | over `slide_beats` beats of the clock, x from 0 to 1. Its speed past the clock's goes as `faster * (1 - x)`, and with it a bend of `6x(1 - x)` of what that line leaves, to the nearest beat. So the most it bends is one and a half times what is left, shared over the beats. Both go by the clock's beat and not by time, so each change of the clock's tempo on the way moves its end by a few frames at most, and they are closed as above |
| further off, and jumps | put at the nearest place in the beat, or the next one on where that is before the track's start, at the clock's tempo |
| further off, and waits for the beat | as it was, until the block that reaches the clock's next beat. That block begins as a jump does, so the deck's own beat is on the clock's to the frame |

A clock that changes its tempo inside a block has each of its tempos for its part of it, and a
track that does is counted in beats across it. So a deck stays within a frame of its place
through both at the tempos music has, and within three where one of them changes in nearly
every block.

A slide knows how far from the beat it is to be at each of its beats, and where its clock is to
be as a block begins. More than 1/32 of a beat from either, the deck or its clock has been moved,
as by a nudge, a loop that was left or a clock put elsewhere. A slide as long as any then begins
from where the deck is, at the speed it has. A deck that waits for a beat of a clock that is put
elsewhere waits for the next one, unless it is put no more than 1/32 past that beat.

## The board

`Board(shape)` is placed once by a program. Each value on it is a published one
([realtime.md](realtime.md)) on cache lines of its own: a write never waits, and a read is
one attempt.

| On it | Written by |
|---|---|
| each deck's clock | the thread that makes that deck's blocks, by `writer(name)` |
| the global clock, Link's, each MIDI port's in | the timing thread, by the same |
| `state`, as above | the timing thread |
| `audio`, the line and each stream's place | the timing thread |

| A reader | |
|---|---|
| `reader()` | one for each thread that reads. It holds its own copy of the board |
| `refresh()` | reads what has changed since. What was met as it was being written stays as it was, is counted in `torn`, and is read the next time |
| `clock(name)` | a clock as last read, and from it a beat, a bar or a tempo at any moment; null where none was ever read. The master's has `shift` added, to its count and to its bars' beginning alike |
| `state`, `audio` | as last read |

The state is read before the clocks, so the clock of a deck it says is master is never
older than the state is, unless that clock was met as it was being written. The reader then
has the one before, or none: a follower told to follow a clock that is null goes on as it
was until the next read.

## How it is checked

| In | Holds |
|---|---|
| `signature.zig` | bars in 4/4, 3/4, 6/8 and 7/8; what is no signature; the unit and the beat of a place; every unit of a bar as long as the next to a micro-beat |
| `sections.zig` | the stored bytes; what is no list of sections; every unit of bars in 4/4, 3/4, 6/8 and 7/8; a track that changes signature in mid-bar; before the first section; a beat no track has. In `model/grid.zig`: a frame's place in the bars, and a grid whose first stretch gives way |
| `clock.zig` | a beat's moment and a moment's beat on both sides of the origin, and both against values worked in fractions, up to a hundred days of frames; the first moment of a beat, at a tempo that divides nothing; a change of tempo, a second one, and one in the place of the last; one change at a time; ten thousand changes, each inside 2^-33 of a frame; bars of 7/8 before and after the one; bars and parts of a beat counted, and the first moment of each; 24 ticks a beat, each once, over twenty thousand turns of any length |
| `relation.zig` | the second stream placed to the frame at ten distances from the first, with stamps 0 to 15 us late; the same with one end of its first far out, with four, with both streams later together, steadily or for a time, and with a stop before its place is known; a wrong place put right, where the stream is steadily later too, and one half a frame late never moved; two measures with a time unmeasured between them; the line of a stream that was moved; a short stop of either stream; few ends of the other to go by; the measure's distance from the whole number; a stream not placed, or that has played nothing, moves nothing; a rate that is no device's; the rate to a part in ten million; a time to its frame and back, the last time there is too; no stream, and the line passed from one to the other, when it ends and when it begins again; a late end, read once or often; a clock that stood; a stream a week old |
| `follow.zig` | the first to be master; a master that stops or has no beats; MASTER on each, on one that cannot lead, on both at once, and its count wrapped; ten thousand changes of hands with the count unmoved, and changes out of the beat; the master's own choice; who counts as following; the circle from either end, at once, and let go; clocks that no one may choose; a clock absent, there, lost and back, each told once; a master whose clock is gone or is none; twenty thousand turns of anything, held to the rules above |
| `board.zig` | each clock read where it was written; the master's from its deck's; each kind of value met as it is written, kept, and read the next time; two readers |

The ends are made by the tests, with the scatter measured on the unit when nothing was
rendered, but for one end 30 us off. The unit's own ends are not in the repository.

## Open

| |
|---|
| Whether the stamps place two streams to the frame on a unit: the plan's measurement 1 |
| What keeps the global clock: its tempo set, tapped, started and stopped. It comes with the thread that calls `turn` |
| The thread that calls `turn`, and gives a deck its clock: the plan's step 7. How a deck follows one and keeps its own is in [deck-follow.md](deck-follow.md) |
