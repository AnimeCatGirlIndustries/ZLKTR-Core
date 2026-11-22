# An audio file's tags

[`src/tags.zig`](../../src/tags.zig). Moved from xzii (its `deck/library/tags.zig`), where
the deck program reads a track's beat grid and points from them; xzii's copy is deleted
when xzii takes this one.

## What it reads

| Container | Where the tags are | Read |
|---|---|---|
| WAV (RIFF) | one ID3v2 tag in a chunk named `id3 ` or `ID3 `, usually after the audio | the chunk found by walking the chunks by their lengths, at most `max_chunks` |
| AIFF (FORM) | one ID3v2 tag in a chunk named `ID3 ` | the same, big endian |
| FLAC | comments, `KEY=value`, in its Vorbis comment block | the block found by walking the metadata blocks |

An ID3v2 tag of version 3 or 4 is a header and then frames, each an identifier, a length
and a body; at most `max_frames` are looked at. A tag of another version is no tag; an
unsynchronised one, or a frame that runs past the tag, is `Malformed`.

| Call | Gives |
|---|---|
| `readObject(source, which, out)` | one of Serato's objects (`Serato BeatGrid`, `Serato Markers2`) as its bytes: from an ID3 `GEOB` frame of that description, or from a FLAC comment (`SERATO_BEATGRID`, `SERATO_MARKERS_V2`) whose value is base64 of a `GEOB`-like body. The same bytes from either container |
| `tempo(source)` | the tag's tempo in beats a minute: ID3's `TBPM`, a FLAC's `BPM` |
| `id3Chunk`, `Frames`, `object`, `text`, `base64` | the pieces the two are made of |
| `build` | writers of the same containers, for tests here and in consumers |

## Rules

| Rule | Because |
|---|---|
| Bytes only through the caller's `readAt(offset, buffer) error{ReadFailed}!usize`; nothing is kept between calls | a reader runs on the deck's disk thread over a stick, and on the desktop over a file; neither shares a file handle with it |
| A header at a time: a frame's body is read only when it is the one wanted | a tag can hold megabytes of artwork |
| Every walk is bounded (`max_chunks`, `max_frames`) and every buffer is the caller's | the deck's disk thread has a small stack and no allocator |

## Gaps

| Gap |
|---|
| `max_chunks` and `max_frames` are declared in `src/tags.zig`, not yet in `src/constants.zig` |
| The tests build their files in memory with `build`; no file from a real program is among them yet. A WAV, an AIFF and a FLAC tagged by Serato itself, as data under `src/testdata/`, would close it |
| MP3's tags (ID3v2 at the start, ID3v1 and APE at the end) are not read: no zlktr program plays MP3 yet |
