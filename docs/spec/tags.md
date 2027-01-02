# An audio file's tags

Status: Built.
Source: `src/tags.zig`.

Where a file's tags are, and the text, the numbers and Serato's objects read from them. Which tag
each field is read from, and what each is taken for, is
[defined](../../../docs/specs/audio/text-and-marks.md). A player reads the marks as it loads a track;
a scan reads the text ([import.md](import.md)). A picture is [audio.md](audio.md#the-picture)'s.

## Implements

| Definition | Here |
|---|---|
| spec:audio/text-and-marks#first-wins "Of several values for one field the first in the file that holds text is taken, whatever its name" | `texts`, in one walk |
| spec:audio/text-and-marks#cut-whole "A text longer than its room is cut between two characters, and is known to be cut" | `Texts.cut` |
| spec:audio/text-and-marks#tempo-exact "It is taken exactly as written" | `microBpm`, integers only: "127.98" is not exact as a binary float |
| spec:audio/text-and-marks#stars-from-a-byte "115 to 174 three" | `texts`. So both scales that players write are one to five: 51 a star, and 1, 64, 128, 196, 255 |
| spec:audio/text-and-marks#stars-from-a-number "One of 6 to 100 is a star for each 20" | the same |
| spec:audio/text-and-marks#counts-apart "Serato's plays and the others are never added together" | `Texts.plays` and `Texts.serato_plays` |
| spec:audio/text-and-marks#costs-itself "A value that does not hold together is passed over, and the others are read" | `Texts.bad` |
| spec:audio/text-and-marks#before-the-fault "what stands before the fault is taken, and that it was so is known" | `Texts.broken`, `Frames.broken` |
| spec:audio/text-and-marks#looked-at "Of a tag up to 256 frames are looked at, and of a FLAC up to 512 comments" | `constants.tags.max_frames`, `max_comments` |

## Interfaces

Every call takes the caller's `source`, `readAt(offset, buffer) error{ReadFailed}!usize`, and keeps
nothing between calls: a player reads through its disk thread and a desktop from a file, and neither
shares a handle with this.

| Call | Gives |
|---|---|
| `texts(source, file_bytes, buffer)` | every field's text, and the four numbers. Its one error is `ReadFailed` |
| `Texts` | a value: where each text lies in `buffer`; the sets `found`, `cut` and `bad`; `broken`; `tempo`, `rating`, `plays` and `serato_plays`, each null for none. `get(buffer, field)` gives a text |
| `readObject(source, which, out)` | the bytes of one of Serato's objects, the same from an ID3 tag's `GEOB` frame and from a FLAC's comment, which is base64 of a body laid out as that frame's: a type, an empty file's name and the object's name, each ended by a zero, and then the bytes. The older markers, `Serato Markers_`, are given from an ID3 tag alone: a file in the [converted form](audio-form.md) carries them on, and no program reads them |
| `Where.step(source, file_bytes)` | where the tags are, of a file read as it arrives: it waits where it stands on `ReadFailed` and is stepped again, so a chunk behind the audio is found though the source has let the file's start go |
| `objectAt`, `tempoAt` | the object and the tempo, read from that place. `tempoAt` does not judge the range, so that a tempo out of range is told from none |
| `id3Chunk`, `Frames`, `Frame.open`, `Frame.plain`, `base64`, `syncsafe`, `pastTag` | the pieces they are made of, which the picture's find and the MP3 and FLAC headers use too |
| `Bytes` | a file held in memory, as a source. `build` writes files for tests, in a test build only |

## Behaviour

### A walk

A tag's frames are walked a header at a time, and a body is read only when it is the one wanted: a
tag can hold megabytes of artwork. 2.2's header is six bytes, its three letters given with a space
after them. A WAV's or an AIFF's chunks and a FLAC's blocks are walked by the audio readers' own
walks.

| Fault | |
|---|---|
| A frame's header that is no header (an identifier that is not capitals and digits, or a length past the tag's end), or a file that ends inside the body of a frame that is read | ends the walk. `objectAt` and `tempoAt` give what was found before it, and `Malformed` when they had not found it, since the rest may have held it. No part of a body is given as the whole |
| A cut in the body of a last frame that nothing here opens, or in the tag's own ten bytes | is not said: the second is no tag |
| A 2.2 tag marked compressed, a tag's length not of seven bits a byte, an extended header that runs past the tag, or in 2.4 says less than its own six bytes | nothing of the tag is read |
| A 2.4 frame's length written eight bits a byte, as 2.3's is | is read: of the two lengths the one that leads to another frame, to padding or to the tag's end, and the format's own where both do or neither. Padding is ten zeros, or zeros to the tag's end: a body of more zeros than that, where the other length lands, is taken for it, and the tag ends there |

2.2 and 2.3 unsynchronise a tag whole, its frames' headers too, so `Frames` undoes it as it goes, and
each walk of such a tag reads it from end to end. 2.4 does it frame by frame, each saying so, or the
tag for them all.

### A track's text

| An ID3v2 text | |
|---|---|
| Its first byte is its encoding | 0, ISO-8859-1; 1, UTF-16 with a byte-order mark, which is required; 2, UTF-16 big endian with none; 3, UTF-8. Another number is `bad` |
| It ends | at its first zero, or the frame's end: of 2.4's several values the first is given |
| `bad` | UTF-8 that is not valid, a surrogate alone, encoding 1 with no mark |
| `COMM` | the encoding, three bytes of a language, a description ended by a zero, then the text |

A FLAC's comment is UTF-8, read whole as it lies, a zero in it text like any other.

A field with no room left in the buffer at all is `found`, `cut` and empty. The four numbers take no
room in it.

## Limits and budgets

| | |
|---|---|
| A field's text | `constants.tags.text_bytes` of its body are read; one longer is `cut` |
| A list of people | `constants.tags.max_people` pairs are looked at |
| A description, a role, a number's text | read and compared in at most 32 bytes |
| The stack | no buffer over 256 bytes |
| Everything else | the caller's |

## How it is checked

[`src/testdata/tag_text.txt`](../../src/testdata/tag_text.txt), 131 files made up by
`tools/tag_text_vectors.py` apart from the Zig code: each a file, the buffer's size and what `texts`
gives. The tests beside the code build files for the objects, the walk and each fault. No file from a
program is among them, and none may be: such a file is someone's.

`texts` was run once over 3,320 files of [a library that Serato
made](../reference/serato-library.md). `readObject` and `tempoAt` were not.

## Open

| Open | Settled by |
|---|---|
| ID3v1 and APE tags at an MP3's end, and an ID3v2 tag behind other bytes at its start, are not found | files that need it |
| ISO-8859-1's bytes 0x80 to 0x9F are given as control characters, though many taggers mean Windows-1252 | files that show it |
| A genre written as a number of ID3v1's list is given as written; a rating written as a fraction is none; in a list of people in UTF-16 a string without its own byte-order mark is not read; a text whose zero lies exactly at `text_bytes` is said to be cut | the same |
