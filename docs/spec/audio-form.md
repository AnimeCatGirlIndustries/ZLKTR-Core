# audio form: audio served already in a deck's page form (the desktop's serving and a deck's byte path built)

The converter's side is built in Core and the desktop serves converted files ([the desktop's side](#the-desktops-side)); a deck stores such a file's bytes as its pages, with no decode ([what is built](#what-is-built), which also says what is not). Of the points left open
([below](#open-the-owners)), the order is taken, by the coordinating session on the
owner's behalf and the owner's to reverse (2026-12-26): the deck's byte path first in the present
loader, then ranges by need. The load target and whether rates a deck refuses today are
converted are the owner's and undecided. What waits on them: converting any rate a deck
does not take today, and nothing else.

Written by the desktop's session, for the desktop program, which does the converting.
Agreed as revised, on the branch it was first written on (Core `topic/audio-form`), by the
session for the deck program at e473f08 and by the session for the library and the drive
at 09475ab and bd702f1. A fresh review then added the artwork, the mark's further fields
(the source's rate and frames, the size of what follows `data`, a layout byte), the size
rule and the specs listed at the end; the deck's session read and agreed each of those,
and the library's session the first round of them, 2026-12-26. Every picture of the source being carried, and what a load does where a row and a mark
still differ, were then agreed by both. It needs no change to a record on the wire;
the change first proposed is kept below as the alternative, with why it is not taken.

The owner's direction it answers: the desktop sends files converted to the rate and width
the device uses; a controller still converts what it reads from a drive, and when the
remote server supports it, takes the converted stream straight into memory.

## What it is

| | |
|---|---|
| The page form | a RIFF/WAVE file with one fixed header, so that it is checked with no decoder: a `fmt ` chunk of the plain form (format tag 1, 16 bytes; never the extensible one), 2 channels, 44,100 Hz, 24 bits a sample, block align 6, byte rate 264,600 |
| Its samples | signed, little endian, left then right, 6 bytes a frame: the bytes a deck's page holds (shown by `zlktr-xz`'s machine area `files`, `tests/machine/drive/form_test.zig`: each page of a converted file is its `data`'s bytes and then silence, and every frame is what the deck makes of the source itself). The `data` chunk's size is the true count of frames times 6, so it is even |
| Before `data` | the conversion's mark ([One conversion's pages](#what-a-deck-does-with-it)), then an `id3 ` chunk carrying the source's tags as ID3v2, whatever container the source had; the waveform's chunk is after `data` (below). The `id3 ` chunk holds the marks a deck reads today (the tempo, the Serato objects) and the source's text, which a deck does not read today; no picture (`APIC`) and no other frame, so that what lies before the samples is small and bounded: a megabyte of cover there is 0.08 s at 100 Mbit and more on a slower link. A chunk of odd size carries RIFF's pad byte, and a reader walks chunks by size plus pad |
| The picture | a deck reads a file's embedded JPEG for its jog today (`audio.picture.Find`, [audio.md](audio.md); [drive.md](drive.md), "A track's artwork for a deck's jog"), so a page-form file must carry it. Proposed, and agreed in outline by the deck's session (2026-12-26: after `data`, the source's bytes as they are; the waveform's chunk has since been put between the two, at the same session's asking): the source's pictures are carried after `data` in a second `id3 ` chunk holding an ID3v2 tag with every picture the source has, each an `APIC` frame, in the source's order, their bytes and kinds as the source has them. Which one a jog shows is then the find's own choice as it is over the source (a JPEG that fits its buffer, a front cover first; the cases where it is another picture than over the source are with [what is built](#what-is-built)), and a picture that is not a JPEG is passed over there as it is today. The form is chosen because the picture find already looks there: it walks every chunk and tries each `id3 ` chunk in turn, moving on from one with no picture (`src/audio/picture.zig`), and the tag readers take the first `id3 ` chunk, so the marks are not affected. So a deck as it is today, and a deck built before the byte path, finds the picture with no change. The chunk has no largest size of its own: it is as large as the source's pictures, megabytes for some files, and a stat's size and the bytes of a whole read grow by as much. A reader that takes the file front to back reads it after the samples, which delays nothing it plays. A deck that reads by offset takes it in one read when it wants it: the mark gives the size of what follows `data`, and the waveform's chunk before it is of a size the frames give. A source with no picture has no such chunk. Shown by a test beside the find (`src/audio/picture.zig`, "a WAV with a tag of marks before its audio and a tag of pictures after it"): from such a file today's find gives the picture, and `tags.id3Chunk`, `tags.tempoAt` and `tags.Where` (a deck's way, as the file arrives) give the first chunk and its tempo, and `tags.texts`, `tags.readObject` and `tags.objectAt` its title and a Serato object, never the pictures' chunk. An AIFF is not covered: the page form is a WAV. Agreed by the deck's session and the library's (2026-12-26) |
| Where | at the source's own path under `lib/<library>/audio/`, under the source's own name: a FLAC keeps its name and holds WAV bytes. A reader picks a container by a file's first four bytes (`audio.parse`), never by its name |
| The samples | the source's frames converted by `audio.convert` to 44,100 Hz and made words by `audio.sample.wordOf` ([convert.md](convert.md#a-sample-as-a-word)): the words a deck's page would hold had the deck converted the source itself. A source already 44,100 Hz and 16 or 24 bits is its own samples, exact |
| The track's length | `units.framesAt(file_frames, file_rate, 44_100)`, the one length every program gives a converted track ([convert.md](convert.md)) |
| Who says so | the file, by its header: a deck takes the byte path for any file whose first 84 bytes are the page form's, the conversion's mark among them (`markOf`), from a network device or a drive alike. A plain 44,100 Hz 24-bit WAV has no mark and is decoded as any other file. The device says nothing ([below](#the-record-and-why-it-does-not-change)) |
| What is not converted | a file under `audio/` that is not audio, or that the desktop cannot convert (a container or a layout the readers refuse; a rate or a length the converter refuses, `Convert.fits`), is served as it is, its own bytes: the deck reads it as today and refuses it by the name it has today. So not every file is in the page form, and none need be. Open, and the owner's as a pair: whether the desktop converts a file of a rate the deck's own list refuses today (`constants.audio.file_rates_hz`, the deck's list, which `config.arena.file_rates` in `zlktr-xz` is to name). The library calls playable what a deck plays from a drive; a track converted by the desktop and refused from a drive prepared from the same library would be both, unless preparing a drive converts it too. So the two go together or neither. Until he says, the desktop converts only what a deck takes today |

## The record, and why it does not change

First proposed: `Device` gains a `u8` at its end, `audio_form` (absent or 0: files as they
are; 1: every file in the page form; any other: treated as 0), so a deck would know from
the device that its files are converted, and refuse one that was not.

Not taken, because the header already says everything the field would. A page-form file is
a WAV whose fixed header a deck checks before it stores a byte; a deck that takes the byte
path on the header alone gets the same speed from any desktop that converts and from a
converted file on a drive, which the field would not reach. What the field
alone would add is the refusal of an unconverted file from a device that said converted;
without the field such a file is only decoded, as today, which is slower and not wrong.
And a file that cannot be converted has to be served as it is in any case, so "every file"
was never true. Kept for when it is needed: a later form that is not a file a present deck
can read at all would need the device to say so, and the record takes a field at its end
without breaking a present reader (checked: `a-desktop` with one byte appended and its
length one more decodes in Core 634fc10's `Device.decode`, the whole length taken).

So an old deck against a converting desktop loads each file by its present WAV path:
correct, bit for bit, without the speed, with its marks from the `id3 ` chunk before the
samples and its jog's picture from the one after them. A new deck against an old desktop decodes as today.

## What a deck does with it

| | |
|---|---|
| A file whose header is the page form's, from anywhere | the bytes of `data` are stored as pages with no decode, no conversion and no rounding. The track's length is taken from `data`; a `data` whose size is not a whole number of frames, or whose end is not at the size the stat gave less what the mark says follows `data`, which is a file cut short or still being written, is not taken for the form: it is read as the plain WAV it also is, and refused `incomplete` where its audio is less than it states. Everything the check needs is before the samples: the header, the mark, and the place `data` begins |
| Any other file | as today: decoded and converted on the deck, or refused by the name it has today. A WAV with the extensible `fmt `, another rate or another width is such a file, and so is a plain 44,100 Hz 24-bit WAV, which has no mark |
| Where its cases are | the deck's machine areas: `files` for a page-form file from a desktop, `stream_desktop` for one longer than its lane's share (`zlktr-xz`'s files.md, "A file already in the page form") |
| Identity | the source's alone. A play is recorded against the source: its path and the qid's version, which stays the source's own (its time in seconds, a `u32`, as today: [ctl.md](ctl.md), `played`). Path and version name the file, not the count: the library is to resolve the line to a row when it receives it and count against the row, whose key is the audio's (`audio_key`), so that a tag edit or a rename moves no count either. That is the library's plan and not built: a desktop keeps the play in its log, by the uid of the folder served and the path below it ([plays.md](plays.md#the-log)), and no holder resolves one to a row yet. A new release of the converter changes no source's identity, so no play count moves with an upgrade. A key of the audio (`audio_key`), where the library uses one, is of the source's bytes, never the served ones. A file found in the form already among a library's own is its own source: its key is of its own `data`, so it and the track it was made from are two rows with two keys ([below](#what-this-changes-elsewhere)) |
| One conversion's pages | kept apart from another's by the conversion's own mark, which is in the file and not in its identity: a chunk of its own directly after `fmt ` and before `id3 `, at a fixed place a reader finds with one small read and without the tags, holding one byte for the mark's own layout (a later field is a new layout, whose file a reader that does not know it reads as the plain WAV it also is, never a longer chunk it misreads), then the converter's version, the source's version (the qid's), the source's rate and its count of frames, the converted track's count of frames, the size of what follows `data` (the waveform's chunk and the pictures', 0 with neither), and where `data`'s body begins ([the bytes](#the-two-chunks-bytes)). The source's rate and frames are there because what is stored and sent is in the file's own frames ([units.md](units.md)): a deck given marks from a library's row, or writing a position back, maps them with `framesAt` between the source's rate and 44,100 Hz, which the WAV header alone no longer tells it. Its size is fixed and small. The mark's copy of the source's rate and frames serves a deck that has the file and no library row; where a row is present the row is the authority and the two must be equal: a difference means the served file is of another version of the source than the row, handled as a changed mark (not kept, read again), never resolved by preferring one. A difference still there after the one reading again does not refuse the load: the file agrees with its own mark and plays right, so the track loads and plays by the mark's rate and frames, the row's marks (cues, loops, grid) are not applied and never reinterpreted, since they cannot be mapped, and the deck says so by name: a notice, counted, not a refusal (none of a row's part is built: no deck reads a library yet). The marks in the file's own tags (Serato's, in time) still apply, since they do not depend on the row. No position is written back to that row from such a load (no cue, loop or grid stored against it) until the row and the mark agree, so a stale row is not made worse. The `played` line is still sent: it names the file, not the row, and whether it counts is the library's to decide when it resolves the file's audio key to a row, so a deck never drops the line. A track is not made unplayable in a set because a library was not scanned again. Asked by the library's session and agreed by the deck's, whose load path it is (2026-12-26). The converted count must equal `data`'s frames; a file where they differ is not taken for the form, as one whose size differs is not. The bytes read through one open of a file are one conversion for the life of that open: a desktop never changes what an open file serves, and a converter's release takes effect at the next open. A deck is to compare the mark at every open of a track it already holds pages of (a reconnect, a resident kept across a session), not at every range; a mark that differs drops the pages held and the track is loaded again (not built: [what is built](#what-is-built)). No reader keeps served bytes, or a served size, across a change of the mark. The qid's path does not differ |
| Which path a load took | the loader's log line of the whole track says it (`stored as it came`, or `converted`), so a sitting sees a load that was slow because a file was not in the page form. The device's record says nothing and needs no change |
| Size | a listing and a stat give the served file's size |
| Writes | none: the served tree is read-only, and a write back to a file's tags is to the source |

## The waveform with the file

A chunk after `data`, before the pictures': the overview and the detail rows as `audio.waveform`
makes them ([waveform.md](waveform.md)), at the deck's rate, made from the audio the conversion's mark names. A converter writes it for every file: which is part of the converter's version, so a stat's size never waits to learn it. A deck is to take it with the file it is loading and make its own when there is none (not built: it always makes its own). No hash of the samples travels: the deck would have to hash what
it is trying not to touch. Its layout is below.

## The two chunks' bytes

Every number is little-endian, as RIFF's are. Both bodies are of even size, so neither
has a pad byte. A reserved byte is written 0 and a reader refuses a layout it does not
know by the layout byte alone, never by a reserved byte's value.

The conversion's mark, chunk `zlkm`, body 40 bytes. With RIFF's 12 bytes and `fmt `'s 24
before it, its head is at byte 36 of the file and its body is bytes 44 to 83: the first
84 bytes of a served file are its header, its form and its mark, one read, and from them
a reader knows every range of the file: the audio at the offset given, for the converted
frames times 6, and what follows it.

| At | Bytes | Field |
|---|---|---|
| 0 | 1 | the mark's layout: 1 |
| 1 | 3 | reserved |
| 4 | 4 | the converter's version |
| 8 | 4 | the source's version (the qid's) |
| 12 | 4 | the source's rate, Hz |
| 16 | 8 | the source's frames |
| 24 | 8 | the converted track's frames, equal to `data`'s size over 6 |
| 32 | 4 | the size of what follows `data`: the waveform's chunk and the pictures', each whole with its head and pad; 0 with neither |
| 36 | 4 | the bytes before `data`'s body: where the first sample is in the file |

A reader checks the last against the `data` head it finds 8 bytes before that place, of
the size the frames give, and refuses a mark that lies. `data`'s body is of even size, so
what follows begins directly after it. Asked by the deck's session: with it the loader
walks no chunk heads to find the first sample.

The waveform, chunk `zlkw`, directly after `data`; the pictures' chunk follows it. Its
size follows from the converted frames alone: 16 + 2 x 1,024 + 4 x rows, where row `n` begins
at the frame nearest to `n` x 44,100 / 200 and the rows are as many as begin before the last
frame's end; its place from the mark alone. It is after
the audio because it is known only when the whole track is converted, and the audio as
it is converted: a reader in order gets audio as it is made and the waveform last, and a
reader by range takes the whole track's 2,048 bytes first from a file already converted,
and the rows of the window it shows.

| At | Bytes | Field |
|---|---|---|
| 0 | 1 | the chunk's layout: 2 |
| 1 | 1 | bit 0, `part`: the peaks alone are known, and every band and value is 0. The other bits are 0 |
| 2 | 2 | reserved |
| 4 | 4 | the rows a second: 200 (`constants.waveform.detail_rows_per_second`) |
| 8 | 4 | the whole track's columns: 1,024 (`constants.waveform.overview_columns`) |
| 12 | 4 | the rows |
| 16 | 2 x columns | the whole track, a `model.waveform.Tinted` each: the peak, the spectral value |
| after it | 4 x rows | the rows from the track's start, a `model.waveform.Column` each: the peak, three bands |

The two bodies are those of [a pack's entries](pack.md), byte for byte, and `part` is what an entry's `part` is.

| | |
|---|---|
| With `part` | a column is what `audio.waveform`'s `Overview` and `Detail` make from the converted frames, so a deck that takes the chunk has the columns its own loader would have made from the same pages. Tests hold the two equal ([what is built](#what-is-built)) |
| Without it | the bodies come from the track's entries, made from the source's own frames by [the same rules](waveform-sizes.md#what-is-kept). Not built: every file converted today is a `part` |
| The entries may be used | when there are both, the rows' and the whole track's, each is whole and of the source's audio key, and its `skip` is what the conversion left out at the start. Else the chunk is a `part`: also where an entry is itself one, as a player makes it |
| The counts | are the converted frames', and an entry's are its source's. At another rate the two may differ by a row: one that the entry lacks is 0, and one too many is left out |
| A `part` | is never written into a library as a whole, nor made an entry from |
| The mark | names the sound, and says nothing of this. Once entries are used, two opens of one file with equal marks may differ in the flag. What the chunk holds is settled when the file is opened, and stays so for that open: a deck reads the head and the bodies in one open, and keeps no `part` by the mark |

A reader refuses a
chunk of another layout, with a bit it does not know, or whose rows a second, columns or rows are not exactly those
its own constants and the mark's frames give, and makes its own waveform as with none.

A source with no tag carried has no `id3 ` chunk before `data`. The most before the first
sample, with that chunk's body held to 65,536 bytes (below): 12 + 24 + 48 + 8 + 65,536 +
8 for `data`'s head, 65,636 bytes, whatever the track's length. After the audio a track
of one hour, the longest a deck takes, has 720,000 rows, a waveform's chunk of 2,882,072
bytes with its head; a track of four minutes has 48,000 rows, 194,072 bytes.

## What is built

[`src/audio/form.zig`](../../src/audio/form.zig), with `constants.audio_form`. Pure: no
I/O, no allocation. It is the one place the layout above is arithmetic, for the desktop's
converter, a drive's preparing and a deck's reader alike.

| Name | Is |
|---|---|
| `Layout` | a writer's value: the converted frames, the bytes of tags before the audio, whether there is a waveform, the bytes of pictures. `fits()`: audio, tags within `tags_bytes_max`, a size RIFF's 32 bits count; every other function takes a layout that fits. `audioOffset()`, `audioBytes()`, `waveformAt()`, `picturesAt()`, `afterData()`, `size()`: every place and the file's size before a sample is converted. `mark(source)`, `head(source)` (the first 84 bytes, the mark the layout's own), `tagsHead()`, `dataHead()`, `waveformHead(known)`, `picturesHead()`: the bytes a writer puts between the bodies it is given |
| `Mark` | the mark as a value, `encode()` and `decode()`. A layout byte not 1 is `UnknownLayout`; a mark that can be true of no file (no frames; the first sample before byte 92, past 65,636, at an odd byte or after a chunk too small to be one; a whole past what RIFF's 32 bits count; a source whose rate and frames do not give the converted frames by `units.framesAt`, a rate of 0 among them) is `BadMark`, so every place worked from a mark read is a sum that cannot overflow, and a position is mapped by a rate that is one. A reader's places from the mark alone: `audioBytes()`, `fileBytes()` (held to the stat's size), `dataHeadAt()` and `isDataHead(8 bytes)` (the `data` head that bears the mark out), `waveformAt()` (where what follows `data` begins: `Wave.check` on the bytes there says whether it is the waveform), `overviewAt()`, `rowAt(row)`, and `picturesAt(waveform)`, `picturesBytes(waveform)` for the pictures' chunk given that answer |
| `markOf(first 84 bytes)` | the mark of a file in the form, checked as `decode` checks it; null for a file that is not (any part of the fixed head another: not RIFF/WAVE, an extensible or float `fmt `, another rate, depth or channel count, no mark's chunk of 40 bytes at byte 36), so a reader picks its byte path with one read |
| `Wave` | the waveform chunk's lead, its chunk head and its body's own, 24 bytes: `rows(frames)`, `bodyBytes(frames)`, `encode(frames, known)`, `check(24 bytes, mark)`, which says what is `Known`, the `whole` or a `part`: `Mismatch` for another chunk's name, size, rows a second, columns or rows, `UnknownLayout` for another layout byte or a bit that is not known |
| `pack(frames, out)` | `[2]f32` frames to the words of `data` by `audio.sample.wordOf`, left then right; the count held to full scale, what is not a number among them |

The mark's and the waveform head's sizes are `constants.audio_form`'s, with the chunks'
names, their layouts, the rate, the tags' bound and the converter's version
(`converter_version`, 5: another whenever a conversion of the same source makes other
bytes, but for how much of its waveform is known, which the waveform's own head says), which a writer puts in the mark.

Tested there: the mark's body, the whole 84-byte head and the waveform's lead against
bytes written by hand; each lie a mark can tell, at its edge; a file of every part, with
tag chunks of odd size, read by today's `audio.parse` (the audio where the layout says)
and walked chunk by chunk in the order above, its sizes written by hand; a reader's
places from the mark alone against that file; each part of the fixed head changed alone
is not the form; each number of the waveform's lead changed alone is refused; the sizes
this document states (65,636; 2,882,072; 194,072); the limits of `fits`, with a waveform
and without; packed frames unpacked by `pcm.unpack` to the words `wordOf` gives, with
samples past full scale, without end and not a number.

The conversion, [`src/audio/converting.zig`](../../src/audio/converting.zig): a file
front to back, a chunk of 4,096 frames a step. It reads no file and no clock and
allocates nothing: it is handed a window of the file's bytes
([decoders.md](decoders.md#a-files-decoding)) and the memory a chunk goes into.

| Name | Is |
|---|---|
| `framesOf(header)` | the converted length, `units.framesAt` to 44,100 Hz; null for a file that is not converted (a rate `Convert.fits` refuses, a length past what `data` counts, or none), which is served as it is. Its caller still holds the length to a whole file with its tags and pictures (`Layout.fits`) |
| `Converting(Mp3)` | one file's conversion, a value of fixed size, too large for a stack: the file's decoding, the chunk being made, the overview |
| `begin(header)`, `step(window, out, rows)` | `begin` sets all a conversion reads, in memory that may hold anything; each step: the next chunk's frames had by `audio.decoding`, made by `audio.convert`, packed into `out` as `data`'s bytes (`chunk_bytes` of room), and the detail rows those frames finished into `rows` (`chunk_rows` of room); `wait`, `lost` as the decoding says them; `done` after the last. The last chunk finishes the track's last row, whole or not |
| `overview`, `held()`, `keepFrom()` | the overview's columns, whole after the last step; samples held to full scale by the decoder and the conversion; the first byte of the file still wanted, which never goes back |

The waveform is made of the words, its rows by `audio.waveform`'s `Rows` with no bands, each sample as the word it became, as a deck's is of
its page. Tested there: a 16-bit file at 44,100 Hz comes out its own samples, a zero byte
under each; a file at 48,000 Hz comes out its length to the nearest frame in three
chunks, and each chunk is the bytes `audio.convert` makes of that chunk alone, in any
order, as a deck makes a page; for both (neither a
whole count of rows, both shorter than 1,024 of them) the overview and the rows are those `audio.waveform`'s `Overview`
and `Detail` make of the same bytes taken a page at a time, as for tracks that end on a
chunk's or a row's edge; a file arriving in parts and let go behind `keepFrom`, the same
bytes; bytes that end early, lost each time asked; samples the conversion held, counted;
a FLAC written by field, its values out as words (`audio/flac.zig`); the files not
converted; the most of a file's frames a chunk needs, at eleven rates to the highest
taken, round and not, at a file's start, middle and end.

The tags and the pictures, [`src/audio/form_tags.zig`](../../src/audio/form_tags.zig):
the two `id3 ` chunks' bodies from a source of any container the tag readers read, each
an ID3v2.4 tag of plain frames with no padding. Pure: it asks for the source's bytes at
an offset, as the readers do.

| Name | Is |
|---|---|
| `write(source, file_bytes, texts_room, out)` | the body of the chunk before the audio, or nothing for a source with nothing carried. In this order: Serato's markers (`Markers2`; `Markers_` from a source that has only that, which among the containers read is an ID3 tag's: no reader here reads an old one from a FLAC) and its beat grid, each a `GEOB` as far as the readers read one (`constants.tags.object_bytes`); the tempo, which `tags.tempoAt` and `tags.texts` give alike, as `TBPM` in a decimal that reads back as that number; every text `tags.texts` gives, as UTF-8, for `constants.tags.text_bytes` at most, cut at a character's edge: `TIT2`, `TPE1`, `TALB`, `TCON`, `TPUB`, `TPE4`, `COMM` (no language, no description), `TDRC` (the year's text as the source has it), `TKEY`, and the producer as `TXXX` `PRODUCER`. A FLAC comment's text is carried up to a zero byte, which ends an ID3 text. Not carried: a rating, a count of plays, any other frame or object |
| `bytes_most` | the most it writes, 50,520 bytes: both objects at the longest the readers read and every text at `constants.tags.text_bytes` of UTF-8. Under the chunk's bound of 65,536, so nothing is ever cut to fit the chunk. `texts_bytes` is the room it reads the source's text in, each field at twice that bound (a one-byte character is two as UTF-8), so no text is cut for another's. A text cut, by the reader's bound on the source or here, reads back from the served file as whole: the served text is to show and is never the source of a write, which goes to the source's tags |
| `Pictures`, `Picture` | the source's pictures in its order, each once: a FLAC's PICTURE blocks, the picture frames of an MP3's tag, those of every ID3 chunk of a WAV or an AIFF. Each is written as an `APIC` frame of the source's MIME type and kind (2.2's three letters as the type they stand for), no description, the picture's bytes as they lie. A writer walks them twice: for `chunkBytes()`, which the file's size needs, then to write `picturesTagHead` of that count and each picture's `head()` and bytes. Passed over: a picture with no bytes, one whose type's text holds a zero byte or is longer than `constants.tags.picture_mime_bytes`, one whose bytes run past the file's end, a frame whose body is not its own bytes (`tags.Frame.plain`: compressed, encrypted, grouped, unsynchronised by its own flag or its tag's, or in 2.4 led by a data length), one that would take the tag past the 28 bits an ID3v2.4 length says, and a tag that does not hold together from the frame that does not. A walk that failed on a read is begun again, never gone on with |

Tags that do not hold together are no error: the file is still converted and served, with
what its tags hold before the fault ([tags.md](tags.md)).

Where the served file's reading is not the source's: a text cut reads back whole
(above); a text `tags.texts` calls bad is not carried, so where no later frame or comment
of the source fills the field the served file has no such field rather than a bad one;
a rating and
the counts of plays are absent; and the picture a find takes differs in these cases. A
WAV or an AIFF with pictures in more than one ID3 chunk: the find over the source takes
the first chunk that has a JPEG, over the served file, whose pictures are one tag, a
front cover first. A picture whose bytes run past the source's end, in a WAV's or an
AIFF's chunk or a FLAC's block, which the find over the source chooses and then cannot
copy (none): it is not carried, and the find over the served file takes another. (An
MP3's tag is bounded by the file, so there the frame does not hold together and both
finds take what came before it.) Those are tested, but for Serato's count of plays,
which no test's source holds, and the cut-off picture in an AIFF, whose chunks are
walked as a WAV's. Two more follow from the
bounds and are not tested as differences: a picture passed over for the 28 bits of a
tag's length, and a front cover past the 256th frame (`constants.tags.max_frames`) of
the one served tag where the source had it in a later chunk; the find over the source
would take either.

Tested there, for a WAV, an AIFF, an MP3 and a FLAC holding the same tags: from the
served file `tags.readObject` gives the source's markers and grid, `tags.tempoAt` its
tempo, `tags.texts` each of its ten texts (one written as UTF-16 in the ID3 sources), and
`picture.Find` the same front cover, the second of two pictures, both carried with their
kinds; Serato's overview is nowhere in the served file; the tag written against bytes
written by hand, and a picture's frame the same; a source with only the old markers, and
a FLAC, which gives none; sources with no tags, with a tag the readers refuse, of no
container; every text and both objects at their longest, the size accounted for to the
byte and the first sample within 65,636 bytes; eight texts that double as UTF-8, each
carried for the bound and none cut for another; a text cut inside a character of three
bytes; a 2.2 tag's tempo and text; a tempo behind a frame that is no number; a FLAC's
text with a zero byte in it; a frame that does not hold together after a text and a
picture; pictures in two chunks of a WAV; a picture past what a tag's length says, with
one after it that fits; a text the reader calls bad; a WAV's and a FLAC's front cover cut
off by the file's end, and an MP3's, where both finds agree. The picture find and this share one reading of a picture's lead
(`picture.apicLead`, `picture.flacLead`).

The file whole, [`src/audio/form_file.zig`](../../src/audio/form_file.zig): the one writer
of the form, for a computer's serving, a deck's machine cases and the preparing of a
drive. It opens no file, reads no clock and allocates nothing: it asks for the source's
bytes at an offset, and works in memory it is handed.

| Name | Is |
|---|---|
| `planOf(source, file_bytes, version, room)` | what becomes of a source, from its header, tags and pictures alone: `convert`, a `Plan`; `in_form`, the mark of a file in the form already whose size and `data`'s head bear it out, whose own bytes are what a reader wants (its mark may be an older converter's: whether it is made again from its source is its owner's choice, by `mark.converter`); `as_it_is`, the refusal it is by the shared set. Not converted: what `audio.parse` refuses, a rate not in `constants.audio.file_rates_hz`, a header that counts more audio than its file holds (a FLAC's count is held to nothing: its frames have no least size), a file with no frame at the form's rate, a file too long for the form or for the conversion |
| `Plan` | the header, the layout, the mark's words of the source (its version is the caller's to give) and the source's size. `size()`, the written file's, before a sample is made; `rows()`, the detail rows a writing is handed room for: 2,880,000 bytes for an hour |
| `Writing(Mp3)` | one file's writing, a value of fixed size, about 5 MB: `begin(plan, rows)`, then `step(source)` until it says `done`. A step gives a `piece`: the file's next bytes and their place, strictly in order, so a writer to a drive never leaves a hole; they stay as they are until the next step. The detail rows wait in the caller's memory until the audio is written, and are one piece of it; every other is at most what lies before the first sample. The same source, plan and converter give the same bytes |
| `failed` | `ended_early`, `read_failed`, `undecodable` (a frame that does not decode, or a chunk's frames further apart than the 4 MiB held), `changed` (another header than planned, or tags or pictures of another size). What was written is then dropped. Any other change of the source is its owner's to find, by its size and time after `done`. A writing left at any step holds nothing |
| `overview()` | the whole track's waveform, after `done`, for an owner that keeps it |

Tested there: the pieces joined against the reader's side of the form (the mark, `data`'s
head, `Wave.check`, the texts, the pictures) and against the conversion's own audio, rows
and overview, at 44,100, 48,000 and 96,000 Hz, with tags and pictures of odd size and of
even, a picture longer than a piece, one of a byte, and none, and from a source
longer than what is held of it; a file written is itself `in_form`, and is not once cut, grown or its `data`'s head another; each refusal; each read of a
whole writing failing in turn; a source cut short; another length, tags and
pictures of another size, a picture grown past its planned room; frames that do not decode. Its sources there are WAVs: the desktop's tests write a FLAC, an AIFF and an MP3
by it.

The desktop serves converted files and holds them (`zlktr-desktop`, `src/app/net/Converted.zig`,
its net.md, "Converted files", from its `e159254`). Not built: the desktop's converting ahead
for the prepare playlists.

A deck's byte path is built (`zlktr-xz` 86edbd9, `src/deck/disk/Loader.zig`, its files.md,
"A file already in the page form"): the present loader, the whole track front to back, a
streamed track's refills read from their own pages' bytes. Not built there: the mark
compared at a later open with the mark of the pages held (a refill's open compares the
version and the size alone, so a converter's release that leaves both as they were is not
seen); the mark compared with a library's row, since no deck reads a library yet; the
waveform's chunk taken, the deck making its own from the pages; and ranges by need. Tested
from a desktop alone, on the emulator: a page-form file on a drive takes the same code and
has no case of its own. Not run on the unit.

## The desktop's side

| | |
|---|---|
| When it converts | the whole track at its open, front to back, a read waiting for the bytes it asks. Not at a stat or a listing, which a deck makes of every file it browses: they give the size and convert nothing. Built. Ahead of an open, not built, for the tracks of the prepare playlists it is given: about 5 s from the track's start and from each cue point and loop start, the residents' rule ([deck-transport.md](deck-transport.md)), its numbers taken from Core's constants when they land there |
| What it is given | a list of paths below `audio/`, each `<root>/<path>` ([tree.md](tree.md#a-path-to-an-audio-file)), in order: empty until the library supplies the prepare playlists; the on-demand path works alone meanwhile. Not built: the desktop takes no list yet |
| What it holds | converted tracks in memory up to a setting, the largest it may hold (2 GiB until set); past it the least recently opened goes first, never one a deck has open, so with enough open at once more than the setting is held. Built |
| A size before conversion | a stat gives the served file's exact size and does not wait for the conversion. The size is the RIFF header, every chunk with its head and pad, and the track's length times 6. The length is from the source's header: `file_frames` is the count the deck's own decode gives, for an MP3 the frames its Xing or Info tag counts, less the delay and padding LAME or FFmpeg writes after it (none where neither did), as `audio.mp3` reads them; one whose tag does not count them is read through to count them, once, in that first read. The `id3 ` chunk's size needs the source's tags read and translated, the picture chunk's the source's picture found, read once with them, and the waveform chunk's size follows from the length: the desktop reads a source's header, tags and pictures once, at the first stat, listing or open that needs its size, and keeps the size by the source's path, inode, size and modification time. The converter's version is not in what it is kept by: it cannot change while the program runs. A kept size is read again when the source's facts change, when its conversion fails, when its folder is served no longer, and when 16,384 are kept (all are then let go). Built. A header that counts more audio than its file can hold: a WAV or an AIFF whose audio bytes run past the file is served as it is, and so is an MP3 whose seconds are more than its bytes give at 8 kbit/s; an MP3 within that, and any FLAC, is given the size its header counts, and what its file then lacks is silence |
| The most before `data` | the `id3 ` chunk carries no picture and is bounded by the tag readers' own bounds (`constants.tags`); its body is held to 65,536 bytes, so the chunks before `data` together (the mark and `id3 `) have the largest size given with [the chunks' bytes](#the-two-chunks-bytes), and what it carries is a list: Serato's Markers2 and BeatGrid objects (Markers_ where a source has only the old one), the tempo, the key, and the text frames a browser and a deck's screen show. Not carried: Serato's Overview (the file has its own waveform chunk), Offsets_ and any other object that describes the source's bytes, which is false of the served ones, and pictures. An object is carried as far as the tag readers read it (`constants.tags.object_bytes` each: of a longer one only the first so many are read, and of a FLAC's some 100 fewer, from the source as from the served file), so the marks are two objects of that size at most, and with every text at the longest the readers read the whole list is 50,520 bytes: it always fits, and nothing is cut to fit. Preparing a drive writes the same chunks by the same writer |
| Tags | a source whose tags are not ID3 (a FLAC's comments, base64 Serato objects) is written as ID3 frames in the `id3 ` chunk ([what is built](#what-is-built), `form_tags`). Tested for each source container: the marks, the grid, the tempo and the text read from the served file are those read from the source. The served file is at its source's own path, so one path is one source |

## What it costs and what is not known

| | |
|---|---|
| Bytes | 15.9 MB a minute: 63.5 MB for 240 s, 111 MB for seven minutes, whatever the source's size was |
| Over a 100 Mbit link | about 11.9 MiB/s at best: about 5.1 s for 240 s of audio read whole, before the seal and with reads one after another. Playable is sooner: the first 5 s and each cue point's 5 s are 1.3 MB each |
| An old deck against a converting desktop | reads the whole converted file through its present loader where it read a smaller compressed one: its load over the network gets longer for compressed sources. By how much is not measured |
| Not measured | the link's rate under the seal on the wire; the unit's port's speed (the deck reads it); a load with a deck playing, with underruns and late turns counted. The first sitting measures these |

## What this changes elsewhere

Changed with the desktop's serving: [tree.md](tree.md) says `audio/<path>` is the
library's files as they are, or converted to the page form under the same name; and
`zlktr-desktop`'s net.md, library.md and plan. With the deck's byte path: `zlktr-xz`'s
files.md. Still to change:

- A file in the form already, put among a library's own files, is served as it is, so its
  mark is of the source it was first made of. Agreed with the library, for its scan: the row
  made of such a file takes the rate and the frames from the mark, so that row and mark are
  equal as a deck requires (an MP3's frames are [what one frame of it says](library.md#1-when-two-files-hold-the-same-audio), and are not asked to be), and the audio key is its source's, once the mark carries it
  ([a converted file](scan.md#a-converted-file)). Whoever plays such a row by its WAV header, the desktop's own
  player included, maps positions between the row's rate and 44,100 Hz.
- What a mark's version is compared with, agreed by the library and the deck: with no row's version and no qid's, for any file. A row's
  version is compared with the qid's; a mark, whole, with the mark of the pages already held. Row
  and mark being equal means their rate and frames. A file converted at its open has its
  source's version in its qid already, and a deck cannot tell one served as it is. On a
  deck's own drive a listing and an open both give `files.op.versionOf`
  ([files.md](files.md)), so a row's version may be compared there.
- [ninep.md](ninep.md), a listing's `version`, the source's time: the served bytes also
  change with the converter, which the version does not show; the conversion's mark does.
- [deck-transport.md](deck-transport.md), the residents' `source`: its version compared on
  every later read stays; the conversion's mark is compared at an open beside it, and a
  mark that differs drops the pages and loads again where a version that differs refuses.
  The length compared beside it is here the served file's, which a
  converter's release may change: the deck's session's answer, to be worded when it builds the residents: a
  page-form file's `source` there is the source's time and the mark, not the served size.
- [units.md](units.md): a page-form file's header gives 44,100 Hz where the stored
  positions are in the source's frames; the mark carries the source's rate and frames.
- [waveform.md](waveform.md): the desktop becomes a caller
  that makes rows at the deck's rate, for the chunk.
- [audio.md](audio.md), and `zlktr-xz`'s files.md under "Artwork": where a page-form file's
  picture is, which files.md's "A file already in the page form" says.
- [drive.md](drive.md), for later and the library's to settle: a file a deck stores on a
  drive in the page form is a derived file, whose row carries the source's key.

## Open, the owner's

1. Taken, on the owner's behalf and the owner's to reverse (2026-12-26): the deck's byte path
   first in the present loader (whole track, front to back), which is built; then ranges
   by need with the residents (its steps 7 and 8), which are not.
2. The load target. The owner's figure (2026-12-25): a whole track loaded in 2 to 5 s at
   most, even on a 100 Mbit link. A whole track in 2 to 5 s holds at 100 Mbit only for tracks of about
   four minutes or less at 24 bits; playable in well under a second is what ranges by need
   give.
3. Whether a file of a rate a deck refuses today is converted, by the desktop and in
   preparing a drive together, or by neither ("What is not converted", above).
