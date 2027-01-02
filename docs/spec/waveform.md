# waveform: a track's overview and its detail rows, made as its frames come

[`src/audio/waveform.zig`](../../src/audio/waveform.zig). The overview, the whole track in a fixed count of columns,
and a window of detail rows, each a hundredth of a second, both made from a track's frames
a chunk at a time, in whatever order the chunks come. The deck makes both as its loader
makes a track's pages, and moves the window with its playhead. The desktop makes the same
for its library: the overview and the row waveform of the analysis file, and the detail
waveform chunk by chunk, to be [kept on a drive](library.md#6-what-is-kept-beside-the-database). The columns are
`model.waveform.Column` ([model.md](model.md#waveforms)); this piece makes their `peak`, and
their three bands stay 0 until an analysis has its own plan.

| File | Holds |
|---|---|
| `src/audio.zig` | the map |
| `audio/waveform.zig` | `level`, `Overview`, `Detail`: a peak to a column's byte; the overview made a chunk at a time; a window of detail rows made a chunk at a time and moved |

| Caller | For |
|---|---|
| `zlktr-xz`, `src/deck/disk/Loader.zig` | `Overview(overview_columns, …)` fed each page as it is made, its `filled` published with the load beside it; `Detail` begun at a track's start, fed each page, moved with the playhead (`follow`), the rows a move gained made from the pages resident (`wants`, `chunk`) |
| `zlktr-xz`, `src/deck/control/jog_view.zig`, `src/deck/display/` | read the columns |
| a file put into a deck's page form (`audio/converting.zig`) | `Overview(overview_columns, …)` over the track as it is converted |

## Interfaces

Every type is a value: no pointer, no allocation, no I/O. A chunk is the caller's run of a
track's frames, of `chunk_frames` each but for the last, and named by its number from the
track's start; the deck's is its arena's page. Frames are `[2]f32`, a sample between -1 and
1 (an audio sample may be `f32`: [design.md](../design.md)); a track's length and a frame's
place are `units.Frames` (64 bits, as `Header.frames()` is), a row's number, a column and a
chunk's number 32 bits.

| Type | Is | Kind |
|---|---|---|
| `Overview(columns, max_chunks, chunk_frames)` | the overview being made: `columns: [columns]model.waveform.Column`; `frames: units.Frames`; `filled: u16`, how many columns from the track's start are finished, the unbroken run (a column past it may be finished and is not said to be); and what it keeps of the chunks taken in, a bit a chunk | value; `max_chunks` sets the bits it holds |
| `Detail(rows, chunk_frames)` | a window of detail rows being made: `first: u32`, the track's row `columns[0]` is; `made: std.StaticBitSet(rows)`, which rows of the window are finished; `columns: [rows]model.waveform.Column`; `frames: units.Frames`, `row_frames: u32`; and for a row across two chunks, which of them were taken in | value |
| `Sight` | the rows a display shows beside the playhead's own: `behind: u32`, before it in the track, `ahead: u32`, after it | value |

| Function | Does | Effects |
|---|---|---|
| `level(frames) u8` | the largest absolute sample of either channel among `frames`, as a column's peak: 256 a full scale, held to 255; a sample that is not a number 0 | none |
| `Overview.begin(frames: units.Frames)` | a track of that many frames, nothing of it taken in. Columns that cover no frame (a track shorter than its columns) are finished at once | changes only itself |
| `Overview.chunk(number, frames) bool` | chunk `number`, `frames` its frames: each column it touches takes the larger of its peak and the chunk's within it. True when `filled` moved. A chunk taken in again changes nothing that was not already true | changes only itself |
| `Detail.begin(frames: units.Frames, row_frames: u32, first: u32)` | a track of that many frames, rows of `row_frames` frames each (`model.waveform.detailRowFrames` of the frames' own rate), the window from row `first`. Rows past the track's end are silence, and made | changes only itself |
| `Detail.follow(row, sight) bool` | the playhead is in that row, and the display shows `sight.behind` rows before it and `sight.ahead` after: the window moves before a row in sight is outside it. Half of the rows out of sight are on each side once it has moved, and it moves again when less than a quarter of that half is left on one, keeping the rows both windows hold. Before the track's start there is nothing to hold, so the window stays at the first row there. True when it moved | changes only itself |
| `Detail.wants(number) bool` | whether chunk `number` holds frames of a row of the window not yet made that it has not given | none |
| `Detail.chunk(number, frames) bool` | as the overview's: each row of the window the chunk touches takes its peak within it; a row in one chunk is made with it, a row across two when both are taken in. True when a row was made | changes only itself |

A row lies in one chunk or across two, never more: `row_frames <= chunk_frames`, checked at
`begin`. The deck's rows are 441 frames at its arena's 44,100 Hz and its chunks 4,096; the
desktop's rows are a hundredth of a second of the file's own rate, at most 1,920 frames at
192,000 Hz, so a chunk of 2,048 frames or more holds any.

## What the rules ask, and how it meets them

| Rule ([design.md](../design.md)) | Here |
|---|---|
| std only | it imports `std` and this library's `model` |
| No I/O, no allocation | the builders are values the caller keeps; the frames are borrowed for one call |
| A machine's numbers as compile-time parameters | the columns, the window's rows, the most chunks and a chunk's frames are compile-time; a row's frames are given at `begin`, since the desktop's follow each file's rate |
| `f32` only for samples | frames are `f32` samples; a length and a place are `units.Frames`, rows and columns `u32` |

## What stays in the program

`zlktr-xz` keeps what is the deck's: the load a view is of (`arena.Loaded`), published beside
core's value in its own `rt.Published` slot, so a reader never takes one load's columns for
another's; when the loader feeds a page, and which pages it feeds after the window moves;
`config.waveform.detail_rows` (1,024), its row of the arena's rate (441), and the lane's sight,
the scene's `rows_behind` and `rows_ahead`.

## How it is checked

In `src/audio/waveform.zig`: a peak as a column's byte; an overview's chunks in order, out of order
and across columns, a track shorter than its columns, of no frames and past 32 bits of frames; a
detail row in one chunk and across two, chunks out of order and twice, the window moved, every row in sight of a
playhead played on, back and jumped held by the window and gained before it comes into sight, a loop played round finding the rows it jumps back to, rows
past the track's end, a window begun at a later row, and another rate's rows.

## Open

- The bands (`low`, `mid`, `high`) are 0: an analysis that makes them is its own plan.
- A rate that is not a whole number of frames a row has no detail waveform in this format
  (`detailRowFrames` is null): the desktop makes none for such a file; the deck converts
  every file to 44,100 Hz first and never meets one.
- The row waveform's own rule (the desktop's 256 columns): taken here to be an overview of
  fewer columns. Whether it is a different reduction (an average, a loudness) is the
  desktop's to say before it is built.
