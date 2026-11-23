# Review: the data model, its state machines and its side effects

Asked by Colin on 2026-11-22, of zlktr-core at `2bc0e75` (rechecked at `6f31f32`) and xzii's
`main` at `71e90c0b` (the three bugs rechecked at `2d99660e`). Read, not run; the sizes are
`@sizeOf` on the deck's build (`arm-linux-musleabihf`, Cortex-A9) and nothing was timed.
The owners of each area answered for it: this library's session and xzii's Orchestrator.

What was asked: the right abstractions; one model wherever two describe the same thing; a
tagged union, switched over with no `else`, for every state machine and every route of
control; effects at the edges and pure code inside; a layout that keeps the hot path in
the A9's L1 (32 KiB, a 32-byte line) and its shared L2.

**Where the work is done.** Colin (2026-11-22): xzii is to be taken over by a new project,
`zlktr-xz`, and the refactoring is done at that step ([open.md](open.md), O34). Since
then xzii is wound down, its `main` final (O40). So every finding about xzii, the bugs
(R1–R3) included, is done in `zlktr-xz`, and its file and line name xzii's final code as
the evidence; this library's own findings are done here, with the step of
[plan.md](plan.md) each belongs to. **The engine (R15, R20, R23, R24) waits for Colin's word before it starts.** Whether
each has landed is in [plan.md](plan.md#the-review) and nowhere else.

## The pattern

This library holds to its rules: no I/O, no clock, effects only through what it is handed.
xzii's trouble has one shape: **a state is modelled again at each seam it crosses, each
copy a flat enum or a set of bools and optionals rather than one union**, and the bugs
below are where two copies disagree.

## Bugs, fixed in xzii now

| | Where | What | Fix | Owner |
|---|---|---|---|---|
| R1 | `deck/model/published.zig:25-26` | The reader copies the value and then takes the generation with a plain `load(.acquire)`. An acquire orders what follows it, not the copy before it, so on ARMv7 the copy's loads may complete after the check and a torn value passes. It carries each lane's `Points`, the staged settings and the save's state (`runtime/Disk.zig:260-283`) | `rt.Published`, whose recheck is a read-modify-write with release (migration M2). The same read was in `grid.Table.read` (each lane's grid) and `waveform.Lane.stillValid` (the tables Display/GPU's `Painter` reads); fixed with it | Library/Disk A fourth place, found later by `zlktr-xz`: `deck/stream/arena.zig:194-203`, `fetch`, the read every lane makes every block, copies from a page and rechecks its sequence and the map's entry by plain acquire loads. Rebuilt in `zlktr-xz` on `rt.Generation` |
| R2 | `runtime/Disk.zig:519-528` | What follows a load (clearing the waveform, re-reading points and grid) is chosen by whether the lane holds a track, not by whether `handle` accepted the load. A load refused `lane_in_use` clears the waveform of the track that plays there, and the pages already resident never refill it. Whether the UI can send such a load is unchecked; the disk thread must not depend on it | `handle` returns `union(enum){ none, answer: Answer, loaded: u32 }`; the load's work runs on `.loaded` only | Library/Disk |
| R3 | `stream/disk.zig:234-239` | The lane is recorded and its reservation made before a FLAC's size is asked. When that fails, `errdefer` closes the file, but the lane keeps the handle: every later load is `lane_in_use`, and a release closes the number again, by then perhaps another file's | Work everything out first; commit the lane at one point, last | Library/Disk |

## One model where there are several

| | Thing | Models today | One model | Owner, step |
|---|---|---|---|---|
| R4 | A deck's transport and state | `control.Snapshot.Transport` (a union, beside `reverse` and `slip` bools); `timing/report.zig:12` `Transport`, flat, which makes reversed, waiting and scratched exclusive and so is mapped lossily (`DeckThread.zig:207`); `Snapshot.Lane.State`, whose `at_start` and `at_end` nothing produces | One union here, as [spec/device-state.md](spec/device-state.md) already argues: `stopped`, `held: Held`, `playing: { reverse, waiting }`, `scratched`, with position a fact and not a state. The snapshot, the timing report and the wire are all made from it | this library, step 8 (needs O3); Audio/Deck, Timing, UI/Interaction in `zlktr-xz` |
| R5 | A point | this library's `PointKind` + `slot` + `?end_frame`, held together by `Point.valid`; xzii's `points.Id`; `symbols.Symbol`; `place.Kind` with an index that is "0 for the others" | `Point = union(PointKind){ cue: Frames, hot_cue: { slot, frame }, loop: { slot, in, out } }` for what is stored; `Target = union(enum){ start, cue, hot_cue: Slot, loop_in: Slot, loop_out: Slot }` for what a press aims at. The row's columns stay its encoding | this library, step 7; Audio/Deck, UI/Interaction |
| R6 | A grid | `enums.GridState` here is xzii's `grid.State` case for case; xzii's `Grid` is a product whose `why`, `count` and `bar_*` mean something only in some states (`holds()`, `grid.zig:78-90`) | `Grid = union(GridState){ none: Why, tempo: BeatFrames, grid: Anchors }`; one of the two enums goes when the grid moves | this library, step 7 (O2); Timing |
| R7 | Refusals | `Refusal` here; xzii's `disk.Refusal`, `library/database.zig:19` `Refusal`, `Disk.SaveFailure`. "Malformed" is a file's tag in `tags.Error` (now here too) and the protocol's in `Refusal.malformed` (192) | One set, and one function from each error that can cross the wire to one refusal. A malformed file gets a word of the format group (32..); `not_a_library` takes 130. The lane-shaped words stay out, as [spec/model.md](spec/model.md#refusals) says, until a load names a deck and an item | this library; Library/Disk (M4) |
| R8 | On air | `OnAir.unknown`, `OnAirBasis.none` and `Play.heard_ms == null` say one thing three ways, and allow `(yes, none)` | `union(enum){ unknown, judged: { heard: bool, basis: enum{ fader_up, direct } } }` as the typed form; the stored columns unchanged | this library; Mixer |
| R9 | Units | `MonoNs`, `WallMs`, `SessionMs`, `Uid` and `Colour` are types of their own; `Frames`, `BeatNs`, `BeatFrames`, `MicroBpm` and `Rev` are bare integers that mix silently, and `BeatNs` and `BeatFrames` are two `u64` tempos on different clocks, wrong by a factor of thousands if swapped. xzii's `grid.framesABeat` (`f64`) and the literal `4294967296` in `Disk.sayGrid` redo `units`' tempo conversions | `Frames`, `BeatNs`, `BeatFrames`, `MicroBpm` and `Rev` each a non-exhaustive enum, as the time types are; the conversions take and give them, with the 128-bit arithmetic inside `units`. `Beats` stays an alias: a signed position added, subtracted and reduced every block, which Zig already keeps apart from the `u64`s. As Timing and this library agreed ([spec/units.md](spec/units.md#musical-time)). xzii's copies of the conversions deleted (M4) | this library; Timing |
| R10 | A deck's index | `u1` (`Effect.deck`, `Meaning.tempo`), `u8` (`holder`, `DeckClocks.master`), `usize`; `2` written again in `input/panel.zig:24`; `controls.Control` names decks in its cases (`tempo_1`, `tempo_2`, `ch1_fader_up`) | One `DeckId`; `Control = union(enum){ tempo: DeckId, jog_period: DeckId, fader_up: DeckId, ... }` | UI/Interaction, `zlktr-xz` |
| R11 | The disk's lane, loaded or not | `lane: [lanes]?Loaded` with `told`, `gone`, `told_gone`; `Reader.Lane.info: ?pcm.Info`; `schedule.Lane.track_pages == 0`. R3 is where they part | One `Lane = union(enum){ empty, loading, ready, gone_untold, gone_told }`, each case carrying what it needs; the reader and the schedule take it from there | Library/Disk, `zlktr-xz` |
| R12 | Two seqlocks in xzii | `host/Mailbox.zig` `Latest` and `model/published.zig` (O19) | `rt.Published` (M2); `Latest` is Runtime/Supervisor's | Library/Disk; Runtime/Supervisor |

## State machines held as bools, optionals and sentinels

Each is to be a union, so that a combination that cannot happen cannot be written.

| | Where | Today | Union |
|---|---|---|---|
| R13 | this library's rows, `model/library.zig` | `Play`: `started_at_ms ?`, `ended_at_ms ?`, `counted`; `List`: `filter` and `materialised_rev` only for a filter; `Track`: the `variation_*` fields only with a group; `Note.frame` only for a track; `Session` open or ended by `length_ms ?`; `Point.end_frame` iff a loop | The union is the type and the columns its encoding, checked once as the row is decoded, as a stored number becomes an enum through `fromStored` (step 5, step 9) |
| R14 | `ninep/pairing.zig` | `Response.kind` with a point unused by a resume; `Challenge.public` all zero for "no code shown" | `Response = union(enum){ by_code: { public, tag }, by_session: { tag } }`; `Challenge.public: ?Public` in memory, the zero bytes its encoding |
| R15 | xzii engine | `Lane`: `track: ?Track`, `playing`, `waiting` (`engine/lane.zig:22-37`); `held: ?Held` and `slip_held: ?Held` (`machine.zig:21,27`); `Held.point` a whole `points.Id`, forcing `else => unreachable` (`machine.zig:416,424`) | `union{ empty, loaded: { motion, residency, loop, slip } }`; `hold: union{ none, preview: Held, slip_return: Held }`; `Held.point: union{ cue, hot_cue: Slot }` |
| R16 | xzii deck thread | `link`, `fading: ?u32`, `retry_at` (`DeckThread.zig:100-103`); stop reasons three times (`Why`, `Snapshot.Stopped`, `Link`) | `Phase = union{ running, fading: u32, suspended: { retry_at }, trying }` with a pure `next`; one stop reason |
| R17 | xzii disk thread | `in_flight: ?Job` and `write_in_flight: bool` (`Disk.zig:504-505`); `Saved.state` with `SaveFailure.none`; `Writing.part = -1` | `union{ idle, read: Job, write }`; `union{ none, writing, written, failed: SaveFailure }` |
| R18 | xzii timing | `holder: ?u8` and `master: ?Timeline` (`coordinator.zig:427` leans on both); five `link_*` fields; `MidiOutState{ started, stop_pending }`; a loan's `fd = -1` for "give it back"; `Command` cases only tests send, routed with `else` (`TimingThread.zig:192`) | `master: ?{ holder, clock }`; `link: union{ off, on: {...} }`; `Loan = union{ lend: i32, recall }`; `Command` cut to what is sent, switched in full |
| R19 | xzii runtime, mixer and UI | `Thread`'s state and fault in two atomics, so a reader can see `ended` before the fault is stored (`Thread.zig:77-78`, Runtime/Supervisor, with M3); `Watch{ ?loan, cancelling }`, which also repeats `Events.Table`'s generations; `MixerSource`'s "no loan" as `link.fd == -1` beside a `loan` count and `owes_gone`; `Forward.handed` reading `passed.frame` unswitched (Mixer, confirmed); `mcu.State{ answering, reason }`, the reason meaningless while answering, and `mcu.Link`'s `fd = -1` with `borrowed: bool` (`mcu.zig:122,135,154`; UI/Interaction, with Mixer, confirmed); the UI's stopping in a shared `*?u64` and four flags, and `layout.resolve` returning a `Mode` that can still be `auto` (UI/Interaction) | one atomic word over `{ not_started, starting, in_place, ended: Fault }`; `Events.Table` made generic over its sources (today it is shaped to deck-io: a fixed source count, its `Woke` mask, the frame deadline), and the timing thread's `Watches`, `keepWatch` and `loanOf` built on it, with `MidiPorts`' `loans` (Timing's branch `timing-midi-in` makes `Watch` an array, one a source, meanwhile); the source's state `union{ none, lent: { fd, loan }, ended_untold }`, taken and released by R18's `Loan`; `take` returning the frame record, `Passed` built at the push; `union{ answering, silent: Reason }`; `Link = union{ closed, own: fd, borrowed: fd }`; `Phase = union{ running, stopping: {...} }`; a `Resolved` type with no `auto` |

**In the deck kinds' shape.** xzii's deck-kinds plan (`docs/components/deck/notes/deck-kinds-plan.md`, its decisions D1 to D7 with Colin, [open.md](open.md) O3) makes a deck a stem set with one position, a lane a stem with a level and a mute, and the snapshot a union by kind. R4, R15, R23 and R26 are to be done in that shape, or they are done twice (Audio/Deck).

`else` over a union or its tag, besides those above: `machine.zig:357`, `control.zig:42,63`
(a new numbered button counts as one), `Tracks.zig:81,137`, `layout.zig:162`.

## Where the effects are

| | Where | What | Instead | Owner |
|---|---|---|---|---|
| R20 | xzii `engine/` | Described as pure and is not: `Lane.render` stores atomics other threads read (`lane.zig:149-167`); `engine.zig:66` adds to a shared count; `Engine.refused` is bumped from `DeckThread`; `DeckThread.zig:170` writes `state.behind` for `machine.heard` to read back | `render` returns a lane's report and the deck thread publishes it; `behind` an argument; `refused` the deck thread's. **Waits for Colin's word** | Audio/Deck |
| R21 | xzii `ui/Controller.zig` | `step` is said to be what changes the controller, but `Ui.zig:204-217`, `Tracks.zig:163,170` and `Runtime` write its fields; `apply_asked: bool` is an effect carried as a flag; a deck's effects are routed in four places (`Panel.send`, `Touch.zig:111`, `Tracks.apply`, `--lanes`) | Each of those an `Input` of `step` (`staged(Config)`, `track_named(deck, name)`, `settings(Settings)`), so `step` is the only writer; `apply_config` an `Effect`; one `route(effects)` on the UI thread, with a case for the effects the UI thread acts on itself (it owns the settings in force, the palette and the arrangement) beside deck records and timing commands. Confirmed by UI/Interaction | UI/Interaction |
| R22 | xzii `runtime/Tracks.zig` | `apply` writes `core.lanes[lane] = .releasing` on a failure (`:173`) rather than feeding it back as an event; `Effect.load` carries a whole `Track` (376 bytes) whose points are always empty | The failure an input of the core; the effect carries `Paged` | UI/Interaction, Audio/Deck |

The two `Audio` unions (`model/track.zig`, `stream/file.zig`) are two ideas, where the
engine reads and how a file decodes, under one name: rename one. `Tracks.Core.Lane` is the
UI's ownership of an arena lane, a union already, and no copy of the engine's.

## Layout

Each is a case to measure on the A9 before it becomes a rule (the Orchestrator's
condition).

| | Where | Found | Proposed | Owner |
|---|---|---|---|---|
| R23 | xzii `engine/lane.zig` | `Lane` is 448 bytes. `render` touches bytes 0–24 and 368–443, with 336 bytes of `Points` between: four lines a lane apart. The atomics other threads read share a line with `gain` and `slip`, read every frame, so the line moves between cores once a block | A hot part of about 96 bytes (audio, position, step, loop, slip, gain, state) in its own array; points apart; the published atomics on a line of their own. **With R20** | Audio/Deck |
| R24 | xzii `engine/lane.zig:156,259` | The window is a local, refilled each block with up to 256 frames where 129 are used at 1×: about 48 lines a lane a block, half wasted, sixteen lanes on one core. Each frame switches twice on the audio and once on the depth | The run sized to the block and the rate, or kept across blocks; one switch a block into a loop made for that audio and depth. **With R20** | Audio/Deck |
| R25 | `rt/ring.zig`; xzii `host/Mailbox.zig` | This library's ring puts `head` and `tail` on lines of their own; xzii's has them together, unaligned, after the items, written from cpu2 and cpu3 at each push and pop. Neither keeps a copy of the other side's index | Each side keeps the other's index as last seen and loads it again only when that says full or empty; xzii's queue replaced (M3) | this library; Runtime/Supervisor |
| R26 | xzii `control.Snapshot`, `control.Record` | The snapshot, 864 bytes, is copied three times a frame a deck on the UI thread (`Latest`, `Ui.snapshots`, `view.zig:98`). A record is 80 bytes for its `levels` body; the rest need about 40, so the deck's ring is 5 KiB where about 2 would do | One copy, read in place; `levels` by its own published value | UI/Interaction, Audio/Deck |
| R27 | xzii `stream/arena.zig:219,277` | Eviction and release scan every page (a by-value copy of the table was fixed in `c0bb9b04`; the scan remains): 21,845 pages of 12 bytes, 262 KiB, half the L2 the audio core shares. `Reader.next` and `urgency` copy sixteen `schedule.Lane`s, about 3.8 KB, a call. Grids are read and published for all sixteen lanes and only one lane a deck is read (`Ui.zig:239`) | `Page` as a `packed struct(u32)` (87 KiB, no `none` sentinel); walk from the ends of `map[v]`; `release` over the lane's own pages; pass the lanes by pointer; grids a deck | Audio/Deck (the arena, the reader, the schedule); the grids a lane, Library/Disk with UI/Interaction |
| R28 | xzii `model/grid.zig`, `model/points.zig` | A grid's `Anchor` is `extern {u64, u32}`, 16 bytes with 4 of padding, searched by frame or by beat, each touching half of every line. `Points` is 336 bytes of `?u64` and `?Loop` | Anchors as two arrays (frame, beat), with the last segment kept as a hint, since callers move forward; points as arrays and a set of which are present (about 208 bytes). **With R5, R6** | Timing; Audio/Deck |
| R29 | `rt/published.zig` | A read's recheck is a read-modify-write, so each read takes the generation's line for its own: several readers of one value move it between them and the writer | Measure on the unit with the deck's readers; the fence it stands for has no other form in Zig 0.17 | this library |
| R30 | `units.Frames` | `u64`: on a 32-bit core every frame's arithmetic is two registers, and every hot position and anchor twice its size. A `u32` holds 24 hours at 48 kHz | A question for Colin ([open.md](open.md), O33): the stored and sent width stays; whether a deck's hot state may hold a track's frames as `u32` | Colin |

Sizes of this library's rows on the deck, for the record: `Track` 208 bytes, `Listing` 216,
`Play` 104, `File` 64, `Point` 48. They are views off every hot path, so they stand; the
capped screen record of [spec/schema.md](spec/schema.md) is where a row's layout for the
deck is decided.

## Gaps

| Gap |
|---|
| xzii was read by three readers working apart, and their findings were rechecked in the code only for R1 to R4 and R15, and by their owner for R10, R19 (the UI's part) and R21. The rest carry their file and line; an owner who finds one wrong says so and it leaves this list |
| Nothing was timed. Every layout finding is a size and a count of lines, not a measurement |
| Whether the UI can send a load to a lane that holds a track (R2) was not traced |
| `beatgrid.read` writes `out.* = find(..., out)` where `find` returns `out` itself: a 4 KiB copy onto its own result, which may alias. Not checked against Zig 0.17's rules |
