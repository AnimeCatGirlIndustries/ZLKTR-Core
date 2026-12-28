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
| A file and its place | 1.. | the deck `deck/stream/disk.zig` |
| A file's format | 32.. | the same |
| A device's capacity | 64.. | the same; UI/Interaction |
| An act asked of a deck | 96.. | UI/Interaction |
| A library | 128.. | the desktop's `LibraryPresence` and `StickRefusal`. `unknown_schema` is one word for a version a device does not know, newer or older: a deck refuses both |
| Sync and transfer | 160.. | [tree.md](tree.md), [sync.md](sync.md). `not_kept` (163): a device cannot keep a play reported to it, and it is not to be asked again ([ctl.md](ctl.md)); 162 is kept for the library session's `batch_too_large` |
| The protocol | 192.. | the 9P codec ([ninep.md](ninep.md)); `not_paired` is an attach with no pairing that succeeded on its connection |

`no_key`, in the library's group, is an act that needs a library's key asked of a library
that carries none. `not_a_library` is a file opened as a library that is not one: not
SQLite's, or with another `application_id` ([schema.md](schema.md#in-code)). The server has no words here: it speaks HTTP, and its answers are its
own.

`encrypted` is a computer's to say: a deck cannot tell an encrypted drive from another
that is not exFAT. A configuration's refusals (`not_a_setting`, `wrong_value`, a file too
long, and the rest) get a group of their own, with a word for the file's length that is
not `too_long`, when the tree's settings file is written.

Left out on purpose: the deck's lane-shaped refusals (`no_such_lane`, `lane_in_use`,
`no_path`), which change when a load names a deck and an item. Sets that are reasons and
not refusals of a request stay their own: a grid's `Why`, a settings file's.

### A socket's drive, and the mappings (proposed)

Not in code. It closes "Refusals and faults" in
[library-development.md](../library-development.md#one-definition-for-each-shared-rule).

**One set.** Why what is in a deck's socket is not a drive is a `Refusal`, in the library's
group. The deck's own enum (`xz:disk/volume.zig`, `Refusal`) goes, and its
`State.refused.why` is this one.

| The deck's today | Here | Said when |
|---|---|---|
| `not_exfat` | `not_exfat` (131) | its first sector is not exFAT's: another file system, an encrypted volume, nothing |
| `unreadable` | `unreadable` (133) | its first sector could not be read |
| `not_mounted` | `not_mounted`, **new, 139** | it holds exFAT and could not be mounted |

No number that is there moves; the two that are there say in the code that they are a socket's
drive's too. A device that does not know the new word takes it as any word
it does not know (`fromWord` gives null).

**The screen and the log say what they say today.** INFO's row prints a refusal as a deck's
band does, its word in capitals with the parts spaced: `NOT EXFAT`, `UNREADABLE`, `NOT
MOUNTED`, the three texts it has now, by the band's own function (`reason` in `scene/decks.zig`), which moves
to `refusal.zig` with room for the longest word there is (`max_word_bytes`), in place of a table. The
disk thread's line prints the tag, which keeps its name. What is lost is the compiler's word
that a drive is refused for one of three reasons only; the machine's tests hold each
transition to its reason.

**Each step has one mapping, where its input is known.**

| From | To | Where | |
|---|---|---|---|
| a kernel's error | a file op's `Fault` | `xz:files/Files.zig`, `fault` | stays: Linux's numbers are the deck's |
| a far end's `Refusal` | a `Fault` | `files.peer.faultOf` | done |
| a file's format error | a `Refusal` | `audio.refusal` | done |
| a `Fault` | the `Refusal` of a load | `xz:disk/Loader.zig`, at the step that failed | stays: `open_failed`, `read_failed` or `no_stick` says which step, and a `Fault` alone does not know it |
| Desktop's own system errors | a `Refusal` | `dt:src/app/net/Serve.zig`, at the act that failed | stays: Desktop makes no `Fault`, so it has no copy of a mapping |

One gap beside them: when a file does not open, for a load or again for a refill, the loader
drops the fault. Its log says it in both, as it does a failed read's. The screen's word for
the load stays `open_failed`.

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
grid that holds checks nothing: anchors rising in frame and in beat inside the track, and
every tempo some tempo, a beat of 1 to 2^24 frames (`constants.grid`) between each two
anchors, in the tail and for a tempo alone, which is what bounds the readers' arithmetic. A
reader given a frame no track has holds its answer at its type's end and never overflows. `Anchors.beatAt`, `frameAt` and `beatFrames` are exact in
128-bit integers. Moved from the deck with only what its running program used: no publishing
table (`rt.Published`), no float, no next-beat search, no stated-bar flag. A grid is about
3 KiB and is placed, never put on a small stack.

## Points

[`model/points.zig`](../../src/model/points.zig). A track's defined points as one value: the
cue, eight hot cues, eight loops, and a word of which are defined, 212 bytes with no
optional in it. `set` and `setLoop` refuse what is no point by name; `put` takes a library
row's typed shape (`Point.where()`), so a row and the set meet in one place; `count` and
`positions` give what a deck keeps resident; `clear` takes a point out ([below](#a-cleared-point-and-a-loop-of-beats)).
Jumping to a point is the deck's.

### A cleared point, and a loop of beats

The two things of cues and loops both programs do over a track's stored points. What a
press does on a deck (CUE held, a loop playing round, a key refused given the transport
and the platter) is the deck's, in its arena's frames; it converts to and from these, the
file's own frames, through `units.framesAt` at its edge (zlktr-xz's
`docs/components/deck/spec/engine.md`, "Proposed: cues and loops"). The desktop makes the
same edits when it edits what a deck will play.

**A point cleared.** `Points.clear(which)`, `Which = union(enum) { cue, hot_cue: u8, loop: u8 }`.

| Case | Does |
|---|---|
| The point is defined | it is not, from then: its bit is cleared and its value set to 0, so two sets that define the same points are equal as values |
| The point is not defined | nothing: clearing is idempotent |
| A hot cue or a loop past the set's count | `NoSuchPoint` |

`Id` (a point that is one position) stays for `set`; `Which` names a loop as well, since a
loop is cleared whole.

**A loop of beats.** `Grid.loopOf(from, beats, length) LoopError!points.Loop`, in
[`model/grid.zig`](../../src/model/grid.zig), `LoopError = error{ NoBeats, OutOfTrack, EmptyLoop }`.
`beats` is a length in micro-beats (`units.beat` is one), so a part of a beat is a length.

| Case | Gives |
|---|---|
| `grid` | `in` is `from`; `out` is the first frame at which the track's beat is at least `beatAt(from)` and `beats` (`Anchors.frameAt`): the loop begins where it was asked, on a beat or not, and across a change of tempo it is that many of the grid's beats long |
| `tempo` | `in` is `from`; `out` is the first frame that many of the tempo's beats after it: a tempo alone has a beat's length and no beat's place |
| `none` | `NoBeats`: a loop of beats needs a beat's length |
| `beats` is 0 or less | `EmptyLoop` |
| `from` at or past `length`, or `out` past it | `OutOfTrack`: never cut short at the track's end |

A loop is never shorter than a frame.

**The tempo at a frame.** `Grid.beatFramesAt(frame) ?BeatFrames` is a beat's length where
the frame is: the grid's in that stretch, a tempo alone the whole track's, null with `none`.
What a screen says of a deck's tempo in beats a minute is this, through
`units.microBpmFromBeatFrames`.

**What length a loop is.** `Grid.beatsIn(loop) ?Beats` is the beats a stretch of the track
holds, rounded down, null with `none`. `Grid.expOf(loop, length) ?i8` is the power of two
of beats a loop is long, when it is one: the loop of two to that power beats from its start
(`loopOf`) ends within a frame of its end. Within a frame, since a loop made from two
beats' frames (each the first frame that has reached its beat) can end a frame from the one
`loopOf` reckons from the start's own beat. `beatsOf(exp) ?Beats` is two to the power `exp`
beats, for `constants.grid.loop_min_exp` to `loop_max_exp`: a 64th of a beat, the least a
whole count of micro-beats gives, to 65,536 beats. A deck reads a loop's length this way and
keeps none ([deck.md](deck.md#beat-loops)).

**A beat's frame.** `Grid.beatNear(frame, length) ?Frames` is the frame of the grid's beat
nearest a frame, where a point set on the beat is put; `Grid.beatFrom(frame, length) ?Frames`
the frame of the first beat at or after it, the beat a deck there is coming to, a deck on a
beat's frame being on it. Both null with no beat's place (`none`, `tempo`) and when the beat
is past the track's end; a beat before the file's first frame has no frame, and the one
after it is taken.

**A jump of beats.** `Grid.frameOn(frame, beats) JumpError!Frames` is the frame `beats` on
from a frame, or back when `beats` is negative, to the nearest frame. Where the tempo does
not change on the way (one stretch of a grid, or a tempo alone) it is the same count of
frames from every frame and both ways, exactly, so a jump on and a jump back return to the
frame they began on, however many are made. Across a change of tempo it is that many of
the grid's beats, the beat at the frame carried to 2^-16 of a micro-beat
(`Anchors.frameOn`). It is not a loop's end: `loopOf` ends on the first frame at which the
beat is reached, a frame later at the most. `NoBeats` with `none`; `BeforeStart` when it
would land before the file's first frame. The track's end is the caller's to hold it to.

All are integers only, exact in the 128-bit `beatAt` and `frameAt`; `clear` is a constant
amount of work, `loopOf` two searches of at most `max_anchors` anchors, `expOf` a bounded
count of steps and at most one `loopOf`; none allocates. Checked in `model/points.zig` (each
kind cleared, defined and not, past the count, and the value after a set and a clear) and
`model/grid.zig` (one tempo from a beat, from between two and from before the first anchor;
across a change of tempo; a part of a beat; a tempo alone; `none`, no beats, past the end
and ending on it; every power's own loop known for it, one made of two beats' frames, and
none for any other), in the deck's 32-bit build as well.

## Marks

[`model/marks.zig`](../../src/model/marks.zig). A track's points and its grid as one value,
`Marks`, what a deck holds of its track beside the audio; made from Serato's markers and
beat grid (`pointsOf`, `gridOf`), read from a file's tags in one call (`read`) and
converted to another rate's frames (`Marks.at`). Its rules are
[deck.md](deck.md#a-tracks-marks)'s.

**A point kept out of a fill.** `Points.fill(from, keep)` takes each point not defined here
that `from` defines and that is not one of `keep` (a bit a point, `Points.bit`). A deck
uses it to take its file's marks around the points it has set or cleared
([deck.md](deck.md), "The track's marks"); the marks of a file say nothing of a deck.

## Not here yet

| Thing | Where it stands |
|---|---|
| The settings table | the deck's; the table is still gaining rows. The file's codec is here ([config-file.md](config-file.md)), over a program's table. A setting's row is to carry: name, kind, default, scope (one, or one a deck), class (user or system), label, unit; a choice's options are data, each with an optional integer and unit |
| `Device`, `LibraryState`, `DeckState` | [device-state.md](device-state.md) |

## Gaps

| Gap |
|---|
| The item's shape and the key: provisional ([open.md](../open.md), O3, O7) |
| The tag tables and the sync merge rules are the desktop's proposals, not approved policys (O8) |
| The filter grammar's parser and its bounds: the longest expression, the deepest tree, and whether `~` (contains) can run along an index, which it cannot on a deck |
| No row has an owned, fixed-capacity form in code yet. It is designed ([schema.md](schema.md#bounded-work)): a type made from a table of caps the caller gives at compile time, with no slice in it, and it comes with the schema module |
| The waveform's band edges are the analysis's and are not fixed |
| A file whose rate is not a multiple of 100 has no whole number of frames a detail row; `detailRowFrames` gives null for it. The deck refuses such rates today |
