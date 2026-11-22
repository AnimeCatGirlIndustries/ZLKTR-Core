# Requirements: what each consumer asked for

Gathered by message on 2026-11-21 from the sessions that own each part. Each row is what
that position said, shortened; where two disagree it is in [open.md](open.md). A position
reviews the part of the specs that is its own.

## Scope

| From | Requirement |
|---|---|
| Colin | a portable core library shared by xzii, zlktr-desktop and later a server: the essential descriptions of data and state; abstractions general enough to extend without fighting hard-coded assumptions; magic values defined once in a constants file; organised and easy to navigate; real-time standards: API lifetimes stated, no allocation or blocking on hot paths, side effects isolated and atomic, threads communicating by rings, constant memory and constant time |
| Colin | the server is a remote link to sync playlists and start and end sessions; it holds no files besides checksums |
| xzii Orchestrator | **nothing moves out of xzii until Colin starts the migration**; core is built beside xzii and xzii imports nothing from it until then. The first cut is the stable library set. Each file's owning position proposes its move; the Orchestrator schedules xzii's side |
| xzii Orchestrator | core owns the portable ring and the published value; xzii's `io_uring` wrapper stays in xzii. A path dependency in development, pinned by hash once xzii consumes it. xzii's layout is assumed as it is today: the move to `zlktr-xz` has no date |
| zlktr-desktop | its `docs/spec` is current and is the requirement for the model, the schema and the tree; only D1, D2, D6, D9 and D11 of its findings are Colin's decisions, the rest is proposal |

## The server

From the zlktr-server session, 2026-11-22. It is Phoenix/OTP, in `../zlktr-server`. The
rows below are its first brief; most were withdrawn the same day, when Colin decided that
the server speaks no 9P and holds no library data it can read. What stands, and what it
asks of this library now, is in [spec/server.md](spec/server.md).

| Requirement | |
|---|---|
| Colin's brief, as it has grown | accounts and tiers; sync and backup of libraries, playlists, metadata and running sessions; perhaps analysis on the server for a higher tier; finding and pairing devices across the internet (a venue's deck streaming a visiting DJ's collection from their computer, after a challenge on the deck); it speaks 9P; audio is never stored, never whole and never on disk; playlists can be reordered on the website |
| One set of vectors for two implementations | its codecs are written in Elixir and held to this library's vectors, so every vector is a data file in this repository in a stated format ([design.md](design.md#vectors)) |
| A website edit is a write to its `remote` library under that library's own `rev`; the desktop merges it as it merges a drive; the server never merges | |
| Refusals of its own | words for an account and its service, added here by asking |
| Records | what a deck or a desktop must decode is this library's; accounts, tiers and organisations are the server's own and never here |

## Order

| From | Order wanted |
|---|---|
| zlktr-desktop | ids, units, stored enums; the schema's open and migrate and the browser's keyset queries; tag readers and the audio key; the record codec; the 9P codec and the tree. The first three make `zlktr scan` prepare a drive |
| xzii Library/Disk | ids, units, enums, the schema's version; the refusal set; the 9P2000 codec over whole messages; the record codec; the audio key; tag readers and the `deck.conf` codec. The analysis-file codec is **held**: a container plan may replace the file with rows of the database |

## Constraints on every API

| From | Constraint |
|---|---|
| Library/Disk | no allocation, no I/O, no state between calls that the caller does not own, a stated bound a call, errors as a closed set whose names are the wire's words |
| Library/Disk | builds and passes for `arm-linux-musleabihf`, Cortex-A9, ReleaseSafe; nothing that needs a C library or a thread; no 64-bit atomics; no stack frame over a few kilobytes; bytes read through the caller's `readAt(offset, buffer) error{ReadFailed}!usize`; integers only where a deck thread reads the result |
| Library/Disk | never: open a file, a socket or a database; allocate; start a thread; keep global state; assume a wall clock; read a path as anything but bytes |
| Timing | no clock read inside a function; no `f64` in any record; 128-bit integers allowed; sizes that cross threads asserted at compile time; a union switched over with no `else`; tests run in the 32-bit build |
| Runtime/Supervisor | no allocation after start; no thread creation, blocking, futex or system call inside push, pop, publish or read; builds with and without a C library; no assumption about cores, classes or affinity; fixed sizes at compile time only |
| zlktr-desktop | the type layer links no C; the library module builds and owns the SQLite amalgamation, one version and one set of options for both programs. Views with stated lifetimes; it copies into its own arenas and needs no heap-owned forms |
| zlktr-desktop | targets: macOS arm64 now, macOS x86_64 soon, Windows and Linux x86_64 within about a month; nothing 32-bit, no wasm |

The deck's constraints on the database module, from xzii's database position, are in
[spec/schema.md](spec/schema.md).

## Units and identities

| From | Requirement |
|---|---|
| Timing | `Beats` (i64 micro-beats), `BeatNs` (u64) and `BeatFrames` (u64, 32.32) are canonical, with their conversions. A stored tempo, where there is a grid, is the grid. A BPM is derived, for a column and a screen: micro-BPM. BPM in hundredths is not enough to play by (28 ms off after six minutes at 128) |
| Timing | the tempo limits, 20 to 999 beats a minute, are the Link SDK's range: a core constant |
| Timing | monotonic, wall and session time are three types that never convert without a stated relation. No record of musical time carries wall time; a clock's timeline is not sent raw to another device |
| zlktr-desktop | deliberate: `Frames` as u64 at the file's rate; `Uid` as 64 random bits; `Rev` as a u64 counter; wall time nullable wherever the deck writes; session-relative milliseconds; a stem's index 0 to 7. First guesses, core's to settle: the deck state's tempo, the colour's width, the gain's unit, the key's cases, other widths |
| Display/GPU | a colour is `0x00RRGGBB` in a u32 of its own type; the top byte reserved, written 0, never alpha; sRGB, no gamma handling |

## The model

| From | Requirement |
|---|---|
| Library/Disk | one closed set of refusals for what crosses the wire, from `Refusal` in xzii's `deck/stream/disk.zig`; take the file and format refusals now and leave the lane-shaped ones, which change with the deck kinds |
| Library/Disk | the grid's stored form is the in-memory one: anchors `{frame: u64, beat: u32}`, at most 256, a tail tempo in Q32.32, `bar_beat` with a known flag, three states |
| Timing | for the grid as the stored form: a stated little-endian layout with no implied padding, and a version; tied to the file's rate; `Why` is a load's reason, not stored; the generation and the table stay xzii's; a source with more than 256 anchors is no grid |
| Library/Disk | format facts: 8 stems, 8 hot cues, 8 loops, the cue, 256 anchors, the overview's 1,024 columns, a column's 4 bytes, the row waveform's 256 columns, `deck.conf`'s 16 KiB, 9P's 32 KiB minimum message. The deck's own: the arena's page, the detail row and chunk, `path_bytes`, lanes, decks, the engine's rate, every thread and queue size |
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
