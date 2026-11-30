# The model: what a library holds

[`src/model/`](../../src/model), [`src/refusal.zig`](../../src/refusal.zig). The tables
these mirror, and why they have their shape, are [tables.md](tables.md) and
[schema.sql](schema.sql); this says what the types are here.

## Stored enums

[`model/enums.zig`](../../src/model/enums.zig). Each has an explicit number a case. A case
is never renumbered and a number never reused; a new case takes the next number; one test
pins every case. A number read from a drive or a wire becomes an enum through
`fromStored`, which gives null for one this build does not know.

| Enum | Cases |
|---|---|
| `LibraryKind` | local, drive, remote (a server's: rows and checksums, no audio) |
| `ItemKind` (provisional) | stem_set, deck_program |
| `Container` | wav, aiff, flac, mp3, m4a |
| `Encoding` | pcm, flac, mp3, aac, alac |
| `Analysis` | none, partial, complete |
| `PointKind` | cue, hot_cue, loop |
| `GridState` | none, tempo, grid |
| `ListKind` | folder, playlist, filter |
| `NoteTarget` | track, session, play, list |
| `DeviceKind` | desktop, xdj_xz, server. Grows by a case |
| `Content` | unknown, clean, explicit |
| `VariationKind` | original, remix, edit, instrumental, acapella, stems, other. The order is the rank's |
| `Rating` | unrated, one to five |
| `Rotation` | cold, one to three |
| `SortColumn` | title, artist, album, genre, tempo, key, rating, added, play_count, last_played |
| `Hide`, `Hidden` | played, variations, explicit; a set of them |
| `KeyAlgorithm` | ed25519 (1). The algorithm of a library's public key, stored before its bytes; a library with no key stores neither |
| `OnAir` | unknown, yes, no |
| `OnAirBasis` | none, fader_up, direct (no mixer between the deck and the outputs: a deck that plays is heard) |

A sort is a `SortColumn` and a direction: data, so a browser has no fixed list of sorts.

### Hiding

What the DJ has switched off in the browser: a `Hidden`, a set of `Hide`, held as a setting
(`browse.hide`, in `deck.conf`'s table, so it travels with the drive) and sent with a query.
Nothing is deleted or changed by it. Each is a predicate along the sort's index.

| Case | Hides | Predicate |
|---|---|---|
| `played` | tracks with a counted play in the running session | on the deck, a set held in memory for the session |
| `variations` | every member of a variation group but the best-ranked one still showing | `variation_rank = 0` |
| `explicit` | tracks marked explicit: "clean only" | `content <> explicit` |
| `variations` and `explicit` | a group whose best member is explicit shows its best clean one | not explicit, and no member of its group that is not explicit has a lower rank: one short range of `track_variation` a row |

## Library data

[`model/library.zig`](../../src/model/library.zig): `Library`, `Root`, `File`, `Track`,
`Stem`, `Point`, `List`, `Tag`, `Session`, `Play`, `Note`. Each mirrors its table; a field
is the column of the same name, and a reference names its row by `uid` (a file by
`audio_key`) where the column holds the row's `id` in the file ([tables.md](tables.md#what-identifies-what)). `Listing` is one row of a browser's screen: a track and
what is worked out as it is read.

**These are views.** Every `[]const u8` in a row is borrowed from whoever produced the row
(a record being decoded, a statement being stepped) and is valid until that producer's
buffer is reused or its statement stepped. A row owns nothing and frees nothing; to keep
one, copy what it points to. A row never goes in a ring or a published value: what
crosses threads is a fixed-size value with no slice in it. Text is UTF-8 bytes; a path is
bytes, compared as bytes.

| Function | Says |
|---|---|
| `File.quality` | how good the encoding is: any lossless file above any lossy one |
| `Stem.valid` | the index is one of the set's |
| `Point.valid(length)` | the point is one of the 26, inside its track, a loop's end after its start, its swatch one of the palette's |

Where a field's type says more than its column, each for a stated reason:

| Field | Type | Column | Why |
|---|---|---|---|
| every colour | `Colour`, `0x00RRGGBB` in a u32 | `INTEGER` | Display/GPU; the settings table holds the same form |
| `Play.heard_basis` | `OnAirBasis`, beside `heard_ms` | `INTEGER NOT NULL`, `none` when nothing was judged | Mixer: "heard" today is "the fader is not at the bottom" alone; the basis is stored so a fuller one later does not change what an old play meant |
| `Stem.stem` | `u8`, checked | `INTEGER`, 0 to 7 | an odd-width field has no place in a record's layout |
| `Track.key` | its stored number | `INTEGER` | the cases are undecided (O7) |
| wall times | `WallMs`, session times `SessionMs` | `INTEGER` | [units.md](units.md#time) |
| references | `Uid`, or `AudioKey` for a file | the row's `id` in the file | `id` never leaves the file ([tables.md](tables.md#what-identifies-what)) |

## A library with no audio

The server holds a library of kind `remote`: its rows and its files' checksums, and no
file. So nothing in the model may assume that a library's audio can be read where its
rows are:

| Rule | |
|---|---|
| A `File` row is a description, not a promise of bytes | `audio_key` and the content hash identify it; whether its bytes are reachable is the holder's state, not the row's |
| A track is named by library and track `uid`, never by a path | already the rule for a drive in another device |
| What needs audio (a load, a preview, analysis, a transfer's source) is refused by a library that has none | by name: `no_audio` |
| What needs no audio works alike on every kind | lists, tags, sessions, plays, notes, sync of rows, matching by `audio_key` |

## Refusals

[`refusal.zig`](../../src/refusal.zig): `Refusal`, the one closed set for everything
asked of a device and refused. A refusal's word is its tag's name: what a log line says
and what 9P's `error` reply carries, so the two ends say one thing.

| Group | Numbers | From |
|---|---|---|
| A file and its place | 1.. | xzii `deck/stream/disk.zig` |
| A file's format | 32.. | the same |
| A device's capacity | 64.. | the same; UI/Interaction |
| An act asked of a deck | 96.. | UI/Interaction |
| A library | 128.. | the desktop's `LibraryPresence` and `StickRefusal`. `unknown_schema` is one word for a version a device does not know, newer or older: a deck refuses both |
| Sync and transfer | 160.. | [tree.md](tree.md), [sync.md](sync.md) |
| The protocol | 192.. | the 9P codec ([ninep.md](ninep.md)); `not_paired` is an attach with no pairing that succeeded on its connection |

`no_key`, in the library's group, is an act that needs a library's key asked of a library
that carries none. `not_a_library` is a file opened as a library that is not one: not
SQLite's, or with another `application_id` ([schema.md](schema.md#in-code)). The server has no words here: it speaks HTTP, and its answers are its
own.

`encrypted` is a computer's to say: a deck cannot tell an encrypted drive from another
that is not exFAT. A configuration's refusals (`not_a_setting`, `wrong_value`, a file too
long, and the rest) get a group of their own, with a word for the file's length that is
not `too_long`, when the tree's settings file is written.

Left out on purpose: xzii's lane-shaped refusals (`no_such_lane`, `lane_in_use`,
`no_path`), which change when a load names a deck and an item. Sets that are reasons and
not refusals of a request stay their own: a grid's `Why`, a settings file's.

## The filter grammar

A filter view's text ([tables.md](tables.md#lists-and-filter-views)). One grammar, one
parser, here; not yet in code.

```
filter  = term { ("and" | "or") term }
term    = ["not"] ( field op value | field value ".." value | "tag" ":" name | "in" ":" list-name | "(" filter ")" )
field   = title | artist | album | genre | label | bpm | key | rating | year | added | plays | last_played | rotation | kind
op      = "=" | "!=" | "<" | "<=" | ">" | ">=" | "~"          # "~" is contains
```

`bpm 122..128 and rating >= 4 and not tag:warmup` parses to a tree of `Filter.Node` (a
tagged union: `compare`, `range`, `tag`, `in_list`, `not`, `all`, `any`), which one
function turns into a `WHERE` clause with its parameters and the index it runs along. A
`bpm` is typed in beats a minute and read into `MicroBpm` with integer arithmetic and no
float, as a tag's tempo is ([tags.md](tags.md)): digits, an optional point and up to six
decimals, so `bpm 122.5..124` parses. The desktop evaluates a filter live; a deck reads its matches
as rows ([tables.md](tables.md#lists-and-filter-views)).

## Waveforms

[`model/waveform.zig`](../../src/model/waveform.zig). One column format for every
waveform: `Column`, four bytes in a file and in memory alike: `peak` (the largest
absolute sample) and `low`, `mid`, `high` (band energies), each 0 to 255.

| Waveform | Columns | Is |
|---|---|---|
| `Overview` | 1,024 | the whole track, whatever its length |
| `Row` | 256 | one row of a browser. The desktop's view |
| Detail | 100 rows a second of the track's own audio | a deck's scrolling picture. A row is the file's rate over 100, in frames (`detailRowFrames`): 441 at 44,100 Hz, 480 at 48,000. Stored in chunks of 1,024 rows (provisional). How many pixels a row takes is a screen's |

A screen's own sizes (the strip a deck draws, the jog's ring) are that screen's:
consumers resample.

## The palette

A palette is an ordered table of named roles, each a colour. The roles are data: settings
rows a device reads, never a list here. Two things are shared, and only these: there are
16 swatches, and a point's `swatch` *n* is the role `swatch_<n>` of the palette in force.

## The grid

[`model/grid.zig`](../../src/model/grid.zig). A track's beat grid as a union over its
state: `none` carries why (a load's reason, never stored), `tempo` carries one tempo, and
`grid` carries `Anchors`: at most 256, their frames and their beats as two arrays, a tail
tempo, and the bar's first beat. `Grid.holds(length)` is the one check, so a reader of a
grid that holds checks nothing. `Anchors.beatAt`, `frameAt` and `beatFrames` are exact in
128-bit integers. Moved from xzii with only what its running program used: no publishing
table (`rt.Published`), no float, no next-beat search, no stated-bar flag. A grid is about
3 KiB and is placed, never put on a small stack.

## Points

[`model/points.zig`](../../src/model/points.zig). A track's defined points as one value: the
cue, eight hot cues, eight loops, and a word of which are defined, 212 bytes with no
optional in it. `set` and `setLoop` refuse what is no point by name; `put` takes a library
row's typed shape (`Point.where()`), so a row and the set meet in one place; `count` and
`positions` give what a deck keeps resident. Jumping to a point and clearing one ran nowhere
in xzii and come with the engine.

### Proposed: a cleared point, and a loop of beats

**Proposed** ([design.md](../design.md), "How a piece arrives"): the two things of cues and
loops both programs need over a track's stored points, designed with zlktr-xz's cues and
loops line. What a press does on a deck (CUE held, a loop playing round, a key refused
given the transport and the platter) is the deck's, in its arena's frames; it converts
to and from these, the file's own frames, through `units.framesAt` at its edge (zlktr-xz's
`docs/components/deck/spec/engine.md`, "Proposed: cues and loops"). The desktop makes the
same edits when it edits what a deck will play.

**A point cleared.** `Points.clear(which)`, where `which` is a union over the points:

```zig
pub const Which = union(enum) { cue, hot_cue: u8, loop: u8 };
pub fn clear(self: *Points, which: Which) Error!void
```

| Case | Does |
|---|---|
| The point is defined | it is not, from then: its bit is cleared and its value set to 0, so two sets with the same points defined are equal as values |
| The point is not defined | nothing; no error: clearing is idempotent |
| A hot cue or a loop past the set's count | `NoSuchPoint` |

`Id` (a point that is one position) stays as it is for `set`; `Which` names a loop as well,
since a loop is cleared whole. Setting the cue and setting a loop are `set` and `setLoop`,
already here.

**A loop of beats.** `Grid.loopOf(from, beats, length)`: a loop of `beats` whole beats
starting at the frame `from`, by the track's grid, in a track `length` frames long.

```zig
pub const LoopError = error{ NoBeats, OutOfTrack, EmptyLoop };
pub fn loopOf(self: *const Grid, from: Frames, beats: u32, length: Frames) LoopError!points.Loop
```

| Case | Gives |
|---|---|
| `grid` | `in` is `from`; `out` is the first frame at which the track's beat is at least `beatAt(from) + beats` beats (`Anchors.frameAt`), so a loop across a change of tempo is that many of the grid's beats long, and the loop begins where it was asked, not on a beat |
| `none` or `tempo` | `NoBeats`: a loop of beats needs every beat's place. A tempo alone would give a length, but a deck's beat loop is refused with no grid (the controls' line and the deck's agree), so the two programs refuse alike |
| `beats` is 0 | `EmptyLoop` |
| `out` past `length` | `OutOfTrack`: never cut short at the track's end |
| `from` at or past `length` | `OutOfTrack` |

| Rule ([design.md](../design.md)) | How |
|---|---|
| No float; exact on 32 bits | beats and frames are integers; `beatAt` and `frameAt` are exact in 128-bit integers already |
| A constant bound | `clear` is constant; `loopOf` is two searches of at most `max_anchors` anchors each (`beatAt`, `frameAt`), as each is today |
| No allocation | none; both work on the caller's value |

How it is checked, when built: `clear` on each kind, defined and not, past the count, and
two sets equal after a set and a clear; `loopOf` on a grid of one tempo (four beats is four
beats' frames), across an anchor where the tempo changes, from a frame between two beats,
at the track's end, with `none`, `tempo` and 0 beats, each in the deck's 32-bit build.

## Not here yet

| Thing | Where it stands |
|---|---|
| The settings table | xzii's; the table is still gaining rows. The file's codec is here ([config-file.md](config-file.md)), over a program's table. A setting's row is to carry: name, kind, default, scope (one, or one a deck), class (user or system), label, unit; a choice's options are data, each with an optional integer and unit |
| `Device`, `LibraryState`, `DeckState` | [device-state.md](device-state.md) |

## Gaps

| Gap |
|---|
| The item's shape and the key: provisional ([open.md](../open.md), O3, O7) |
| The tag tables and the sync merge rules are the desktop's proposals, not Colin's decisions (O8) |
| The filter grammar's parser and its bounds: the longest expression, the deepest tree, and whether `~` (contains) can run along an index, which it cannot on a deck |
| No row has an owned, fixed-capacity form in code yet. It is designed ([schema.md](schema.md#bounded-work)): a type made from a table of caps the caller gives at compile time, with no slice in it, and it comes with the schema module |
| The waveform's band edges are the analysis's and are not fixed |
| A file whose rate is not a multiple of 100 has no whole number of frames a detail row; `detailRowFrames` gives null for it. The deck refuses such rates today |
