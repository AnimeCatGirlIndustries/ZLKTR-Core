# Serato's beat grid and cues

Status: Built.
Source: `src/serato.zig`.

The two objects that Serato writes into a file's tags, decoded into Serato's own values.
[tags.md](tags.md) finds their bytes in a file, and `model.marks` turns the values into a track's
marks ([deck.md](deck.md#a-tracks-marks)).

## Implements

| Definition | Here |
|---|---|
| spec:audio/text-and-marks#hot-cues "from Serato's markers" | `markers`, with the loops |
| spec:audio/text-and-marks#grid "from Serato's beat grid" | `beatGrid` |
| spec:audio/text-and-marks#grid-whole "A beat grid is taken whole or not at all" | one that does not fit its room is refused, never cut |

## Interfaces

Numbers are big endian.

| Object | Layout |
|---|---|
| `Serato BeatGrid` | version `01 00`; a count of markers (32 bits); the markers, 8 bytes each; one byte more. Every marker but the last is a position in seconds (a 32-bit float) and the beats from it to the next marker (32 bits); the last is a position and a tempo in beats a minute (a float), which holds to the track's end |
| `Serato Markers2` | version `01 01`; base64 text, without its closing padding and broken into lines; zeros to the object's end. The text decodes to version `01 01` and entries, each a name ended by a zero, a length (32 bits) and that many bytes; an empty name ends them |
| its `CUE` entry | a zero, the index, the position in milliseconds (32 bits), a zero, the colour (3 bytes, RGB), two zeros, the name ended by a zero |
| its `LOOP` entry | a zero, the index, the start and the end in milliseconds (32 bits each); then what is not read: four bytes of `ff`, the colour in four bytes, a zero, a byte that is 1 for a locked loop, and the name ended by a zero |
| its `COLOR`, `BPMLOCK`, `FLIP` entries | passed over |

| Call | Gives |
|---|---|
| `beatGrid(bytes, out)` | the markers before the last in `out`, and the last's position and tempo; null for a grid of no markers |
| `markers(object, decoded, out)` | the cues and loops in their order in `out`; their names are slices of `decoded`, which is at least `decodedBytes(object.len)` long |

| Answer | When |
|---|---|
| `error.Malformed` | another version, a count or a length past the bytes, an entry cut short |
| `error.TooMany` | more markers or entries than `out` holds, or `decoded` too short |

## Behaviour

- The values are as stored: seconds and a tempo as 32-bit floats, milliseconds, an index, a colour.
  They are a decoder's output and never a record of this library. One function turns them into its
  integers, so the float lives in one place.
- Nothing here knows a file's rate, a tempo's range or how many points a deck has.

## Limits and budgets

One pass over the object. Every buffer is the caller's, and nothing is kept between calls: a player's
disk thread has a small stack and no allocator.

## How it is checked

[`src/testdata/serato.txt`](../../src/testdata/serato.txt), made by `tools/serato_vectors.py` from the
layouts above and apart from the Zig code: an object's bytes a line, and what a decoder gives. One
cue's body is from a file that Serato wrote, and the rest are made from the format.

The 51 cues and the 24 loops in the files that the
[serato-tags](https://github.com/Holzhaus/serato-tags) project publishes have these layouts.
`markers` itself was not run over them, and their bytes are not copied here: they are under
CC BY-SA 4.0.

## Open

| Open | Settled by |
|---|---|
| A loop's colour and name are not read | [points.md](points.md#the-row), which is to keep them. All 24 loops known have one colour, `27aae1`: whether a loop can have another is not known, nor whether later versions of Serato write the same. That project's page gives three bytes before the lock, at offsets that leave room for one; the files have one |
| `Serato Overview`, `Serato Autotags` (its tempo, its gain) and `Serato Markers_` (the older markers) are not read. By the same project Serato prefers `Markers_` to `Markers2` where a file has both | a file whose two disagree |
