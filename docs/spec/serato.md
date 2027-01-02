# Serato's beat grid and cues

[`src/serato.zig`](../../src/serato.zig). What turns Serato's values into the model's (frames, a grid, points) is
`model.marks` ([deck.md](deck.md#a-tracks-marks)), one function for every program;
this file holds Serato's values as stored. [tags.md](tags.md) finds the objects' bytes in
a file.

## The objects

Numbers are big endian.

| Object | Layout |
|---|---|
| `Serato BeatGrid` | version `01 00`; a count of markers (32 bits); the markers, 8 bytes each; one byte more. Every marker but the last is a position in seconds (a 32-bit float) and the beats from it to the next marker (32 bits); the last is a position and a tempo in beats a minute (a float), which holds to the track's end |
| `Serato Markers2` | version `01 01`; base64 text, without its closing padding and broken into lines; zeros to the object's end. The text decodes to version `01 01` and entries, each a name ended by a zero, a length (32 bits) and that many bytes; an empty name ends them |
| its `CUE` entry | a zero, the index, the position in milliseconds (32 bits), a zero, the colour (3 bytes, RGB), two zeros, the name ended by a zero |
| its `LOOP` entry | a zero, the index, the start and the end in milliseconds (32 bits each); what follows (a colour, a lock, a name) is not read |
| its `COLOR`, `BPMLOCK`, `FLIP` entries | passed over |

## The calls

| Call | Gives |
|---|---|
| `beatGrid(bytes, out)` | a `BeatGrid`: the markers before the last in `out`, and the last's position and tempo; null for a grid of no markers |
| `markers(object, decoded, out)` | the cues and loops in their order in `out`; the names are slices of `decoded`, which holds the decoded text and is at least `decodedBytes(object.len)` long |

| Answer | When |
|---|---|
| `error.Malformed` | another version, a count or a length past the bytes, an entry cut short |
| `error.TooMany` | more markers or entries than `out` holds, or `decoded` too short: refused, never cut |

## Rules

| Rule | Because |
|---|---|
| Serato's values as stored: seconds and the tempo as 32-bit floats, milliseconds, an index, an RGB colour | they are a decoder's output and never one of this library's records; a program turns each into its integers in one function of its own, so the float lives in one place |
| No rate, no frames, no tempo range here | they are a program's: the deck's file rate, its grid's limits and its points' slots |
| Every buffer the caller's; nothing kept between calls | the deck's disk thread has a small stack and no allocator |

## How it is checked

[`src/testdata/serato.txt`](../../src/testdata/serato.txt), made by
`tools/serato_vectors.py` from the layouts above and apart from the Zig code: each line an
object's bytes and what a decoder gives. One cue's body is taken from a real file Serato
wrote; the rest are made from the format.

## Gaps

| Gap |
|---|
| A loop's bytes after its end are not decoded, so a loop from a tag has no colour and no name. They are: four bytes of `ff`; the colour, four bytes, `00 27 aa e1` for `27aae1`; a zero; a byte that is 1 for a locked loop and else 0; the name, ended by a zero. So are all 24 loops (21 different ones) in the files that Serato wrote and the [serato-tags](https://github.com/Holzhaus/serato-tags) project publishes. The version in those files is 2.1, which the project takes to be Serato's, but for the three loops in a FLAC file, where it reads 0.1. Its [page](https://github.com/Holzhaus/serato-tags/blob/main/docs/serato_markers2.md) says three bytes and not one before the lock, at offsets that leave room for one. All 24 have that one colour: whether a loop can have another is not known, nor whether later versions write the same |
| In the vectors only one entry comes from a real file. The 51 cues (45 different ones) in the files that project publishes have the layout above. Their bytes are not copied here: they are under CC BY-SA 4.0. `markers` itself was not run over them |
| `Serato Overview`, `Serato Autotags` (its tempo, its gain) and `Serato Markers_` (the older markers) are not read. The same project says that Serato prefers `Markers_` to `Markers2` where a file has both |
