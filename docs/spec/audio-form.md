# The converted form's bytes

Status: Built.
Source: `src/audio/form.zig`.

The arithmetic of a file in the [converted form](../../../docs/specs/audio/converted-form.md): where each
part lies, the mark, the waveform's head, and the audio as bytes. It is the one place for it, for whoever
writes such a file ([audio-form-write.md](audio-form-write.md)) and for a deck that reads one. The layout,
byte for byte, is the definition's.

## Implements

| Definition | Here |
|---|---|
| spec:audio/converted-form#told-by-bytes "A player knows one by its first 84 bytes" | `markOf` |
| spec:audio/converted-form#mark-true "of a known layout, the file as long as the mark says, and the audio where it says" | `Mark.decode`; `fileBytes`, held to the file's size by the caller; `isDataHead` |
| spec:audio/converted-form#size-known "The file's size is known before a sample is made" | `Layout.size`, from the track's length and the sizes of its tags and pictures alone |
| spec:audio/converted-form#waveform-wrong "is not taken, and costs nothing else" | `Wave.check` |
| spec:audio/converted-form#same-sound "The samples are those a player would have made" | `pack`, by [the one rule for a word](convert.md#a-sample-as-a-word) |

## Interfaces

| A reader's | Gives |
|---|---|
| `markOf(first 84 bytes)` | the mark of a file in the form; `UnknownLayout` or `BadMark` for one whose mark `decode` refuses; null for any other file: no RIFF or WAVE, another form of `fmt `, another rate, depth or count of channels, or no mark of 40 bytes at byte 36 |
| `Mark.encode`, `decode` | the mark's 40 bytes. `UnknownLayout` for a layout that is not 1. `BadMark` for one that is true of no file: no frames, a first sample before byte 92, past 65,636, at an odd byte or after a chunk too small to be one (between 92 and 102), a file past what RIFF counts, or a source whose rate and length do not give the frames |
| `audioBytes`, `fileBytes`, `dataHeadAt`, `waveformAt`, `overviewAt`, `rowAt(row)` | a place or a size, worked from the mark alone |
| `isDataHead(8 bytes)` | whether the head of `data` bears the mark out |
| `picturesAt(waveform)`, `picturesBytes(waveform)` | the pictures' chunk, by whether there is a waveform before it |
| `Wave.check(24 bytes, mark)` | how much of the waveform is known, `whole` or `part`. `UnknownLayout` for another layout, or a flag that is not known. `Mismatch` where the chunk's name, its size, the rows a second, the columns or the rows are not those that the mark's frames give, or where the file the mark describes has no room for the whole chunk |

| A writer's | Gives |
|---|---|
| `Layout` | a value: the frames, the bytes of tags before the audio, whether there is a waveform, the bytes of pictures. `fits` says whether it can be a file, and every other call takes one that does |
| `audioOffset`, `audioBytes`, `waveformAt`, `picturesAt`, `afterData`, `size` | each place, and the file's size |
| `mark(source)`, `head(source)`, `tagsHead`, `dataHead`, `waveformHead(known)`, `picturesHead` | the bytes that go between the bodies |
| `Wave.rows(frames)`, `bodyBytes(frames)`, `encode(frames, known)` | the rows of a track, the size of its waveform's body, and its head |
| `pack(frames, out)` | `[2]f32` frames as the words of `data`, and how many samples were held to full scale, one that is no number among them |

## Behaviour

- A mark read is checked so that no place worked from it can overflow, and so that a place is mapped by a
  rate that is one.
- The waveform's place is the mark's, and its size the frames'. So a reader by offsets takes the whole track's
  2,048 bytes first, and then the rows of the window it shows.
- The two bodies of the waveform are those of [a pack's entries](pack.md), byte for byte. With `part` a column
  is what [`Overview` and `Detail`](waveform.md) make of the converted frames, so a deck that takes the chunk
  has the columns that its own loader would have made.
- A `part` is never put in a library as a whole, nor made an entry from.
- No hash of the samples is in the file: a deck would have to read all that it is spared from reading.

The machine that serves such a file does not say that its files are converted. The file says it, so one from a
drive is known as well, and a file that cannot be converted is served beside it.

## Limits and budgets

| Limit | Is |
|---|---|
| The first sample | at most 65,636 bytes into the file |
| The longest track with a waveform | 713,669,791 frames, some four and a half hours: RIFF counts its size in 32 bits |
| An hour's waveform | 720,000 rows, a chunk of 2,882,072 bytes |
| Each call | a fixed amount of work, and no memory taken. `pack` is one pass over its frames |

A converted track is 15.9 MB a minute, whatever its source took.

## How it is checked

The tests beside the code, against bytes written by hand: the mark, the head and the waveform's head; each thing
that a mark can say wrongly, at its edge; each part of the head changed alone; a file of every part, with chunks
of odd size, read by `audio.parse` and walked chunk by chunk; a reader's places against that file; the sizes
above; and words packed and then unpacked by the WAV's reader.

On the emulator XZ's area `files` has each page of a converted file, from a desktop, held to be its `data`'s bytes
and then silence.

## Open

| Open | Settled by |
|---|---|
| The source's audio key in the mark, which is then a mark of another layout | [the stored scan](scan.md#a-converted-file) |
| The mark compared with a library's row. Where they still differ after the file was read once more, the track is to load and play by the mark, and none of the row's points is to be put on it or stored to it. The points in the file's own tags still apply, as they do not depend on the row, and the play is still sent, as it names the file. The player says so by a notice, counted, and not by a refusal. The frames of an MP3's row are what one frame of it says, and are not asked to be equal | the first player that reads a library |
| A whole waveform, made from the source's own frames and taken from the track's entries in a pack. It is to be used only where both entries are whole, of the source's audio key, and begin where the conversion did. At another rate the counts may differ by a row: one that the entry lacks is 0, and one too many is left out | [the pack](pack.md), in the library |
| Two opens of one file with equal marks may then differ in how much of the waveform is known. So a deck is to read the waveform's head and its bodies in one open | the same |
