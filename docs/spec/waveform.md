# A track's waveform

Status: Built.
Source: `src/model/waveform.zig`, `src/audio/waveform.zig`.

The columns a waveform is drawn from, and their making from a track's frames, a run at a time. Which of them are kept and
what each place draws is [waveform-sizes.md](waveform-sizes.md)'s, and how they look the design's [waveform.md](../../../docs/design/waveform.md).

## Implements

None: waveform data has no definition yet.

## Interfaces

| A column | Bytes | Is |
|---|---:|---|
| `Column` | 4 | `peak`, the largest sample of either channel, and `low`, `mid` and `high`, the same of the sound in each [band](waveform-bands.md). Each is 0 to 255, in that order, in a file and in memory alike. The bands are 0 where they were not made |
| `Tinted` | 2 | `peak`, and `value`, [where the sound lies](waveform-value.md), of a picture of a whole track |

| A waveform | Columns | Is |
|---|---|---|
| `Overview` | 1,024 | the whole track, whatever its length |
| rows | 200 a second of the track's own sound | the fine waveform, which a lane scrolls |

Each builder is a value its caller keeps, with no pointer in it. A chunk is a run of the track's frames, named by its number from
the track's start: of a player, a page of its memory. A builder's columns, rows and chunks are fixed when the program is compiled, and a track's
rate is given at `begin`.

| Builder or call | Does |
|---|---|
| `level(frames)` | a column's peak: 256 a full scale, held to 255. A sample that is no number is 0 |
| `rowFrame(row, rate, per_second)`, `rowAt(frame, …)` | the frame a row begins at, and the row a frame is in |
| `Overview(columns, max_chunks, chunk_frames)` | the whole track: `begin`, and then `chunk`, in any order, which is true when `filled` moved. `filled` is how many columns from the start are finished without a gap. A later one may be finished and is not said to be |
| `Rows.take(frames, split, last, out)` | a whole track's rows, from its start, a run of any length at a time, with the bands where their split is given. `out` has `Rows.most(rate, per_second, frames)` rows. The last run may be empty: it finishes the last row |
| `Detail(rows, chunk_frames)` | a window of rows round a playhead, from chunks in any order: `first`, the row it begins at, and `made`, which rows are finished. `begin` starts one |
| `Detail.follow(row, sight)` | moves the window with the playhead. True when it moved, and the rows it gained are then to be made |
| `Detail.wants(number)`, `chunk(number, frames)` | whether a chunk has something for a row that is not made, and the chunk taken in, which is true when a row was made |
| `Sight` | the rows that a display shows before the playhead's own and after it |

## Behaviour

- Row `n` begins at the frame nearest to `n` × the rate / 200, a half going up, and ends where the next begins. It is worked out from the
  track's start each time and never added up. At 44,100 Hz a row is 221 or 220 frames.
- A chunk taken in again changes nothing. A track shorter than its columns has those that cover no frame finished at once.
- A row lies in one chunk or across two, and is made when each has been taken in. Rows past the track's end are silence, and
  made.
- The window moves before a row in sight is outside it. Half of the rows out of sight are then on each side, and it moves again when less than a
  quarter of that half is left on one. Rows that both windows hold are kept. Before the track's start there is nothing to hold, so the window
  stays at row 0. A player's window is to have 2,048 rows, of which 1,199 are out of sight, so that a row is there 0.74 s before it is shown.
- A player's overview and window are peaks alone, and so are the rows of a [converted file](audio-form.md). Nothing makes a
  whole track's rows with their bands yet.

## Limits and budgets

| Limit | Value | Kind |
|---|---|---|
| columns of the overview | 1,024 (`waveform.overview_columns`) | a format fact |
| rows a second | 200 (`waveform.detail_rows_per_second`). Another number is another form of what is kept | a format fact, and a first value |
| a row | at most a chunk's frames: 960 at 192,000 Hz | checked at `begin` |
| a track's length | 64 bits of frames. A row's number has 32 | |

Nothing here allocates or waits. On a busy M1 the peaks of a minute of sound took 2 to 5 ms of processor time.

## How it is checked

- The tests in `src/model/waveform.zig`: a row's first frame at any rate and far in, and the way back.
- The tests in `src/audio/waveform.zig`: chunks in order, out of order and twice; tracks shorter than their columns, of no frames and past 32
  bits; rows of 221 and 220 frames with a chunk's edge inside one; every row in sight held, of a playhead played on, back and
  jumped, and of a loop that has been round; and a window's rows the same as a whole track's at four rates.

## Open

| Open | Decides it |
|---|---|
| Whether 200 rows a second serve | the owner, at the unit, by [the closest sizes of the lane](waveform-sizes.md#open) |
