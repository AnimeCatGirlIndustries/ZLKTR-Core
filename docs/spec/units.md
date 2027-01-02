# Units and identities

Status: Built.
Source: `src/units.zig`, `src/ids.zig`.

The types of what every program counts in and names things by. What each counts, and why, is in the
[conventions](../../../docs/specs/conventions.md); who a machine is, in
[identity](../../../docs/specs/system/identity.md).

## Implements

| Definition | Here |
|---|---|
| spec:conventions#file-frames "counts of frames of the file's own audio, at the file's own rate" | `Frames` |
| spec:conventions#engine-frames "each to the nearest frame and exactly, in whole numbers" | `framesAt`. The deck's rate is its program's, and is passed in |
| spec:conventions#time-own, spec:conventions#time-wall | `MonoNs` and `WallMs`, each a type of its own and no integer that can be added to the other by accident |
| spec:conventions#beats "a count of millionths of a beat" | `Beats` |
| spec:conventions#frames-a-beat "a tempo as frames a beat of a stated audio clock" | `BeatFrames` |
| spec:conventions#bpm-returns "written as frames a beat comes back as itself" | `beatFramesFromMicroBpm`, `microBpmFromBeatFrames` |
| spec:conventions#colour "It carries no alpha" | `Colour` |
| spec:system/identity#read-strictly "Sixteen digits, in capitals or not, are a uid" | `Uid.parse` |
| spec:system/identity#never-told "The address is never sent as an identity" | `controllerUid` gives the uid alone |

## Interfaces

### Audio

| | |
|---|---|
| `Frames` | `u64` |
| `framesAt(frames, from_hz, to_hz)` | the nearest frame, a half rounded up, exact in 128-bit integers. Neither rate is 0 |
| `Span` | `offset` and `len`, both `u64`: a run of bytes. Whoever gives one says what the offset is from |

### Time

| | |
|---|---|
| `MonoNs` | nanoseconds of one machine's monotonic clock. `since` is 0 when asked backwards; `after` stops at the largest |
| `WallMs` | milliseconds since the Unix epoch, signed. Optional wherever a machine with no clock may be the writer |

### Musical time

| | |
|---|---|
| `Beats` | `i64`; `beat` is one |
| `BeatFrames` | `u64`, 32.32 fixed point: a grid's in its file's frames, a deck's in its stream's |
| `MicroBpm` | `u32`: a column to sort by, a screen. Where there is a grid, the tempo that is stored is the grid's, and this is worked out from it. Hundredths would not do to play by: at 128 they are 28 ms off after six minutes |
| `beatFramesAt(beat_frames, from_hz, to_hz)` | a tempo in frames a beat at one rate as at another, to the nearest |
| `inRange(micro_bpm)` | whether a clock may have the tempo: `min_micro_bpm` to `max_micro_bpm` |

A tempo of 0 is not one these take.

### Colour

`Colour` is `0x00RRGGBB` in a `u32` of its own type. `from` drops the top byte of what was stored or
sent.

### Identities

| Type | Names | Made by |
|---|---|---|
| `Uid` | a row, the same in every library it is copied to, or a machine: 64 bits | whoever creates the thing, from random bits. This library draws none |
| `AudioKey` | a file's audio ([audio-key.md](audio-key.md)) | `audio_key.compute` |
| `Drive` | a drive, by its uid, its volume's serial number and its length: [which drive it is](library.md#2-which-drive-it-is). `Drive.same` is that rule but for its copies | whoever mounted it |

`Uid.text` and `AudioKey.text` are sixteen hexadecimal digits in small letters, the most significant
first. `Uid.text` and `Uid.parse` are the one rule wherever a uid is written: a `ctl` line, a
discovery name, 9P's uname and a library's attach name.

### A player's uid

`controllerUid(address)` takes the six bytes of the unit's Ethernet address and gives what
[identity](../../../docs/specs/system/identity.md#layout) says. Its context, `zlktr device uid v1`,
is `constants.device.uid_context`.

## Behaviour

Every function is exact in integers and rounds to the nearest: a half up in `framesAt`, and away from 0 in
`divNearest`, which the others divide by. None takes or gives a float, and a
result too large for its type is the largest.

## Limits and budgets

Each is a constant amount of work, reads no clock and allocates nothing.

## How it is checked

`src/testdata/tempo.txt`, made by `tools/tempo_vectors.py` with exact fractions, and
`src/testdata/controller_uid.txt`, made by `tools/controller_uid_vectors.py`: both apart from the
code, every address in them made up. The tests beside the code hold the rest.

## Open

| Open | Settled by |
|---|---|
| `Frames`, `BeatFrames` and `MicroBpm` are other names for integers, and are to be types of their own. A `BeatFrames` is in 32.32, so a count of frames passed for one is wrong by a factor of 2^32. `Beats` stays an `i64`: the grid and a deck add and scale it every block, and Zig refuses to mix it with a `u64` already | the change, here and in every program |
| A musical key's cases and their order | the library's line of work ([the plan](../plan.md#not-decided)) |
