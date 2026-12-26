# decoders: a file's frames out of its bytes

Plan step 30. [`src/audio/pcm.zig`](../../src/audio/pcm.zig), [`src/audio/flac.zig`](../../src/audio/flac.zig), [`src/mp3.zig`](../../src/mp3.zig). The decoding side of `zlktr-xz`'s `src/deck/codec/`, moved, after the
reading side ([audio.md](audio.md)): a WAV's or an AIFF's frames unpacked, a FLAC frame
decoded, an MP3's frames decoded by the vendored minimp3. Each is handed bytes its caller
holds and the facts `audio.parse` gave, and writes the frames into the caller's memory.
The deck's loader decodes a file this way as it arrives through its load window, a page's
frames at a time; the desktop decodes the same files the same way to make a library's
waveforms ([waveform.md](waveform.md)) and to play a preview.

| File | Holds |
|---|---|
| `audio/pcm.zig` | `unpack`, beside `Info`: a WAV's or an AIFF's frames at 24-bit scale |
| `audio/flac.zig` | beside `Info`, `parse` and `Blocks`: `FrameError`, `FrameHeader`, `Frame`, `Samples`, `frameHeader`, `decode`: a frame's header checked against itself and the file, and the frame decoded |
| `src/mp3.zig`, `third_party/minimp3/` | `Decoder`: MP3 frames one after another through minimp3. A module of its own, `zlktr_mp3`, since it links C (design.md, "How a piece arrives"), as the library's database is; never reached from `src/root.zig` |

| Caller | For |
|---|---|
| `audio/decoding.zig` (`Decoding`), below | `pcm.unpack` for a run's frames out of the window; `flac.decode` and the MP3 decoder's `frame` a frame at a time, each from the byte the last ended at, and again from a resume point |
| `zlktr-xz`, `src/deck/disk/Loader.zig`, from the change that adopts this | `Decoding` for a page's frames as a file arrives through its load window, a frame a call with its clock looked at between calls |
| `audio/converting.zig`, the desktop's converter | `Decoding` over a file front to back, with no bound a call ([audio-form.md](audio-form.md)) |
| `zlktr-xz`, `tests/encoded/` | the loader's decoding over the reference encoders' files: stays there, as a check of the program's path |
| the desktop | the same three over a file read front to back, for its waveforms; and from a resume point for a preview |

## Interfaces

Every call is pure: the bytes are borrowed for the call, the frames written into memory the
caller hands over, nothing kept but what a decoder's own value holds. A frame of the output
is `[2]i32` at 24-bit scale (a 16-bit sample times 256), the form a 24-bit page stores; an
MP3's samples are `f32`, as minimp3 gives them, between -1 and 1 or a little beyond, and the
caller makes them words with `audio.sample.wordOf` ([convert.md](convert.md#a-sample-as-a-word)).

| Type | Is | Kind |
|---|---|---|
| `flac.FrameError` | `BadFrame`, the bytes begin no frame or it does not hold together; `BadChecksum`, its own check failed; `Truncated`, it ends past the bytes given; `Mismatch`, it is not as the file's header said (channels, depth, more samples than `constants.audio.flac_max_block`) | |
| `flac.FrameHeader` | `first: u64`, the track's frame its first sample is; `samples: u16`; `channels: u4` (1 as they are, 8, 9, 10 the three stereo forms); `len`, its bytes with its check | value |
| `flac.Frame` | `first: u64`, `samples: u16`, `bytes: usize`, what a decoded frame was | value |
| `flac.Samples` | `[2][flac_max_block]i32`: a frame's samples, each channel its own (`flac.Block` is a metadata block, `audio.md`'s) | the caller's memory, 128 KiB: never on a stack |
| `zlktr_mp3.Decoder` | minimp3's state (its bit reservoir and overlap) and the last frame's samples, interleaved: `pcm: [2 * mp3.max_frame_samples]f32`. `init()` | value, placed and kept by the caller across frames |
| `zlktr_mp3.Decoder.Frame` | `samples: u32`, a channel's in `pcm`, 0 for bytes passed over that held no frame; `channels: u32`, one or two; `bytes: usize`, what it took | value |

| Function | Does | Effects |
|---|---|---|
| `pcm.unpack(info, bytes, out: [][2]i32)` | the frames `bytes` holds, at 24-bit scale, into `out`; a frame of `out` past what the bytes hold is silence (a file ended short of its header) | writes `out` |
| `flac.frameHeader(info, bytes) FrameError!FrameHeader` | the frame header `bytes` begins with, checked: its sync, its own CRC-8, the channels, depth and block the file allows. A place that passes is a frame's start | none |
| `flac.decode(info, bytes, out: *Samples) FrameError!Frame` | the frame `bytes` begins with, decoded into `out`: constant, verbatim, fixed and LPC subframes, Rice-coded residuals of both kinds, wasted bits, the three stereo forms, checked by its CRC-16 | writes `out` |
| `zlktr_mp3.Decoder.frame(bytes, at_end) ?Frame` | the frame `bytes` begins with, decoded into `pcm`; null when they hold no whole frame (more is needed, or, `at_end`, there is none). A frame is given to minimp3 only when the whole of it has arrived, by `audio.mp3.frameHeader`'s length, so it never passes over bytes that are a frame still arriving. A frame found whose bit reservoir is not whole (the first after a decoding begun mid-file) is silence of its length, so frames are counted from a resume point as from the start | changes only the decoder |

## What the rules ask, and how it meets them

| Rule ([design.md](../design.md)) | Here |
|---|---|
| std only, no I/O, no allocation | `pcm` and `flac` import `std` and this library; the MP3 decoder links minimp3, compiled freestanding: what it takes of a C library (`memcpy`, `memmove`, `memset`, `memcmp`) is the Zig compiler's runtime's, and `third_party/minimp3/include/` stands in for `string.h` and `stdlib.h` |
| C only as a module of its own | `zlktr_mp3`, as `zlktr_library`; a program takes it beside `zlktr_core` |
| A machine's numbers as compile-time parameters | none here: a FLAC frame's most samples is the format's (`constants.audio.flac_max_block`) |
| `f32` only for samples | the MP3 decoder's output samples; every place and count is a whole number |

The vendored decoder is minimp3 at commit `48e3a085f0e1a99446b34614e1e7f17f09dc2e82`
(CC0 1.0), its `minimp3.h` and `LICENSE` as that commit has them, by SHA-256, with the unit
that compiles it (Layer III alone, float samples): `zlktr-xz`'s `vendor/minimp3/` moved
whole, its README with it.

## A file's decoding

[`src/audio/decoding.zig`](../../src/audio/decoding.zig): the loader's decoding of `zlktr-xz`
(`src/deck/disk/decode.zig`), moved, so that a deck's loader and a desktop's converter have
a file's frames by one path. It reads no file and no clock.

| Name | Is |
|---|---|
| `Window` | what has arrived of a file: its bytes from `base`, the file's size, whether more will come. `arrived()`; `readAt`, as the header's parser and the picture's finder read: past what has arrived fails until no more comes |
| `Decoding(source_most, Mp3)` | one file's decoding, a value of fixed size, too large for a stack: the frames decoded and held, the resume points, the decoders' memory. `source_most`, the most of a file's frames one run asks for, is the program's number. `Mp3` is `zlktr_mp3.Decoder`, which a program hands in because that module links C and this one does not reach it |
| `begin(header)`, `resumeAt(header, point)` | from the file's start, or from a run's resume point (`noted` when the run was first had); `keepFrom(header, needs)` is the first byte any run from there wants |
| `frames(header, window, needs, most) Supply` | the run's frames at 24-bit scale: `ready`; `wait`, more of the file is wanted; `later`, `most` frames of a compressed file were decoded and the run wants more; `lost`, the bytes end before them or a frame does not decode (`failed`). `most` is how a caller with a deadline bounds a call: it hands in 1 and looks at its clock between calls; a caller with none hands in as many as there are; never 0. `needs` is of `source_most` frames at most. The frame that reaches the track's end makes its run ready in the same call, the silence past the end with it |
| `frames_decoded`, `clipped`, `noted`, `failed` | frames of a compressed file decoded since `begin`, a try that came to no frame not among them (it wraps; a caller timing a call knows by it whether the call decoded); samples held to full scale; the resume point of the run last asked for; why decoding stopped |

It differs from the deck's file it was in three ways beside its two parameters. The
deadline is frames handed in, not a clock. The frame that reaches the track's end makes
its run ready in that call, where a deadline passed used to put the silence off a call. A
FLAC frame that is not where the last ended is refused `out_of_place` whatever is held:
before, one met with no frame held was taken as in place, and a file whose frames skip
then read before the frames held.

So a FLAC whose first frame is not numbered from 0 (one cut out of a longer stream and not
numbered again) is refused: `lost`, with `failed.why` `out_of_place` at its first frame's
byte. A deck says it by that word.

Tested: samples that lie as they are, from windows that begin anywhere, waiting, lost and
ended short (`audio/decoding.zig`); a FLAC of frames written by field, a run across
frames, a frame a call against all at once, a resume point noted and resumed from, a
frame failing its check, out of its place, not a frame, and bytes ending early, runs with
everything held let go between them, and a first frame not numbered 0
(`audio/flac.zig`); an MP3 through the decoder a frame a call, three and as many as
there are, a frame not wholly arrived, the track's last run and the call its last frame
is decoded in (`src/mp3.zig`). Not tested here: more frames held than there is room for
(`too_many`), and the ring of resume points past its 64. A FLAC's and an MP3's samples
through it against the reference encoders' files are `zlktr-xz`'s `tests/encoded/`.

## What stays in the program

`zlktr-xz` keeps the loader's use of the decoding: its load window, which runs it asks for,
the turn's budget and the clock that keeps it, and the longest a frame took. Its
`src/deck/codec/` and `vendor/minimp3/` are deleted in the change that adopts this, its
build taking `zlktr_mp3` from this library at the commit its `build.zig.zon` names, compiled
as this build compiles it.

| Tests that move | From |
|---|---|
| a WAV's and an AIFF's frames unpacked, little and big endian, silence past the bytes | `codec/pcm.zig` |
| a FLAC frame decoded from frames the tests write by field (every subframe kind, the stereo forms, wasted bits); a header that checks itself; a frame cut short | `codec/flac.zig` |
| MP3 frames of silence decoded; half a frame asks for more; a frame whose reservoir is not whole is silence of its length | `codec/mp3.zig` |

## Open

- Conversion between rates (`zlktr-xz`'s `disk/convert.zig`) moves only if a second program
  needs it: the desktop's library needs neither conversion nor the resampler
  (`zlktr-xz`'s files.md). Its plan waits for the desktop to say it does.
- An MP3 with no Xing or Info tag is refused before any frame is decoded (audio.md): nothing
  here changes that.
