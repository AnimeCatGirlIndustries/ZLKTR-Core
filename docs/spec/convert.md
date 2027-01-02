# A file converted to a player's rate

Status: Built.
Source: `src/audio/convert.zig`, `src/audio/sample.zig`.

Which of a file's frames a chunk of the converted track needs, and the chunk made from exactly those by
the [resampler](sinc.md). A file is converted once, at its load, so nothing after it knows that it had
another rate. The player and the desktop convert to 44,100 Hz by this one path, and so play the same.

## Implements

| Definition | Here |
|---|---|
| spec:audio/files-that-play#rate "the file's own rate" | `fits` holds for each rate of the definition. Which of them a program takes is `constants.audio.file_rates_hz` |
| spec:audio/converted-form#frames "the source's length at 44,100 Hz to the nearest frame" | `units.framesAt`, the one length of a converted track |

## Interfaces

`Convert(target_rate, chunk_frames)`, a chunk being a whole number of the resampler's blocks of 128.

| Call | Gives |
|---|---|
| `fits(file_rate, file_frames)` | whether a file can be converted: its rate one the resampler narrows for, and its frames within 32 bits. Asked first, since a length comes from a file |
| `needs(chunk, file_rate, file_frames)` | the file's frames that a chunk reads: those under it and the resampler's reach on either side, cut to the file |
| `blocksOf(file_rate)` | how many calls of `make` a chunk takes: one at the target's own rate |
| `make(chunk, b, source, named, file_rate, file_frames, out)` | one block of a chunk, from exactly the frames that `needs` named. What the file does not hold is silence |
| `sample.wordOf(v)` | a sample as a word of 24 bits, and whether it was held to full scale |

Frames come as the [decoders](decoders.md) give them. A chunk's are `f32`, and may go a little beyond 1
where the sound between a file's samples does.

## Behaviour

- The track's frame `n` is at `n * file_rate / target_rate` of the file.
- A block's place is worked from its own first frame by whole numbers, and never by a sum carried on. So
  chunks are the same whenever and in whatever order they are made, they meet exactly, and nothing drifts.
- A file at the target's rate is its own frames.

### A sample as a word

- A word is a whole number from -2^23 to 2^23 - 1. As a sample it is that times 2^-23, exactly.
- `wordOf` takes the nearest word, a half going away from 0. Past full scale it is the word at that end,
  and what is no number is 0; both are told, and the caller counts them.
- Each word made a sample and a word again is itself. So a file of 24 bits at the target's rate passes
  through whole.
- One function makes the word, so that a player's memory and a file a desktop converts hold the same words
  from the same samples.

## Limits and budgets

- Nothing is kept between calls and no memory is taken. A call makes one block.
- A track has at most 2^32 - 1 frames of its file, twelve hours at 96,000 Hz.

## How it is checked

The tests beside the code: the frames a chunk needs; the rates and lengths `fits` refuses; a file at the
target's rate as it is; a tone from 48,000 Hz whole across the chunks' edges; a chunk the same whenever it
is made. Every one of the 2^24 words there and back, the halves between words, and the ends.

## Open

None.
