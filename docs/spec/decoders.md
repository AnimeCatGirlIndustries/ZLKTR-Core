# A file's frames out of its bytes

Status: Built.
Source: `src/audio/decoding.zig`, `src/audio/pcm.zig`, `src/audio/flac.zig`, `src/mp3.zig`.

A file's frames for a run of them, out of as much of the file as has arrived: a WAV's and an AIFF's
unpacked, a FLAC's and an MP3's decoded in order. The player's loader and a desktop's converter have a
file's frames by this one path. What a file is, [its start](audio.md) has said.

## Implements

| Definition | Here |
|---|---|
| spec:audio/files-that-play#flac-damaged "A FLAC is read no further than a block of sound that does not decode" | `lost`, with `failed` |
| spec:audio/files-that-play#cut-is-silence "What it lacks is silence, up to the length it says it has" | a run past the last byte of a file that will hold no more |
| spec:audio/files-that-play#mp3-damaged "passed over, counted and played" | the frames come by `mp3.Walk`, as they were counted |

## Interfaces

A frame is `[2]i32` at the scale of 24 bits: a sample of 16 bits is times 256. An MP3's samples are made
words by [`wordOf`](convert.md#a-sample-as-a-word).

`Decoding(source_most, Mp3)` is one file's decoding. `source_most` is the most frames that one run asks
for. `Mp3` is the MP3 decoder's type, handed in by the program since that one links C.

| Call | Does |
|---|---|
| `begin(header)` | from the file's start |
| `resumeAt(header, point)` | from a point `noted` when a run was first had |
| `keepFrom(header, needs)` | the first byte that any run from there on wants |
| `frames(header, window, needs, most)` | a run's frames: `ready`; `wait`, for more of the file; `later`, after `most` compressed blocks; `lost`, where the file goes on and the window will hold no more of it, or where a block does not decode, and `failed` says which |
| `frames_decoded`, `clipped`, `noted`, `failed` | the blocks decoded since `begin`; the samples held to full scale; the run's resume point; why it stopped |

A `Window` is what has arrived of a file: its bytes, from where, and whether more will come.

| By itself | Does |
|---|---|
| `pcm.unpack(info, bytes, out)` | frames as they lie. Past the bytes is silence |
| `flac.frameHeader(info, bytes)` | a block's head, checked by its own CRC-8 |
| `flac.decode(info, bytes, out)` | a block decoded and checked by its CRC-16, or `BadFrame`, `BadChecksum`, `Truncated`, `Mismatch` |
| `zlktr_mp3.Decoder.frame(bytes)` | one block of an MP3, as `f32`. One whose data began in blocks not had is silence of its length, so frames are counted from a resume point as from the start |

## Behaviour

- **A deadline is blocks handed in, and not a clock.** A caller with one asks for one block a call and
  looks at its clock between calls. A caller with none asks for as many as there are.
- The block that reaches the track's end makes its run ready in the same call, with the silence past it.
- A FLAC's block that is not where the last one ended is `out_of_place`, whatever is held. So a FLAC cut
  out of a longer one and not numbered again is refused at its first block.

The MP3 decoder is [minimp3](../../third_party/minimp3/) at commit
`48e3a085f0e1a99446b34614e1e7f17f09dc2e82` (CC0 1.0), Layer III alone with float samples, compiled with
no C library. It is the module `zlktr_mp3`, which a program takes beside `zlktr_core`.

## Limits and budgets

- No file is read, no clock and no memory taken.
- A `Decoding` is large and is placed once, never on a stack. A FLAC's block decoded is 128 KiB.
- A run is at most `source_most` frames. 64 resume points are kept.

## How it is checked

The tests beside the code: samples unpacked from windows that begin anywhere; a FLAC written field by
field, across blocks, one a call against all at once, resumed, and failing in each way; an MP3 whole,
damaged, cut and in pieces of any size. XZ's `tests/encoded/` compares a FLAC's and an MP3's samples with
what the reference encoders made.

## Open

| Open | Settled by |
|---|---|
| Two cases that no test has: more frames held than there is room for, and a resume from a point noted after the 64 places have gone round | a test of each |
