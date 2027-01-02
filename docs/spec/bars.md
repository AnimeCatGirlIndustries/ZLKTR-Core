# A time signature, and a track's bars

Status: Built.
Source: `src/timing/signature.zig`, `src/timing/sections.zig`.

What a bar is, where in one a beat lies, and where a track's signatures begin. Whole numbers only.

## Implements

| Definition | Here |
|---|---|
| spec:conventions#signature, spec:conventions#bar | `Signature` |
| spec:conventions#beat | `units_a_beat`, for a grid whose beat is more than one unit |
| spec:conventions#the-one | `One`, and `Section.from` |
| spec:conventions#four-four "With nothing else given a track is in 4/4" | `Sections.taken` |
| spec:conventions#signature-changes "every signature begins a bar" | `Sections` |

## Interfaces

### A signature

A beat is what a grid and a clock count, and a tempo is beats a minute. A signature groups beats and
changes no tempo.

| Field | Is | 4/4 | 6/8 in two | 7/8 |
|---|---|---|---|---|
| `count` | the units in a bar, the upper number | 4 | 6 | 7 |
| `unit` | the note a unit is, the lower number | 4 | 8 | 8 |
| `units_a_beat` | how many units one counted beat is | 1 | 3 | 2 |
| `groups` | how they are felt, each group's size in order | none | 3, 3 | 2, 2, 3 |
| `bar()` | the bar's length in beats | 4 | 2 | 3.5 |

`holds()` is the one check: a count of 1 to 32, a unit that is a note down to a 32nd, a bar of a whole
number of micro-beats, and groups that add up to the bar or none. The other functions are for one that
holds.

`place(in_bar)` says which unit and which beat a place in the bar is in, each with the part gone by in
2^-16. The two differ where a beat is more than one unit. In a bar that is no whole number of beats the
last beat is cut short.

`Bar` is where in the bars a beat is, of a track or of a clock: the bar's number, the place in it, the
signature in force and `One`, who says where the bars begin: a person set it, a file, a library or a
clock's sender states it, an analysis found it, or nothing says it and beat 0 is taken.
[A beat pulse](scene.md#the-beat-pulse) is drawn from it and how far the sound goes in one refresh.

### A track's sections

A grid holds `Sections`, 1 to 16 of them (a first value), in the order they begin. Each is 24 bytes, in
the form it is stored in, little endian, and has no padding but the bytes named.

| Field | Is |
|---|---|
| `from` | where its first bar begins, in micro-beats of the grid, signed |
| `signature` | `count`, `unit`, `units_a_beat` and 8 of `groups`, a byte each |
| `one` | who says so, a byte: 0 set, 1 stated, 2 found, 3 taken |
| `sure` | how sure an analysis is of a one it found, of 255; 0 for any other |
| `reserved` | 3 bytes, 0 |

`Sections.of` makes them of a list, `holds()` checks them, and `barAt(beat)` gives the `Bar`, for
sections that hold.

## Behaviour

| Case | |
|---|---|
| Nothing says where the bars are | one section, taken: 4/4 from beat 0 as the grid numbers it |
| Before the first section | the first is carried back, its bars numbered below 0 |
| A section that begins before the bar before it is whole | cuts that bar short. It begins a bar |
| More than 16 | `Sections.of` refuses them, `TooMany`. What is kept where one source or several give more is [library.md](library.md#what-is-found-in-a-tracks-audio)'s |
| The track's frames are moved, or its first anchors lost, as in a file that begins later | the sections stay as they are and are at the same sound, as they are counted in beats |

`Sections.holds()` is the one check, of stored bytes too, made by [`Grid.holds`](grid.md). It refuses a
`one` that is none of the four, and a reserved byte that is not 0.

Which sections a track has, of a person's, a library's and the analysis's, is
[library.md](library.md#what-is-found-in-a-tracks-audio)'s.

## Limits and budgets

| Limit | Value | Kind |
|---|---|---|
| units a bar; the shortest note; groups | 32; a 32nd; 8 (`signature`) | a format fact |
| sections | 16 (`grid.max_sections`) | a first value |
| a section | 24 bytes | a format fact |

Nothing is allocated.

## How it is checked

The tests beside the code:

- a bar's length in beats, in 4/4, 3/4, 6/8 and 7/8
- what is no signature
- the unit and the beat of a place
- every unit of a bar as long as the next to a micro-beat
- the stored bytes
- what is no list of sections
- every unit of bars in 4/4, 3/4, 6/8 and 7/8
- a track that changes signature in mid-bar
- before the first section
- a beat no track has
- in `src/model/grid.zig`: a frame's place in the bars, and a grid whose first stretch gives way

## Open

None.
