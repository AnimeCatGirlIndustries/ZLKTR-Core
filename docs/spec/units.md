# Units and identities

[`src/units.zig`](../../src/units.zig), [`src/ids.zig`](../../src/ids.zig). Integers only;
every function is a constant amount of work, reads no clock and allocates nothing. The
numbers are in [`constants.zig`](../../src/constants.zig).

## Audio

| Type | Is |
|---|---|
| `Frames` (`u64`) | a position or a length in a file's own audio, at the file's own rate. A frame is one sample a channel |

A position is never in seconds and never at an engine's rate: a file converted to another
rate has positions that are no longer its own. **What is stored and sent is always in the
file's own frames**, so a library means the same on a device that never resamples. A deck
that converts a file to its engine's rate as it loads it maps a stored position into its own frames as it loads, and
a position set on the deck back into the file's before it is stored, both through
`framesAt(frames, from_hz, to_hz)`: the nearest frame, exact in 128-bit integers. From a
file at a rate at or above the engine's, an engine frame comes back to itself through the
file's; from one below, it comes back to its nearest, which is then fixed. The engine's
rate is the deck's, a machine fact, and is passed in.

## Bytes

| Type | Is |
|---|---|
| `Span` (`offset: u64`, `len: u64`) | a run of bytes: `len` of them, the first at `offset`. Whoever gives one says what the offset is from: a file's beginning for a chunk's body, a tag, a PCM file's run of frames or the audio key's region, the region's beginning for one of the key's windows |

## Time

Three kinds. None converts to another without a stated relation, so each is a type of its
own and not an integer that can be added to another by accident.

| Type | Is | Stored | Sent |
|---|---|---|---|
| `MonoNs` | one device's monotonic clock, nanoseconds | never | only beside what relates it to the reader's clock |
| `WallMs` | milliseconds since the Unix epoch, UTC | yes, optional wherever a device with no clock may write | yes |
| `SessionMs` | milliseconds since a session began, monotonic | yes: what a deck writes | yes |

| Relation | Function |
|---|---|
| Two moments on one device | `MonoNs.since`, `MonoNs.after` |
| A moment in a session, from one device's clock | `SessionMs.of(now, began)`: held at the type's end (49 days), never wrapped |
| A moment in a session, dated | `WallMs.at(offset)`: the session's start, once a device with a clock has given it |

There is no function from `MonoNs` to `WallMs`: a deck has no wall clock, and what dates a
session is another device telling it the time.

## Musical time

| Type | Is | For |
|---|---|---|
| `Beats` (`i64`) | a musical position in micro-beats | every position in beats; `beat` is one |
| `BeatNs` (`u64`) | a tempo as nanoseconds a beat | a clock on a device's monotonic clock |
| `BeatFrames` (`u64`, 32.32) | a tempo as frames a beat of a stated audio clock | a grid, in the file's frames; a deck, in its stream's |
| `MicroBpm` (`u32`) | a tempo in millionths of a beat a minute | **derived**: a column to sort by, a screen |

What a deck plays by is a grid, or a `BeatFrames`. `MicroBpm` is exact enough to show and
to sort by, and is never synced to: a tempo in hundredths of a BPM is 78 parts a million
off at 128, 28 ms after six minutes.

| Conversion | Exact |
|---|---|
| `beatFramesFromMicroBpm`, `microBpmFromBeatFrames` | a micro-BPM written to frames a beat comes back as itself |
| `beatNsFromMicroBpm`, `microBpmFromBeatNs` | to a nanosecond of a beat: 17 micro-BPM at the fastest tempo, 0 at 128 |
| `hold` | a tempo held to the range, and whether it had to be |

| `beatFramesAt(beat_frames, from_hz, to_hz)` | a tempo in frames a beat of a file's audio as frames a beat at an engine's rate, and back; to the nearest |
| `FrameNs` (`u64`, 32.32) | a frame's length on a device's monotonic clock, **measured** as the slope of the fitted relation between an audio clock and the host clock, not the nominal rate. `frameNsFromRate(rate_hz)` gives the nominal one, for a device that has measured none yet |
| `beatFramesFromBeatNs(beat_ns, frame)`, `beatNsFromBeatFrames(beat_frames, frame)` | a tempo on the host clock as frames a beat of a measured audio clock, and back, to within a nanosecond of a beat across the tempo range. Vectors: `src/testdata/tempo.txt`, made by `tools/tempo_vectors.py` with exact fractions |

The fit that measures a clock keeps its float inside its own thread and gives a `FrameNs`
out, so nothing that crosses a thread or sits in a timeline holds a float.

A clock's tempo is never made from a `MicroBpm` that came from a `BeatNs`: it would move by
up to 17 millionths at the fastest tempo each time round. Nothing that plays or syncs goes
through `MicroBpm`.

**To change** (the data-model review's R9, as Timing decided it, 2026-11-22): `BeatNs` and
`BeatFrames` become types of their own, since each is a `u64` tempo on a different clock and
passing one for the other is wrong by a factor of thousands; nothing adds two tempos, so the
conversions take and give the types and the 128-bit arithmetic moves inside this file's
functions. `Beats` stays an alias of `i64`: it is a position that the timeline, the follow
stage and the grid add, subtract, reduce by the quantum and scale every block, and Zig
already refuses to mix it with a `u64` without a cast. `Frames`, `MicroBpm` and `Rev`
become types of their own too. Not yet done; today all six are aliases. The
audio clock's measured rate, a float, stays inside the one thread of the program that
measures it; nothing here takes one.

## Colour

`Colour`: `0x00RRGGBB` in a `u32` of its own type. sRGB as a panel shows it, with no gamma
handling. The top byte is reserved: written 0, dropped by `Colour.from`, ignored by every
reader. It is not alpha.

## Identities

| Type | Names | Made by |
|---|---|---|
| `Uid` | a row, the same in every library it is copied to: 64 random bits | whoever creates the row, from random bits the caller supplies. The library draws none |
| `AudioKey` | a file's audio ([audio-key.md](audio-key.md)) | `audio_key.compute` |
| `Rev` (`u64`) | a library's change counter | the library's one writer. Ordered within one library only |

### A controller's uid

`ids.controllerUid(address)`: SHA-256 over the context `"zlktr device uid v1"` (a constant of
this library) and the unit's Ethernet address, its six bytes in order; the uid is the
digest's first eight bytes, read little-endian. The serial number is not used, O32). The address is read by
the deck's supervisor from the boot loader's environment and never leaves the unit; the uid
does. A unit whose environment lacks the address has no uid, and says so; nothing is
invented. Vectors: `src/testdata/controller_uid.txt`, made by `tools/controller_uid_vectors.py`
apart from the code; every address in them is made up.

A desktop, a server and any device with no factory identity keep a random `Uid`.

A `Uid` as text is sixteen hexadecimal digits, most significant first, wherever one is
written: a `ctl` line, a discovery name and its `uid` pair, 9P's uname and a library's attach name. `Uid.text` writes them in lower
case. `Uid.parse` takes exactly sixteen digits of either case and nothing else: no sign,
prefix, separator or space. These two are the rule for every program; Core's own writers and readers use them.

`AudioKey.text` is the key as sixteen lower-case hexadecimal digits, most significant
first; `AudioKey.shard` is its first byte.

## Gaps

| Gap |
|---|
| A musical key's cases and their order are not chosen ([open.md](../open.md), O7) |
| A controller's uid can be searched back to its Ethernet address (the maker's three bytes are known, the rest are 24 bits); the address is in every frame the deck sends on its network anyway, and the deck's rule is about not publishing it ([open.md](../open.md), O32) |
| The grid's four functions (`beatAt`, `frameAt`, `nextBeat`, `beatFrames`) are not here yet ([plan.md](../plan.md), step 7) |
