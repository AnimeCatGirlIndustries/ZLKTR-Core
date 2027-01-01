# audio: where a file's audio lies, what it is, and its embedded picture

[`src/audio.zig`](../../src/audio.zig), [`src/audio/`](../../src/audio/). The reading side of `zlktr-xz`'s `src/deck/codec/`, moved: a file's header read
through a source of bytes at an offset, giving where its audio lies and what it is, and the
JPEG embedded in it, found as the file is read. The deck's loader reads both as a file
arrives through its load window. The desktop reads the same to scan a library. With the
audio key ([audio-key.md](audio-key.md)) and the tag readers ([tags.md](tags.md)), this is
all a scan reads of a file before any decoding. The decoders, the waveforms and the conversion follow, each with
its own plan, in the order of `zlktr-xz`'s `docs/components/deck/spec/files.md`,
"Portability".

| File | Holds |
|---|---|
| `src/audio.zig` | the map: one line a file |
| `audio/header.zig` | `Header`, `Error`, `parse`, `refusal`: the one choice among the containers, by a file's first four bytes |
| `audio/pcm.zig` | `Depth`, `Info`: the samples of a WAV or an AIFF as they lie, where a run of frames is found by arithmetic |
| `audio/chunks.zig` | `Chunks`: the walk over a RIFF or FORM file's chunks, which the WAV and AIFF readers, the picture find and `tags.id3Chunk` share |
| `audio/wav.zig` | `parse`: a RIFF/WAVE file's `pcm.Info` |
| `audio/aiff.zig` | `parse`: a FORM/AIFF or AIFF-C file's `pcm.Info` |
| `audio/flac.zig` | `Info`, `parse`, `Blocks`: a FLAC's header, and the walk over its metadata blocks that the picture find and `tags`' comment search share |
| `audio/mp3.zig` | `Info`, `parse`: an MP3's header, its delay and its length, from the encoder's tag or `Counting` its frames |
| `audio/picture.zig` | `Find`, `Result`: the JPEG embedded in any of them |

| Caller | For |
|---|---|
| `zlktr-xz`, `src/deck/disk/Loader.zig` | `start` over what has arrived of a file, run again as more arrives, then for an MP3 that does not say its length `Counting.run`, which goes on from where it stood (not built: it calls `parse`, so such a file longer than its window is refused `incomplete`); `refusal` for a LOAD refused; `Find` stepped as more arrives, its JPEG passed to the jog as it is; `Header.audioOffset` where the frames begin |
| `zlktr-xz`, its decoders (until their own plan) | `flac.Info` for the FLAC frame decoder; `mp3.Info.skip` for the MP3 decoder; `pcm.Info` for its unpacking |
| the desktop's scan | `parse`; `Header.region` for the audio key; `Find` for the embedded art a track's artwork asset is made from ([drive.md](drive.md#a-tracks-artwork-for-a-decks-jog)) |

## Interfaces

A **source** is anything with `readAt(offset: u64, buffer: []u8) error{ReadFailed}!usize`,
chosen at compile time ([design.md](../design.md#side-effects)). It gives fewer bytes than
asked only at the file's end. `ReadFailed` means the bytes are not to be had now: a
drive's failure, or on the deck bytes that have not arrived yet. Nothing here keeps a
source or a byte of it between calls.

| Type | Is | Kind |
|---|---|---|
| `pcm.Depth` | `s16`, `s24`; `frameBytes` (4, 6) | value |
| `pcm.Info` | `audio_offset: u64`, where the first frame is; `audio_bytes: u64`, the bytes the file's chunk says its audio is, or the rest of the file where a WAV's does not say; `frames: u64`; `rate: u32`; `depth`; `order: std.builtin.Endian`, little in a WAV, big in an AIFF unless `sowt`; `bytesOf(first, count)`, where a run of frames lies | value |
| `flac.Info` | `audio_offset: u64`, the first frame's first byte; `frames: u64`; `rate: u32`; `depth`; `min_block`, `max_block: u16`, a frame's fewest and most samples; `bits()` | value |
| `mp3.Info` | `audio_offset: u64`, the first frame of audio (after the encoder's tag frame); `frames: u64`, the samples a channel that were encoded, no more; `rate: u32`; `skip: u32`, decoded samples to pass over at the start; `channels`, the first frame's | value |
| `Header` | `union(enum) { pcm, flac, mp3 }`; `frames()`, `rate()`, `bits() ?u8` (none for an MP3, whose samples its decoder makes), `audioOffset()`, `region(file_bytes) ?units.Span` | value |
| `Error` | the readers' errors, below | |
| `chunks.Chunks` | `init(source) Error!?Chunks`, a walk from the first chunk in the container's own byte order (RIFF little, FORM big), null for neither; `next(source) Error!?Chunk`, a `Chunk` being `id: [4]u8` and `body: units.Span`, null after `constants.audio.max_chunks` or at the file's end | value |
| `flac.Blocks` | `init(source) Error!?Blocks`, null for no `fLaC`; `next(source) Error!?Block`, a `Block` being `kind: u7`, `last: bool`, `body: units.Span`, null after the last block or `constants.audio.max_blocks` | value |
| `picture.Find` | where the find stands in a file and any picture found and not yet copied. `of(header)`; `step(source, file_bytes, out: []u8) Result` | value: no pointer; the caller keeps it between steps |
| `picture.Result` | `jpeg: usize`, that many bytes copied to the front of `out`; `none`; `wait`, step again when more of the file is held | value |

| Function | Does | Effects |
|---|---|---|
| `start(source, file_bytes) Error!Start` | as `parse`, and for an MP3 whose tag does not say its length, `count`: a `mp3.Counting`, whose `run(source)` counts to the file's end and gives its `Info`. For a caller that holds part of a file at once: `run` goes on after a `ReadFailed` from where it stood, and reads nothing before `walk.at` | none, but to the `Counting` |
| `parse(source, file_bytes) Error!Header` | reads the first four bytes and hands the file to the reader they name | none; a `ReadFailed` changes nothing, so the caller calls it again when it holds more |
| `refusal(e: Error) Refusal` | each error to the one set ([refusal.zig](../../src/refusal.zig)) | none |
| `Header.region(file_bytes)` | the audio key's region: a WAV's or an AIFF's audio bytes that are present, `min(audio_bytes, file_bytes - audio_offset)`; a FLAC's from its first frame to `file_bytes`; null for an MP3 (Open) | none |
| `Find.step` | looks on from where it stands: copies the JPEG it takes into `out`, or says there is none, or waits | changes only `Find` and `out` |
| `mp3.Walk.next(source) ?Place` | the next frame, where it is and its length, by the rules [below](#an-mp3-that-does-not-say-its-length); null at the file's end. `Info.walk(at)` begins one at a frame. The one finder of an MP3's frames: the count's and the decoding's | moves the `Walk` |
| `mp3.frameHeader(b)` | a Layer III frame header's samples, rate, length in bytes and side information, from its four bytes; null for none. | none |

| Error | Refusal | When |
|---|---|---|
| `UnknownFormat` | `unknown_format` | none of the first four bytes' choices |
| `NotWav`, `NotAiff`, `NotFlac` | `not_wav`, `not_aiff`, `not_flac` | the container's magic, or its format chunk or block, does not hold together |
| `NotMp3` | `not_mp3`, a new refusal (44) | no Layer III frame after an ID3v2 tag or none, or one alone and no tag in it. The deck said `unknown_format` for want of a word |
| `Incomplete` | `incomplete` | a WAV or an AIFF with no format or no audio chunk among the chunks looked at; a FLAC that does not say its length. A WAV or an AIFF that holds less audio than it states is read all the same, so that a library can list it; `form_file.refusalOf` says `incomplete` for it, and a program asks that before it plays or converts a file. The desktop does; the deck's loader does not yet |
| `UnsupportedEncoding` | `unsupported_encoding` | not integer PCM: compressed, floating point |
| `UnsupportedChannels` | `unsupported_channels` | not stereo |
| `UnsupportedDepth` | `unsupported_depth` | not 16 or 24 bits a sample |
| `UnsupportedRate` | `unsupported_rate` | an AIFF's rate that is no whole number of frames a second. Which rates load is never judged here: the caller asks of the rate a header gives |
| `UnsupportedBlock` | `unsupported_block` | a FLAC whose frames hold more than `constants.audio.flac_max_block` samples, or fewer than 16 |
| `Empty` | `empty` | no audio |
| `ReadFailed` | `read_failed` | the source's |

`TooLong` is not among them: `frames` is `u64`, the width of `units.Frames`, and whether a
length is too long is the caller's (the deck's, by its arena's share).

## What each reader reads

| Container | Taken | Refused |
|---|---|---|
| Choice | `RIFF` a WAV; `FORM` an AIFF; `fLaC` a FLAC, behind an ID3v2 tag too; any other `ID3`, or a frame's sync (`0xFF`, then three high bits set), an MP3 | anything else, `UnknownFormat` |
| WAV | `RIFF`, `WAVE`, then chunks by their lengths, each padded to even. `fmt `, at least 16 bytes, at most 40 read: encoding 1 (PCM), or `0xFFFE` (extensible) with PCM in the first two bytes of its sub-format, 24 bytes in. `data`, after `fmt `: `audio_offset` its body, `audio_bytes` its stated length, or for a length of 0xFFFFFFFF, which a program that writes to a pipe leaves, the rest of the file; `frames` that over the frame's bytes. Little endian | a `data` before `fmt ` is `Incomplete`; any other encoding, `UnsupportedEncoding` |
| AIFF | `FORM`, `AIFF` or `AIFC`, then chunks, big endian. `COMM`, 18 bytes (22 in AIFF-C): channels, frames, bits, the rate as an 80-bit IEEE extended number; AIFF-C's compression `NONE` or `twos` (big endian) or `sowt` (little). `SSND`: its offset field passed over; `audio_bytes` what follows it. `frames` the fewer of what `COMM` says and what `SSND` holds | any other compression, `UnsupportedEncoding`; a rate with a part below the point, negative or past 32 bits, `UnsupportedRate` |
| FLAC | `fLaC`, at the file's start or after an ID3v2 tag, then metadata blocks to the one marked last. `STREAMINFO` (kind 0), 34 bytes: the fewest and most samples a frame, the rate (20 bits), channels, bits a sample, total samples (36 bits). `audio_offset` follows the last block | a block of kind 127, or no `STREAMINFO`, `NotFlac`; total samples 0, `Incomplete` (`NotFlac` when the rate is 0 too) |
| MP3 | an ID3v2 tag at the file's start passed over by its syncsafe length, and ten bytes more for a footer; the first frame after it, in the `constants.audio.mp3_looked_over` places from there on, is the first header with a frame of its rate after it, as some taggers leave zeros or the end of a longer tag behind theirs. Right at the tag's end, as at the start of a file with none, a frame that holds an encoder's tag needs no other after it. The first frame's header: Layer III, MPEG-1, 2 or 2.5, not a reserved index. After its side information the encoder's `Xing` or `Info` tag, and past its optional fields the encoder's delay and padding, 12 bits each, where the encoder is LAME or FFmpeg (`LAME`, `Lavf`, `Lavc`). `frames` = the tag's frames times the samples a frame, less delay and padding. `skip` = the delay plus `constants.audio.mp3_decoder_delay`, the filter bank's 529 every decoder of the format has | no Layer III frame where one must start, `NotMp3`; [an MP3 that does not say its length](#an-mp3-that-does-not-say-its-length) is counted |

### An MP3 that does not say its length

One with no tag, with a Xing tag that has no frames flag, or with a Fraunhofer `VBRI` tag, whose
count is not taken, as what it includes differs between versions. Its frames are counted by their
headers, none of them decoded, by the walk its decoding takes: a track is as long as it plays.

| | |
|---|---|
| The first frame | of audio where it holds no tag, and another must then follow it, or the file is no MP3 |
| A frame | a header of the first one's rate, and so of its version, whatever its bit rate; the whole of it in the file. One whose damaged header says a length not its own may take the frames in that length with it |
| Anything else | passed over to the next frame that has another after it: a damaged stretch, or a tag at the end. The frame found is decoded as the first of a file is, `Place.parted`: its data may begin in the frames before, and those across the stretch are not its own |
| `frames`, `skip` | as from a tag's count. With no word of the padding, the track ends where the decoder does, its delay of 529 taken off |
| Cost | one read of 5 bytes a frame, some 2,300 a minute; 256 bytes a read while it looks for one. `parse` pays it each time |

### The picture

| Container | Where it is |
|---|---|
| FLAC | a `PICTURE` block (kind 6) among the metadata blocks |
| MP3 | the ID3v2 tag at the file's start: an `APIC` frame (2.3, 2.4) or `PIC` (2.2) |
| WAV | an `id3 ` or `ID3 ` chunk holding an ID3v2 tag, anywhere among the chunks, often after the audio |
| AIFF | an `ID3 ` chunk, the same |

A front cover (picture type 3) is taken over any other, and else the first. Only a JPEG is
taken: MIME type `image/jpeg` or `image/jpg`, or 2.2's format `JPG`. Its bytes are copied as
they lie, and only if they fit `out` whole. A frame whose body is not its picture's own
bytes (compressed, encrypted, grouped, unsynchronised, or led by a data length: not
`tags.Frame.plain`) is passed over, as an unsynchronised tag is. Nothing here reads the JPEG itself. Whether it is
in the form a jog takes is the caller's to check.

A find that meets bytes the source does not hold returns `wait` and keeps where it stood.
That includes the bytes of a picture already found, so stepping again copies them. The
caller decides when no more will come (the deck: when its read of the file has ended).

## What is changed from the deck's code

Moved as it is, except:

| Change | Because |
|---|---|
| One walk over a RIFF or FORM file's chunks (`Chunks`), used by both readers, the picture find and `tags.id3Chunk`; one walk over a FLAC's blocks (`flac.Blocks`), used by `flac.parse`, the picture find and `tags`' comment search; the ID3v2 frames through `tags.Frames` | one way to do each. The deck's picture find walked an ID3v2 tag's frames bounded only by the tag's length, a count read from the file; `Frames` stops at `constants.tags.max_frames` |
| `tags.Frames` takes version 2.2 too: six-byte frame headers, three-letter identifiers (given as `[4]u8` with a trailing space) | the picture find reads 2.2's `PIC`. `readObject` finds nothing in a 2.2 tag, as Serato writes none |
| The chunks are walked in the container's byte order, never the samples' | fixes the deck's defect: a picture in an AIFF-C `sowt` file was never found, its chunk lengths read little endian |
| A picture found whose bytes are not all held waits, kept by the find, instead of being dropped | fixes the deck's defect: a picture is lost when its tag arrives before its last bytes |
| An unsynchronised ID3v2 tag: its text, objects and tempo are read, no picture to the find | `tags` undoes it ([tags.md](tags.md)); a picture is given as a span of the file, where it does not lie as its own bytes |
| A FLAC behind an ID3v2 tag is a FLAC | some taggers leave one. It was taken for an MP3 and refused |
| `frames` is `u64`; no reader refuses `TooLong` | a count is `units.Frames`' width; a length's limit is one program's |
| `pcm.Info.data_offset` is `audio_offset`, as in every other `Info`, and `Header.audioOffset()` gives it | one name; the deck's loader switched over the three |
| `pcm.Info` gains `audio_bytes` | the audio key's region for a WAV and an AIFF is the audio chunk's present bytes ([audio-key.md](audio-key.md)), which `frames` loses: an odd byte past the last frame, and an AIFF's `COMM` count |
| `NotMp3` is refused `not_mp3`, a new refusal, 44 in the format group | a word for each fault; a published number is added, none renumbered |
| The bounds are `constants.audio`: `max_chunks` 64 and `max_blocks` 64, moved from `constants.tags`, which reads them there; `flac_max_block` 16,384; `mp3_decoder_delay` 529 | one place a number. The deck walked 32 chunks and `tags` 64: 64 is kept. A file with more before its audio is refused by both alike |

`flac_max_block` is a format fact by design.md's test: it decides which files a deck refuses,
and the desktop must agree to say so before a file is sent. 16,384 is four times the FLAC
subset's 4,608 at these rates. MPEG's 1,152 and 576 samples a frame are the format's own and
stay in `mp3.zig`. Buffer sizes local to a function stay there: at most 40 bytes of a WAV's
`fmt `, 34 of a `STREAMINFO`, 256 of the start of an `APIC` frame, 32 of a MIME type.

## Limits and budgets

None of it is a hot path. It runs on the deck's disk thread and on the desktop's scan, and
it is held to the same rules: no allocation, every buffer the caller's, every walk bounded
by a constant and never by a count read from the file. One is not: the frames of an MP3 that
does not say its length are counted to the file's end, as nothing else says it. A caller
that may not read a whole file at once asks `start`, and hands `Counting.run` as much of the
file at a time as it reads in a turn.

| Call | Reads at most | Each at most |
|---|---|---|
| `parse`, a WAV or an AIFF | 1 + 2 a chunk, `max_chunks` chunks: 129 | 40 bytes |
| `parse`, a FLAC | 1 + 2 a block, `max_blocks` blocks: 129 | 34 bytes |
| `parse`, an MP3 whose tag says its length | 5: the magic, a FLAC's magic, the ID3v2 header, the first frame's header, the encoder's tag; 1 more behind an ID3v2 tag, for a FLAC's magic there | 156 bytes (a Xing tag's fields and the LAME tag's start) |
| `start`, any other MP3 | the same and 1 for a `VBRI` tag, 2 with no tag. What is not a frame right behind an ID3v2 tag costs one read more each 253 bytes looked over, one for each header in them, and three more for one right at the tag's end: some 22,000 in all for 64 KiB of nothing but headers, which no file holds but one made for it. A caller whose bytes are still arriving pays them again each time it asks | 256 bytes |
| `parse`, the same | those, then one a frame of audio and one each 253 bytes of what is none, to the file's end | 256 bytes |
| `Find.step` | the walk's headers (`max_chunks` or `max_blocks`, then `max_frames` frames of one tag), 2 a picture frame or block, and the copy | 256 bytes; the copy `out.len` |
| The stack | some 1.5 KB in `parse` of an MP3, the compiled frames of its calls added up in an optimised 64-bit ARM build; `Find.step` and the deck's 32-bit build are not measured | |

## How it is checked

| Check | |
|---|---|
| Vectors | `src/audio/testdata/headers.txt` (68) and `src/audio/testdata/pictures.txt` (19), in the text form of [design.md](../design.md#vectors), each file's header stating its form. A header vector: `name file(hex) expected`, expected being a refusal's word or the `Header` written with no spaces (`pcm:offset=44,bytes=4000,frames=1000,rate=44100,depth=16,order=little`; `flac:` and `mp3:` the same way). A picture vector: `name room held file(hex) at_held whole`: the find, given `room` bytes, stepped over a source holding the file's first `held` bytes (a read past them fails), giving `at_held`; a fresh find over the whole file gives `whole`, and so does the first stepped on when `at_held` is `wait`; `jpeg=<offset>+<len>` (the bytes at that place in the file), `none` or `wait`. The tests in `header.zig` and `picture.zig` embed them |
| Made by | `tools/audio_vectors.py`, `uv run --no-project python tools/audio_vectors.py src/audio/testdata`: a second implementation of each layout written from this spec, apart from the Zig code. The bytes are made up: no file from a real program, no captured sample |
| The cases | every test of the deck's readers, as vectors: each container's plain form, chunks or blocks before the audio (an odd one padded), an odd byte past the last frame, WAV's extensible form, AIFF-C's three uncompressed compressions and a compressed one, a rate not whole, an `SSND` offset past its end, a FLAC past 32 bits of frames, with no length and with too large or small a block, an MP3 behind an ID3v2 tag with and without a footer and with every Xing field, its delay and padding, an `Info` tag, no tag, MPEG-2, Layer II, a tag length not syncsafe; every refusal; FLAC front cover over another, back cover alone, PNG passed over, too large for `room`; ID3v2.2, 2.3 and 2.4, a syncsafe frame size, a UTF-16 description, an unsynchronised tag passed over; a WAV's tag after its audio, waiting and then found. New with the changes: a picture in an AIFF-C `sowt` file; a front cover found while its bytes are not held, `wait` then the JPEG; a picture past `max_frames` frames, not found; a 2.4 frame flagged unsynchronised passed over, and a 2.3 front cover flagged compressed passed over for a plain picture after it |
| Tests beside the code | the 80-bit rate's round trip at rates from 1 to 2^32 - 1 and its refusals; the chunk and block walks stopping at their bounds; each fault its own refusal, `not_mp3` at 44; `Header`'s accessors; `region` of a WAV whole, with an odd byte and cut short, and of a FLAC; MPEG frame headers; a run of frames past 32 bits. `tags`' own tests run through the shared walks; one changed: a 2.2 tag is now a tag, so a version 1 and a version 5 tag stand for "another version", and a test of 2.2's frames and of a compressed 2.2 tag is added |
| Builds | `zig build` for every target, freestanding among them; `zig build test-deck-container`, whose 32-bit `core-test` runs in the ARMv7 container |
| In `zlktr-xz` | once adopted, its loader's machine tests (`-Dtest-area=drive`) and `tests/encoded/`, its decoders against files the reference encoders made, which stay there |

## The rules, and how they are met

| Rule ([design.md](../design.md)) | How |
|---|---|
| Standard library only; no OS call; no C | none; the source is the caller's |
| No `usize` in arithmetic with a frame count | offsets and counts are `u64`, frames `u64`, rates `u32`; a `usize` is only a buffer's length or index |
| No float | the AIFF rate's 80-bit number is read with integers: its exponent and mantissa, a part below the point refused |
| No allocation; no large value on the stack | every buffer is the caller's; the largest local is 256 bytes |
| A constant, stated bound | [above](#limits-and-budgets), with its one exception |
| I/O the caller's, through `readAt` | every read; after a `ReadFailed` a call is made again from its start, and `Counting` and `Find` go on from where they stood |
| A stored or sent enum keeps its numbers | `not_mp3` is added at 44; nothing is renumbered |

## What stays in `zlktr-xz`

The load window as a source (`Arrived` in `disk/Loader.zig`) and every call; which rates
load (`disk/convert.zig`); the unpacking of PCM frames, the FLAC frame decoder and the MP3
decoder with minimp3, until the decoders' plan. In the change that takes this piece,
`zlktr-xz` deletes `codec/wav.zig`, `codec/aiff.zig` and `codec/picture.zig`, and from
`codec/root.zig`, `pcm.zig`, `flac.zig` and `mp3.zig` what is here, with their tests.

## Open

| | |
|---|---|
| An MP3's audio region | not defined ([audio-key.md](audio-key.md), Gaps), so `region` gives none for an MP3. Proposed for that spec: from the first frame (the encoder's tag frame included) to the file's end, less an ID3v1 tag (`TAG`, the last 128 bytes), an APEv2 tag (`APETAGEX` footer) and an ID3v2 tag with a footer (`3DI`), found by at most three reads at the end. A key's definition is subject to format review |
| What is refused | mono, 8 and 32 bits, floating point, compressed AIFF-C: what no deck plays. Whether the desktop lists such files in a library is its own choice |
| The MP3's tags | `tags` reads no MP3 ([tags.md](tags.md), Gaps). With `Frames` taking the ID3v2 tag at an MP3's start for the picture, the gap narrows to `readObject` and `tempo` finding that tag |
| Real files | none here; `zlktr-xz`'s `tests/encoded/` checks against reference encoders' files, and stays there |
