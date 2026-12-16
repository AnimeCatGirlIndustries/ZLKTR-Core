# jog: a turntable's platter read from a jog, and the platter's state machine

Built on the branch `jog`, by `zlktr-xz`'s jog line, for core's verifying. Plan step 32. Written by `zlktr-xz`'s jog line and handed to
core on 2026-12-08. Colin, asked in core's session on 2026-12-10: move it now. The thresholds
still change later, from the owner's recording sitting at the unit. The rest of the deck's
engine (core's review, R15, R20, R23 and R24) stays his to start.

`src/jog/tracker.zig`, `src/jog/platter.zig`: `zlktr-xz`'s `src/deck/jog/tracker.zig` and
`src/deck/engine/platter.zig`, moved.

- **The tracker** is a model of the physical platter, kept from every reply of a jog: where
  the platter is and how fast it turns, at any time.
- **The platter's state machine** says what the platter is doing: free, nudged at the rim,
  held, spinning after a let-go, or scrubbed with SHIFT. That gates every input of a deck.

The deck runs both on its thread, once a reply and once a block. The desktop would run the
same two: for a deck of its own, for a controller other than the XDJ's jog, and to replay a
recording of the unit's jog against a change before it reaches the unit. The deck's own step,
its `next` and its state are plan step 37 ([deck.md](deck.md)), `src/deck/`, where a load
names the program's track by a type parameter.

| File | Holds |
|---|---|
| `src/jog.zig` | the map: `tracker`, `platter` |
| `jog/tracker.zig` | `Jog`, `Sample`, `Edges`, `At`, `one`, `partsOf`, `Tracker(jog)` |
| `jog/platter.zig` | `Tag`, `State` and what each state keeps (`Free`, `Nudge`, `Rest`, `Held`, `By`, `Spin`, `Ref`, `Scrub`), `Limits`, `Seen`, `Noted`, `Moved`, and the transitions |

| Caller | For |
|---|---|
| `deck` (`src/deck/model.zig`: `next`, `step`), for `zlktr-xz`'s `src/deck/threads/deck.zig` | each reply's `Sample` fed to the deck's `Tracker`, and its edges given to the platter's transitions; `tick`, the follow point and the correction once a block |
| `zlktr-xz`, `src/deck/jog/root.zig` | the deck's `Tracker(jog)` and its `Limits`, both from `config.deck.jog` |
| `zlktr-xz`, `src/deck/jog/reply.zig` | stays there: the XDJ jog's 24 bytes made into a `Sample`, and PLAY's and CUE's edges (its `Keys`); neither is the tracker's |
| `zlktr-xz`, `tools/jog-replay/` | a recorded trace replayed through both, with `Limits` given on the command line |
| the desktop | a deck's platter on the desktop; another controller's jog, made into a `Sample` by that controller's own reader |

## Interfaces

Every type is a value. Nothing allocates, does I/O or reads a clock: every time is an
argument, a `units.MonoNs` on the clock the jog's replies are stamped by. No float anywhere.

| Quantity | Type |
|---|---|
| A count unwrapped | `i64` |
| A place between counts | `i64`, in `one` (2^16) a count |
| A speed or a step | core's `sinc.position.Step` (`unit` is the record's own speed) |
| A deck's place | `i64`, in 2^-32 of a frame |
| A time | `units.MonoNs` |

| Type | Is | Kind |
|---|---|---|
| `Jog` | a jog's numbers: counts a turn; a turn's time at the record's speed (ps); its timer's tick (ps) and the counts a period spans; the still speed (ppm); the longest wait for the next count (`cadence_most_ms`); how far before a block's wake the platter is read (`look_back_ms`); how long a count stands before the platter is at rest (`rest_after_ms`); the replies kept | compile-time parameter |
| `Sample` | a reply as the tracker takes it: `count: u16`, the absolute count wrapping at 16 bits; `period: ?u16`, ticks the last `counts_a_period` counts took; `down: bool`, the last count went down; `touch: bool` | value |
| `Tracker(jog)` | the platter's model: the count unwrapped, the latest period and speed and whether it is believed, when the count last moved and the replies' cadence, the reply that showed it stopped, the touch, and the last `jog.recent` replies (time, count, speed as decayed at its time, period, when its next count was due) | value; `jog.recent` sizes it |
| `Edges` | what a reply changed: the touch on or off (on at a link's first reply when found down: a hand already on the record); a gap in the replies' numbers; the counts moved, signed | value |
| `At` | where the platter is and how fast it turns at a time: `place` in `one`s, `speed` | value |
| `State` | what the platter is doing, a tagged union over `Tag` (`free`, `nudge`, `held`, `spin`, `scrub`), each state keeping only its own (a hold's anchor, follow point, rest point, how it began, when let go; a spin's provisional time and its sight of the coast; a scrub's last count) | value |
| `Limits` | the machine's thresholds: the release, the hand's speed, a grab's drop and window, the hold's band, the correction's time, floor and share, and the nudge's bend and most | value, given at run time |
| `Seen` | what the machine needs of the deck at an event: where it is, its last step, its motor, the wake, SHIFT, the track's length, and the `Limits`, by value | value |
| `Moved` | the state after, and what is counted of it (`Noted`: a hold by motion, one unconfirmed, a let-go taken back) | value |

| Function | Does | Effects |
|---|---|---|
| `Tracker.feed(sample, at, seq) Edges` | a reply taken in. The first after an open, or after the link stopped answering, has no movement and no speed. After a loss the count goes on from the last, the nearer way round 16 bits. A period is believed only when the last two counts went the same way and the direction agrees | changes only itself |
| `Tracker.lost(at) Edges` | the link not answering: the speed 0 at once, the touch taken as off; the next reply is a first | changes only itself |
| `Tracker.at(time) At` | between two replies, a line between them, each reply's speed as decayed at its time; across a gap in which the platter came to rest, the older reply's fall; past the newest, its speed decayed (`K / max(period, ticks overdue)`) and its place held within a count of it. Under the still speed, 0 | none |
| `Tracker.readAt(wake)`, `rested(at)`, `pastNewest(at)`, `speedOf(period)`, `still` | the time a block reads the platter at (`look_back_ms` back, never before a stop); at rest (still, and a stop shown or the count standing `rest_after_ms`); past the newest reply; a period's speed; the still speed | none |
| `touched(state, tracker, seen, on) Moved`, `turned(state, tracker, seen, moved, at) Moved`, `unshifted(state, tracker, seen) State` | the touch went on or off; a reply moved the count (a scrub's turn with SHIFT; under the touch, followed by the hold; untouched, gated by the state: a nudge or a hold by motion from rest, a spin caught by a braking hand); SHIFT let go | none |
| `released(tracker, seen) Held`, `resumed(tracker, seen) State`, `loaded(state, tracker, at) State`, `cued(state, tracker, cue_frame) State` | a let-go on a motor at rest; the platter given the jog back after a loop's end was moved; a load or an unload; a press putting the deck on a frame (CUE, or a jump to a point): a hold goes on anchored there, a spin ends, a nudge ends | none |
| `tick(state, tracker, seen, t) Moved` | what the clock alone moves, at the block's time `t` on the platter: a nudge or a coast ended when still; an untouched hold ended once still for the release and the deck within a frame of its place; a provisional spin confirmed | none |
| `follow(limits, held, p, still) Held`, `correction(limits, e, speed) Step`, `nudgePpm(limits, speed) i64` (`Of`'s: the correction and the nudge need the jog's turn and the frames' rate) | a held platter's follow point (the exact count while it moves; the band's rest point while a touching hand rests); the correction that keeps a held deck on its place; a nudge's bend of the motor | none |
| `framesOfPlace(counts) i64`, `count_frames`, `settled` | a place's frames at the jog's turn; a count's frames; within a frame | none |

The platter's functions take the tracker by `*const` for the call and keep nothing of it. The
state's types are values of no jog, at the file's top; the functions are a namespace generic
over the jog and the frames' rate (`platter.Of(jog, rate)`, with its `Tracker`), since a
count's frames are a turn's frames (`turn_ps × rate / 10^12`, whole) over `counts_a_turn`.
Times kept in the state are `MonoNs`: a hold's `off` (let go then) and `still_since`, a spin's
`provisional_until`, a sight's `time`, and `Seen.wake`.

## What the rules ask, and how it meets them

| Rule ([design.md](../design.md)) | Here |
|---|---|
| std only | it imports `std` and this library's `sinc` (`Step`, `unit`) and `units` |
| No I/O, no allocation, no clock | the tracker is a value its caller keeps; a time is an argument |
| A machine's numbers as compile-time parameters | the jog's numbers (`Jog`) and the frames' rate are compile-time. The thresholds (`Limits`) are a value given at run time: they size nothing, and they are first guesses to be set from a recording of a hand at the unit. A replay tries them against one recording with no rebuild (zlktr-xz's controls.md, "The replay reading a recorded trace") |
| No float | none: counts, places, speeds and times are integers, 128-bit where a product needs it |
| A constant bound on each call's work | `at` walks at most `jog.recent` replies; every other call is straight-line |
| No `usize` with a time or a count | only as an index into the kept replies |
| A tagged union switched with no `else` | `State` is switched by its cases throughout |
| The three kinds of time are distinct types ([units.md](units.md)) | every time is a `units.MonoNs`, never a bare `u64` |

## What stays in zlktr-xz

The jog's bytes and keys (`jog/reply.zig`); the deck's `Jog` and `Limits` from its config
(`jog/root.zig`); the making of a block (`deck.make`, `engine/block.zig`, the arena); the
thread, the trace and the report. The deck's step, `next` and state are core's `deck` from
plan step 37 ([deck.md](deck.md)).

## How it is checked

The tracker's 16 tests move with it; they already read a jog described in the test. The
platter's 6 tests move with it, given `Limits` written in the test in place of the deck's,
and a seventh compiles every function of `Of` at the cases' jog.
Most of the platter's transitions are tested through the deck's `next` and block step: the
deck's cases, moved from zlktr-xz's `engine/deck.zig` with the deck's model (plan step 37,
[deck.md](deck.md)) and now beside it in `src/deck/model.zig`. Across the move, the replay of the
unit's recorded traces is the check: before and after adoption, each recording replays to the
same blocks. The deck's 32-bit tests run in the ARMv7 container, as for every piece.

## Open

- The 16-bit wrap of `Sample.count` is the XDJ jog's. A controller with another counter
  unwraps to 16 bits in its reader, or `Jog` takes the count's width.
- The cost of the 128-bit products on the Cortex-A9, once a reply and once a block: not
  measured.

## Settled in core's review (2026-12-08)

- `Seen` holds `Limits` by value, so every type here is a value; 40 bytes a call is nothing
  beside a reply's work.
- A time is `units.MonoNs`, as everywhere in core.
- The module is `jog`.
