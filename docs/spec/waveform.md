# waveform: a track's overview and its detail rows, made as its frames come

[`src/audio/waveform.zig`](../../src/audio/waveform.zig). The overview, the whole track in a fixed count of columns,
and a window of detail rows, each a hundredth of a second, both made from a track's frames
a chunk at a time, in whatever order the chunks come. The deck makes both as its loader
makes a track's pages, and moves the window with its playhead. The desktop makes the same
for its library: [three sizes of it](waveform-sizes.md), to be kept on a drive. The columns are
`model.waveform.Column` ([model.md](model.md#waveforms)). The overview and the window are peaks alone,
their three bands 0. `Rows` makes a whole track's rows with [the bands](#the-bands), from its start to its end, for a
pass over the file. Nothing calls it yet.

| File | Holds |
|---|---|
| `src/audio.zig` | the map |
| `audio/waveform.zig` | `level`, `Rows`, `Overview`, `Detail`: a peak to a column's byte; a whole track's rows with their bands; the overview made a chunk at a time; a window of detail rows made a chunk at a time and moved |
| `audio/bands.zig` | `Bands`, `Parts`, `runIn`: the sound split into low, mid and high |
| `audio/spectral.zig` | `Transform`, `Sums`: a transform's power weighed and summed, and the byte the sums come to |
| `audio/pictures.zig` | `Pictures`: the whole track in 1,024 columns and in 96, each a peak and a [spectral value](#the-spectral-value) |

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
| `Bands` | the filters' state, for one track in order | value |
| `Parts` | a run of frames in its three bands: `low`, `mid`, `high` | view, the caller's memory |
| `Rows` | a whole track's rows being made: the row in hand and where it ends | value |
| `Transform` | a transform of both channels at once, with its room and its weights for a rate | value, about 80 KB |
| `Sums` | the two sums of any number of transforms | value |
| `Pictures` | both pictures being made: the frames the next transform needs, a transform, and each column's peak and sums | value, 161 KB |
| `Sight` | the rows a display shows beside the playhead's own: `behind: u32`, before it in the track, `ahead: u32`, after it | value |

| Function | Does | Effects |
|---|---|---|
| `level(frames) u8` | the largest absolute sample of either channel among `frames`, as a column's peak: 256 a full scale, held to 255; a sample that is not a number 0 | none |
| `Bands.begin(rate_hz)`, `split(frames, out: Parts)` | a track's split, from its start or from `runIn(rate_hz)` frames before the first wanted; then its next frames, however many at a time. A sample that is not a number counts as 0, and one past 8 times full scale as that | changes itself and `out` |
| `Rows.begin(rate_hz, per_second)`, `take(frames, parts, last, out) u32` | the track's next frames and the same split: the rows they finish, in `out`, at most `Rows.most` of them. The track's last run, which may be empty, finishes its last row, whole or not | changes itself and `out` |
| `Transform.begin(rate_hz)`, `sums(early, late) Sums` | ready for a rate that has points (`pointsOf`); then the sums around one frame, whatever came before, from as many frames as it has points, in two runs: so a player can make them in any order | changes itself |
| `Sums.add(other)`, `value() u8` | put together; the byte | changes itself; none |
| `Pictures.begin(rate_hz, frames) bool`, `take(run)`, `end(whole, small)` | a track of that many frames, which are then given in order, a run of any length at a time; then both pictures. `end` is for when exactly that many were given: a file that gives fewer than it said is filled up with silence, or begun with what it has. False, and nothing begun, for a rate that has no transform: 0, or above 192,000 Hz | changes itself and the two |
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

`Rows` needs no whole number of frames a row: row `n` begins at the frame nearest to `n` × the rate / the rows a second, a
half going up (`model.waveform.rowFrame`), worked out from the track's start each time. So at 200 a second and 44,100 Hz a row is 221 or 220 frames.

## The bands

Where a column's low, mid and high lie, and how loud each is.

| | |
|---|---|
| The edges | 300 Hz and 2,800 Hz (`constants.waveform.low_edge_hz`, `high_edge_hz`), the same for a track of any rate |
| The split | by filters, a sample after another: at each edge a fourth-order Linkwitz-Riley pair, 24 dB an octave each side. A tone on an edge is 6 dB down in both bands. The sound is split at the lower edge, and what is above it at the upper. A transform of 2,048 points is 46 ms long, and a hi-hat would be spread over several rows |
| A band's value | the peak's own rule, `level`, over what is in the band: the largest sample of either channel, 256 for full scale, held to 255. So the peak and the bands are on one scale, and so are two tracks. No weight is in it: a display that shows the quiet bands wider does so by a number of its own |
| Put together | the greatest of each, as for the peak: a wider size is made from the rows, without the sound |
| Why the largest and not the power | in 10 ms the power of a 30 Hz note swings by half, and its largest sample falls by a fifth at most |
| A rate with no sound above an edge, or whose edge is over three eighths of it: under 7,467 Hz for the upper, under 800 for the lower | the bands above it are 0, and the band below takes the rest. With an edge nearer to half the rate the filters would ring on for long |
| From where | the track's start. Begun `runIn`, a fiftieth of a second, before a row, from rest, the row is the same to one level, whatever came before at up to full scale: so a part of a track can be made alone, by `split`, `rowFrame` and `level`. `Rows` counts from the track's start |
| Late by | 2 ms at the lower edge at most, which is the filters' own delay |

**Measured**, 2027-01-02, on 15 whole tracks under open licences, 60.5 minutes, at 44,100 Hz and 200 rows a second, of the rows whose peak is above 8:

| | Peak | Low | Mid | High |
|---|---|---|---|---|
| Median | 76 | 41 | 24 | 10 |
| 95 in 100 are at or under | 216 | 168 | 88 | 80 |
| The same with each track counted alike | 68, 211 | 36, 152 | 25, 90 | 8, 73 |

Mid is over low in 35% of them and high over mid in 25%. With edges at 200 and 2,500 Hz mid was over low in 47% of rows at 100 a second, against 34%, and a made bass note of 165 Hz, a sawtooth through a low pass of 500 Hz at 12 dB an octave, had more in mid than in
low. At 300 it and every lower one has most in low, and a made voice at 120 and at 220 Hz has most in mid.

On a busy M1 the peaks and the bands of a minute of audio took 52 to 90 ms of processor time and the peaks alone 2 to 5, the decoding not in either. On the unit it is not timed.

**A row of 5 ms is shorter than half a cycle of a note under 100 Hz**, so the height of a steady one goes up and down from row to row, of the peak as of the low band: at 50 Hz to 0.71 of its
greatest and at 40 Hz to 0.59. At 10 ms it is 1.0 and 0.95. Two rows put together have no more of it than one of 10 ms.

## The spectral value

One number for a column of [the whole track's picture and the small one](waveform-sizes.md): where its sound lies between low and high, which a display turns into a hue.

| | |
|---|---|
| From | [the spectrogram's transforms](spectrogram.md#how-a-level-is-made), all of them, one each 10 ms: their length for the rate and their window. Transform `n` is for the frame nearest to `n` / 100 s, a half going up (`model.waveform.rowFrame`), so there is one at every rate up to 192,000 Hz. A transform belongs to the column that its frame is in |
| A bin's weight | its power, the left channel's and the right's added, × (its frequency / 1,000 Hz) ^ 0.8 |
| The bins | those from 40 Hz up to, and without, 16 kHz, and under half the rate. At 80 Hz and under there is none, and no transform is worked out: so at most two are for one frame |
| Its place | log2(frequency / 40) / log2(400): 0 at 40 Hz, 1 at 16 kHz |
| A column's value | 1 + 254 × the mean of its bins' places by their weights, rounded, a half going up. 0 is none: where the weights' sum is 0, and [where else](waveform-sizes.md#what-is-kept) |
| Put together | two sums are kept, of the weights and of the weights × the places. Those of two parts added are those of the whole. So it is the mean and not the median, which has no such sums |
| The sums are whole numbers, 64 bits | a transform's own two are added in `f32`, from its lowest bin to its highest, a tone at full scale in one channel being a power of 1. Each is then rounded once to a whole number of 2^-36, which is 108 dB under that tone, and only whole numbers are added from there. So a track cut anywhere and taken in any order gives the same byte. A sample counts as in the bands, 8 times full scale at the most |
| A column with no transform in it, of a track under about 10 s | has those of the one nearest its middle, the earlier of two as near |

It is the same for the same sound in any track: nothing in it is worked out from the track.

**The weight, measured** on the same tracks in 1,024 columns. By power alone the bass holds every column: half of them are under 73.

| The power of the frequency | 0 | 0.6 | **0.8** | 1.0 | 1.2 |
|---|---|---|---|---|---|
| A column's value: 5, 50 and 95 in 100 are at or under | 21, 73, 139 | 36, 107, 178 | **44, 122, 192** | 55, 139, 204 | 65, 156, 212 |
| From the 5th to the 95th inside one track, the median track | 81 | 100 | **110** | 103 | 92 |
| A made kick, voice at 120 Hz, snare and hi-hat | 31, 78, 101, 238 | 36, 99, 166, 240 | **39, 105, 184, 240** | 43, 110, 197, 240 | 52, 115, 206, 240 |
| A kick with a quiet hi-hat on it | 32 | 48 | **67** | 102 | 149 |

At 0.8 a track's own columns are spread the widest, and the middle of all of them is nearest the middle of the scale. Weights by the ear's own curve (A) and by loudness in its bands were tried too, and neither spread
them more in Hz: loudness least of all, 594 to 2,177 Hz. From one transform in five the value is 30 or more off in one column of 20, so none is left out.

On a busy M1 both pictures of a minute of audio took 121 to 223 ms of processor time, nearly all of it the transforms. On the 15 tracks every column of the 1,024 had the value of a second implementation in 64 bits.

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

In `src/audio/bands.zig`: the rows of a made sound at five rates, at 100 and 200 a second, against those of a second implementation (`tools/band_vectors.py`), to one level, and the same
however the sound is cut; a tone in the middle of each band is that band's alone, on an edge half in each, and between them by the filters' own law; rates with no sound above an edge; a click at a row's
first and last frame; what any sound can leave after a run-in, and a row made from one, with a 30 Hz note at nearly full scale cut anywhere; a sample that is not a number; the filters empty after silence.

In `src/audio/spectral.zig`: sums put together in any order and the byte they come to, its halves among them; a tone at full scale in one channel, a power of 1 at each count of points; the least that counts;
the points for a rate, the first bin and the last, and the window; a sample past what counts.

In `src/audio/pictures.zig`: both pictures of a made sound at six rates, and of tracks shorter than their columns, against those of a second implementation (`tools/spectral_vectors.py`), to one step, and the same to the
byte however the sound is cut; a tone's value, its place on the scale at any rate and loudness; a loud low sound beside a quiet high one and the other way round; a click at a column's first and last frame; silence, a sound that
never swings, a column of no frame and a track of none; a sample that is not a number; a column between two transforms as near; the frames a transform is of.

In `src/audio/waveform.zig`: a peak as a column's byte; an overview's chunks in order, out of order
and across columns, a track shorter than its columns, of no frames and past 32 bits of frames; a
detail row in one chunk and across two, chunks out of order and twice, the window moved, every row in sight of a
playhead played on, back and jumped held by the window and gained before it comes into sight, a loop played round finding the rows it jumps back to, rows
past the track's end, a window begun at a later row, and another rate's rows.

## Open

- The bands on a player: what the filters cost on the unit is not timed. Its rows are peaks alone until it is.
- What the spectral value costs on a player is not timed either.
- A rate that is not a whole number of frames a row has no detail waveform in this format
  (`detailRowFrames` is null): the desktop makes none for such a file; the deck converts
  every file to 44,100 Hz first and never meets one.
- Which sizes are kept, the browser row's among them, and the rows' rate: [waveform-sizes.md](waveform-sizes.md).
