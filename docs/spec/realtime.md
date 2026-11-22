# Between threads: the ring and the published value

[`src/rt.zig`](../../src/rt.zig), [`src/rt/`](../../src/rt). The two ways one thread gives
another something without either waiting. A message goes through a **ring**; state is a
**published value**. There is no third way: no lock, no condition, no shared structure a
caller guards itself.

## What every operation here keeps

| Property | |
|---|---|
| Time | a constant number of steps. No loop, except a copy of a stated fixed size |
| Memory | none taken: the storage is inside the value, sized at compile time |
| Waiting | none: no lock, no futex, no system call, no retry |
| Atomics | 32 bits, never wider |
| Needs | no C library, no operating system, no thread of its own |
| Assumes | nothing about cores, classes or affinity |

## Lifetime

Both are **placed**: the value holds its own storage, is put where it will live before the
threads that use it start (in the program's reserved, locked memory), and is never moved
or copied afterwards. What goes in is copied in and what comes out is copied out, so
nothing a caller holds refers to the inside. Neither keeps alive anything an element
points to: an element is a value with no pointer to memory another thread may change.

## The ring

```zig
pub fn Ring(comptime T: type, comptime spec: Spec) type
// Spec = struct { capacity: u32, element_bytes: usize }
```

A single-producer single-consumer queue of fixed capacity.

| Topic | |
|---|---|
| Threads | `push` from exactly one thread, `pop` from exactly one other, `len` from either |
| `push(item: *const T) bool` | false, with nothing changed, when full. The item is dropped: counting it, and what to send after a drop, are the caller's |
| `pop(out: *T) bool` | false, with `out` untouched, when empty |
| Capacity | a power of two, at least 2 |
| The element | its size is stated where the ring is declared and checked at compile time. A mailbox's element is one tagged union, small and fixed |
| Indices | `u32` counters of pushes and pops, so the layout and the wrap are the same on the unit and a desktop |
| Layout | the two indices and the elements each on a cache line of their own, from the target's line size |
| Order | first in, first out; nothing is reordered, duplicated or lost except by a refused push |

One tagged union a ring, defined once in a file both ends import, handled by a `switch`
that names every case: xzii's mailbox rule, which this is built for.

## The published value

```zig
pub fn Published(comptime T: type) type
pub fn PublishedList(comptime T: type, comptime capacity: u32) type
```

A value one thread writes and any thread reads. The generation is odd while the value is
being written; a reader takes it, copies, and takes it again.

| Topic | |
|---|---|
| Threads | `publish` from **exactly one** thread: it takes the generation and then stores it, which two writers would tear. `read` and `generation` from any number |
| `publish(new)` | replaces the value. Never waits |
| `read(out) ?u32` | **one attempt**. The generation the value was read at; or null when nothing was ever published or a write was met |
| On null | `out` may hold part of a value and is not to be used. A reader reads into a scratch value and keeps its own last one |
| Why one attempt | a reader of a real-time class on the writer's core can pre-empt the writer mid-write; a retry there cannot succeed until the reader yields, and spins its bound for nothing. No retrying read is offered, so a deck thread cannot be handed one |
| Generation 0 | "never published". Never the generation of a value: the counter skips it when it wraps, so a reader can tell nothing-yet from a value of zeros |
| `generation()` | the generation alone: a reader holding one reads again only when it has moved |
| The copy | made straight into `out`, so no `T` is put on the call's stack |
| The two fences | the copy is not an atomic access, so only the generation's own operations order it. The writer's odd marker is a read-modify-write with acquire, so the copy cannot become visible before it; the reader's recheck is a read-modify-write with release (an add of 0), so the copy's reads cannot complete after it. A plain store and a plain load give neither, whatever their ordering, and ARMv7 reorders both |
| A reader writes | the recheck writes the generation's cache line without changing it, so readers on several cores contend for that line. Accepted: a reader asks once a turn |

`PublishedList` is the same for up to `capacity` elements with a count: a write and a read
copy only what is in use, and a list longer than the capacity is refused, never cut short.
It is what a grid's anchors and a waveform's columns are published through.

A writer that never pauses can keep a reader from ever reading whole. In use the writer
publishes once a block or once a frame and the reader asks once a turn.

## What a hot path may call

Everything in `rt`; everything in `units`; `Refusal`'s functions; the model's validation
functions. Not `audio_key.compute`, whose reader does I/O: it belongs to the thread that
reads storage.

## Gaps

| Gap |
|---|
| On real Cortex-A9 cores, run by xzii's Runtime/Supervisor (2026-11-22, core at 2bc0e75, the deck's ReleaseSafe build): on the emulator's four-core machine, the torn-read test and the ring's order test passed 3 of 3 runs each; on the unit, from its memory beside the running deck program on cores 0 and 1, the ring's test passed 3 of 3 and the torn-read test passed in the 2 runs whose output was kept (a third exited 0 with its lines cut). So the fences hold where stores and loads are reordered. Not run: the case the single-attempt read exists for, a reader of a real-time class pre-empting the writer on one core |
| The cost of the two read-modify-writes on the Cortex-A9 is not measured |
| xzii's `Latest` (four tries, `false` for never or torn) and `Published` (one try, a generation) become this one type at the migration; `Latest`'s callers change from a `bool` to an optional |
| A value read while it is written is a data race the language does not define; the volatile copies are the customary answer and are what xzii does today |
