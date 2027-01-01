# An audio file's tags

[`src/tags.zig`](../../src/tags.zig). Moved from the deck (its `deck/library/tags.zig`), where
the deck program reads a track's beat grid and points from them; the deck's copy is deleted
when the deck takes this one.

## What it reads

| Container | Where the tags are | Read |
|---|---|---|
| WAV (RIFF) | one ID3v2 tag in a chunk named `id3 ` or `ID3 `, usually after the audio | the chunk found by the audio readers' walk over the chunks (`audio/chunks.zig`), at most `constants.audio.max_chunks` |
| AIFF (FORM) | one ID3v2 tag in a chunk named `id3 ` or `ID3 ` | the same, big endian |
| FLAC | comments, `KEY=value`, in its Vorbis comment block | the block found by the audio readers' walk over the metadata blocks (`audio/flac.zig`, `Blocks`), at most `constants.audio.max_blocks` |

An ID3v2 tag of version 2, 3 or 4 is a header and then frames, each an identifier, a length
and a body; at most `constants.tags.max_frames` are looked at. 2.2's frame headers are six
bytes, a three-letter identifier (given with a space after it) and a 24-bit length; the
picture find reads 2.2's `PIC` ([audio.md](audio.md)), and `readObject` finds nothing in a 2.2
tag. A tag of another version is no tag. Some taggers put an ID3v2 tag before a FLAC's `fLaC`:
it is passed over (`flac.startOf`), and the file's tags are its comments.

What a tag says before its fault is given, and a fault costs only itself:

| Fault | |
|---|---|
| A frame's header that is no header (its identifier not capitals and digits, its length more than the tag has left), or a file that ends inside the tag, in the body of a frame that is read too | ends the walk: `Frames.broken`, `Texts.broken`. `objectAt` and `tempoAt` give what was found before it, and `Malformed` when they had not found it, since the rest may have held it. No part of a body is given as the whole. Two cuts are not said: in the body of a last frame that no reader here opens (a picture), and in the tag's own ten bytes, which then are no tag. A WAV or an AIFF whose tag lies behind its audio plays, with the text found before the cut. An MP3 cut in its tag, in a frame's header too, has no audio and is refused for that |
| A frame whose body does not hold together | passed over, and the walk goes on |
| A 2.2 tag marked compressed (by a scheme never defined), a tag's length not seven bits a byte, an extended header that runs past the tag or in 2.4 says less than its own six bytes | nothing of the tag is read: `broken`, or `Malformed` |
| A FLAC's comment that runs past its block | as a frame's |
| A 2.4 frame's length written eight bits a byte, as 2.3's is | read: of the two lengths the one that leads to another frame, to padding or to the tag's end, the format's own where both do or neither. Padding is ten zeros, or zeros to the tag's end: a body of more zeros than that where the other length lands is taken for it, and the tag then ends there. Lengths under 128 are the same either way |

An unsynchronised tag is read: a zero was put after an `FF` wherever the two bytes could be
taken for the start of a frame of audio, and is left out. 2.2 and 2.3 do it to the tag whole,
frame headers among it, so `Frames` undoes it as it goes, and a body passed over is read:
each walk of such a tag reads it from end to end.
2.4 does it frame by frame, each saying so, or the tag for them all. `Frame.open` gives a
frame's own bytes as a source to read, undone, and past 2.4's data length. A picture in such
a tag or frame is not shown or carried: the pictures' readers give a picture as a span of
the file.

| Call | Gives |
|---|---|
| `readObject(source, which, out)` | one of Serato's objects (`Serato BeatGrid`, `Serato Markers2`; `Serato Markers_`, the markers as written before, from an ID3 tag only and read by no program here: a page-form file carries it from a source with no `Markers2`, [audio-form.md](audio-form.md)) as its bytes: from an ID3 `GEOB` frame of that description (the tag a WAV's or an AIFF's ID3 chunk, or the one at a file's first byte, which is an MP3's), or from a FLAC comment (`SERATO_BEATGRID`, `SERATO_MARKERS_V2`) whose value is base64 of a `GEOB`-like body. The same bytes from either container, for the two a FLAC keeps; the old markers from a FLAC are none |
| `Where`, `Place`, `objectAt(source, place, which, out)`, `tempoAt(source, place)` | the same two reads for a file read as it arrives: `Where.step(source, file_bytes)` finds where the tags are (a FLAC's comments, the ID3 tag at an MP3's first byte, a WAV's or an AIFF's ID3 chunk), waiting where it stands on `error.ReadFailed` and stepped again, so a chunk after the audio is found though the source has let the file's start go; `objectAt` and `tempoAt` then read from the place. `readObject` and `tempo` are these over a file held whole |
| `tempo(source)` | the tag's tempo as `units.MicroBpm`: ID3's `TBPM` or `TBP` (in a WAV's or an AIFF's chunk, or an MP3's tag), a FLAC's `BPM`, the first that is a number, as `texts` takes it; decimal text read with integers only (`microBpm`: digits, an optional point, at most six decimals). Whether it is in range (`units.inRange`) is the caller's to judge, so a tempo out of range is told from none |
| `id3Chunk`, `Frames`, `Frame.open`, `base64` | the pieces the two are made of; `Frames` is also the picture find's walk |
| `syncsafe`, `pastTag` | a length written seven bits a byte: a tag's, a 2.4 frame's; and where a file goes on after an ID3v2 tag, which the MP3 and FLAC header readers pass over |
| `build` | writers of the same containers, in a test build only (they take the testing allocator); `Bytes`, a file held in memory, for anyone |

## A track's text

Built. What an import makes a track's row from:
nothing read a title before it.

```zig
pub fn texts(source: anytype, file_bytes: u64, buffer: []u8) error{ReadFailed}!Texts
```

| Topic | |
|---|---|
| `Field` | `title`, `artist`, `album`, `genre`, `label`, `remixer`, `comment`, `year`, `key`, `producer`. Not stored and not sent: a name in this call only |
| `Texts` | a value: for each field, where its text lies in the caller's `buffer`; and three sets of fields: `found` (the file has text for it), `cut` (only part of it is in `buffer`), `bad` (a frame or a comment of it held bytes that are not the text their encoding says; a later one may still have filled the field). `broken`: the tags do not hold together, and what they hold after the fault is not here. `get(buffer, field)` gives the text or null; `year(buffer)` the year's first four digits as a number |
| `buffer` | the caller's. Each field's text is written after the one before, as UTF-8. A text that does not fit is cut at a code point's boundary and marked `cut`; a deck gives a small buffer and takes the cut, a desktop a large one. A text marked cut is never the source of a write to a file's own tags (a page-form file carries it as far as it was read, to show: [audio-form.md](audio-form.md)) |
| Where | a FLAC's comments; a WAV's or an AIFF's ID3 chunk; an ID3v2 tag at a file's first byte, which is an MP3's. `file_bytes` bounds that last tag |
| Work | one walk of the frames (`constants.tags.max_frames`) or the comments (`max_comments`); of a field's body at most `constants.tags.text_bytes` are read, a longer one cut; no buffer on the stack over 256 bytes |
| The first wins | of several frames or comments for one field, the first that holds text; an empty one is passed over, and so is one that is `bad` |
| Errors | `ReadFailed`, the reader's, and no other. A field's own text being wrong is `bad`, a tag that does not hold together `broken`: the rest of the row is still read |

| Field | ID3v2.3, 2.4 | 2.2 | A FLAC's comment, by any of these names |
|---|---|---|---|
| `title` | `TIT2` | `TT2` | `TITLE` |
| `artist` | `TPE1` | `TP1` | `ARTIST` |
| `album` | `TALB` | `TAL` | `ALBUM` |
| `genre` | `TCON` | `TCO` | `GENRE` |
| `label` | `TPUB` | `TPB` | `LABEL`, `ORGANIZATION`, `PUBLISHER` |
| `remixer` | `TPE4` | `TP4` | `REMIXER`, `MIXARTIST` |
| `comment` | `COMM` with an empty description | `COM`, the same | `COMMENT`, `DESCRIPTION` |
| `year` | `TYER`, `TDRC` | `TYE` | `DATE`, `YEAR` |
| `key` | `TKEY` | `TKE` | `KEY`, `INITIALKEY` |

Text extraction includes producer, tempo, rating and play counts.

| | ID3v2.3, 2.4 | 2.2 | A FLAC's comment | Gives |
|---|---|---|---|---|
| `producer`, a tenth field of text | `TXXX` whose description is `PRODUCER`; 2.4's `TIPL` and 2.3's `IPLS`, the name after the role `producer` | `TXX`, `IPL`, the same | `PRODUCER` | text, as every field. There is no frame of its own for it: these are where taggers put it. Of several producers the first |
| `tempo` | `TBPM` | `TBP` | `BPM` | `units.MicroBpm`, by `microBpm`: what `tempo(source)` gives |
| `rating` | `POPM`, its rating byte | `POP` | `RATING` | stars, 1 to 5; none for a byte or a number of 0, which is unrated. A byte: 1 to 57 is one star, 58 to 114 two, 115 to 174 three, 175 to 229 four, 230 to 255 five, so that both scales players write are one to five: 51 a star (51, 102, 153, 204, 255) and 1, 64, 128, 196, 255. A comment's number: 1 to 5 is stars; 6 to 100 a hundredth part, a star to each twenty, to the nearest and never less than one. A comment's number as built; the byte's ranges are the owner's ([library-plan.md](../library-plan.md#answered), C14) |
| `plays` | `PCNT`; `POPM`'s counter, where it has one | `CNT`, `POP` | `PLAYCOUNT`, `PLAY_COUNT` | a count, `u32`; one too large for it is given as the largest. What a tag says and no more: an import seeds a track's count from it ([library-plan.md](../library-plan.md#answered), C15) |

| `serato_plays` | `TXXX` whose description is `SERATO_PLAYCOUNT`, its value decimal text | `TXX`, the same | `SERATO_PLAYCOUNT` | the count Serato itself keeps of the track and writes into the file, apart from `plays`, so that whoever imports says whose count it takes (a conversion "should use seratos values"). Where Serato writes it is a finding of 2026-12-04, below |

The four numbers are fields of `Texts` beside the sets, each null when the tags have none or
it does not read as a number; they take no room in the buffer. A description, a role and a
number's text are compared and read in at most 32 bytes; of a list of people at most
`constants.tags.max_people` pairs are looked at.

The order in the file decides, never the order of the names: of `PUBLISHER`, then `LABEL`, the
publisher is the label; of `TYER` and `TDRC`, whichever is first. A comment's name is compared
without regard to case.

| An ID3v2 text | |
|---|---|
| Its first byte is its encoding | 0, ISO-8859-1, each byte the code point of its number; 1, UTF-16 with a byte-order mark, which is required; 2, UTF-16 big endian with none; 3, UTF-8. Another number is `bad` |
| It ends | at its first zero code unit, or the frame's end: of 2.4's several values the first is given |
| `bad` | UTF-8 that is not valid; a surrogate alone; encoding 1 with no mark |
| `COMM` | the encoding, three bytes of a language, a description ended by a zero, then the text. Only one whose description is empty is a comment: a player's own (`iTunNORM` and the like) is passed over |
| A frame compressed, encrypted or grouped (its header's second flag byte) | passed over: `Frame.open` gives none. One unsynchronised or with a data length is read. `Frame.plain(version)` says whether a body lies as its own bytes: the picture find asks it, and passes over an `APIC` or `PIC` of which it is not so ([audio.md](audio.md)) |

A FLAC's comment is UTF-8 already: read into `buffer` as it lies, whole, a zero in it text
like any other, and `bad` when it is not valid.

A text is `cut` when the buffer has no room for all of it, a field with no room at all being
found, cut and empty; and when it is longer than `constants.tags.text_bytes`.

Vectors: `src/testdata/tag_text.txt`, 131, made by `tools/tag_text_vectors.py` apart from the
Zig code, every byte made up: each a file, the buffer's size and what `texts` gives.

## What a library Serato made shows

A reading, 2026-12-04, by zlktr-core's library session, on the host (macOS, Apple M1), of a
library Serato made on a test volume: Serato's `_Serato_/database V2` (30,748,814
bytes, its version text `2.0/Serato Scratch LIVE Database`) and the audio files it names.
Read-only; what was printed was counts, field names and lengths, never a track's name, path
or text. Four Python scripts written for it (Python 3.13.12, run by `uv run --no-project`,
reading the bytes with `struct` and no library of Serato's), and then `tags.texts` itself at
483fa09, through a throwaway Zig 0.17.1 program linking the C library for its file calls.
None of the scripts is kept in this repository, and the library is private: this is a
reading that cannot be repeated from here. What holds `tags.texts` is the generated vectors
above, not these counts.

| The library | |
|---|---|
| Tracks | 43,669: 23,280 MP3, 11,092 WAV (`wave` to Serato), 5,608 FLAC, 3,478 QuickTime, 211 AIFF |
| Serato's database's count | a field `utpc`, four bytes big endian, on 4,877 tracks, from 1 to 106, 53,026 in all; absent on a track never played. A flag `bply` is set on 64 tracks, each of which has a `utpc` |
| Its history | 7 sessions, 33 entries. Their paths, written differently from the database's, were not matched to tracks, and nothing here rests on them |

| Serato's count in the files | |
|---|---|
| Where | the file itself: an ID3 `TXXX` frame described `SERATO_PLAYCOUNT`, decimal text, in an MP3, an AIFF and a WAV; a comment of that name in a FLAC. Written as 0 for a track never played |
| Against the database, by the scripts | MP3s with a count: 2,413 of 2,441 equal, 25 differ, 3 have none; without: 150 of 150 equal (as 0). FLAC with a count: 148 of 150 equal, 2 differ; without: 150 of 150. AIFF without a count: 149 of 150 equal, 1 has none. In all 27 that differ, the file says more |
| `PCNT` | in none of 1,357 MP3s whose tags were walked |
| `POPM` | in 1,628 of 1,800 MP3s read, every one under one address, Traktor's; its counter four bytes, every one 0; its rating byte 0 in 1,563, 204 in 32, 153 in 28, 102 in 4, 255 in 1: Traktor's scale of 51 a star. Serato has no rating |
| So | `plays` reads 0 from such a file, and its count is `serato_plays`. The rating's ranges were first built to the other scale alone and read Traktor's one star as two; the owner set the ranges above on 2026-12-04, and four vectors' ratings changed with them (the bytes 32, 96, 160 and 224) |

| `tags.texts` over 3,320 of its files | |
|---|---|
| Which | up to 600 a type with a count and 600 without: 1,200 MP3, 1,200 FLAC, 709 WAV, 211 AIFF, into a buffer of 16 KiB |
| What it gave | no error; no field `bad`; every text valid UTF-8; none cut |
| `serato_plays` | equal to the database's count in 3,214, more in 15 (9 FLAC, 6 MP3), absent in 91 (90 WAV, 1 AIFF) |
| `plays` | 0 in 1,099 MP3s, from Traktor's `POPM`; absent in every FLAC, WAV and AIFF |
| A genre | in 1,190 of 1,200 MP3s; the other 10 hold an empty `TCON`, as a second walk of their frames in Python agreed |
| Not looked at | QuickTime files, which nothing here reads |

## Rules

| Rule | Because |
|---|---|
| Bytes only through the caller's `readAt(offset, buffer) error{ReadFailed}!usize`; nothing is kept between calls | a reader runs on the deck's disk thread over a stick, and on the desktop over a file; neither shares a file handle with it |
| A header at a time: a frame's body is read only when it is the one wanted | a tag can hold megabytes of artwork |
| Every walk is bounded (`constants.tags`, `constants.audio`) and every buffer is the caller's | the deck's disk thread has a small stack and no allocator |
| No float in what it gives: a tempo is millionths of a beat a minute | it goes straight into a grid a deck thread reads, and "127.98" is exact that way and is not as a binary float |

## Gaps

| Gap |
|---|
| The tests build their files in memory with `build`, and the vectors' files are made up: no file from a real program is among them, and none may be, a real file being someone's. `texts` has been run over real files once, by hand ([above](#what-a-library-serato-made-shows)); `readObject` and `tempo` have not |
| An MP3's tags at its end (ID3v1 and APE) are not read by `readObject` or `tempo`, which read the ID3v2 tag at its first byte (`Where`), as the picture find does through `Frames`; an ID3v2 tag after other bytes at a file's start is not found |
| A track's text: ID3v1 and APE tags at a file's end are not read, so an MP3 with no ID3v2 tag has no text; a genre written as a number of ID3v1's list (`(17)`, `17`) is given as written; ISO-8859-1's bytes 0x80 to 0x9F are given as the control characters the standard says, though many taggers mean Windows-1252 by them; a track's number, a disc's and an album's artist are not fields; a text whose zero lies exactly at `text_bytes` is said to be cut; in a list of people in UTF-16 each string must have its own byte-order mark, and one without is not read; of several producers only the first is given; a rating written as a fraction (`0.8`) is none |
