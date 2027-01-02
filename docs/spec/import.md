# A file's facts, for a list

Status: Built.
Source: `src/import.zig`.

What one audio file says of itself, read for a list of tracks. What a scan does with it is
[defined](../../../docs/specs/library/scan.md); the walk and the list are the desktop's. What a
library that is stored does with it is proposed in [scan.md](scan.md).

## Implements

| Definition | Here |
|---|---|
| spec:audio/files-that-play#still-listed "A file refused is still in a desktop's list" | `read` gives `refused` and the word, and `isAudioName` takes `m4a`, so that such a file is listed |
| spec:audio/text-and-marks#tidied "a text with each control character made a space" | `fit`, done once in the caller's `Room`. It is never written back to a file |
| spec:library/scan#bad-tags "Tags that do not hold together cost the text and not the file" | `texts.broken`, with what stands before the fault |
| spec:library/scan#what-is-read "Of its audio nothing, but for an MP3 that does not say how long it is" | the bytes read are held by a test |

## Interfaces

```zig
pub fn read(source: anytype, file_bytes: u64, room: *Room) error{ReadFailed}!Read
pub const Read = union(enum) { audio: Facts, refused: Refusal };
```

| | |
|---|---|
| `isAudioName(name)` | whether a file of this name is worth opening, by its extension in any case |
| `source` | the caller's, `readAt(offset, buffer) error{ReadFailed}!usize`, asked for ranges anywhere in the file |
| `Room` | the texts' memory, the caller's, one a scan. They lie in it until the next `read` |
| `Facts` | a value with no pointer in it |

| Of `Facts` | |
|---|---|
| `header`, `container` | the audio's facts, and which of the four formats it is |
| `rate()`, `frames()` | the header's; of a file in the [converted form](audio-form.md), its source's |
| `made` | that form's mark, null for any other file |
| `unplayable` | why no deck plays a file whose header is read (`form_file.refusalOf`, the rule its conversion goes by). Null is no promise: a FLAC or an MP3 cut short is known for one only when it is played |
| `text(room, field)` | a text, fit to show |
| `tempo()`, `rating()` | the tag's tempo when it is in range, else null; its stars, 0 for none |

## Behaviour

- A header with a rate of 0 is refused `unsupported_rate`: no place in such a file is a time.
- A scan is stopped through its source, which answers `ReadFailed` once it is cancelled: `read`
  returns at once, having asked nothing more. The caller knows whether it cancelled or the file could
  not be read.
- The caller takes a file's length and time before it reads the file. Taken after, a file that grew
  during the read would be kept with its new time and its old facts, and never be read again.

## Limits and budgets

| | |
|---|---|
| An ordinary file | a few KiB of headers and tags, at most 8 KiB with every field. A tag made to be hard to read costs more, within `constants.tags` |
| An MP3 that does not say its length | read through, one read of five bytes for each of its blocks: some 11,500 for five minutes ([audio.md](audio.md#an-mp3-that-does-not-say-its-length)) |

Reads are short, and most lie beside the one before: a source over a slow medium keeps a buffer.

## How it is checked

The tests beside the code, over files made in the test: one of each format with every field and with
none, the page form, each refusal, a tag that breaks, a source that fails at each of its reads, and
one that counts the bytes asked. No file of a person's.

## Open

| Open | Settled by |
|---|---|
| The audio key, its points and its grid, a track's and a disc's number, and whether the tags say live or explicit. A year is to be its text's first four digits, and an MP3's depth 0 | [the stored scan](scan.md), which needs them |
| A file with no byte of audio whose header names no fault, as a FLAC of a header alone, is taken: `refusalOf` has no word for it | the same |
| A file's sort names (`TSOT` and the like) are not read, so a list sorts by the text shown | [the sort key](sort-key.md) |
