# A deck

Status: Built.
Source: `src/deck.zig`, `src/deck/model.zig`, `src/deck/sent.zig`, `src/deck/heard.zig`.

The model of a deck: its state as one value, what it is sent, an event applied to it, and the step of its
next block. Every program that has a deck runs this one. A player runs it on its deck's thread, once an
event and once a block, and makes the block's sound from where it holds the track. A recording of a deck's
events run again through it gives what the deck did.

This page has the state, the events, and the one way in which a deck's place is written. What a deck does is
on a page a function:

| Page | Has |
|---|---|
| [deck-step.md](deck-step.md) | a block's step: the motor, the platter over it, the direction |
| [deck-tempo.md](deck-tempo.md) | the tempo, its range, lock and slider |
| [deck-points.md](deck-points.md) | the cue point, hot cues, the pads, and a press that waits for its beat |
| [deck-loops.md](deck-loops.md) | loops, loops of beats, stored loops, a jump of beats |
| [deck-slip.md](deck-slip.md) | slip, and a rev slip |
| [deck-search.md](deck-search.md) | a tap, and a search kept up |
| [deck-emergency-loop.md](deck-emergency-loop.md) | a track of which no more will come |
| [marks.md](marks.md) | a track's points and grid, as a deck has them |
| [deck-lights.md](deck-lights.md) | what a deck shows, and its lights |
| [deck-rest.md](deck-rest.md) | what is proposed and not built |

## Implements

| Definition | Here |
|---|---|
| spec:conventions#acts-where-it-is "the whole frame nearest where its next sound starts, held within the track" | `here` |
| spec:conventions#cut-on-its-frame "begins exactly there, at the speed it is to play, with no fade" | `Cut`, and a block at one step |
| spec:conventions#refused-changes-nothing | `Refused`, which says why: `next` gives back the deck as it was, but for what the event says of the key itself: a loop key or a search key is then down, or up, and a hold whose time came is made |
| spec:conventions#one-set-of-consequences "by why it was made" | `move` ([the move](#the-move)) |
| spec:conventions#hand-goes-on-holding | `move`, by the platter's `cued` |
| spec:conventions#empty-deck, spec:conventions#moved-by-hand | each press's own test of the track and of `scrub` |
| spec:conventions#sent-and-lost "a loop's, a rev slip's, a search's and a pad's actions that are kept up are let go" | the event `released` |
| spec:deck/play-pause#starts, spec:deck/play-pause#stops "it is stopped from the press" | `pressPlay` |
| spec:deck/play-pause#plays-on, spec:deck/play-pause#stops-sounding | the flag of `Holds`' `preview` |
| spec:deck/play-pause#end-stops "That it ended is said once" | `after`, and `After.ended` |
| spec:deck/load#at-its-start, spec:deck/load#forward, spec:deck/load#deck-keeps | the event `load`, as [the state](#the-state) says of each part |
| spec:deck/load#kept-up-ends, spec:deck/load#under-a-hand | the same: every hold ended, and the platter's `loaded` |
| spec:deck/load#goes-with-the-track | the same, and `next`, which empties the marks |

## Interfaces

Every type is a value. Nothing allocates, does I/O or reads a clock, and there is no float. A time is an
argument, `u64` nanoseconds on the clock that the jog's replies are stamped by. A deck's place and its points
are whole numbers of its own frames in 32 bits. Between frames a place is a `sinc.position.Position`, and a
speed is a `Step` ([sinc.md](sinc.md)).

### What a program gives

`deck.Of(d: Description)` is the deck of a program, every number of which is given at compile time.

| Field | Is |
|---|---|
| `Loaded` | the type that a load names a track by. It is held, compared and handed back, and never read |
| `jog` | the jog's numbers, for the tracker and the platter ([jog.md](jog.md)) |
| `rate` | the deck's frames a second |
| `block_frames` | the frames of a block |
| `tempo_limit_ppm` | what a tempo is held to either way. It is not less than the widest range |
| `scrub_turn_frames` | the frames that a turn moves the deck by, in a move through the track |
| `loop_hold_ms` | the hold's time of the loop keys |
| `search` | the search's numbers: `control.search.Numbers`, the same for every program unless it gives its own |
| `shape` | the resampler's shape, for the greatest step a block holds |

`Of(d).Tracker` and `Of(d).Platter` are the jog's at those numbers. The platter's thresholds stay a value at
run time, so that a recording is run again with others without a build.

### The calls

| Call | Does |
|---|---|
| `next(deck, marks, tracker, limits, event, wake)` | applies one event. Gives the deck after it, the cut it made, why it refused a press if it did, what the platter's machine noted, and what the press changed of the track's points (`edit`). The marks are changed in place |
| `step(deck, tracker, limits, wake)` | the step of the next block, and the deck as the block begins ([deck-step.md](deck-step.md)) |
| `after(before, stepped, outcome)` | the deck after that block, from where the block's walk left it |
| `stepOf(tempo)` | the step of a tempo. No other place makes a speed from a tempo |
| `view(deck)` | the deck as it is shown ([deck-lights.md](deck-lights.md#what-is-shown)) |

A program's block is `step`; then the sound made round the deck's loop from `stepped.from` to
`stepped.asked`, whose walk is `sinc.Resampler(d.shape).block`; then `after`, given that walk's `Outcome`.

### The state

| Part of `Deck` | Is | A load |
|---|---|---|
| `tempo` | the tempo, its range, lock and slider ([deck-tempo.md](deck-tempo.md)) | keeps it |
| `times` | the brake's, the start's and the lift's, in ms | keeps them |
| `shift`, `pads`, `quantize`, `slip`, `instant`, `rim` | the modifier down; the pads' mode; and the four that are on or off, the last whether the jog is [all rim](jog.md#all-rim) | keeps them |
| `reverse` | the direction is reverse | makes it forward; an unload keeps it |
| `holds` | what is kept up ([below](#what-is-kept-up)) | ends every one |
| `searched` | the jog while a search has it, and null else ([deck-search.md](deck-search.md#the-jogs-part)) | null: a load ends every hold |
| `platter` | what the platter is doing ([jog.md](jog.md#the-states)) | the platter's own `loaded` |
| `track` | `empty`, or `loaded` with a `Playing` | made anew |

Only a deck that holds a track has a place, a length and a `transport`, which is `stopped` or `playing`. A
`Playing` is the load, the length, `at` (where the next block starts), the motor's step and the last block's,
the cue point, the loop, the loop's end that the jog moves, a jump that waits, the place underneath, and what
there is of a track that can no longer be read. "At its end" is found by comparing and is no state.

### What a deck is sent

A deck is sent events and nothing else, each applied in the order it is given. No level is published beside
them, so two changes inside one turn are both applied, and none overtakes another. A program merges its own
events with the jog's replies by the time at which each happened.

| `Event` | Is |
|---|---|
| `command` | one of the program's, below |
| `reply` | a reply of the jog, which the tracker has just taken in: the touch gone on or off, the counts moved, what the keys at the jog did, and its time |
| `wake` | a turn with nothing else in it. Told a deck while `Holds.waiting` says so, for what the time alone brings |
| `marks` | the track's points and grid as its file has them ([marks.md](marks.md)) |
| `points` | what presses on every deck that has the track made of its hot cues and stored loops ([marks.md](marks.md#one-track-on-two-decks)) |
| `remains` | the frames there are of a track of which no more will come, or none when it can be read again ([deck-emergency-loop.md](deck-emergency-loop.md)) |

| `Command` | Carries | Changes |
|---|---|---|
| `load`, `unload` | the track's name and its length; nothing | the track |
| `shift` | down or up | `shift`. Let go, a move through the track ends. Nothing else carries the modifier: what goes by it reads this |
| `slide`, `tempo_reset`, `tempo_range`, `tempo_range_kept` | the slider's place in parts a million of its travel; nothing; nothing; a range's place in `control.tempo.ranges_ppm` | the tempo |
| `brake_ms`, `start_ms`, `lift_ms` | a time | that time |
| `slip` | | `slip` turned over, or `instant` with the modifier down |
| `jog_mode` | | `rim` turned over ([all rim](jog.md#all-rim)) |
| `track_back` | | the place, to the track's start ([deck-search.md](deck-search.md#the-tracks-start)) |
| `quantize` | on or off | set. One control may be for several decks, so a press says what they are to have |
| `reverse`, `reverse_up` | | the direction, or a rev slip |
| `loop_in`, `loop_in_up`, `loop_out`, `loop_out_up`, `four_beat`, `four_beat_up`, `reloop` | | the loop |
| `loop_store`, `loop_call`, `loop_delete` | nothing; the way; nothing | the stored loops |
| `pad`, `pad_up`, `pad_mode` | the pad's number from 0; the same; the mode | by the mode. Nothing of what a pad means is sent |
| `search`, `search_up` | the way | a search |
| `released` | | every loop key, pad, search key and rev slip let go, because events before it were lost. The cue point's hold is the jog's and stays. The sender follows it with the levels as they stand |

A let-go of what the deck does not have as down is passed over, so a sender may say that a key is up without
knowing whether its press arrived. Play and the cue point's keys come with the jog's reply, as `Pressed`.

## Behaviour

### One event

In this order `next`:

1. applies the event. In one reply the touch is first, then play, the cue point's press and its let-go, then
   the turn;
2. applies it again as with quantize off, where it would have begun a wait for a jump to a stretch of the
   track that the deck cannot play on to ([deck-emergency-loop.md](deck-emergency-loop.md));
3. refuses it, `unreadable`, where the deck would go to a place that can no longer be read;
4. ends the hold that `four_beat` began, where the loop that it made is no longer the one that plays;
5. begins or ends the move of a loop's end by the jog;
6. begins or ends slip, by what the event changed;
7. makes the event's change to the marks: a point, `points`, `marks` and `remains`;
8. puts a deck that is outside its run of a track that can no longer be read in the run it stands in, or the nearest.

### The move

Every write of a deck's place that is not a block's own walk or a load is `move`, which is given why. One
table then says what follows. One caller adds to it: `jumpBy`, for a stopped deck's step of a search.

| Why | The cue point | The loop | Slip | A jump that waits | The platter is told | The cut |
|---|---|---|---|---|---|---|
| `cue`: back to the cue point | stays | stays | ends | ends | yes | `cue` |
| `cue_set`: the cue point marked where the deck stands | the place | stays | stays | ends | yes | none |
| `hot_cue`: a hot cue, at once | the point | left where the point is outside it | ends unless slip is on | ends | yes | `hot_cue` |
| `hot_cue_waited`: the same, made on its beat | the point | the same | ends unless a hot cue's pad keeps the deck away | ends | yes | `hot_cue` |
| `reloop`: into the loop that is set | stays | plays | stays | ends | yes | `reloop` |
| `seam`: a place taken by the loop's own rule, a loop gone back to its start, and a playing deck put inside what there is of its track | stays | stays | stays | stays | yes | `reloop` |
| `end_moved`: the jog moved a loop's end before the deck | stays | stays | stays | stays | no: the jog is the loop's | `reloop` |
| `loop_call`: a stored loop called | the loop's start | the one called, playing | ends | ends | yes | `cue` |
| `jump`: a jump of beats, a tap of a search | stays | moves with the deck | stays | ends | yes | `jump` |
| the same, for a stopped deck's step of a search | stays | stays where it is. Where the step takes the deck out by the end that its direction wraps at, left, still set | ends where the loop is left, with what kept the deck away | ends | yes | `jump` |
| `scan`: a skip of a search kept up, and back to the track's start | stays | left, still set | ends, with what kept the deck away | ends | yes | `jump` |
| `slip`: slip's return | stays | stays | ends | ends | yes | `slip`, where the place is another |
| `platter`: a held record at rest, a move through the track | stays | stays | stays | stays | no: the place is the platter's | none |

A cut is counted when the deck sounds, which the caller knows. A move to another stretch of a track that can no
longer be read ends slip and a jump that waits, whatever its row says.

### What is kept up

`Holds` has a place for each thing that can be kept up on a deck. Nothing else says which key sounds a stopped
deck, what keeps a deck away, or which key is down since when. A load and an unload end every one.

| Place | Begun by | Keeps | Ended by |
|---|---|---|---|
| `preview` | the cue point's press or a hot cue's pad, on a stopped deck | its key; that play was pressed meanwhile | that key's let-go; the cue point's press on a playing deck; a stored loop called; for a pad's, another mode and `released` |
| `hand` | the record held on a playing deck with slip on | | the hand off |
| `loop` | a loop begun on a playing deck with slip on; a slip loop's pad | | the loop left |
| `pad` | a hot cue's pad on a playing deck with slip on; a slip loop's pad. The last pressed has it | its key | that pad's let-go; another mode; `released`; for a slip loop's, its loop left |
| `rev_slip` | `reverse`, where it is a rev slip ([deck-slip.md](deck-slip.md#a-rev-slip)) | | `reverse_up`; play; `released` |
| `loop_in` | `loop_in` | when it began, until its hold is made | `loop_in_up`; `released` |
| `loop_out` | `loop_out` | | `loop_out_up`; `released` |
| `four_beat` | `four_beat` on a deck that was not looping | when it began | its hold made or lapsed; `four_beat_up`; its loop left; `four_beat` again; `released` |
| `search_forward`, `search_back` | `search` on a deck with a track | when it began; then whether it searches and the blocks heard since its last skip | its `search_up`; `released` |

`hand`, `loop`, `pad` and `rev_slip` are what keeps a deck away. The place underneath is kept while any of them
stands, and what ends slip with no return ends all four. The end of the track that stops a deck does too.

A hold's time is the wake's milliseconds in 14 bits, and how long it has been is a difference that wraps at
16.384 s. A hold of the loop keys is made at the first wake from `loop_hold_ms` to twice that after the press, and
lapses at a later one. So a thread that stood still makes no hold late, but where it stood for a whole wrap to
within a hold's time. A search's is made at the first wake from its time on.

### An end of the track

`after` stops a deck that its walk ran off the end, and a playing deck in reverse that its motor, or a hand turning it
back, takes onto the first frame. It
ends what keeps the deck away and a search that is kept up. `After.ended` says so for the block that met the end,
and not for a hand that goes on pushing the record against it. A deck in a rev slip is stopped by neither end.

## Limits and budgets

| Limit | Is | Held by |
|---|---|---|
| A `Deck` | 280 bytes at the most, and 280 at the XDJ-XZ's numbers in 64 bits and in 32: a deck's thread reads all of it each block | an assertion in `Of`, for every description |
| A hold | 16 bits; all of them 20 bytes | the test of the holds |
| A `Command` | 12 bytes with a load named in 32 bits, and to be at most 16 | the program that has the ring, since the size is its `Loaded`'s |
| A track | under 2^31 frames. A longer one fails an assertion | the program's load, which refuses it |
| A hold's time | under 8.192 s | an assertion in `Of` |
| An event, and a step | a constant amount of work, but for a search of the grid and of the eight stored loops | |
| Arithmetic | 64 bits, and 128 in the tracker, the grid and a move through the track | its cost on the XDJ-XZ is measured by its program's `src/measure/turn.zig` |

An event that a program has no room to send is the program's to answer for, by `released` and the levels.

## How it is checked

`zig build test -j2`, and the same tests built for the deck's 32-bit processor. They run at the XDJ-XZ's numbers
as values.

| Tests | Hold |
|---|---|
| `src/deck/heard.zig` | a deck as it is heard. Events go in, each at its time, and a block's samples come out, over a track whose every sample names its frame. Each case says what is heard |
| the same, "whatever a deck is sent, in any order" | events of every kind in any order, from a seed. After each event and each block the deck is in its track; nothing that was let go holds it; slip ends on the place underneath; a playing deck is moved by nothing that is not said as a cut; a refused event changes nothing but its key; the cue point is moved only by its own press, a pad and a stored loop |
| `src/deck/model.zig`, "the move is the one writer of a deck's place" | each row of [the move](#the-move) |
| the same, "the holds: a place for each, begun and ended alone" | `Holds`, and its size |
| the same, "events are applied in the order sent" | the modifier before and after a press |
| `src/deck/sent.zig` | the names and the order of the commands, which a recording is read by |

A program that replays recordings names these cases and fields in its own text, so one renamed here is renamed
there in the landing that takes this Core.

## Open

| Open | Decides it |
|---|---|
| Two rules for one thing: a hot cue played at once ends slip unless slip is on; made on its beat it ends slip unless a hot cue's pad keeps the deck away. They differ where slip is switched between the press and the beat, and for a pad pressed on a stopped deck that a hand keeps away. Proposed: the second for both | the deck's next change |
| A press is taken at the turn that reads it, 3 to 10 ms after it on the XDJ-XZ: a first value | trying it on the unit |
| Where a point set on a deck is kept | [points.md](points.md) |
