# sinc: the windowed-sinc resampler

**Proposed.** A plan ([design.md](../design.md), "How a piece arrives"): nothing of it is in
this repository yet. It is built and tested in `zlktr-xz` (`src/deck/dsp/`,
`src/deck/sinc/`, specified in its `docs/components/deck/spec/sinc.md`), and moves here so
that the desktop plays and renders with the same resampler as the deck. When it lands, the
present tense below is true here and xz deletes its copy.

A track's frames become output frames at a step: forwards or backwards, from a stop to a
greatest step, pitch following speed; or a file at one rate becomes frames at another. Pure
code that holds no state: a kernel made at compile time, and a resampler a caller calls a
block at a time.

## Where it sits

`src/sinc.zig` is the map, `src/sinc/` the files, reached from `src/root.zig` as `sinc`. What
xz calls `dsp/` folds in: it serves only this.

| File | Holds | From xz |
|---|---|---|
| `sinc/window.zig` | the Kaiser window and the Bessel function it is made of, each usable at compile time | `dsp/window.zig` |
| `sinc/kernel.zig` | `Kernel(shape)`: the kernel's table; `Stretch`, how it is laid for a step; `frame`, one output frame from the source frames round a place | `dsp/kernel.zig` |
| `sinc/position.zig` | `Position`, `Step`, `unit`, `Loop`, `Ramp`, `Walk`: a place, a speed, a step's line, and the walk a block makes | `sinc/position.zig` |
| `sinc/reach.zig` | `Span`, `Spans`, `walk`: the walk made once, its places kept, the source frames it reads named | `sinc/reach.zig` |
| `sinc/resample.zig` | `Resampler(shape)`: `held`, `walk`, `fill`, `spanFrames`, `Walked`, `Source` | `sinc/resample.zig` |

`constants.sinc` is the shape both programs play with, so that the desktop's preview sounds
as the deck does.

## Interface

### Terms

| Term | Is |
|---|---|
| Position | a place in a track: a whole frame (`u32`) and a part of the way to the next (`u32`, in 2^-32 of a frame). 8 bytes. A track's frames at whatever rate the caller's track is; 32 bits of frames is the width a deck's hot state holds (open.md, O33), and `units.Frames` (`u64`) stays the width stored and sent, converted at the caller's edge |
| Step | source frames an output frame, `i64` in 2^-32 of a frame. `unit` (2^32) is the source as recorded; negative is reverse |
| Loop | the frames from `in` up to, not including, `out`. It is of its track: it has a frame and ends no later than the track does. What is handed as a loop and is not one is no loop (`Loop.of`) |
| Span | a run of a track's frames: `count` from `first` |
| Shape | the kernel's and the walk's numbers, a comptime parameter: `taps`, `stop_band_db`, `table_entries_per_frame`, `narrowing`, `greatest_step` |

### The shape

```zig
pub const Shape = struct {
    taps: u32,                    // source frames read at a step up to 1, half each side
    stop_band_db: u32,            // the Kaiser window's stop band
    table_entries_per_frame: u32, // entries of the table a source frame; a power of two
    narrowing: u32,               // the step above which the kernel is stretched no further
    greatest_step: u32,           // the greatest step either way; a greater one is held
};
```

`constants.sinc`, the shape both programs play with. Each number is a proposal of the deck's
owner, marked so in `constants.zig`:

| Number | Value | Gives |
|---|---|---|
| `taps` | 32 | 16 source frames either side of a place at a step up to 1 |
| `stop_band_db` | 80 | the window's shape (beta 7.857) |
| `table_entries_per_frame` | 128 | one wing of the kernel as 2,049 `f32`, 8 KiB, a constant of the program |
| `narrowing` | 4 | 64 frames either side at most |
| `greatest_step` | 8 | `spanFrames(128)` is 1,144 |

A program may make a `Resampler` at another shape (a render with more taps); its tests make
it at `constants.sinc`.

### The calls

`Resampler(shape)`. A block is two calls: its walk, then, once the caller has fetched the
frames the walk named, its fill.

| Call | Does | Its memory and lifetimes |
|---|---|---|
| `held(step)` | `step`, or the greatest step that way when it is greater | |
| `walk(places, at, from, to, loop, frames) Walked` | a block's walk: `places[k]` is where output frame k is read (a `Position` as one `u64`), for a block of `places.len` frames of a track of `frames`, at a step that moves in a straight line from `from` to `to`, each held first, round `loop` if one is given | `places` is the caller's, at least the block's length; it is read back by `fill` and is not kept |
| `fill(out, source, places, walked)` | fills `out`, the block whose walk was made into `places`, from `source`; each frame read at its place; what the walk did not make is silence | `out` and `source` are the caller's; `source.before` and `source.after` hold exactly the frames of `walked.spans`, as stereo `f32`; nothing is kept |
| `spanFrames(out_frames)` | the most frames a span holds: the room a caller keeps for each of the two | comptime |

| `Walked` | |
|---|---|
| `spans` | the frames the block reads: `before`, and `after` when the walk goes round a held loop's seam. Neither is longer than `spanFrames` |
| `stretch`, `frames` | how the kernel is laid for the block, and the track's length: `fill`'s |
| `at` | where the next block starts; where the position rests, when `ended` |
| `made` | output frames made from the track: fewer than asked when an end was reached; the rest is silence |
| `ended` | the position ran off an end of the track |

A frame the caller cannot hand over (not resident, not decoded) is handed as silence;
counting it is the caller's.

## Behaviour

What `zlktr-xz`'s `docs/components/deck/spec/sinc.md` specifies today, unchanged, moves here
whole: the kernel (exactly 1 on its centre and 0 on every other whole frame; stretched by
the step above 1 so nothing above the output's band folds, to `narrowing`; read alone on
whole frames at exactly `unit`); a block's walk (its heading, a held loop's seam gone round
only from the loop's side, a walk outside a loop staying outside to the block's edge); a step
that moves (frame k of n at `from + (to - from) * k / n`, rounded towards `from`, so the next
block takes the line up exactly); the ends of a track (resting at `frames` or at
`Position.before_start`, a block back into the track beginning on the nearest frame); and
the spans (two stretches at most, each within `spanFrames`). It is written out here as the
code lands, and xz's spec then points here.

## The rules, and how it meets them

| Rule ([design.md](../design.md)) | How |
|---|---|
| Standard library only, no OS call | none is made. The table is made at compile time with `@sin` and the Bessel series |
| Every target compiles | the deck's, freestanding ARM, WebAssembly: `zig build` says; nothing here is target-specific |
| No float in a position, a time, a tempo or a count | a `Position` and a `Step` are integers. The `f32` is audio: the kernel's table, the frames `fill` reads and writes. It is never stored or sent, which the module's header says |
| No `usize` in arithmetic with a frame count | every `usize` built from a frame count in xz's code is found and made a fixed-width integer as it moves, each with a test in the deck's 32-bit build that would have caught it |
| 128-bit arithmetic allowed | not needed: the walk is `u64` and `i64` throughout, each sum and wrap checked at the top of 32 bits of frames (xz's tests, which move) |
| No allocation; every buffer the caller's | `places`, `out` and `source` are the caller's; nothing is allocated |
| No large value on the stack | `walk` and `fill` keep a few words on the stack; the table is a constant, not a local; a caller's spans are its own |
| A constant, stated bound | a block's work is its frames times at most twice the reach; the reach is bounded by `narrowing`; every loop is bounded by the block or the reach. At the deck's shape: 8,192 multiply-adds a block at a step up to 1, 32,768 at 4 and above, two spans of at most 1,144 frames |
| No clock, no global state, no function pointer | none |
| A machine's numbers as comptime parameters | `Shape` |

## What stays in the programs

| | |
|---|---|
| `zlktr-xz`, `src/deck/engine/block.zig` | a deck's block: the arena's reads of a set's stems, their sum, the still rule, the move onto a whole frame at exactly 1. It calls `zlktr_core.sinc` |
| `zlktr-xz`, `src/deck/disk/convert.zig` | a file at another rate made the arena's: calls `zlktr_core.sinc` at a step of the file's rate over 44,100, until the files line moves its conversion here too (xz's board, "What moves to core") |
| `zlktr-xz`, `src/measure/block.zig` | the measuring program's reading of the block on the unit |
| The deck's numbers | the block's length, the still threshold, the arena's rate: xz's `config.zig` |

## How it is checked

Every test of xz's `dsp/` and `sinc/` moves with it, made at `constants.sinc`, in the
library's tests and so in the deck's 32-bit build in the ARMv7 container: the window
against a table's values; the kernel's zeros, its reach, a level passed at any place and
stretch; the walk forwards, back, round a loop, off either end, at the top of 32 bits of
frames; a step's line exact at both ends; a walk outside a loop that turns round; random
walks with every place under one of two spans within the bound; blocks from the spans alone
equal to blocks from the whole track (1,500 random blocks); blocks against the kernel's
formula worked directly; tones held to their level and to nothing beside them, at steps
between 0.5 and 3.7 and from a 48,000 Hz source. In xz these are most of its pure test
binary's time under the emulator; their time in the container is said at the code's
hand-over.

## Open

| | |
|---|---|
| The five numbers of `constants.sinc` | proposals of the deck's owner; the taps "the number to build on", not heard against 64 |
| Above `narrowing` | what is above the output's band folds |
| A step past `greatest_step` | held: the walk covers less than was asked; what a caller does about it is the caller's |
| No band limit at a cut | a track's end, and any cut in a source, rings off whole frames |
| The inner loop | scalar, with safety checks: a bounds check for each table read and each source frame; no vector code |
