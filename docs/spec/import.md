# import: a file's facts, and what a scan found

**Built.** What a library stored on a disk does with it is [scan.md](scan.md). For the desktop's scan
(`zlktr-desktop`, `docs/spec/library.md`), which walks folders, opens files and holds the
results. Core opens nothing, waits for nothing and allocates nothing.

## Reading a file

```zig
pub fn read(source: anytype, file_bytes: u64, room: *Room) error{ReadFailed}!Read
pub const Read = union(enum) { audio: Facts, refused: Refusal };
```

| Topic | |
|---|---|
| `source` | the caller's, `readAt(offset, buffer) error{ReadFailed}!usize`, as every reader here takes. It is asked for ranges anywhere in the file. Only an MP3 whose tag does not say its length is read through, five bytes a frame ([audio.md](audio.md#an-mp3-that-does-not-say-its-length)) |
| To stop a scan | the source answers `ReadFailed` once the scan is cancelled. `read` then returns at once, having kept nothing. So a scan stops between any two reads, and the caller, who knows that it cancelled, tells that from a file that could not be read |
| Memory | `Room`, fixed and the caller's, one a scan: the texts' buffer. `Facts` holds no pointer; its texts lie in `room` until the next `read` |
| Bytes of one file | a few KiB of headers and tags, none of its audio. Held by a test: at most 8 KiB for a tag with every field. A tag made to be hard to read costs more, bounded by `constants.tags` |

Its reads are short and most lie beside the one before, so a source over a slow medium keeps a
buffer. An MP3 that does not say its
length takes one short read a frame more, in the file's order: by arithmetic some 11,500 for five
minutes.

| `Facts` | |
|---|---|
| `header` | `audio.Header`: rate, frames, bits, where the audio lies |
| `container` | which kind of file: `wav`, `aiff`, `flac`, `mp3` |
| `rate()`, `frames()` | the header's; for a file `made`, its source's |
| `made` | the mark of a file in the deck's [page form](audio-form.md), made from another file. Null for any other file |
| `unplayable` | why no deck plays a file whose header is read (`form_file.refusalOf`, the rule its conversion goes by): a rate none takes, a WAV or an AIFF with less audio than it says, too few frames or too many. A list shows it as it shows a refusal. Null is no promise: a FLAC or an MP3 cut short is known for one only when it is played |
| `texts` | `tags.Texts`, made fit to show (below); `text(room, field)` gives one. A list shows a file with no title by the file's name, and sorts it by that. `texts.broken`: the tags did not hold together |
| `tempo()` | the tag's, when in range (`units.inRange`), else null |
| `rating()` | the tag's stars, 1 to 5; 0 for none |

| The file | Gives |
|---|---|
| No tags | `audio`, with no text |
| Bad tags | `audio`, `texts.broken` set, never a refusal: the audio plays. What the tags hold before the fault is given, as `tags.texts` has it |
| A header no deck takes: a WAV, an AIFF or a FLAC in mono, 8 or 32 bits, floating point, a rate of 0, an `.m4a`, no audio file at all | `refused`, with `audio.refusal`'s word. The scan lists it by its name with that word |
| Shorter than its header says | `audio` |
| A read that fails | `ReadFailed`. The scan says so of that file, keeps what it knew of it and goes on |

`isAudioName(name)` says whether a name's extension is worth opening: `wav`, `wave`, `aif`,
`aiff`, `aifc`, `flac`, `mp3`, and `m4a`, so that one is listed as refused. The list is
Core's, so that every program finds the same files.

Made fit to show: `texts` gives valid UTF-8. A control character becomes a space; a byte-order mark,
a zero-width space and a soft hyphen are dropped; spaces at either end go. The text only gets
shorter, so `read` does it in `Room`, once. It is never written back to a file.

## What a scan found

A file's name across scans is its root's uid and its path, as bytes. Its version is its size and
modification time, to the millisecond as the system gives it, **taken before it is read**. Taken
after, a file that grew during the read would be kept with its new version and its old facts, and
never read again.

While the desktop holds its table in memory, these rules are all there is, and they are the
desktop's to apply:

| | |
|---|---|
| A file at a known path with the version known | is not opened. One refused is known too |
| Any other | is read, and what was known of that path is replaced |
| A read that fails | leaves what was known of the file, and says so |
| A known path that a whole walk did not meet | leaves the table. Not so for a walk cancelled, a root that is away, or what lies below a folder that could not be read |
| A result for a root that is gone | is dropped: each scan has a number of the caller's, sent with each result. Core keeps no scan |
| A file changed with its size and time as they were | is not seen. A scan asked to read everything again finds it |

## What waits

| | |
|---|---|
| AAC (question 34) | the header does not read an `.m4a`, and its key's region and its tags are not defined. Until then it is refused |
| For [the scan](scan.md) | `read` is to give a file's audio key too, over [its region](library.md#1-when-two-files-hold-the-same-audio), its points and its grid, a track's and a disc's number, and whether the tags say live or explicit ([tracks.md](tracks.md#live-and-explicit)). A year is its text's first four digits; an MP3's `depth_bits` is 0. A file with no byte of audio whose header names no fault, a FLAC of a header alone, is to be refused `incomplete`; `form_file.refusalOf` gives no word for it today |

## Tests

All over files made in the test by `tags.build` and the header vectors. No file of a person's.

| Held | By |
|---|---|
| Each row of the tables above | a file a container with every field set, and one with none |
| Each value read | the readers' own vectors, made apart from the Zig code; here, that each reaches its field |
| A cancelled scan | a source that fails at its nth read, for every n: `ReadFailed`, and nothing asked after it |
| The bytes read | a source that counts, over a file a container |

## Not in this piece

A picture is found by `audio.picture` when it is shown. Sort names (`TSOT` and the like) are not read,
so a list sorts by the text shown ([sort-key.md](sort-key.md#what-the-key-is-made-from) wants them).
Tags at an MP3's end are not read ([tags.md](tags.md#gaps)).
