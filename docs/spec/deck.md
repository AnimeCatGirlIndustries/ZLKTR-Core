# deck: a deck's model, its cues and its loops

The deck model owns events, motion, jumps, quantization, loops and slip. The consumer reads audio and maps hardware controls. Physical validation remains separate.


A deck is a turntable with a track on it: a tempo, a motor, a platter under a hand, a place
in the track, a cue point and a loop. The same model serves both consumers.

- the deck program runs it on its deck's thread, once an event and once a block, and makes
  the block from its arena;
- the desktop runs the same model for a deck of its own, replays a recording of the unit
  against a change before it reaches the unit, and edits the points a deck plays.

## Where it is

| File | Holds |
|---|---|
| `src/deck.zig` | the map: `model`, `sent`; `Of`, `Description` |
| `deck/model.zig` | `Description`; at its top `Transport`, `Key`, `Holds`, `Adjusting`, `Loop`, `Tempo`, `Cut`, `Refused`, `Reply`, `Outcome`; in `Of(description)` `Platter`, `Tracker`, `Load`, `Command`, `Playing`, `Track`, `Deck`, `Event`, `Next`, `Stepped`, `After`, and `stepOf`, `next`, `step`, `after` |
| `deck/sent.zig` | at its top `Adjust`, `Pressed`; in `Of(Loaded)` `Load`, `Command` |
| `sinc/resample.zig` | in `Resampler(shape)`: `begins`, `Block`, `block`, the position half of a deck's block ([sinc.md](sinc.md), "A deck's block") |

A program keeps what is its own: the block made from where it holds the audio, the ring its
commands cross and the size of one on it, the report and the trace, the thread, the jog's
bytes, and its numbers, given as a `Description`. What begins and ends a program's deck
thread is no event of a deck.

### The description

`deck.Of(comptime d: Description)`: a namespace generic over what a program's deck is made of.

| Field | Is | `zlktr-xz` gives |
|---|---|---|
| `Loaded: type` | what a load names a track by: held, compared and handed back, never read here | `arena.Loaded` |
| `jog: jog.tracker.Jog` | the jog's numbers, for the tracker and the platter | `config.deck.jog`'s |
| `rate: u32` | the deck's frames a second | `config.arena.rate` (44,100) |
| `block_frames: u32` | the frames of a block: a motor's start or brake is a share of a speed a block | `config.audio.block_frames` (128) |
| `tempo_limit_ppm: i32` | the tempo held to this either way before it is a step; not negative, and no less than the widest of the tempo's ranges | `config.deck.tempo_limit_ppm` |
| `scrub_turn_frames: u32` | the frames a turn of the jog moves the playhead in a scrub | `config.deck.jog.scrub_turn_frames` |
| `shape: sinc.Shape` | the resampler's shape, for the greatest step a block holds | `sinc.shape.shared` |

`Of(d).Platter` is `jog.platter.Of(d.jog, d.rate)` and `Of(d).Tracker` its tracker: a program
takes its tracker and its platter from here, or makes them from the same numbers, which is
the same type. The platter's thresholds stay a run-time value (`jog.platter.Limits`), given
to `next` and `step`.

### The calls

| Call | Does |
|---|---|
| `next(deck, marks, tracker, limits, event, wake_ns) Next` | one event applied: a command, a reply's edges with its time, a turn's wake, or the track's file's marks. The deck after it, the cut it made, the press it refused and what the platter's machine noted. `marks` are the track's, in the deck's frames: the deck's own, kept beside the deck for their size, and changed by `next` and nothing else |
| `stepOf(tempo_ppm) Step` | the step of a tempo: the one place a speed is made from a tempo |
| `step(deck, tracker, limits, wake_ns) Stepped` | the step of the deck's next block and the deck as it begins: the two steps the block is asked at (`from`, `asked`), a held platter's place, a scrub's jump, a cut made at the block's start (`taken`: a jump that waited for its beat, or a scan's skip), the correction, what the clock moved in the platter's machine, the tracker's answer. Nothing is read of a track |
| `after(before, stepped, outcome) After` | the deck after the block `stepped` asked. `before` is the deck `step` was given; `outcome` is what the block's walk found: where it left the deck (`at`), whether a step was held at the greatest (`held`), whether it ran off an end (`ended`). A walk run back off the start leaves the deck on frame 0; a held platter's place past the greatest step is given up and its anchor moved; an end of the track stops the deck. `After` says the deck, the step the block ended at, the frames given up, and whether an end was met in this block. An empty deck is unchanged, at a step of 0, and `outcome` is not read |

A block, for a program: `step`; then the block made at `stepped.deck`'s place from
`stepped.from` to `stepped.asked` round the deck's loop (`Loop.played`), whose walk is
`sinc.Resampler(d.shape).block`; then `after` with that walk's `walked.at`, `held` and
`walked.ended`. Everything `zlktr-xz`'s `make` returned is in `After`, `Stepped` and its own
block.

Every type is a value; nothing allocates, does I/O or reads a clock; no float. A position is
`sinc.position.Position`, a step `sinc.position.Step`. A time is given as nanoseconds, a
`u64` on the clock the jog's replies are stamped by (`wake_ns`, `Reply.ns`), as `zlktr-xz`
gives it, and is a `units.MonoNs` from where the tracker and the platter take it. A deck's
place and its points are whole numbers of its own frames in 32 bits:
a program refuses a track longer than that at its load.

### What it must still fit

| Budget | Now | Held by |
|---|---|---|
| `Deck` | at most 264 bytes: read whole every block. 264 at `zlktr-xz`'s numbers, on the host and on the deck's 32-bit build: 24 of them are a jump that waits for its beat (quantize), 24 what there is of a track that can no longer be read, 16 slip's place and what holds the deck away (slip), and 8 its direction, a level of one byte, and the SEARCH keys' two holds, carried to the deck's alignment | a compile-time assertion in `Of`, so it holds for every description |
| `Command` | 12 bytes at `zlktr-xz`'s load, at most 16 | the assertion and the test, in `zlktr-xz` beside its ring: the size is its `Loaded`'s to give |
| A track's length | below 2^31 frames: a place is held to the track as a signed 64-bit number of 2^-32 of a frame (`within`), and a longer track fails its assertion | the program's load, which refuses a track far shorter (`zlktr-xz`: an hour) |
| A turn's arithmetic | 64-bit steps, and 128-bit products where the tracker and the grid need them: their cost on the unit's processor is `zlktr-xz`'s to measure ([jog.md](jog.md), Open) | `zlktr-xz`'s `src/measure/turn.zig` |

### How it is checked

`zig fmt --check`, the check for every target and the deck's 32-bit tests here, at
`zlktr-xz`'s numbers as values and a load named in 32 bits as it names one.

| | |
|---|---|
| What a deck is sent, and its audio | `sent`: a load holds the program's track's name, and the names and order a recorded trace reads; `sinc.resample`: a deck's block begins on the nearest whole frame and plays the track's frames, and holds each step and is the walk from where it begins |
| A deck as it is heard | [`deck/heard.zig`](../../src/deck/heard.zig): key and hand events go in, each at its time, and the block's samples come out, over a track whose every sample names its frame. The cases say what is heard. A long run sends a deck events of every kind in any order, from a seed, and holds it after each event and each block to what is true of every deck: it is in its track, a key let go holds nothing, slip ends on the place the deck keeps underneath, a playing deck is moved by an event only by a cut that is said and a deck heard by a block likewise, a stopped deck only by an event that may move one, a refused event changes nothing but its own key and, where a block has begun or left a loop, what any event then settles, the jog done with a loop's end is the hand's that is on it, the cue point is moved by an event only by CUE, a pad or a stored loop, a key that waits its time is as it was after a wake before it (4 BEAT's while the loop it made is played), a sample is of the place it was made at, and a playing deck's every place is in what there is of a track that can no longer be read, and no end but its track's stops it. That the place underneath is the right one is the cases' to say |

In `zlktr-xz`: its pure tests, among them that a playing deck's block is its track's frames
as they are and that a deck whose lane was unloaded plays silence, counted; the unit's
recorded turns replayed through `tools/jog-replay`, which reads the trace's text and the
names of the model's enum cases, so a case or a field renamed here is renamed there in the
landing that pins it; and the `deck` and `far` areas on the emulator.

## A track's marks

A deck's model reads two things of its track beyond its length: its stored points and its
beat grid. Both are core's already (`model.points.Points`, `model.grid.Grid`), in a file's
own frames. Nothing makes them from a file, and nothing gives them to a deck.

| Piece | Is |
|---|---|
| `model.marks.Marks` | a track's marks: `points: Points` and `grid: Grid`, in one rate's frames, and no pointer. About 3.6 KiB, so a deck holds it beside its state in memory of its own, as it holds its jog's tracker, and gives it to `next` by `*const`. Everything here writes one through a pointer and returns none |
| `model.marks.pointsOf(entries, rate_hz, length, out) u32` | Serato's markers (`serato.markers`' entries) made the model's: a cue's milliseconds its nearest frame at the file's rate, its index the hot cue's, a loop's two ends a stored loop; an entry out of the track, a loop whose end is not past its start or an index past the model's eight is left out, and how many were is returned. Serato stores no main cue: `Points.cue` stays undefined. A cue's colour and name are read by `serato.markers` and not kept by `Points` (Open) |
| `model.marks.gridOf(object, tag_tempo, rate_hz, length, scratch, out)` | a track's grid from its tags. Serato's beat grid (the bytes `tags.readObject` gave) made the model's: each marker's seconds its nearest frame, its beats to the next the anchor's beat number, the first marker beat 0 and no bar stated, the last marker's tempo the tail. With no such object, or one of no marker, the tag's stated tempo (`tags.tempoAt`) is `Grid.tempo`. `Grid.none` with its reason otherwise: no source, more markers than a grid holds, a tempo out of range, markers that do not hold together (`Grid.holds`). The only float is Serato's own value, read once into whole frames and millionths of a beat a minute |
| `Marks.at(from_hz, to_hz, to_length, out) u32` | the same points and grid in another rate's frames (`units.framesAt`, `units.beatFramesAt`), for a track `to_length` frames long there, which whoever converted the audio says: a deck converts once, at its load. Two points that land on one frame stay two; a point past the shorter track's last frame is held on it; a loop left with no frame is left out and counted; anchors that no longer rise, or leave the track, make the grid `none`, `malformed` |
| `tags`: an MP3's tag | `tags.Where` finds an ID3v2 tag at an MP3's first byte as it finds a WAV's and an AIFF's chunk and a FLAC's comments. A tag at the file's end only (ID3v1) holds neither |
| `tags.Where`, `tags.Place` | where a file's tags are, looked for as the file is read: a walk that waits on bytes its source does not hold and goes on from where it stood, as the picture's find does. A deck's loader holds a window of its file, which has let the file's start go by the time a WAV's or an AIFF's tag arrives after the audio; `readObject`, which begins at the file's first byte, is for a file held whole. `tags.objectAt` and `tags.tempoAt` read from a place found |
| `model.marks.read(source, place, rate_hz, length, room, out)` | the whole of it in one call: the tags at a place read, Serato's markers and grid or the tag's tempo made the marks. A read that fails for bytes not held is made again; tags that do not hold together are said (`Read.unread`) and give nothing. `Room` is the caller's working memory, about 11 KiB |

Built: [`model/marks.zig`](../../src/model/marks.zig) and `tags.zig`'s `Where`, with their
tests: each rule above on bytes the tests make, the conversion between rates, an MP3's tag
followed by audio and an MP3 with none, a WAV's tag found with its start let go. A deck's
own use of them (the marks `next` changes) is [what a deck does](#what-a-deck-does).

`serato.zig` still holds only Serato's values as stored ([serato.md](serato.md)). What turns
them into the model's was left to each program; it is `model.marks` from this step, since
the deck's loader and the desktop's scanner need the same one.

A program finds the tags with its own file reads (`tags.Where`), reads the marks at the
file's rate (`marks.read`), converts them to its deck's (`Marks.at`) and gives its deck the
marks with the load or after it: a WAV's and an AIFF's tag lies after the audio, so
marks may come after the track plays. Marks that come late leave every point the deck has
set or cleared since the load as the deck left it.

The marks are the deck's state with the deck, and `next` alone changes them, so that every
program that runs a deck has the same marks after the same events. A deck's are a
`TrackMarks`: the track's `Marks`, which is the file's model and says nothing of a deck,
and beside it what the deck has done since the load (`touched`, a bit a point it set or
cleared; `filled`, its file's marks taken).

| Event | The marks |
|---|---|
| a pad that sets or clears a hot cue, `loop_store`, `loop_delete` | the point set or cleared, the loop kept or its place cleared, before `next` returns: the deck's next event reads it. The point is the deck's own from then to the next load (`TrackMarks.touched`) |
| `load`, `unload` | emptied, with what the deck had made its own: another track's marks are none of this one's |
| `Event.marks`, the track's file's marks once the program has read them | taken once a load (`TrackMarks.fill`): each point of the file's the deck has neither set nor cleared, and the grid when there is none. A point the deck set stays, and one it cleared stays cleared. A loop the deck stored keeps the place it took, and the file's loop of that place is not taken. Marks sent again for the same load, and marks sent a deck with no track, change nothing |

The deck is a value of 264 bytes at the most and the marks about 3.6 KiB, so `next` takes
the deck by value and the marks by a pointer; what shows or keeps the marks reads them
after `next`.

### What a deck shows

`Deck.view(deck) View` is the deck as it is shown and reported, one definition for every
program and every reader: the screen, a jog's display, a report, a trace. A reader takes
the view and works out nothing of the deck from other fields. The view holds what
something shows or says today, and a field is added with its first reader: what sounds a
stopped deck, a jump that waits, the loop's end the jog moves and the platter's state are
the deck's and are not in it, having none yet.

| `View` | Is |
|---|---|
| `of`, `frames` | the track held, null for an empty deck; its length |
| `at` | where the next block starts |
| `transport` | `stopped` or `playing` |
| `on_cue` | stopped exactly on the cue point: the frame, and no part of one. The rule CUE's press uses |
| `cue` | the cue point |
| `loop` | `LoopView`: the loop's state by name and its ends, 0 for an end it has none of |
| `slip` | where the motor has gone on to while slip holds the deck away, null otherwise |
| `slip_loop` | the loop is one that holds the deck away, so that `slip` does not go round it |
| `tempo`, `locked`, `caught` | the tempo in parts a million, its lock, whether the slider has caught it. The lock and the catch are read by a program's trace of the deck's state; whether a screen or a jog's display shows them is open (proposed: both do) |
| `range` | the tempo's range: its place in `control.tempo.ranges_ppm`, the settings row's value |
| `slip_on`, `instant`, `quantize`, `shift`, `pads` | the deck's levels and what its pads do. SHIFT is read by a program's trace of the deck's state |
| `reverse` | the deck's direction: true in reverse. A rev slip does not change it |
| `rev_slip` | a rev slip is held ([Rev slip](#rev-slip)): for REV's light |

An empty deck's view is its levels and its tempo, and nothing of a track. The view is 64
bytes at zlktr-xz's numbers.

### A deck's lights

`deck.lights.Of(View, rate)` is what a deck's keys and pads show, its LOAD key and its jog's
ring with them, for a deck whose frames are `rate` a second. The
lights blink, and a blink begins when what it shows began, so they are a `State` that takes
each view as it is seen and a function of that state and a time. A program keeps one
`State` a deck and holds no rule of its own, and sees a view at each look: SLIP's beat (below)
goes by the track and is as of the view last seen. The blinks' and the pulse's times are the
program's (`lights.Times`), since they are a machine's; none of them is 0.

| Call | Does |
|---|---|
| `State.seen(view, about, now_ms) State` | what the lights show after this view: no track, a track loading (whatever the deck holds), on the cue point, playing, stopped elsewhere, and since when; the loop's state and since when; a cue marked when the deck comes to stand on its cue point from playing or from elsewhere, or when the same track's cue point moves, and not by a load; SLIP, reverse, instant start and since when, the pad mode; whether the track runs out, and since when |
| `About` | what the lights go by beside the view, each of it optional: the hot cues set in the track the deck holds; that track's grid; whether the deck's next track loads; whether what LOAD would load is a track (the browser's chosen row, where the browser is shown); whether the ring is to say that the track runs out, which is the setting `jog.end_warning` |
| `ending(view) bool` | whether the track runs out: the deck plays forward, and what is left of the track is heard, at the deck's tempo, within `constants.deck.ending_s` (30 s). Held away, by the place it goes back to, and so also while that rests on the track's end, as the let-go ends the track. Not round a loop, unless the loop is what holds the deck away (`slip_loop`): the track then runs out beneath it |
| `State.at(times, now_ms) Lights` | the lights then, each blink lit first, but for SLIP's beat: a key's lit or not; a pad's and a pad mode key's a `Colour`, each of red, green and blue a share of 255 of its full light, all 0 for dark, and whether it is dim. A program turns a share into its light's own number |

| The deck | PLAY | CUE | LOOP IN | LOOP OUT | Source |
|---|---|---|---|---|---|
| no track | off | off | on | on | captured, candidate |
| a track loading | on | off | blinks, `loop_in_ms` | on | captured, candidate |
| stopped on its cue point | blinks, `play_at_cue_ms` | on | on | on | captured, candidate |
| playing | on | on | on | on | captured, candidate |
| stopped elsewhere | blinks, `play_stopped_ms` | blinks, `cue_stopped_ms` | on | on | captured, candidate |
| a cue just marked, a track held | as its state | as its state | blinks, `loop_in_ms`, for `marked_for_ms` | as its state | captured, candidate |
| a loop started, a track held | as its state | as its state | blinks, `loop_in_ms` | on | our own choice |
| a loop played round, a track held | as its state | as its state | blinks, `looping_ms` | with LOOP IN | our own choice |

The other lights:

| Light | Shows |
|---|---|
| RELOOP | lit while a loop is set; blinks with LOOP IN while the loop is played round; dark with no loop, one only started, no track, or a track loading |
| REV | lit while the deck's direction is reverse, and while a rev slip is held |
| SLIP | lit while the deck's SLIP is on. Instant start turns the light over for `instant_for_ms` every `instant_every_ms`, from when it was turned on: a short dark in a lit light, a short light in a dark one. While something holds the deck away from its place underneath (`View.slip`, [Slip](#slip)), neither shows: the light is lit for the first half of each of the track's beats as that place passes them, and dark for the second, so it beats where the deck will be. A loop no longer than half a beat underneath can keep it in one half. Where no beat is known there, and once the place has stood still for `away_ms` (a deck paused in a loop, the track's end), it blinks, `away_ms` lit and as long dark, counted from when the deck went away |
| TEMPO RESET | lit while the track held is at its own speed, playing or not; dark off it and with no track |
| LOAD | blinks with LOOP IN while the deck loads; else lit while what it would load is a track |
| the jog's ring | lit; blinks, `ending_ms`, while the track runs out, unless `jog.end_warning` is off |
| HOT CUE, BEAT LOOP, SLIP LOOP, BEAT JUMP | white, orange, blue, red; the chosen pad mode's lit, the others dim |
| the pads, in HOT CUE | white where the hot cue is set in the track held, dark where it is not, through a load of the next too; white until a point has a colour (Open) |
| the pads, in BEAT LOOP and SLIP LOOP | the pad whose loop is played round blinks with the loop's lights, in its mode's colour, and the others are dark. It is known by the loop's length, whatever made the loop and on a loop made longer or shorter; none blinks for a length no pad has, with no beat's length known, or through a load |
| the pads, in BEAT JUMP | dark |

The sources, so that neither table is read as authority:

- **Captured, candidate.** Read from the frames the stock program of zlktr-xz's machine
  wrote to a jog, against the transport it showed, each state seen once or twice
  (zlktr-xz's link spec, "The patterns"). LOOP OUT was lit in every state seen.
  The pad mode keys' four colours are from one frame it wrote to the erp controller, the
  chosen key's lit and the others' dim.
- **Our own choice.** The loop's rows, for which no capture has a loop begun or played, and
  the rest of the second table.
- **Never looked at on a unit.** No row of either has been checked against the lights
  themselves. Until one is, every row is a candidate.

Core states no blink time: `Times` has no default, and a program's configuration is the
one place they are written.

## What a deck does

What is felt, written here to be read by the owner at the unit; built as written, and
changed if he says so. What is built today (CUE, the manual loop, IN and OUT ADJUST) is
`zlktr-xz`'s `docs/components/deck/spec/deck.md`, "Cues and loops".

Common to all of it:

- **A jump is a cut on its frame.** The deck's next block begins exactly there at the speed
  it is to play, without a fade. Count jumps by kind and check for audible artifacts.
- **A jump tells the platter.** A hold goes on anchored at the new frame where the platter
  is; a nudge ends, Free, so that it keeps nothing of the place the deck left; a spin on a
  playing deck goes on to the motor (`jog.platter.cued`).
- **Where the deck is**, for a press: the whole frame nearest where its next block starts,
  as for the keys built today. A press is taken at the turn that reads it.
- **A point is where audio is.** A program keeps the frames round every point resident, so
  a jump never waits for disk. A jump
  to frames not resident is silence until they are, counted, and the block does not wait.
- **A scrub takes no jump, and an empty deck none.** Refused, counted.
- **A hand goes round a loop.** In a loop a place is a place round it: the block's walk takes
  the deck round the loop that plays, and a hold's place goes with it, the nearest to the
  deck of those a whole number of the loop's lengths apart (`roundLoop`, in the block's
  step). A hand turning the record round the loop and resting has the deck inside the loop,
  where the counts put it round the loop, either way. What a block held at the greatest step
  gives up is measured the same way, the nearer way round (`after`): a block that went round
  the loop gives up what the hand ran ahead, never the loop's length with it. Built with beat loops; before them a hold's
  place went on past the loop's end, and a resting hand put the deck there, outside its loop.

### The pads

A deck has eight pads (`sent.pads`) and a pad mode (`Deck.pads`, a `sent.PadMode`), which
is the deck's own: hot cues at first, kept across a load and an unload. The deck is sent a
pad going down (`pad`, its number from 0), coming up (`pad_up`) and a mode's key pressed
(`pad_mode`), and nothing of what a pad means: that is the mode's.

| Mode | A pad down | Its let-go |
|---|---|---|
| `hot_cue` | the hot cue of its number ("Hot cues") | the point's let-go, when the pad is the one that sounds the deck or holds it away with slip |
| `beat_loop` | a loop of beats: the pads 1/4, 1/2, 1, 2, 4, 8, 16 and 32 (`PadMode.beats`; "Beat loops") | nothing |
| `slip_loop` | a slip loop of the same beats ("Slip") | the slip loop left, when the pad is the one that holds it |
| `beat_jump` | a jump of beats: the pads 1 back, 1 on, 2 back, 2 on, 4 back, 4 on, 8 back and 8 on (`PadMode.jump`; "Stored loops and the beat jump") | nothing |

| | |
|---|---|
| A mode's key, another mode's | every pad the deck holds is let go first, as that pad's own let-go does it; the pad's own let-go then finds nothing |
| The mode's own key | nothing |
| A pad's let-go the deck does not hold, in any mode | passed over |
| A pad past the eighth | passed over |
| `released` | every pad held is let go; the mode stays |

### Hot cues

Built: the pad's press and let-go in the mode `hot_cue`, `pressHot` and `letGoHot` in
[`deck/model.zig`](../../src/deck/model.zig), with a test a row of the table below. The
press that sounds a stopped deck is one hold, `Holds`' `preview`: whether one does, whether PLAY was
pressed meanwhile, and whose key it is (CUE's, or a pad's). Every hold a deck has is in
`Holds` ("Holds", below), and `Deck` is no larger.

Eight points, `Points.hot`: a pad's number is its point's, at the pad's press (`pad`, with
SHIFT as the deck holds it) and its let-go (`pad_up`).

| Pressed | The deck | Does | A cut |
|---|---|---|---|
| a point not set | loaded | the point is set where the deck is; the deck goes on as it was | |
| a point set | playing | goes to the point and plays on from it | `hot_cue` |
| a point set | stopped | goes to the point and sounds from it at the tempo's step for as long as the pad is held; let go, it goes back to the point and stops, as CUE does from the cue point; PLAY pressed meanwhile, it plays on | `hot_cue`, and again at the let-go |
| a point set, under a hand | stopped or playing | goes to the point; the hold goes on from it where the platter is, so the hand has the record at the point | `hot_cue` when playing |
| with SHIFT, a point set | loaded | the point is cleared | |
| with SHIFT, a point not set | | refused | |
| any, in a scrub; any, on a track of no frames | | refused: a scrub takes no pad, to set and to clear as to play | |

- A jump to a hot cue moves the cue point to it: CUE then returns there.
- A hot cue played out of a loop leaves the loop (it stays set); one played to a place inside
  the loop that plays keeps it.
- Only one press sounds a stopped deck at a time: CUE held, or one pad. A second pad pressed
  while one holds the deck sounding takes the deck to its own point and the hold with it.

### Beat loops

Built: a pad in the mode `beat_loop` and the case `four_beat`
of what a deck is sent, the holds the deck times itself, and `beatLoop`, `loopInHeld` and
`resize` in [`deck/model.zig`](../../src/deck/model.zig), with a test a row of the table
below; the grid's part is [model.md](model.md#a-cleared-point-and-a-loop-of-beats). What
length a loop is, is read from the loop and the grid (`Grid.expOf`).

The deck holds its loop keys (`Deck.holds`): LOOP IN and LOOP OUT are down from `loop_in`
and `loop_out` to `loop_in_up` and `loop_out_up`. 4 BEAT is not kept as down: the deck
keeps only its hold, from a `four_beat` on a deck that was not looping until the hold is
made, `four_beat_up` comes, or the deck no longer plays the loop that press made (left, or
another begun). A hold is the deck's to time. A press keeps the wake it was learnt at, and
a deck whose key waits (`Holds.waiting`) is told each turn's wake with nothing else in it
(`Event.wake`); the first wake from the description's `loop_hold_ms` after the press makes
the hold, once. Which end of a looping deck's loop the jog moves is read from the keys
(`Holds.adjust`): IN's while LOOP IN is down, else OUT's. `released`, a load and an unload
let go of them all.

| A hold's time | |
|---|---|
| Kept as | the wake's ms, 14 bits: a difference that wraps at 16.384 s |
| Made | at the first wake from `loop_hold_ms` to twice it after the press |
| Lapses | at a first wake later than that: a thread that stood still for a hold's time more makes no hold |
| Late | only when the thread stood still a whole wrap, to within a hold's time: the hold is made then |

A loop a number of beats long, from where the deck is, looping at once.

| Sent | The deck | Does | A cut |
|---|---|---|---|
| a BEAT LOOP pad (a length, two to a power beats: -2 is a quarter of a beat, 5 is 32) | loaded, not looping a loop of that length | a loop from where the deck is, that many beats of the grid long (`Grid.loopOf`), and the deck loops | |
| a BEAT LOOP pad of the length of the loop that plays | looping | leaves the loop and plays on; the loop stays set | |
| `four_beat` (whether SHIFT is held) | not looping | as the BEAT LOOP pad of 4 | |
| `four_beat` | looping | the loop doubled; with SHIFT, halved | `reloop` when the deck is sent back |
| LOOP IN held its time | a start set, not looping | a loop of 4 beats from the start set; a deck that has played past its end meanwhile is where it would have been in the loop | `reloop` when the deck is sent back |
| LOOP IN held its time | looping | nothing: IN held on a looping deck is the jog's, IN ADJUST | |
| 4 BEAT held its time, from a press on a deck that was not looping | looping | the loop doubled: eight beats | `reloop` when the deck is sent back |
| 4 BEAT held its time | no longer playing the loop its press made: left, or left and another begun | nothing: the hold ended when the loop was left | |

- With a grid of a tempo alone (`Grid.tempo`), a beat's length is the tempo's and the loop
  starts where the deck is: `Grid.loopOf` gives it. With no grid the press is refused,
  counted (`Refused.beat_loop`), as is IN held with no start
  set, and any of them on an empty deck.
- A loop that would end past the track is refused, never cut short.
- **A loop of beats is one by its length, however it was made.** A loop is a power of two
  of beats long when the grid's loop of that many beats from its start ends within a frame
  of its end (`Grid.expOf`: a 64th of a beat to 65,536 beats). So a loop made by a pad
  is one, and so is a manual loop whose IN and OUT fell on two beats' frames; a pad
  of that length leaves it, and it is resized by its beats.
- A loop of beats halved or doubled becomes the grid's loop of half or twice the beats from
  its start, so it stays on the beat however often it is resized: doubled by its frames, a
  quarter of a beat at 128 beats a minute would be 31 frames short of 32 beats after seven
  doublings. Any other loop, with or without a grid, and a loop of beats past the lengths
  the grid gives, is halved and doubled by its length in frames.
- Halved, the loop is never shorter than one frame: a loop of one frame halved is refused
  (`Refused.loop_size`). A deck left past the new end by a halving goes to where it would
  have been in the shorter loop: its place past the start, less whole lengths of the new
  loop. So a loop halved on the beat stays on the beat. The platter is told, as at any jump.
- Doubled past the track's end, refused. A loop is resized only while it plays: 4 BEAT on
  a deck that does not loop makes a loop.

### A track that can no longer be read

Built: `Event.remains`, `There`, `Remains`, `inRun`, `outgrown`, `putInside` and `keptThere` in
[`deck/model.zig`](../../src/deck/model.zig), with its cases there and in `deck/heard.zig`. No
program sends the event yet.

A drive is pulled, or a file can no longer be read, in the middle of a set. What is in memory
still plays. So that a deck's motor never plays it into silence, it makes a loop by itself when
it comes to the end of that.

A program sends `remains` once no more of the track will come: the runs of frames that are
there (`There`), each without a gap and with a gap between any two: two that touch are sent as
one. Of a long track these are the one round the deck and those
round its cue point, hot cues and loops. They are kept with the track's marks; the deck has the
one it is in, or of a deck that stands in none the nearest, and that is "what there is" below. A track that is there whole needs none, and audio that is only
late is no cause. Sent with null, the track can be read again; runs that are none of the
track's are left out, and with no other nothing changes. A load clears it. At an end that is not the track's own the program
leaves out as many frames as the resampler's filter reaches, 64 at the most (`kernel.reach_max`):
a block between two frames, or at another speed, reads that far past its last place.

| | |
|---|---|
| Made | in the block that would reach the end of what there is that the deck's direction goes to, whatever moves the deck there: the motor, a scan, a hand that pushes it on. Until then the deck plays all it has, and its loop keys do as ever |
| The loop | the last four beats there, up to the last frame, on a beat or not: a length of whole beats keeps the deck on the beat. Two beats, one or a half where there is no room for four, the longest that fits; all there is where that is less. With no beat's length, 2 s |
| In reverse | the first beats there, from the first frame |
| The other end | a hand that pulls the record back to it, a rev slip, or a motor that still turns round after REV, rests there, silent, as at the track's own start, up to a block before it. Let go, the deck plays on from there, and slip puts it where it would have been. No loop is made |
| An end that is the track's own | makes none: the deck plays to it and is stopped there |
| A loop the deck plays, whole inside | plays on. One that would take the deck outside is left, still set, where it would go round or at the end of what there is, whichever comes first, and the deck plays on from there. With SLIP on, slip puts it where it would have been |
| LOOP EXIT | leaves the loop. The deck plays to the end of what there is and round again. A stopped deck's loop is left wherever the deck stands: leaving is no jump |
| A pad, CUE, RELOOP, CALL or a tap of SEARCH to another run | goes there, and what there is is that run from then. With QUANTIZE on it is at once: no block goes on from one run to another. Slip ends where the deck is put, as in a scan, and so does a jump that waits for a beat of the run it left |
| A pad, RELOOP, CALL or a tap of SEARCH to a place in none | refused, counted (`unreadable`), at once or with a beat to wait for, and of a stopped deck that stands on that place already; the deck is as it was. SEARCH's key is up all the same |
| A jump that waits for its beat | made first where its beat is there, and at once where it is not. One to a place that is not in the deck's run ends when the program says so |
| SEARCH held | the scan keeps to what there is, and is over at either end of it: the deck plays on from there |
| A deck found outside, as by PLAY on one that stood there | put inside by whole lengths of the beats at that end, a cut, said as `reloop`. So it is on the beat it was on where that is a whole number of beats and the tempo does not change between. Past the end its direction goes to, it is in the loop; before the other, it plays on from there. A hand at rest on it goes on from there too |
| Slip's place underneath | goes round the loop too, once it is at the end of what there is; at the other end it waits for the motor to turn round. One that is not in the deck's run when the program says so ends slip, and one of a deck put inside is put inside with it, by the same lengths |
| A stopped deck | makes none. CUE goes to its point, there or not |
| A grid that comes late (`Event.marks`) | makes the loops its own beats, if none is made yet |
| Kept | nowhere: it is the deck's loop, lit as one, and no point of the track is changed. SLIP does not hold the deck away by it |

### One stream of events

A deck is sent events and nothing else. Every level a deck acts on is the
deck's own field, changed only by an event, in the order the events were
sent.

| Event | The deck's field | Rule |
|---|---|---|
| `shift: bool` | `Deck.shift` | SHIFT went down or came up. Let go, a scrub ends. TEMPO RESET, a hot cue's pad, 4 BEAT, LOOP IN, REV, a SEARCH key's let-go and the jog read this field; no event carries SHIFT of its own |
| `loop_in`, `loop_in_up`, `loop_out`, `loop_out_up`, `four_beat`, `four_beat_up` | `Deck.holds` | A loop key went down or came up: its press's own rule, and the key held by the deck for its hold and for the end the jog moves ("Beat loops"). A let-go of a key the deck does not hold is passed over: the deck is as it was, so a sender may say a key found up without knowing whether its press was sent |
| `slide: i32` | `Tempo.slider`, `Tempo.ppm` | Where the slider stands, in parts a million of its travel (`control.tempo.place`); every event is a new reading. The deck makes it a tempo over its range ("The tempo's range") |
| `tempo_range` | `Tempo.range`, `Tempo.ppm` | TEMPO RANGE pressed: the next range |
| `tempo_range_kept: u8` | `Tempo.range`, `Tempo.ppm` | Set, not gone on from: from a kept setting, or when the sender sends a deck its levels afresh. A range's place in `control.tempo.ranges_ppm` |
| `brake_ms`, `start_ms`, `lift_ms`: `u16` | `Deck.times` | One time changed, in ms |
| `slip` | `Deck.slip`, or `Deck.instant` with the deck's SHIFT down | The key pressed: turned over. With SHIFT it turns instant start ([deck-transport.md](deck-transport.md), "Instant start") and leaves slip as it is |
| `reverse` | `Deck.reverse`, or `Holds`' `rev_slip` | REV pressed. With `Deck.shift` down a rev slip begins, or is refused. With it up a rev slip begins when `Deck.slip` is on and the deck plays with its direction forward, and in every other case the direction is turned over ("Reverse", "Rev slip") |
| `reverse_up` | `Holds`' `rev_slip` | REV let go: a rev slip ends. Nothing with none held |
| `search`, `search_up` (forward or back) | `Holds`' `search_forward`, `search_back` | A SEARCH key went down or came up: the deck holds and times it, and its let-go before its time is a tap ("Search") |
| `quantize: bool` | `Deck.quantize` | Set: by its key, from a kept setting, or when the sender sends a deck its levels afresh. One key may be for several decks, so a press says what they are to have, the other of what the deck last reported, and none is left apart by an event it lost |
| `pad`, `pad_up`, `pad_mode` | `Deck.pads` | A pad went down or came up, or a mode's key was pressed: what a pad does is the deck's mode's ("The pads") |
| `released` | the pad's holds, `Holds`' `pad` and `preview`, `rev_slip` and the SEARCH keys' | Events before it were lost, a pad's let-go perhaps among them: every pad the deck took as held is let go, as its own let-go does it. CUE's hold is the jog's and stays. The sender follows it with the levels |

No level is published beside the events, so two changes inside one turn
are both applied and none overtakes an event sent before it. An event is
lost only when its sender has no room for it; what a sender does then is
the sender's contract (for the XDJ-XZ, zlktr-xz's deck spec: the levels
are sent afresh). Tests: "events are
applied in the order sent" and "SLIP is the deck's to turn over, and QUANTIZE is set" in
[`deck/model.zig`](../../src/deck/model.zig).

A jog's reply and a program's events are applied in the order the program gives them: it
merges them by the time each happened.

### The tempo's range

A deck holds its tempo's range: one of `control.tempo.ranges_ppm`, the tempo the
slider asks at a stop. The ranges are the options of the settings row
`tempo.range` ([settings.md](settings.md)), 6, 10, 16 and 50 parts a hundred, and a
deck begins at the row's default, 10. The range is the deck's own state, each
deck's its own. A program keeps it in the settings from the view's `range`
and sends a kept one back as `tempo_range_kept`.

| Event | Deck | What the deck does |
|---|---|---|
| `slide` | the slider writes the tempo (not locked, caught) | the tempo is the slider's share of the range: `control.tempo.over(range, place)` |
| `slide` | locked | the place is kept and the tempo stays |
| `slide` | not caught | the place is kept; the slider catches the tempo when what it asks over the range reaches or passes it, and writes from there |
| `tempo_reset` | locked | unlocked, the tempo kept |
| `tempo_reset` | not locked, SHIFT down | locked: the slider moves nothing |
| `tempo_reset` | not locked, SHIFT up | the tempo is 0 |
| `tempo_reset`, unlocking or to 0 | the slider stands on the tempo: what it asks over the range is the tempo | it has met it, so it writes the tempo from there, whichever way it goes, and `tempo_range` takes it along |
| `tempo_reset`, unlocking or to 0 | it stands elsewhere, or was never read | not caught |
| `tempo_range` | any | the range is the next in the list, the first after the last |
| `tempo_range` | the slider writes the tempo and has been read | the tempo is at once the same share of the new range: a playing motor at the tempo's step is at the new one's, an exact step, from its next block |
| `tempo_range` | not caught | the slider catches the tempo if what it asks over the new range is on the tempo, or the other side of it from what it asked over the old: then the tempo is what it asks. Else the tempo stays |
| `tempo_range` | locked, or the slider never read | the tempo stays |
| `tempo_range_kept` | any | the range is the one named, and the tempo as after `tempo_range`; a place past the last range is passed over |

A program's slider is a place and nothing else: no program holds a range, and
what a program shows of the range it reads from the view's `range`.

### Key lock

Not built: a deck's speed and pitch move together over every range. Proposed,
for MASTER TEMPO (the tempo changed and the pitch kept): a state of the deck,
turned over by its key, shown in its view, and kept as a settings row a deck.

| A block is made by | When | Pitch |
|---|---|---|
| The resampler, as today | key lock off; or the platter held, nudged, spun or scrubbed; or the motor starting, braking or turning | follows the step |
| A stretcher | key lock on, the platter free, the motor at the tempo | the track's own |

Going from one to the other is a crossfade of a stated length, so a hand on
the platter is heard at once. Open: whether the widest range is refused or held
to a limit with key lock on (proposed: refused past 16% until the stretcher is
measured at it), and what the stretcher costs a turn, measured before the key is
bound.

### Quantize

Built: the case `quantize`, `Deck.quantize`, `Waiting` and `Playing.waiting`, `onBeat`,
`waitFor`, `standing` and `made` in [`deck/model.zig`](../../src/deck/model.zig); the grid's part is
`Grid.beatNear` and `Grid.beatFrom` ([model.md](model.md#a-cleared-point-and-a-loop-of-beats)).

The deck's own level, set by the event `quantize`. It changes nothing on a deck whose grid has no beat's place: with a tempo alone, or no grid, every press is as
without it.

- **A point set is on the beat.** A hot cue set, a loop's start (IN), a loop's end (OUT), a
  beat loop's start: the frame of the grid's beat nearest where the deck is
  (`Grid.beatNear`), behind the deck or ahead of it. An end put on a beat behind the deck
  leaves the deck past it: it is put where it would have been in the loop, as at a halving
  (`reloop`), and so is a deck past the end of a loop of beats whose start was put on a beat
  behind it. A start put ahead is played into. OUT whose nearest beat is at or before the
  start is refused, as OUT at the start is.
- **A jump is taken on the beat.** A hot cue played, or RELOOP into a loop set, on a deck
  that plays with its motor heard: the deck plays on and the press waits
  (`Playing.waiting`) for the beat the deck is coming to (`Grid.beatFrom`: a deck on a
  beat's frame is on its beat). The jump is made at the start of the block that would reach
  that beat, to the point less the frames still to go: a cut at a block's start, said by
  the block's step (`Stepped.taken`), and the beat lands on the point to the frame. What the
  jump brings comes with it and not before: the cue point, a loop left or entered. A point
  nearer the track's start than the frames still to go has no frame to begin that block on:
  it is taken by the first block at or past the beat, as far past the point, so the beat
  still lands on it.
- **At once, as without quantize:** on a stopped deck, one sounding from a point with its
  key held, one heard travelling backward ("Reverse"), under a hand, in a spin, in a scan ("Search"), where no beat is left in the track, and in a loop that
  ends at or before the beat, which the deck would never reach.
- **A wait ends early.** The wait is looked at again as each block begins (`standing`). A
  deck stopped or taken by a hand while a jump waits, one whose loop now ends before the
  beat, or one found behind where the last block found it (something took it back), is put
  on the point at that block, before the platter is read, so a hand's hold goes on from the
  point. CUE ends the wait, on a deck it stops and on one it finds stopped, and so does a
  scrub, with no jump; a load holds none. A loop made while a jump waits ends the wait too,
  with no jump: OUT, a loop of beats, IN held. IN alone ends only a RELOOP that waits, whose
  loop is no longer set.
- A beat jump does not wait: it moves the deck by whole beats, which keeps the
  beat as it is.

One jump waits at a time: a second replaces the first.

`Deck` holds the wait, 16 bytes and whether there is one, and the level: 216 bytes from 192
([What it must still fit](#what-it-must-still-fit)).

### Stored loops and the beat jump

Built: the cases `loop_store`, `loop_call`, `loop_delete` and a pad in the mode `beat_jump` of what a deck is
sent, and `loopStore`, `loopCall`, `loopDelete` and `beatJump` in
[`deck/model.zig`](../../src/deck/model.zig), with a test a row of the table below; the
grid's part is `Grid.frameOn` ([model.md](model.md#a-cleared-point-and-a-loop-of-beats)).

Eight loops, `Points.loops`.

| Sent | The deck | Does | A cut |
|---|---|---|---|
| `loop_store` | a loop set or looping | the loop is kept in the first place not in use; refused when all eight are, with no loop, and for a loop kept already | |
| `loop_call` (next or previous) | loaded | the stored loop whose start is next after, or last before, where the deck is: the deck goes to its start and stops there, the cue point with it, and the loop is the deck's, looping: PLAY plays into it, and it loops. Refused with none that way | `cue` when playing |
| `loop_delete` | the loop set or looping is a stored one, by its ends | that place is cleared; the deck's own loop stays. Refused when it is none of them | |
| a BEAT JUMP pad (a length, two to a power beats as a beat loop's is said, on or back) | loaded, a grid or a tempo | the deck goes that many beats of the grid on or back from where its next block starts, a whole count of frames (`Grid.frameOn`, the nearest), its part of a frame kept, held to the track's first and last frame; a loop that plays moves with it by the same beats, so the deck is where it was in it | `jump` when playing |

- A stored loop that is not of the deck's track (its end past the track's) is none to CALL.
- A beat jump is at once, with QUANTIZE or without: whole beats keep the beat as it is. Where
  the tempo does not change on the way a jump is the same count of frames on as back, so
  jumps on and back never walk the deck off the beat. A jump that waits for its beat is
  replaced by it. A loop set and not played stays where it
  is. A loop that plays and would not lie in the track where the jump puts it refuses the
  jump. With a tempo alone the beats are the tempo's; with no grid, refused.
- CALL and a beat jump are jumps: a scrub takes neither, and an empty deck none; under a
  hand the hold goes on from where the deck was put.

### Reverse

Built: the deck's `reverse`, turned over by the event `reverse` (REV), and
said in the view.

| Case | Rule |
|---|---|
| The motor | a playing deck's wanted step is the tempo's step, negated in reverse |
| A change of direction | passes through rest and is no cut: the brake time down to nothing, then the start time up the other way. With no brake time the start begins in the same block; with neither, the deck is at its step the other way at once |
| The track's start | a playing deck in reverse that its motor, or a hand turning it back, runs onto its first frame is stopped there and says it ended, once, as one that plays onto its end. It stays in reverse: PLAY there ends again |
| A deck off its start | one that ran back off its first frame rests on that frame and is silent until it goes forward or is put elsewhere: in rev slip, under a hand that turns on, rests or scrubs against the start, in a block that turns from back to forward, and at PLAY in reverse. A deck that only reached its first frame gives it in the next block. A loop from the first frame takes the deck round |
| CUE and a pad that sound a stopped deck | sound it forward, whatever the direction |
| A nudge | bends the speed the hand's way: forward on the rim is a deck in reverse slower |
| A loop | walked from its end to its start and from its end again, by the walk. The place underneath with slip goes round a loop that is not slip's the same way, by the walk's own rule (`sinc.position.round`), and a place at rest past a loop's end is in the loop |
| Quantize | a jump on a deck heard travelling backward is at once: its motor's way, or its direction's while the motor rests, and the other way in a rev slip. A deck turned forward whose motor still goes back is one; a deck turned to reverse whose motor still goes forward waits for its beat until the motor turns. In a rev slip a jump is at once whichever way the deck is heard. A jump that waits when the deck begins to travel backward, or a rev slip begins, is made at that block |
| The tempo | a change is at once on a motor at the tempo's step either way, an exact step |
| A loop made ahead of a deck in reverse | until the loop keys' own rules in reverse are built ([deck-transport.md](deck-transport.md), "Reverse"): the deck is not put in the loop at the press and no cut is said; the next block's walk takes it in from the loop's end |
| A load | the direction is forward |

### Rev slip

Built: REV held on a playing deck is a rev slip, a hold of its own (`Holds`' `rev_slip`), in
two ways: with SHIFT down, whatever SLIP is; and with SLIP on, on a deck whose direction is
forward. Events `reverse` and `reverse_up`. The view says it (`View.rev_slip`).

| Case | Rule |
|---|---|
| While held | the deck is heard the other way from its motor, at once: in reverse on a forward deck, forward on one in reverse. The motor goes on as it would, and the place underneath (`Playing.slip`) with it, from where the deck was |
| REV let go | the hold ends. With nothing else holding the deck away it is put on the place underneath, a cut (`slip`), at its motor's step |
| SHIFT let go first, or SLIP turned off | nothing: the hold is REV's. SLIP is read at the press alone, so turned on while REV is down it begins none |
| REV alone, SLIP on, elsewhere | the direction is turned over, as with SLIP off: on a deck in reverse, one that does not play, one a key sounds from a point, and an empty one. The let-go does nothing, and a PLAY done while REV is down begins no rev slip |
| An end of the track | a deck in rev slip is stopped by neither: it rests there, and the let-go puts it back on its place |
| PLAY | ends the rev slip: the deck is put on the place underneath, a cut (`slip`), and stops there. A rev slip is never on a stopped deck (a scan's skip ends one before the scan's end stops the deck), so a key that sounds one from a point sounds it forward |
| A hand | the hand has the deck, as it has a playing one, and a rev slip may begin under it; let go, the spin goes to the rev slip's speed, the motor's the other way. A nudge bends that speed and a scrub goes on at it (read in the code; no test holds the last two) |
| A jump | is at once in a rev slip, with QUANTIZE or without, and one that waited is made at the block after the rev slip's press. A hot cue's jump with SLIP off ends the rev slip, as it ends slip, and the next block is at the motor's step; a jump of beats and RELOOP leave the rev slip on |
| Whatever ends slip | ends the rev slip with it: CUE, CALL, a hot cue played with SLIP off, a scan's start and each of its skips |
| `released` | ends it, as a let-go |
| Refused, counted (`rev_slip`) | with SHIFT, on a deck that is empty, does not play, or that a key sounds from a point |
| No bound | a rev slip lasts as long as the key: no count of beats or time ends it |

### Search

Built: the SEARCH keys' holds, the tap and the scan. Events `search` and `search_up`, each
with its way; the numbers are `control.search.Numbers`, one definition for every program,
which a program's `Description.search` takes as they stand. Not built: the jog picking a
scan's speed ([deck-transport.md](deck-transport.md), "Search").

| Case | Rule |
|---|---|
| A key down | held by the deck from its press and timed on the turn's clock. While its time (`hold_ms`, 330) is not made the deck is told each turn's wake (`Holds.waiting`) |
| A tap | the key up before its time. Read at the let-go, by the wake it came at, so a wake between changes nothing |
| A tap, deck playing | `tap_beats` (4) of the grid's beats the key's way, as a jump of beats goes, with QUANTIZE on or off: whole beats keep the beat as it is. A tempo with no beat's place is a grid. On a track with neither, `tap_no_grid_ms` (2 s) |
| A tap, deck paused | one step of 1 / `steps_a_second` (150) of a second, 294 frames at 44,100 Hz, from where the deck is. Paused is the transport: a deck still braking steps too, and no cut is said, as for a jump of beats |
| SHIFT and a tap | `large_ms` (20 s), playing or paused. SHIFT is the deck's as it stands when the key comes up |
| Where it lands | held to the track's ends: its first frame, or its last. The part of a frame is kept but there |
| The loop the deck plays | goes with the deck, by the same beats or the same frames; a paused deck's step leaves it where it is. A step that takes the deck out of it by the end the deck's direction wraps at (to or past its end forward, before its start in reverse) leaves the loop, still set, and ends slip where the deck is, so PLAY plays from the place found and nothing takes the deck back to the place underneath; out by the other end the loop stays, and the deck plays into it. A loop set and not played stays |
| The cut | `jump` on a playing deck, none on a paused one. The cue stays, slip's place underneath stays but where a paused step leaves the loop, a jump that waits ends, the platter is told (`move`'s `jump`) |
| A key held its time | no tap: a scan begins at the wake that makes the hold, and its let-go ends the scan and moves nothing |
| A scan | the deck is heard forward at the tempo's step for `scan_heard_ms` (133 ms, 46 blocks of 128 at 44,100 Hz), then skipped `scan_forward_ms` (6.57 s) forward or `scan_back_ms` (7.03 s) back, a cut (`jump`) at the block's start, and again: about fifty times the record's speed. A paused deck is heard while it scans and is silent where it is at the let-go; a playing one plays on from there |
| A scan's start | a new place: the loop the deck plays is left, still set; slip ends where the deck is, with what held the deck away (a hand's, a loop's, a pad's hold, a rev slip); a jump that waits ends; the motor is at its step at once, so no brake, start or turn stands after it. A bend goes on. Refused, counted (`search`), on a scrubbing deck and while the jog moves a loop's end: the key is then down and scans nothing |
| In a scan | a jump is at once, with QUANTIZE on or off. A hand on the platter has the deck, and the scan counts nothing until it is let go. Both keys held, forward's scans. A deck in reverse is heard forward and skipped the key's way. Each skip is a new place as the start is: a loop made in a scan is left, still set, at the next skip, and a rev slip or a slip hold begun in one ends there with no return; a rev slip in a scan is heard forward. PLAY changes the transport and cuts nothing: the scan is heard either way |
| The track's ends | the scan is over, the key still down. A skip past the last frame leaves the deck paused on it, silent from that block; that is no `ended`. A skip back past the first frame leaves the deck on it, going on as it was from that block: a playing deck plays, a paused one is silent there, one in reverse is run onto its start by its motor and stopped there, in that block or, where a start, brake or tempo change was still sliding, within the next. A scanning deck that plays onto an end between skips is stopped there as any deck is, and the scan is over |
| The clock | the turn's, as LOOP IN's and 4 BEAT's holds: a press and a let-go taken in one turn are a tap. The time is 14 bits of ms, so a key down more than 16.384 s on a deck told no wake in its first 330 ms reads as a tap; a deck that waits is told every turn's wake |
| Refused, counted (`search`) | a key on an empty deck, which then holds nothing; a tap or a scan's start on a scrubbing deck or while the jog moves a loop's end; a tap where the loop would leave the track. A wake says one refusal: where LOOP IN's hold is refused in the wake a scan is, LOOP IN's is said |
| `released`, a load | end the holds; a let-go after is nothing |

### Holds

Built: `Holds` in `src/deck/model.zig`, the one registry of what holds a deck, a place
for each hold a deck can have. Nothing else says which key sounds a stopped deck, what
keeps a deck away with slip, which loop key is down or since when.

| Place | Begun by | Says | Ended by |
|---|---|---|---|
| `preview` | CUE, or a hot cue's pad, on a stopped deck | its key; that PLAY was pressed meanwhile | that key's let-go; CUE on a playing deck; CALL; for a pad's, a change of the pads' mode and `released` |
| `hand` | the platter held on a playing deck with SLIP on | | the hand off |
| `loop` | a loop begun on a playing deck with SLIP on; a SLIP LOOP pad | | the loop left |
| `pad` | a hot cue's pad on a playing deck with SLIP on; a SLIP LOOP pad. One at a time: the last pressed | its key | that pad's let-go; a change of the pads' mode; `released`; for a SLIP LOOP pad's, its loop left |
| `loop_in` | LOOP IN | the wake it began at; that its time is not yet made | its let-go; `released` |
| `loop_out` | LOOP OUT | | its let-go; `released` |
| `rev_slip` | REV on a playing deck, with SHIFT, or with SLIP on and the direction forward | | REV's let-go; `released` |
| `search_forward`, `search_back` | a SEARCH key on a loaded deck | the wake it began at; that its time is not yet made, so its let-go is a tap; its time made, whether it scans and the blocks heard since its last skip | its let-go; `released`; a load |
| `four_beat` | 4 BEAT on a deck that was not looping, while its time is not yet made | the wake it began at | its time made or lapsed; its let-go; the loop its press made left, by an event or by a move a block makes (a waited jump, a scan's skip); 4 BEAT again on the deck now looping; `released` |

`hand`, `loop`, `pad` and `rev_slip` are what keeps a deck away (`Holds.away`): the place
underneath (`Playing.slip`) is kept while any stands, and whatever ends slip ends all
four. A load and an unload end every hold. A hold is 16 bits, a deck's holds 20 bytes,
and a deck is no larger for them.

### Slip

Built: `Playing.slip` and `Holds`' `hand`, `loop` and `pad`, the deck's `slip` turned over by the event `slip`, a pad's press and let-go in the mode `slip_loop`, and `slipLoop`, `slipSettle` and the place's step in
`step`, in [`deck/model.zig`](../../src/deck/model.zig), with a test a row below.

With slip, what takes a playing deck away from where
its motor would have it is undone when it ends: the deck is back where it would have been
had it played on, on the beat it would have been on.

| What takes the deck away | Begins | Ends |
|---|---|---|
| A hand on the record | the platter held, on a playing deck with SLIP on | the platter no longer held: the hand off |
| A loop | the deck begins to loop, playing, with SLIP on: OUT, a loop of beats, 4 BEAT, IN held, RELOOP into the loop set, at once or on its beat | the deck no longer loops, however it left: RELOOP/EXIT, the loop's own length asked again, a hot cue outside it |
| A hot cue's pad | pressed for a point set, on a playing deck with SLIP on: the deck goes to the point as without slip, at once or on its beat, and plays on from it | that pad let go; a jump still waiting for its beat is not made |
| A SLIP LOOP pad: a length as a BEAT LOOP pad's | pressed on a playing deck, whatever SLIP is: a loop of that many beats from where the deck is, as a BEAT LOOP pad makes it, and never the loop left because its length is asked again | that pad let go: the deck leaves the loop, which stays set. A pad pressed while another holds has the hold, and only its own let-go ends it |
| REV | pressed on a playing deck, with SHIFT, or with SLIP on and the direction forward: [Rev slip](#rev-slip) | REV let go |

- **The place underneath** (`Playing.slip`) is where the deck was when the first of them
  began. Each block it goes on by the motor's step, the mean of the block's first and
  last: the tempo's while the deck plays, braking and starting with PLAY as the motor
  does, whatever the platter or the loop does to what is heard. It is held to the track:
  at the track's end it rests there.
- **A loop that is not slip's is gone round underneath.** A deck that loops a loop made
  with SLIP off, and is then held by a hand with SLIP on, has its place underneath taken
  round that loop as the motor would have gone. Under a loop slip began with, or a SLIP
  LOOP pad's, the place goes on past the loop's end: that is the loop's slip.
- **When the last of them ends the deck is put on the place underneath**, at the motor's
  step from the next block: a cut, `Cut.slip`, counted when the place is not where the deck
  is. A spin ends, Free: the platter coasting on is ignored until it is still, as at a
  load. A deck stopped by PLAY meanwhile is put on the place its motor braked to.
- **SLIP is read only when something begins.** Turned off while a deck is away, what holds
  the deck away ends as it would have and the deck goes back. Turned on while a hand already
  holds the record, or a loop already plays, nothing begins: that hold and that loop are
  not slip's.
- **Nothing begins on a stopped deck.** A hand there finds a place and a pad sounds from
  its point, as without slip; a SLIP LOOP pad there is refused, counted (`Refused.slip_loop`),
  as it is on an empty deck, with no beat's length, and past the track's end.
- **What puts a deck on a frame and stops it ends slip with no return**: CUE on a playing
  deck, CALL, a load, the track's end. A scan's start and each of its skips end it too,
  the deck going on from the place the scan found.
- **A jump of beats while a deck is away** moves the deck and not the place underneath.
- **A hot cue played with SLIP off on a deck that is away** ends slip with no return: the
  deck is where the press put it.

### What is counted, and said

`Cut` gains `hot_cue`; `Refused` gains `hot_cue`, `beat_loop` (a loop of beats not given),
`loop_size` (a loop not halved or doubled), `loop_store`, `loop_call`, `loop_delete` and
`beat_jump`. The cases built today keep their names. A jump that waited for its beat and a scan's skip are
said by the block's step (`Stepped.taken`), every other cut by `next`. A program's report says the cue point and the loop's state as today; the points
themselves it publishes from its `Marks` when one changes, not every block.

## Open

- **Slip, what is not built.** A pause with slip (PLAY stopping what is heard while the
  place underneath plays on). SLIP stays on
  across a load: whether a load turns it off is open for physical testing. Whether a
  hot cue played with SLIP on should leave the cue point where it was (it goes with the
  deck to the point, as without slip) is open too.
- **A slider's noise at an unlock.** A slider stands on the tempo when it asks exactly that. The
  XDJ-XZ's controller tells a slider's change only past 24 of its 16,368 readings, so one left alone
  reads the same at the unlock as at the lock while its noise stays inside that. Whether it ever
  leaves it is not measured: a slider off its centre, left alone on the unit, its told changes
  counted. One that did would have the tempo to catch again, and a move away from it does not catch it.
- **Reverse, what is not built.** The loop keys' rules in reverse and a jump that waits for
  the next beat the way the deck travels ([deck-transport.md](deck-transport.md), "Reverse").
- **Where a point set on a deck is kept.** A deck's edits live in its `Marks` until the
  track is unloaded, and are lost then until what [points.md](points.md) proposes is built. That waits on [the
  library's tables](tables.md#to-settle-before-the-tables-are-fixed).
- **A deck before its loop's start.** IN ADJUST can move a loop's start forwards past the
  deck, and nothing takes the deck with it (an end moved back past the deck sends it to the
  start, a cut): the deck plays on into its loop and loops at its end, with no cut, and a
  hand holding the record still there holds it before the loop (both tested). A hand
  *turning* it there is not tested and is odd: the hold's place is still taken the nearest
  way round the loop's length, though the deck is not inside the loop, so a turn of more
  than half the loop's length in a block moves the deck by whole lengths of the loop.
  Whether a start moved past the deck should take the deck to the start, as the end does,
  is for listening tests; that rule would leave a looping deck always inside its
  loop.
- **A main cue from a file.** Serato stores none; the cue point at a load is the track's
  first frame until the library gives one.
- **A point's colour and name.** `serato.markers` reads a cue's, and not a loop's
  ([serato.md](serato.md#gaps)); `Points` has no place for them. A person is to be able
  to choose a colour too. What the library keeps of both is [points.md](points.md#the-row)'s; the
  model follows it when a screen draws them.
- **A grid from analysis.** No program works a tempo or a grid out of the audio. A file with
  no grid in its tags has none.
- **A bar.** Serato states no bar's first beat, so a loop or a jump is counted in beats, never
  bars.
- **A press is taken at the turn**, 3 to 10 ms after it on the unit: a first value, as for
  the keys built today.
- **Lights whose function is not built**: VINYL, MASTER, SYNC and MASTER TEMPO. Each gets its
  field with its function ([A deck's lights](#a-decks-lights)).
