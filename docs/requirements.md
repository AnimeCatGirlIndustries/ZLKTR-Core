# Consumer requirements

The deck and desktop share format definitions and pure operations. Machine-specific
capacities and operating-system services belong to the host.

## Constraints on every API

| From | Constraint |
|---|---|
| Library/Disk | no allocation, no I/O, no state between calls that the caller does not own, a stated bound a call, errors as a closed set whose names are the wire's words |
| Library/Disk | builds and passes for `arm-linux-musleabihf`, Cortex-A9, ReleaseSafe; nothing that needs a C library or a thread; no 64-bit atomics; no stack frame over a few kilobytes; bytes read through the caller's `readAt(offset, buffer) error{ReadFailed}!usize`; integers only where a deck thread reads the result |
| Library/Disk | never: open a file, a socket or a database; allocate; start a thread; keep global state; assume a wall clock; read a path as anything but bytes |
| Timing | no clock read inside a function; no `f64` in any record; 128-bit integers allowed; sizes that cross threads asserted at compile time; a union switched over with no `else`; tests run in the 32-bit build |

The [schema](spec/schema.md) defines the SQLite module boundary.


## Units and identities

| From | Requirement |
|---|---|
| Timing | `Beats` (i64 micro-beats) and `BeatFrames` (u64, 32.32) are canonical, with their conversions. A clock's own tempo type is proposed ([units.md](spec/units.md)). A stored tempo, where there is a grid, is the grid. A BPM is derived, for a column and a screen: micro-BPM. BPM in hundredths is not enough to play by (28 ms off after six minutes at 128) |
| Timing | the tempo limits, 20 to 999 beats a minute, are the Link SDK's range: a core constant |
| Timing | monotonic, wall and session time are three types that never convert without a stated relation. No record of musical time carries wall time; a clock's timeline is not sent raw to another device |
| zlktr-desktop | deliberate: `Frames` as u64 at the file's rate; `Uid` as 64 random bits; `Rev` as a u64 counter; wall time nullable wherever the deck writes; session-relative milliseconds; a stem's index 0 to 7. First guesses, core's to settle: the deck state's tempo, the colour's width, the gain's unit, the key's cases, other widths |
| Display/GPU | a colour is `0x00RRGGBB` in a u32 of its own type; the top byte reserved, written 0, never alpha; sRGB, no gamma handling |

## The model

| From | Requirement |
|---|---|
| Library/Disk | one closed set of refusals for what crosses the wire, from `Refusal` in the deck's `deck/stream/disk.zig`; take the file and format refusals now and leave the lane-shaped ones, which change with the deck kinds |
| Library/Disk | the grid's stored form is the in-memory one: anchors `{frame: u64, beat: u32}`, at most 256, a tail tempo in Q32.32, `bar_beat` with a known flag, three states |
| Timing | for the grid as the stored form: a stated little-endian layout with no implied padding, and a version; tied to the file's rate; `Why` is a load's reason, not stored; the generation and the table stay the deck's; a source with more than 256 anchors is no grid |
| Library/Disk | format facts: 8 stems, 8 hot cues, 8 loops, the cue, 256 anchors, the overview's 1,024 columns, a column's 4 bytes, the row waveform's 256 columns, `deck.conf`'s 16 KiB, 9P's 32 KiB minimum message, a name's 765 bytes and a path's 4,096. The deck's own: the arena's page, the detail row and chunk, lanes, decks, the engine's rate, every thread and queue size |
| Orchestrator | machine facts: the deck count, lanes a deck, any per-deck settings scope. "8 stems" may be one: the deck-kinds plan ties it to a deck's lanes |
| Display/GPU | one column format: peak, low, mid, high, a byte each. The overview and the detail row are format facts; the strip's and the jog's sizes are consumers. A palette is an ordered table of named roles, each a colour; the roles are data. Shared: 16 swatches, and "point swatch n is role `swatch_n`". Jog artwork stays out of core's constants |
| Audio key: Library/Disk | the region's length first, then the windows in file order; the middle and end offsets from the length alone; a region shorter than three windows hashed whole, once; at most three reads |
| UI/Interaction | every user-facing choice is a row of the settings table, not a constant. A sort and a filter are data. Not to hard-code: deck count, lanes, the quantum, steps a beat, the rate, the screen, the palette |
| Mixer | a setting's options are board data; an option may carry an integer and a unit beside its label. Core holds a setting's meaning, never the bits it becomes in a frame |

## Device state

| From | Requirement |
|---|---|
| UI/Interaction | a track deck as a remote sees it is not one enum: `load` (empty, loading, ready, refused with a reason); `transport` (stopped, playing, held with what holds it); flags `reverse`, `wheel_held`, `slip`; position and length in frames; a stem's present, muted, level and waiting. "At start" and "at end" are positions. A deck program has its own state in the kind's union |
| UI/Interaction | a remote command is an input to the controller beside a touch: an id the remote chose, the deck, the item, the action; answered accepted or refused. Refusals: `locked`, `heard`, `not_loadable`, `unknown_item`, `busy`, `queue_full` |
| UI/Interaction | general enough to share later: the deck's record language (`control.Record`, `Button`, `Value`, `Levels`), the controller's shape, the layout's settings types. The XZ's own: the control map, touch calibration, geometry |
| Timing | not one clock source for the machine: each follower chooses its own clock. Clocks: global, master, link, a MIDI clock in on a port. Followers: each deck, each MIDI port out, the Link session, the mixer. A remote reader sees, for each clock, its tempo, transport and beat as of the sending (to display, not to sync by); the quantum; which deck holds master; what each follower follows; Link on and its peers; faults as levels |
| Mixer | leave the mixer out of the shared state. "On air" a deck is optional with three values and a **stated basis**; channels are a list of their own with their own count, a deck holding an optional channel; the mixer is a follower that may not exist; "outputs up" is an optional fact of the device. Not to hard-code: a frame layout, the channel count, that deck n is channel n, that a mixer exists, that a fader has a position |

## The primitives between threads

| From | Requirement |
|---|---|
| Runtime/Supervisor | the published value's two fences are read-modify-writes (the writer's marker with acquire, the reader's recheck with release); plain loads and stores do not order the copy, whatever their ordering. `publish` is single-writer |
| Runtime/Supervisor | one published-value type. A read is a single attempt returning the generation or null; no retrying read is offered at all. Generation 0 is "never published" and reads as null. Volatile copies |
| Runtime/Supervisor | the ring: drops are counted by the caller; no batch pop; head and tail on separate cache lines from the target's line size; indices fixed at u32; the caller states the element's size and the ring asserts it |
| Runtime/Supervisor | a generation-published fixed table, since the grid's and the waveform's are written by hand and the 9P thread will read the same kind. No counter set |
| zlktr-desktop | message types only; its mailboxes are `std.Io.Queue` |
