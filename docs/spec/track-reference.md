# A reference to a track

Status: Built.
Source: `src/list/reference.zig`.

What a list's entry and [a sampler's place](samplers.md#a-place) hold, and what is sent to name a track to another machine: a track, with the file it was found
in. Title and artist stand beside it in an entry, to show when nothing of it can be opened. Which file it then opens is [track-open.md](track-open.md), which is not built.

## Implements

None: a track has no definition yet.

## Interfaces

| Part | | Present |
|---|---|---|
| `track` | the track's uid | when its library has a row for it |
| `library` | the uid of the library that gave the track | with `track` |
| `source` | where the file was: a drive by its [identity](library.md#2-which-drive-it-is), or a desktop's library by its uid; the path as bytes; the length; the stamp | always |
| `audio` | the audio key, the number of [its rule](audio-key.md), the rate, and the frames but of an MP3, [whose count is no part of its audio](library.md#1-when-two-files-hold-the-same-audio) | when it is known |
| `copy` | the drive's own copy of a served file: path, length and stamp | when there is one |

| Call | Does |
|---|---|
| `Reference.valid()` | whether it is one: each path names a file below its root, a served one has its root's name first, a copy stands beside a served file alone, and a key has the number of its rule and a rate |
| `write(w)` | its fields into [a record](records.md), from one that is valid |
| `read(r)` | its fields back, its paths views of the record's bytes. `Malformed` for what is not valid |

## Behaviour

Its fields in a record, each integer little endian, a flag one byte, and a path its length in two bytes and then its own:

| In order | Is |
|---|---|
| the source's kind | one byte: 0 a drive, 1 a desktop's library |
| of a drive | a flag and its uid, 8 bytes, when it has one; its volume serial, 4; its sectors, 8 |
| of a desktop | its library's uid, 8 bytes. The path is then the one under its `audio/`, its root's name first |
| the source | its path; its length, 8 bytes; its stamp, 4 |
| `track` | a flag; then the track's uid and its library's, 8 bytes each |
| `audio` | a flag; then the key, 8 bytes, its rule's number, 1, the rate, 4, and a flag with the frames, 8, when they are known |
| `copy` | a flag; then its path, length and stamp |

The kinds' numbers are stored, so neither is ever another. Keys made by two rules are never compared.

## Limits and budgets

A reference takes at most `Reference.fixed_bytes` and its paths.

## How it is checked

The tests in `src/list/reference.zig`: a reference reads back with each part there and absent, and cut anywhere it is refused; the most that one takes; and each
thing that is no reference.

## Open

None.
