# A file in the converted form, written

Status: Built.
Source: `src/audio/form_file.zig`, `src/audio/converting.zig`, `src/audio/form_tags.zig`.

What becomes of a source file, and the writing of a file in the
[converted form](../../../docs/specs/audio/converted-form.md) from it: its audio converted, its tags and
pictures carried, its waveform made. It is the one writer, for a desktop's serving, and for a drive's preparing once that is built. The
places and the heads are [audio-form.md](audio-form.md)'s.

## Implements

| Definition | Here |
|---|---|
| spec:audio/converted-form#what-is-converted | `planOf`, by `refusalOf`: the rule by which a deck's loader and a list go too |
| spec:audio/converted-form#in-form-already "A file that is in the form already is handed on as it is" | `planOf` gives `in_form` |
| spec:audio/converted-form#size-known "The file's size is known before a sample is made" | `Plan.size` |
| spec:audio/converted-form#made-at-open "It is made from front to back" | `Writing.step` |
| spec:audio/converted-form#source-changed "what was made is dropped" | `failed`, and its caller's own look at the source's size and time |
| spec:audio/converted-form#tags-carried, spec:audio/converted-form#text-cut-here "for its first 4,096 bytes of UTF-8" | `form_tags.write` |
| spec:audio/converted-form#pictures-after "in the source's order", spec:audio/converted-form#pictures-left | `form_tags.Pictures` |
| spec:audio/converted-form#waveform-always | `Converting`, which makes it of the words it writes |

## Interfaces

Each takes the caller's `source`, `readAt(offset, buffer) error{ReadFailed}!usize`. Nothing here opens a file, reads a
clock or takes memory.

| The whole file | Does |
|---|---|
| `planOf(source, file_bytes, version, room)` | reads the header, the tags and the pictures, and says what becomes of the file: `convert` with a `Plan`; `in_form` with its mark, which may be an older converter's; or `as_it_is` with the refusal |
| `refusalOf(header, file_bytes)` | why a file whose header is read is neither converted nor played, or null |
| `markOf(source, file_bytes)` | the mark of a file in the form and whole. Null for any other, also one whose mark is refused: it is the plain WAV that it also is |
| `Plan.size`, `rows` | the written file's size; how many rows its caller is to have room for |
| `Writing(Mp3).begin(plan, rows)` | a writing from the file's start, in memory that may hold anything |
| `step(source)` | the file's next bytes and their place, strictly in order; `done`; or `failed` |
| `overview()` | the whole track's waveform, after `done` |

| `failed` | When |
|---|---|
| `ended_early` | the source ends before what its header, tags or pictures name |
| `read_failed` | its bytes could not be read |
| `undecodable` | a block does not decode, or those of one chunk lie further apart than the 4 MiB held |
| `changed` | its header is another than was planned, or its tags or pictures are of another size |

| The parts | Do |
|---|---|
| `converting.framesOf(header)` | the converted length, `units.framesAt` to 44,100 Hz, or null |
| `Converting(Mp3)`: `begin`, `step(window, out, rows)`, `keepFrom`, `held`, `overview` | the audio, 4,096 frames a step, with the rows that they finished. `wait` and `lost` are [the decoding](decoders.md#interfaces)'s |
| `form_tags.write(source, file_bytes, texts_room, out)` | the tag before the audio, or nothing |
| `form_tags.Pictures.next`, `chunkBytes`, `Picture.head` | the source's pictures in its order. They are walked twice: for the chunk's size, and then to be written. A walk that failed on a read is begun again and never gone on with, as what it had passed is not given again |

The room is the caller's: for `planOf` a `Room`; for `Converting.step` `chunk_bytes` and `chunk_rows`; for `form_tags.write` `texts_bytes` for the
texts and `bytes_most` for what is written. Less is a caller's fault, and asserted.

## Behaviour

### What is not converted

What `audio.parse` refuses; a rate that is not in `constants.audio.file_rates_hz`; a WAV or an AIFF that states
more audio than its file has, and an MP3 that states more than its bytes give at 8 kbit/s; no frame at the form's
rate; and one too long. A FLAC's stated length is held to nothing, since its blocks have no least size.

### The tag before the audio

An ID3v2.4 tag of plain frames with no padding, in this order:

| | |
|---|---|
| `GEOB` | Serato's markers and its beat grid, as far as [the readers](tags.md) read one |
| `TBPM` | the tempo, in a decimal that reads back as the same number |
| `TIT2`, `TPE1`, `TALB`, `TCON`, `TPUB`, `TPE4`, `COMM`, `TDRC`, `TKEY`, and `TXXX` described `PRODUCER` | the texts, as UTF-8 |

- A text is cut between two characters. Each has room of its own, so none is cut for another's.
- A FLAC's text is carried up to a zero byte, which ends an ID3 text. A text that `tags.texts` calls `bad` is not
  carried.
- Tags that do not hold together are carried as far as they do. The file is still converted.
- Serato's overview, its offsets and any other object are not carried: they say things of the source's bytes, which are false of these.

### A picture

An `APIC` frame of the source's type and kind, with no description and the picture's bytes as they lie. 2.2's three
letters become the type that they stand for. Passed over, beside what [the definition](../../../docs/specs/audio/converted-form.md#rules) leaves out: a picture
with no bytes, one that would take the tag past the 28 bits that its length has, and all of a tag from a frame that does not hold together.

The picture that a reader finds may then be another than over the source. Over a WAV or an AIFF with pictures in
several chunks it takes the first chunk that has a JPEG; over the converted file, whose pictures are one tag, a front
cover first. And a picture cut off by the source's end is not carried, so another is found. The same follows, and is not tested, of one left out
for the 28 bits, and of a front cover behind the 256th frame of the one tag.

### The waveform

It is a `part`: made of the words written, as a deck's own is of its page.

### A writing

- The same source, plan and converter give the same bytes.
- A piece stays as it is until the next step. The rows wait in the caller's memory until the audio is written, and are
  one piece.
- A writing holds nothing of anyone's, and may be left at any step.

`constants.audio_form.converter_version` is raised with any change after which the same source gives other bytes: a
decoder, the conversion, what is carried, how the waveform is made. How much of the waveform is known is not such a
change, since the waveform's head says it.

## Limits and budgets

| Limit | Is |
|---|---|
| A `Writing` | about 5 MB, placed once and never on a stack. The rows are its caller's: 2,880,000 bytes for an hour |
| The tag before the audio | 50,520 bytes at the most, with every text and both objects at their longest. The form allows 65,536, so nothing is cut to fit |
| A step | one chunk decoded and converted, with the reads that it needs; or one piece of a picture. The first reads the header and the tags again, and with them the whole of an MP3 that does not say its length. `planOf` does the same |

How long a conversion takes is read at [the desktop](../../../zlktr-desktop/docs/contracts/converted-files.md).

## How it is checked

| Tests beside the code | Hold |
|---|---|
| `form_file.zig` | the pieces joined, read back as a deck reads them, at 44,100, 48,000 and 96,000 Hz, with and without tags and pictures; a file written is itself `in_form`, and is not once it is cut or grown; each refusal; each read failing in turn; each way a source changes |
| `converting.zig` | a source at 44,100 Hz comes out its own samples; chunks that meet at another rate; the waveform equal to the one a deck makes; a source that arrives in parts |
| `form_tags.zig` | from a WAV, an AIFF, an MP3 and a FLAC with the same tags, the same marks, grid, tempo, texts and picture read from the converted file; every bound; every picture passed over |

Desktop's tests write a FLAC, an AIFF and an MP3 by it, and XZ's area `files` compares every frame on the emulator with
what the deck makes of the source itself.

## Open

| Open | Settled by |
|---|---|
| Whether a file of a rate that a deck refuses is converted: by the desktop and in a drive's preparing together, or by neither | the owner |
