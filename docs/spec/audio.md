# A file's start: where its audio lies and what it is

Status: Built.
Source: `src/audio/header.zig`, `src/audio/chunks.zig`, `src/audio/wav.zig`, `src/audio/aiff.zig`, `src/audio/flac.zig`, `src/audio/mp3.zig`, `src/audio/pcm.zig`, `src/audio/tail.zig`, `src/audio/picture.zig`, `src/audio.zig`.

What is read of an audio file before any of it is decoded: its format, where its frames begin, how many
there are and at what rate, and the picture in it. The player's loader reads it as a file arrives, and a
desktop's scan over a whole one. [`src/audio.zig`](../../src/audio.zig) names every file of the module.
After it come the [decoders](decoders.md) and the [conversion](convert.md).

## Implements

| Definition | Here |
|---|---|
| spec:audio/files-that-play#looked-at "Of a WAV or an AIFF the first 64 chunks are looked at" | `constants.audio.max_chunks` and `max_blocks`, for every walk |
| spec:audio/files-that-play#tags-before "At an MP3's start up to four ID3v2 tags are passed over" | `mp3_front_tags` and `mp3_looked_over` |
| spec:audio/files-that-play#mp3-length "An MP3's length is what its encoder wrote of it" | the `Xing` or `Info` tag, or `Counting` |
| spec:audio/files-that-play#mp3-damaged "to the next block of sound that has another after it" | `mp3.Walk`, which counts and decodes by one rule |
| spec:audio/files-that-play#wav-length-unsaid "has all the rest of the file for its audio" | `wav.parse` |
| spec:audio/files-that-play#aiff-length "the fewer of the frames it states and the frames it has" | `aiff.parse` |
| spec:audio/files-that-play#refused-by-name "A file is refused with one word" | `refusal`, one word an error |
| spec:audio/fingerprint#tags-change-nothing "Writing, changing or removing a tag leaves it as it was" | `Header.region` and `tail.endOf` |

Whether a rate plays, and a file that holds less than it states, are `form_file.refusalOf`'s: it is asked
before a file is played or converted, and a library lists such a file all the same.

## Interfaces

A **source** is anything with `readAt(offset, buffer) error{ReadFailed}!usize`, chosen when it is
compiled. It gives fewer bytes than asked only at the file's end. `ReadFailed` says that the bytes are not
to be had now: a drive that failed, or bytes that have not arrived.

| Call | Gives |
|---|---|
| `parse(source, file_bytes)` | a `Header`: a WAV's or an AIFF's samples as they lie, a FLAC's facts, or an MP3's |
| `start(source, file_bytes)` | the same; or, for an MP3 that does not say its length, a `Counting`, whose `run` counts to the file's end and goes on after a `ReadFailed` from where it stood. For a caller that holds a part of a file at once |
| `refusal(error)` | the word for an error |
| `Header.frames`, `rate`, `bits`, `audioOffset` | the length, the rate, the depth (none of an MP3) and where the frames begin |
| `Header.region(source, file_bytes)` | the bytes an [audio key](audio-key.md) is made of: a WAV's or an AIFF's audio that is present; a FLAC's and an MP3's from its first frame to the tags at the file's end |
| `pcm.Info.bytesOf(first, count)` | where a run of a WAV's or an AIFF's frames lies |
| `chunks.Chunks`, `flac.Blocks` | the walk over a WAV's or an AIFF's chunks, and over a FLAC's metadata blocks. The [tags](tags.md) are found by them too |
| `mp3.Walk.next(source)` | the next block of sound, where it is and its length. `parted` after a stretch passed over |
| `picture.Find.step(source, file_bytes, out)` | the picture copied into `out`, `none`, or `wait` until more of the file is there |

## Behaviour

### What each format is read for

| Format | Read |
|---|---|
| WAV | `fmt `, at least 16 bytes, of which the first 40 are read: the encoding 1, or the extensible form, `0xFFFE`, with 1 in the first two bytes of its sub-format, 24 bytes in. `data` after it: its body, its stated length. Little endian |
| AIFF, AIFF-C | `COMM`: channels, frames, depth, and the rate, an 80-bit number read with whole numbers alone. The compression `NONE`, `twos` or `sowt`, which is little endian. `SSND`, its offset passed over |
| FLAC | `STREAMINFO`, 34 bytes: the fewest and most samples a block, the rate (20 bits), channels, depth and length (36 bits). The audio follows the last metadata block. One of kind 127 is refused |
| MP3 | the first header of Layer III, the encoder's tag after its side information, and the encoder's delay and padding, 12 bits each, where LAME or FFmpeg wrote them (`LAME`, `Lavf`, `Lavc`) |

- An MP3's first block of sound is the first header that has another of its rate after it. Right at a tag's
  end, or at the file's first byte, one that holds an encoder's tag needs none after it.
- A count of frames includes the delay and the padding, which are taken off. `skip` says how many decoded
  samples to pass over first: the delay, and the decoder's own 529.
- Chunks are walked in the container's byte order, and never in the samples': an AIFF-C of `sowt` has
  big-endian lengths.

### An MP3 that does not say its length

- Its blocks of sound are counted by their headers, and none is decoded. Each is of the first one's rate
  and lies whole in the file.
- Anything else is passed over to the next that has another after it. That one is decoded as the first of
  a file is, since its data may begin in blocks that were passed over.
- A damaged header that says a length not its own may take the blocks within that length with it.

### The picture

| In | Lies in |
|---|---|
| a FLAC | a `PICTURE` metadata block |
| an MP3 | an `APIC` frame, or `PIC` in version 2.2, of the ID3v2 tag at its start |
| a WAV, an AIFF | the same, in a chunk `id3 ` or `ID3 `, often after the audio |

- A front cover is taken over any other, and otherwise the first.
- Only a JPEG is taken, by its stated type (`image/jpeg`, `image/jpg`, or 2.2's `JPG`), as its bytes lie, and only where it fits `out` whole. Whether
  it is in the form a jog takes is the caller's to look at.
- One whose bytes do not lie in the tag as they are (compressed, encrypted, unsynchronised) is passed
  over.
- A picture found before its last bytes have arrived waits, and the find keeps where it stood.

## Limits and budgets

- No memory is taken and every buffer is the caller's. No call reads more than 256 bytes at once but the
  picture's copy. `parse` of an MP3 takes some 1.5 KB of stack in a 64-bit build.
- No walk goes by a count read from the file alone. One has no other bound: an MP3 that does not say its
  length is counted to its end, one read of 5 bytes a block of sound, some 2,300 a minute.
- A caller whose file is still arriving calls `parse` again with more, and pays its reads again.

| Call | Reads |
|---|---|
| `start`, a WAV, an AIFF or a FLAC | some 130 at the most, for 64 chunks or blocks |
| `start`, an MP3 | 5 to 8 with one tag or none, 5 where it says its length and has no tag; and 2 for each further tag |
| The same, its first block of sound looked for behind a tag | one more for each 253 bytes looked over one for each header among them, three more for a header right at the tag's end, and one to see that what is behind the tag is no second one: some 22,000 at the worst |
| `region`, a FLAC or an MP3 | 3 at the most |

## How it is checked

Vectors in `src/audio/testdata/`: `headers.txt`, `pictures.txt` and `regions.txt`, made by
`tools/audio_vectors.py`, a second reading of each layout written apart from the code. Their bytes are
made up. Each file's head states its form.

The tests beside the code: the AIFF's rate there and back; the walks stopping at their bounds; each fault's
own word; the picture waited for; a length past 32 bits. Files from real encoders are read by XZ's
`tests/encoded/`.

## Open

| Open | Settled by |
|---|---|
| The stack that `Find.step` takes, and both in the player's 32-bit build | a reading of that build |
