# Where a column's sound lies

Status: Built.
Source: `src/audio/spectral.zig`, `src/audio/pictures.zig`.

The spectral value: one number for each column of a picture of the whole track, between low and high, which a display turns into a
hue. And the making of both pictures, 1,024 columns and 96. Nothing calls it yet.

## Implements

None: waveform data has no definition yet.

## Interfaces

| Type or call | Is |
|---|---|
| `Transform` | a transform of both channels at once, with its room and its weights for a rate. About 80 KB |
| `Transform.begin(rate)`, `pointsOf(rate)` | ready for a rate that has points: up to 192,000 Hz |
| `Transform.sums(early, late)` | the two sums round one frame, from as many frames as it has points, in two runs. What came before does not matter, so they can be made in any order |
| `Sums.add(other)`, `value()` | two parts put together, and the byte they come to |
| `Pictures` | both pictures being made: the frames the next transform needs, a transform, and each column's peak and sums. 161 KB |
| `Pictures.begin(rate, frames)`, `take(run)`, `end(whole, small)` | a track of that many frames, given in order a run of any length at a time, and then both pictures. `begin` is false, and nothing is begun, for a rate that has no transform |

## Behaviour

| | |
|---|---|
| The transforms | [the spectrogram's](spectrogram.md#how-a-level-is-made), by their length for the rate and their window, one each 10 ms. Transform `n` is for the frame nearest to `n` / 100 s, a half going up, and belongs to the column that its frame is in |
| The bins | from 40 Hz up to, and without, 16 kHz, and under half the rate |
| A bin's weight | its power, both channels' added, × (its frequency / 1,000 Hz) ^ 0.8 |
| A bin's place | log2(frequency / 40) / log2(400): 0 at 40 Hz and 1 at 16 kHz |
| A column's value | 1 + 254 × the mean of its bins' places by their weights, rounded, a half going up. 0 is none: where the weights' sum is 0, and [where else](waveform-sizes.md#interfaces) |
| Put together | the sum of the weights and the sum of the weights × the places are kept, so two parts added are the whole |
| The sums | whole numbers of 64 bits. Each transform's two are added in `f32`, from its lowest bin to its highest, as the order is part of the result, and rounded once to a whole number of 2^-36 of a full-scale tone's power, 108 dB under it, and only whole numbers are added from there. So a track cut anywhere and taken in any order gives the same byte |
| A column with no transform in it, of a track under about 10 s | has that of the one nearest its middle, the earlier of two as near |
| A sample | that is no number counts as 0, and one past 8 times full scale as that |

It is the same for the same sound in any track, since nothing in it is worked out from the track. A file that gives fewer frames than it said is filled up with silence by the caller, or
begun with what it has.

## Limits and budgets

| Limit | Value | Kind |
|---|---|---|
| the scale, the weight, the transforms a second | 40 Hz to 16 kHz, 0.8, 100 (`waveform.spectral`) | a format fact |
| the small picture | 96 columns (`waveform.small_columns`) | a format fact |
| a transform's points | 2,048 up to 48,000 Hz, 4,096 up to 96,000, 8,192 up to 192,000 (`waveform.spectral.transforms`) | a format fact |
| transforms for one frame | two at the most | worked out |

On a busy M1 both pictures of a minute of sound took 121 to 223 ms of processor time, nearly all of it the transforms.

### How the weight was chosen

Measured on [the same tracks](waveform-bands.md#how-the-edges-were-chosen) in 1,024 columns. By power alone the bass holds every column.

| The power of the frequency | 0 | 0.6 | **0.8** | 1.0 | 1.2 |
|---|---|---|---|---|---|
| A column's value: 5, 50 and 95 in 100 are at or under | 21, 73, 139 | 36, 107, 178 | **44, 122, 192** | 55, 139, 204 | 65, 156, 212 |
| From the 5th to the 95th inside one track, the median track | 81 | 100 | **110** | 103 | 92 |
| A made kick, voice at 120 Hz, snare and hi-hat | 31, 78, 101, 238 | 36, 99, 166, 240 | **39, 105, 184, 240** | 43, 110, 197, 240 | 52, 115, 206, 240 |
| A kick with a quiet hi-hat on it | 32 | 48 | **67** | 102 | 149 |

At 0.8 a track's own columns are spread the widest, and the middle of all of them is nearest the middle of the scale. Weights by the ear's own curve
and by loudness in its bands spread them less. From one transform in five the value is 30 or more off in one column of 20,
so none is left out.

## How it is checked

- The tests in `src/audio/spectral.zig`: sums put together in any order, a full-scale tone at each count of points, the first bin and the last.
- The tests in `src/audio/pictures.zig`, against a second implementation (`tools/spectral_vectors.py`) at six rates, to one step: however the sound is
  cut; a loud low sound beside a quiet high one and the other way round; silence; a column of no frame; tracks shorter than their
  columns.
- On the 15 tracks every one of the 1,024 columns had the value of a second implementation in 64 bits.

## Open

| Open | Decides it |
|---|---|
| What it costs on a player | a measurement on the unit |
