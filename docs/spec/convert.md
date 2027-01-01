# convert: a file's frames at a player's rate, made a chunk at a time

[`src/audio/convert.zig`](../../src/audio/convert.zig). The rate arithmetic of `zlktr-xz`'s
`src/deck/disk/convert.zig`, moved: which of a file's frames a chunk of the converted track
needs, and the chunk made from exactly those through this library's resampler
([sinc.md](sinc.md)), at a step of the file's rate over the target's. A file is converted
once, at its load, so that nothing after it knows the file had another rate. The deck converts every
file to its arena's 44,100 Hz this way; the desktop's playback converts to its engine's
44,100 Hz the same way, so a track sounds as it does on the deck (the desktop's macOS
session, for its playback step: one track auditioned, converted once at load, held whole).

| File | Holds |
|---|---|
| `src/audio.zig` | the map: a line more, `convert` |
| `audio/convert.zig` | `Convert(target_rate, chunk_frames)`: `fits`, `Frames`, `needs`, `blocksOf`, `make` |
| [`audio/sample.zig`](../../src/audio/sample.zig) | a sample as a 24-bit word: `full_scale`, `scale`, `highest`, `lowest`, `wordOf` |

| Caller | For |
|---|---|
| `zlktr-xz`, `src/deck/disk/Loader.zig` | `needs` for each page of a track, its frames had by `audio.decoding` ([decoders.md](decoders.md#a-files-decoding)); `make` a block at a time within the disk thread's turn, into a page's frames, which the deck makes its arena's 24-bit words with `sample.wordOf` and counts what was held to full scale |
| the desktop's playback | `needs` and `make` over a track decoded whole, every chunk in turn, or the chunk at a seek first |

## Interfaces

Pure: nothing is kept between calls, nothing allocated, the source frames borrowed for the
call. A track is the file converted: its frame `n` is at `n * file_rate / target_rate` of the
file. A chunk is `chunk_frames` of the track's frames, named by its number from the start.
The place of every block of a chunk is worked from that block's own first frame and the two
rates by whole-number division, never by a sum carried from the block before, so chunks made
in any order, on any day, are the same chunks, meet exactly at their edges, and nothing
drifts along a track. A file at the target rate is its own frames, as they are.

Source frames are `[2]i32` at 24-bit scale, as the decoders give them
([decoders.md](decoders.md)); a chunk's frames are `[2]f32`, as the resampler's `fill`
writes them and a deck's block reads them, between -1 and 1 or beyond where the waveform
between a file's samples goes past full scale (the caller holds or rounds them). A track's
length and a frame's place are `units.Frames`; a chunk's number and a count are `u32`.

| Type | Is | Kind |
|---|---|---|
| `Convert(target_rate: u32, chunk_frames: u32)` | the namespace of one player's conversion: its rate and its chunk, compile-time. `chunk_frames` a multiple of the resampler's block (128) | type |
| `Frames` | `first: units.Frames`, `count: u32`: a run of a file's own frames | value |

| Function | Does | Effects |
|---|---|---|
| `fits(file_rate, file_frames) bool` | whether a file is converted: its rate within what the resampler's kernel narrows for (`constants.sinc`), so nothing folds, and not 0; its frames as many as the resampler's walk counts, 32 bits of them. Asked first: `needs` and `make` take a file that fits as given, and a file that does not is refused by its caller by name (`too_long` for its length), since a length comes from a file and nothing a caller hands in stops the program. Which of the rates that fit a program takes is its own list | none |
| the track's length | `units.framesAt(file_frames, file_rate, target_rate)`, rounded to the nearest frame: the one length every program gives a converted track, so the deck and the desktop agree on its last frame (asked by the desktop: its buffer's size, how many chunks, how much of the last is the track) | |
| `needs(chunk, file_rate, file_frames) Frames` | the file's frames chunk `chunk` reads: at the target rate, its own; at another, the frames under it and the kernel's reach either side. Cut to the file: a chunk past its end needs none | none |
| `blocksOf(file_rate) u32` | the calls of `make` a chunk is made in: 1 at the target rate, else a chunk's blocks of 128 | none |
| `make(chunk, b, source, named, file_rate, file_frames, out: *[chunk_frames][2]f32)` | block `b` of chunk `chunk` into its place in `out`, from `source`, exactly the frames `needs` named for that chunk (`named`). What the file does not hold is silence. A chunk's blocks may be made in any order, each once | writes its block of `out` |

## What the rules ask, and how it meets them

| Rule ([design.md](../design.md)) | Here |
|---|---|
| std only, no I/O, no allocation | it imports `std` and this library's `sinc` and `units`; its working memory is the call's stack, a block at a time |
| A machine's numbers as compile-time parameters | the target rate and the chunk are compile-time; a file's rate and length are each file's, given at each call |
| `f32` only for samples | the chunk's samples; a place is a whole number of 2^-32 of a file's frame, worked in 128 bits |

## A sample as a word

A chunk's samples are `f32`; a page, a device's stream and a file written for a deck hold
24-bit words. One function makes the word, so that the deck's pages and a file a desktop
converts for a deck are the same words from the same samples. The deck calls it today; the
desktop's conversion is proposed and not built.

| | |
|---|---|
| A word | a signed whole number from `lowest` (-2^23) to `highest` (2^23 - 1). As a sample it is the word times `scale` (2^-23), exact in `f32`, in [-1, 1) |
| `wordOf(v) struct { i32, bool }` | `v` is a sample times `full_scale`. The word nearest it, a half going away from 0; a whole number is itself. The flag says it was held: a value that rounds past full scale is the word at that end, and what is not a number is 0, both flagged. The caller counts the flags; the count means what the deck's `clipped` means |
| Exact both ways | every word made a float and made a word again is the word it was, not flagged: a file already at 24 bits and the target rate passes through whole |
| Cost | no allocation, no loop, no call into a library on a processor with a floating-point unit: two compares for the range, one for the sign, an add and a conversion to a whole number. In a build with safety checks the conversion carries its own range check, never taken: the value is within range by the compares before it |

Tests beside the code: every one of the 2^24 words there and back; halves of both signs
near 0 and where a float's step is a half; up to 4,096 floats either side of the half above
each of eleven words from 0 to 2^23 - 2 (every float between the two words where there are
fewer), of both signs; the least floats, the powers of two from 2^-126 to a quarter and a
value just under a half; the last float that is a word at each end and the first that is held;
infinities, the greatest floats and not-a-number. The tests do not walk every `f32`. The
rule this replaced in the deck added a half and cut, which makes the last float under a
half (0.5 - 2^-25, and its negative) a 1 and not a 0; the case table holds that value.

## What stays in the program

`zlktr-xz` keeps the arena's page: where a chunk's words are stored, the count of what was
held, and storing the page (`arena/sample.zig`, which names this module's scale and
`wordOf` and adds none of its own). It keeps its
list of the rates it takes (`config.arena.file_rates`, to name `constants.audio.file_rates_hz`, which a desktop converts by; each one `fits`, as this module's tests hold), the refusal of any
other, and when the loader makes which page. Its `disk/convert.zig` is deleted in the change
that adopts this.

| Tests that move | From |
|---|---|
| a chunk's frames found from its first and last blocks are every block's; the rates `fits`, and a length one past 32 bits does not; a chunk at the target rate is its own frames, cut to the file; a chunk at another rate reaches the kernel's span either side; a file at the target rate is its frames as they are, and the same through the resampler at a step of 1; a tone at 48,000 Hz is the same tone at 44,100, whole across the chunks' edges, made in any order; a chunk is the same whenever it is made, each block at its exact place; a chunk asks only for frames the file has | `disk/convert.zig`, its output read as `[2]f32` where it read a stored page |
| what is held to full scale | the rule is here (`audio/sample.zig`); the count, and a page's bytes, stay in `zlktr-xz` |

## Open

- The resampler's walk counts a track's frames in 32 bits: a file is converted while its
  frames fit them (twelve hours at 96,000 Hz), and `fits` says so first.
- The desktop's output stage, from its engine's 44,100 Hz to a device's rate, is its own
  question (its audio.md, Open). If it is a conversion of a continuous stream, chunks numbered
  from the stream's start serve it with these same calls; that is a note, not a promise.
- Whether the deck's block and arena move to core is the owner's to decide (the desktop's
  audio.md, Open); nothing here depends on it.

## AAC converted by the desktop (proposed)

Not built. When it comes, before prepared drives or after, is the owner's to say. 3,478 of the
43,669 files of one private collection are AAC, 8%. Until then such a file is listed and refused by
name. The desktop serves an AAC file in the deck's page form, as it does an MP3 or a FLAC, so a
deck needs no decoder. It waits for nothing else of the library.

| Needed | |
|---|---|
| A decoder on the desktop | the Mac's own (AudioToolbox), a C interface called from Desktop's `platforms/macos`. No third-party code. Core takes it as a type beside the MP3 decoder's, begun with the file's configuration bytes and given a packet at a time: unlike an MP3's frame, an AAC packet does not say where it begins or ends. A program with none passes a type that says so and serves the file as it is |
| The header in Core | the QuickTime container read for the rate, the channels, the configuration with a packet's length in frames (1,024 or 960), the place of each packet, and the count of frames without the encoder's delay and padding: from an edit list that trims something, else from `iTunSMPB`, and with neither the file is served as it is, as an MP3 with no count is. The served size must be exact before a sample is made. The packets' tables are about 4 bytes a packet, some 600 KB for an hour, and may lie at the file's end: read in pieces, every offset and count checked |
| Which files | AAC-LC at first. ALAC, which lies in the same container, and HE-AAC are refused by name until decided for. HE-AAC may be stated in the configuration or be seen only in the packets, where the header reads as AAC-LC at half the rate. The converter looks for it in the first packets, or it would serve such a file without its upper half |
| The tags in Core | the container's own text, its picture, and Serato's objects where they lie in it, written into the served file as they are for the other formats |
| An audio key | over the packets as they lie in the source, never over decoded samples; defined with vectors before a library holds such a row, as an [MP3's](library.md#1-what-makes-two-files-one-track) is. Packets may lie in several places, and a key today is over one unbroken region, so both the [definition](audio-key.md) and the row's columns may need to change |
| The decoder's own version | it is the system's and may change with it, so one source may give other samples after an update. The [mark](audio-form.md) has a converter's version already, a constant of the build; whether it covers the system's decoder, or such a change is stated as not seen, is open. A new field would be a new mark, which decks in use refuse. Tests compare within a tolerance |

Read on 2026-12-28 on an M1 with the Mac's own tools, one generated stereo file of 420 s at
44,100 Hz and 256 kbit/s: the file states 18,522,137 frames, 2,112 of delay and 935 of padding;
that many frames were decoded; a click written at frame 200,000 was decoded at frame 200,000;
all of it took 0.4 s. The delay was in the encoder's `iTunSMPB` text. The tools' versions and the
source's own count were not kept, so the end is not shown and the reading is to be repeated. Not
looked at: the decoder fed one packet at a time, a file by another encoder, one that states no
delay, and where Serato's points lie against the decoded frames. An error there moves every cue,
so real files are compared before this is offered.

| Still refused by a deck | |
|---|---|
| An AAC file on a drive, put there by hand or on a drive prepared without conversion | the deck decodes none |
| A protected file, HE-AAC and ALAC, a mono one | on a drive and from a desktop alike. The deck names the kind where the first page of the file says it, and reads no more to find out. Whether the desktop converts a rate no deck takes is open in the [audio form](audio-form.md) |

A drive prepared by the desktop may hold the converted file in place of the source: 264,600
bytes a second, so 79 MB for five minutes against about 10 MB at 256 kbit/s. For 3,478 tracks of
five minutes, a length assumed, that is 276 GB. Preparing a drive therefore converts AAC for the
tracks put on it and never for a whole collection unasked. A decoder on the deck would avoid the
size; none has been looked at.
