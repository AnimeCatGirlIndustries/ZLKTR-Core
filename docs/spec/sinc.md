# The resampler

Status: Built.
Source: `src/sinc.zig`, `src/sinc/`.

Makes output frames of a track's frames at a step: forwards or backwards, from a stop to a greatest step,
the pitch following the speed. By the same path a file at one rate becomes frames at another. It is a
windowed sinc whose table is made at compile time for a shape. It holds no state: a caller owns the place
in the track, and calls it a block at a time.

## Implements

| Definition | Here |
|---|---|
| spec:deck/tempo#own-speed-exact "a deck plays the track's frames as they are" | a walk at exactly one frame a frame from a whole frame reads each frame alone ([the kernel](#the-kernel)); `begins` puts a deck that is back at its own speed on a whole frame |
| spec:deck/tempo#pitch-follows "pitch moves with its speed" | the step is the only speed there is. Nothing here keeps a pitch |
| spec:deck/brake-start-lift#evenly "by the same amount in the same time" | within a block the step moves in a straight line, and the next block takes it up where it was left ([a step that moves](#a-step-that-moves)) |
| spec:deck/jog#held-flick "the deck goes at that speed" | `held`: the greatest step either way. What is given up is the deck's to count |

A file converted at its load is [convert.md](convert.md)'s.

## Interfaces

| Term | Is |
|---|---|
| Position | a place in a track: a whole frame (`u32`) and a part of the way to the next (`u32`, in 2^-32 of a frame). In the track's own frames, at whatever rate they are. What is stored or sent is `units.Frames` (`u64`), and the caller converts |
| Step | source frames an output frame, `i64` in 2^-32 of a frame. `unit` (2^32) is the source as recorded, and a negative step is reverse |
| Loop | the frames from `in` up to, not including, `out`. It has a frame and ends no later than the track. What is given as a loop and is not one is no loop (`Loop.of`) |
| Span | a run of a track's frames: `count` of them from `first` |
| Reach | how far the kernel reads round a place: `below` frames at and below its frame and `above` above it (`Stretch`) |

`Resampler(shape)` makes a block in two calls: its walk, and then, once the caller has fetched the frames
that the walk named, its fill.

| Call | Does |
|---|---|
| `held(step)` | gives the step, or the greatest that way when it is greater |
| `walk(places, at, from, to, loop, frames)` | finds where each output frame is read, for a block of `places.len` frames (fewer than 2^32) of a track of `frames`, at a step that moves from `from` to `to`, each held first, round `loop` if there is one. `places` is the caller's and `fill` reads it back. A silent block whose place still moves needs nothing more |
| `fill(out, source, places, walked)` | fills `out` from `source`, each frame read at its place. What the walk did not make is silence |
| `begins(at, from, to)` | gives the place a deck's block begins at ([a deck's block](#a-decks-block)) |
| `block(places, at, from, to, loop, frames)` | walks a deck's block: both steps held, the start moved by `begins`, then `walk`. Gives the walk (`walked`), whether a step was held (`held`), whether the start was moved (`moved`), and the two steps as held (`first`, `last`) |
| `spanFrames(out_frames)` | gives, at compile time, the most frames a span holds: the room a caller keeps for each of the two |

| Field | Is |
|---|---|
| `Source.before`, `Source.after` | each span's frames in order, as stereo `f32`. A frame that the caller does not have is given as silence, and the caller counts it |
| `Walked.spans` | the frames the block reads: `before`, and `after` when the walk goes round a loop's seam |
| `Walked.stretch`, `Walked.frames` | how the kernel is laid for the block, and the track's length, for `fill` |
| `Walked.at` | where the next block starts, or where the place rests when `ended` |
| `Walked.made` | the output frames made from the track |
| `Walked.ended` | whether the place ran off an end, in this block or on its last step |

`Shape` has five numbers, and the table and every bound follow from them. `shape.shared` is the one every
program plays with, so that a preview on the desktop sounds as the deck does. Its numbers are
`constants.sinc`:

| Number | Value | Gives |
|---|---:|---|
| `taps` | 32 | 16 source frames either side of a place at a step up to 1 |
| `stop_band_db` | 80 | the Kaiser window's shape (beta 7.857) |
| `table_entries_per_frame` | 128 | one wing of the kernel as 2,049 values of `f32`, 8 KiB, in the program |
| `narrowing` | 4 | the step above which the kernel is stretched no further: 64 frames either side |
| `greatest_step` | 8 | the greatest step either way |

## Behaviour

### The kernel

A sinc whose zeros are on the whole frames, under a Kaiser window. One wing is one table, and a value
between two entries is the line between them.

| At | The kernel |
|---|---|
| a whole frame | is exactly 1 on it and exactly 0 on every other, so a place on a frame gives that frame as it is |
| a step up to 1 | as it is: 16 frames either side, its cutoff at half the source's rate |
| a step above 1 | stretched by the step: its cutoff is half the output's rate, it reaches 16 times the step, and its sum is scaled by one over the step. The same table, walked in smaller steps |
| a step above `narrowing` | as at `narrowing`. What is above the output's band folds into it |
| a step that moves | laid once a block, for the greater of the block's two steps |
| a step of exactly `unit`, either way, from a whole frame | reads the frame alone, since every other tap is one of its zeros. The spans are then the block's own frames: 128 for a block of 128, and not 159 |

A frame that the source does not have is silence. There is no delay: the kernel is centred on the place.

Worked from the kernel's own transform, and not measured: the level is within 0.1 dB to 19.5 kHz and 3 dB
down at 21.4 kHz; the stop band is reached at 25.5 kHz; the image of a 20 kHz tone is 28 dB down; the line
between two table entries errs by -92 dB.

### A block's walk

| The walk | Rule |
|---|---|
| begins | at the place given, or on the track's nearest frame when the place rests past an end and the walk goes back |
| begins past the loop's far end, the way it is going | is played from inside the loop: forwards, a place at or past `out` is as far past `in`; in reverse, one before `in` is as far before `out` |
| is going | its first step's way, or its last's when its first is 0 |
| at each output frame | reads at its place, and then moves by that frame's step |
| reaches a loop's seam from inside | goes round: forwards it lands as far past `in` as it was past `out`, and back as far before `out`, however many loop lengths past |
| is outside the loop, going away | goes on where it is to the block's end, and the next block begins inside. A block comes to be there only by turning round out there |
| is outside the loop, going towards it | walks into it |
| reads round a seam | the track's own frames either side of the place, and not the loop's other end |
| has a step of 0 | stays: every output frame is the same frame |

### A deck's block

`block` is all that a deck asks of a block before any sound is read. A program that makes the sound and one
that only follows a deck's place therefore walk it alike.

A block at exactly `unit` from first to last, forwards, whose place is between two frames, begins on the
nearest whole frame, half a frame going up. From there it is the track's frames as they are, and stays on
whole frames. Left between two, every frame after would be filtered. This is the one move of a place that
nothing asked for. It is half a frame at most, 11 microseconds at 44,100 Hz, and `moved` says that it was
made.

No other block's start is moved: not one in reverse, at another step, or whose step moves, even from exactly
`unit`; nor a place on a whole frame, nor `Position.before_start`.

### A step that moves

- Frame `k` of `n` is made at `from + (to - from) * k / n`, in whole numbers, the division rounded towards
  `from` (`Ramp`).
- Frame 0 is made at `from`, and the frame after the last would be made at `to` exactly. So a next block
  that is given this one's `to` as its `from` goes on along the line.
- The same step twice is a step that does not move. A block that begins so at a new speed has no line up to
  it.
- In a walk that turns round, each frame goes its own step's way. A turn inside a loop, or by its seam, goes
  round the seam as any step does. A turn outside it stays outside for the block.
- `Ramp` holds a step to 2^29 frames. `walk` has by then held it to the shape's own greatest.

### The ends of a track

| | Past the last frame | Before the first frame |
|---|---|---|
| A walk that runs off it rests at | `frames`, with no part | `Position.before_start`: frame and part all ones, no place of any track |
| A block from there, further off | makes nothing, and the place stays. With a loop it begins inside the loop | the same |
| A block from there, back into the track | begins on the last frame | begins on the first |
| A step of 0 there | makes nothing | the same |

The first frame is a place like any other: in reverse it is read, and then the walk rests before it. A place
anywhere past the last frame is at rest past the end.

A track cut off in the middle of a sound rings in any walk that is not on whole frames, since the kernel
reads silence past the cut. A 1 kHz tone at half of full scale, cut off at a step of 1.08, peaked 11% over
its level in its last blocks.

### The spans

A walk goes from one frame to the next but at a loop's seam, and a step that moves in a line turns round
once at most. So a block's places lie in two stretches of the track at most.

- `before` is the stretch the walk begins in, and all that is read when it goes round no seam. `after` is
  the other.
- A place landed on after going round a seam joins the stretch that it is nearer. It begins the second when
  that has not been begun and the place is not in the first. Every other place stays in the stretch of the
  one before it.
- A span is the lowest to the highest frame under the kernel in its stretch, cut to the track.
- `fill` reads each frame from the span that holds every frame under its kernel: `before` when it does, and
  else `after`. The two may overlap, and are never joined.
- Neither is longer than `spanFrames`, whatever the loop and however the step moves, because a walk outside
  a loop never enters it within a block.

## Limits and budgets

`walk` and `fill` are on the audio path: no allocation, no lock, no system call, and nothing read but their
arguments and the table. For a block of 128 frames at `shape.shared`:

| Work | Bound | At a step up to 1 | At 4 | At 8 |
|---|---|---:|---:|---:|
| Source frames read an output frame | twice the reach. One, at a step of exactly 1 on a whole frame | 32 | 128 | 128 |
| Multiplications and additions a block | the frames, times that, times two channels | 8,192 | 32,768 | 32,768 |
| Frames a span, of two | `(out_frames - 1) * step + 2 * reach`. 128 at a step of exactly 1 on a whole frame | 159 | 636 | 1,144 |
| Divisions | three a block for the stretch and two for the line; one a frame where a step is longer than the loop | | | |
| The caller's memory | two spans of `spanFrames` frames, and the places | 18 KiB and 1 KiB | | |

What a block costs on a unit is the target's to measure. On the XDJ-XZ's Cortex-A9 the kernel is 113 us of a
128-frame block at a step just over 1, about 14 ns a multiplication and addition, its table read included.

## How it is checked

The tests beside the code, run on the host and in the deck's 32-bit build, all at `shape.shared`. Every
signal is made in its test.

| File | Checks |
|---|---|
| `src/sinc/window.zig` | the Bessel function against a table's values; the window 1 at its centre, falling to its edge, the same both ways |
| `src/sinc/kernel.zig` | the table on the whole frames; the reach by step, to its limit; a level passed as it is at any place and stretch; silence past the source; the kernel that reads one frame against the whole one |
| `src/sinc/position.zig` | a walk forwards, in reverse, round a loop and off either end; the rule of the two ends; what is no loop; a step's line exact at both ends; a walk outside a loop that turns round; no wrap at the top of 32 bits of frames |
| `src/sinc/reach.zig` | one span and two; a loop shorter than the block's travel; random walks at steps that move, with every place under one of the two spans and neither over its bound |
| `src/sinc/resample.zig` | a step of 1 gives the track's frames both ways and reads no other; the ends; a step of 0 and one past the greatest; a deck's block; a block cut into two calls the same block; 1,500 random blocks from the spans alone equal to the same from the whole track; blocks against the kernel's formula worked directly; the tones below |

| Tone | Held to |
|---|---|
| 1 kHz at speeds 0.5, 0.943, 1, 1.0595, 2, 3.7, -0.8 and -1.3: its level; everything else | within 0.01 dB; below -90 dB |
| 15 kHz at 0.9: its level; everything else | within 0.05 dB; below -90 dB |
| 1 kHz of a 48,000 Hz source made 44,100: its level; everything else | within 0.01 dB; below -90 dB |
| 17.6 kHz at twice the speed, which would fold to 8.8 kHz; 8.8 kHz at 3.7 times, which would fold to 11.5 kHz | below -85 dB |
| a block of full-scale noise against the formula, its worst sample | within 0.00015 of full scale |

## Open

| Open | Settled by |
|---|---|
| Every number of `constants.sinc` is a first value. 32 taps have not been heard against 64 | listening, at the unit |
| A cut in a source rings off whole frames, as a track's end does: there is no fade at one | whether it is heard |
| The inner loop is plain code with its safety checks on: one for each table entry and each source frame | the block's cost on the unit, if it has to fall |
