# The model: what a library holds

[`src/model/`](../../src/model), [`src/refusal.zig`](../../src/refusal.zig). The tables
these mirror, and why they have their shape, are the desktop project's
(`../zlktr-desktop/docs/spec/schema.md`, `schema.sql`); this says what the types are here.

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

## Library data

[`model/library.zig`](../../src/model/library.zig): `Library`, `Root`, `File`, `Track`,
`Stem`, `Point`, `List`, `Tag`, `Session`, `Play`, `Note`. Each mirrors its table; a field
is the column of the same name. `Listing` is one row of a browser's screen: a track and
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

What differs from the desktop's draft, each for a stated reason:

| Field | Here | Draft | Why |
|---|---|---|---|
| `Track.tempo_micro_bpm`, `Play.tempo_micro_bpm` | `MicroBpm` | `bpm_x100` | Timing: hundredths are not enough to state a tempo; both sort alike ([open.md](../open.md), O4) |
| every colour | `Colour`, `0x00RRGGBB` in a u32 | `u24` | Display/GPU; the settings table holds the same form |
| `Play.heard_basis` | `OnAirBasis`, beside `heard_ms` | absent | Mixer: "heard" today is "the fader is not at the bottom" alone; the basis is stored so a fuller one later does not change what an old play meant |
| `Stem.stem` | `u8`, checked | `u3` | an odd-width field has no place in a record's layout |
| `Track.key` | its stored number | `Key` | the cases are undecided (O7) |
| wall times | `WallMs`, session times `SessionMs` | integers | [units.md](units.md#time) |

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
| Sync and transfer | 160.. | the desktop's `api.md` |
| The protocol | 192.. | the 9P codec ([ninep.md](ninep.md)); `not_paired` is an attach with no pairing that succeeded on its connection |

`no_key`, in the library's group, is an act that needs a library's key asked of a library
that carries none. The server has no words here: it speaks HTTP, and its answers are its
own.

`encrypted` is a computer's to say: a deck cannot tell an encrypted drive from another
that is not exFAT. A configuration's refusals (`not_a_setting`, `wrong_value`, a file too
long, and the rest) get a group of their own, with a word for the file's length that is
not `too_long`, when the tree's settings file is written.

Left out on purpose: xzii's lane-shaped refusals (`no_such_lane`, `lane_in_use`,
`no_path`), which change when a load names a deck and an item. Sets that are reasons and
not refusals of a request stay their own: a grid's `Why`, a settings file's.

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

## Not here yet

| Thing | Where it stands |
|---|---|
| `Points` and `Grid` as the values a deck holds | xzii's, on `main`; they move at the migration ([plan.md](../plan.md), step 7) |
| The settings table and `deck.conf` | xzii's; the table is still gaining rows. A setting's row is to carry: name, kind, default, scope (one, or one a deck), class (user or system), label, unit; a choice's options are data, each with an optional integer and unit |
| The filter grammar | the desktop's `model.md`; with the schema module |
| `Device`, `LibraryState`, `DeckState` | [device-state.md](device-state.md) |

## Gaps

| Gap |
|---|
| The item's shape, the key, the gain: provisional ([open.md](../open.md), O3, O6, O7) |
| The tag tables and the sync merge rules are the desktop's proposals, not Colin's decisions (O8) |
| No row has an owned, fixed-capacity form in code yet. It is designed ([schema.md](schema.md#bounded-work)): a type made from a table of caps the caller gives at compile time, with no slice in it, and it comes with the schema module |
| The waveform's band edges are the analysis's and are not fixed |
| A file whose rate is not a multiple of 100 has no whole number of frames a detail row; `detailRowFrames` gives null for it. The deck refuses such rates today |
