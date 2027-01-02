# The bands of a waveform

Status: Built.
Source: `src/audio/bands.zig`.

A track's sound split into low, mid and high, and how loud each is in a [row](waveform.md). No program makes them yet.

## Implements

None: waveform data has no definition yet.

## Interfaces

| Call | Does |
|---|---|
| `Bands.begin(rate)` | a split from the track's start, or from `runIn(rate)` frames before the first that is wanted |
| `split(frames, out)` | the next frames in their three bands, into the caller's memory, however many at a time |
| `runIn(rate)` | a fiftieth of a second of frames |
| `Parts` | the three runs, `low`, `mid` and `high` |

## Behaviour

| | |
|---|---|
| The edges | 300 Hz and 2,800 Hz, the same at any rate |
| The split | by filters, a sample after another: a fourth-order Linkwitz-Riley pair at each edge, 24 dB an octave each side, first the lower edge and then what is above it at the upper. A tone on an edge is 6 dB down in both bands |
| A band's value | the peak's own rule, [`level`](waveform.md#interfaces), over what is in the band. So the peak and the bands are on one scale, and so are two tracks. It is not weighed: a display that shows quiet bands wider does so by a number of its own |
| Put together | the greatest of each, as for the peak, so a wider size is made from the rows without the sound |
| A rate with no sound above an edge, or whose edge is over three eighths of it | the bands above are 0, and the band below takes the rest. That is under 7,467 Hz for the upper edge and under 800 Hz for the lower |
| Begun part way | a run-in before the row, from rest, gives the same row to one level whatever came before it at up to full scale. So a part of a track can be made alone |
| A sample | that is no number counts as 0, and one past 8 times full scale as that |

Why filters and not a transform: one of 2,048 points is 46 ms long, and would spread a hi-hat over several rows. Why the
largest sample and not the power: in 10 ms the power of a 30 Hz note swings by half, and its largest sample falls by a fifth at most.

## Limits and budgets

| Limit | Value | Kind |
|---|---|---|
| the edges | 300 Hz, 2,800 Hz (`waveform.low_edge_hz`, `high_edge_hz`). Another pair is another form of what is kept | a format fact |
| the filters' delay | 2 ms at the lower edge | worked out |

On a busy M1 the peaks and the bands of a minute of sound took 52 to 90 ms of processor time.

### How the edges were chosen

Measured on 15 whole tracks under open licences, 60.5 minutes at 44,100 Hz and 200 rows a second, of the rows whose peak is above 8:

| | Peak | Low | Mid | High |
|---|---|---|---|---|
| Median | 76 | 41 | 24 | 10 |
| 95 in 100 are at or under | 216 | 168 | 88 | 80 |

Mid is over low in 35% of the rows and high over mid in 25%. With edges at 200 and 2,500 Hz, mid was over low in 47% of the rows at 100 a second
against 34%, and a made bass note of 165 Hz had more in mid than in low. At 300 it and every lower one has the most in low, and a made
voice at 120 and at 220 Hz has the most in mid.

A row of 5 ms is shorter than half a cycle of a note under 100 Hz, so the height of a steady one goes up and down from row to
row: at 50 Hz to 0.71 of its greatest, at 40 Hz to 0.59. Two rows put together have no more of it than one of 10 ms, which
has 1.0 and 0.95.

## How it is checked

- The tests in `src/audio/bands.zig`, against the rows of a second implementation (`tools/band_vectors.py`) at five rates, to one level: however the
  sound is cut; a tone in the middle of each band and on an edge; rates with no sound above an edge; a click at a row's
  first and last frame; and a row made from a run-in.

## Open

| Open | Decides it |
|---|---|
| What the filters cost on a player. Its rows are peaks alone until that is timed | a measurement on the unit |
