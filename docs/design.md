# Design: what the library is and the rules it is held to

## What belongs here

| In | Out |
|---|---|
| Types that are stored on a drive or sent between devices, and the units they are in | anything sized by one machine: lanes, decks, a page, a queue's length, the audio rate |
| Pure functions over those types: conversions, validation, codecs | anything that opens a file, a socket or a database, reads a clock or starts a thread |
| The primitives two threads share a value through | the threads, their rings of the operating system (`io_uring`), their priorities and cores |
| The one list of constants and the one set of refusals | a second definition of something a consumer still defines ([open.md](open.md), O1) |

The test for a number: if every device must agree on it for a drive or a message to mean
the same thing, it is a **format fact** and is declared in `src/constants.zig`. If it is
one program's choice, it is a **machine fact**, stays in that program, and reaches a
generic type here as a compile-time parameter. Every user-facing choice is neither: it is
a row of the settings table, which is data.

## Consumers

| Consumer | Imports | Supplies |
|---|---|---|
| xzii, the deck program | the pieces as they move, one at a time: first the 9P codec, then the library's readers and the published value, the ring, the units and the refusals ([plan.md](plan.md)) | its rings, its threads, its board's numbers as parameters |
| zlktr-desktop | the model, the schema, the tag readers, the audio key, the codecs; and the shared specs it once kept, the tables, sync and the tree ([open.md](open.md), O14) | `std.Io`, its allocators, its own mailboxes |
| The website | the database module, built for WebAssembly and run in the page: it opens and edits a library the server keeps as objects it never opens ([spec/server.md](spec/server.md)) | the library's bytes, by HTTP |
| The server | nothing: it is Elixir, speaks HTTP, and holds no library data it can read; it cites this library's specs where its answers name the same things | |

## Layout

```
build.zig            targets and steps only
src/
  root.zig           the map: one line a module, nothing else
  constants.zig      every number and name the library fixes
  units.zig          Frames; MonoNs, WallMs, SessionMs; Beats, BeatNs, BeatFrames, MicroBpm; Colour
  ids.zig            Uid, AudioKey, Rev
  refusal.zig        the one closed set of refusals
  audio_key.zig      what identifies a file's audio
  tags.zig           where an audio file's tags are and what they hold
  audio.zig          the index of audio/
  audio/             a file's header before decoding: header.zig, pcm.zig, chunks.zig, wav.zig, aiff.zig, flac.zig, mp3.zig, picture.zig
  serato.zig         Serato's beat grid and cues, decoded
  model.zig          the index of model/
  model/             what a library holds: enums.zig, library.zig, waveform.zig
  rt.zig             the index of rt/
  rt/                ring.zig, published.zig
  library.zig        the library's database: its own module, `zlktr_library`, linking SQLite
  library/           sqlite.zig, schema.zig, connection.zig
  ninep.zig          the index of ninep/
  ctl.zig            a device's ctl commands, parsed: played
  ninep/             9P2000: protocol.zig, codec.zig, header.zig, pairing.zig, pairs.zig, server.zig, client.zig, opening.zig, link.zig, seal.zig
  listing.zig        a directory's entries as values, in 9P's stat form
  mdns.zig           owned DNS messages, caller-placed decoding and bounded encoding
  discovery.zig      one device's side of discovery on an interface, both address families
  control.zig        the index of control/
  control/           what a deck's controls mean: catchup.zig, hold.zig, tempo.zig, vinyl.zig
  deck.zig           the index of deck/
  deck/              a deck's model: model.zig, sent.zig
  testdata/          vectors a module's tests embed; ninep/testdata/ beside its own
tools/               what made each set of vectors, named in the vectors' header
docs/
  spec/              one document a module, and the shared specs: the schema, sync, the tree
```

| Rule | Because |
|---|---|
| `root.zig`, `model.zig` and `rt.zig` are maps only | a reader finds a thing by reading one short file |
| A file imports `constants.zig` for a number, never another file's copy of it | one place a number |
| A module that needs C (the schema, with SQLite) is its own module of this package | a consumer that needs only types links no C |
| The test is beside the code, in the same file | xzii's rule; a type and what it promises are read together |
| A spec in `docs/spec/` is named for its module | |

## Rules

Each binds every public function. A function that departs from one says so in its doc
comment, with the reason.

### Portability

| Rule | Because |
|---|---|
| Standard library only; no C library, no operating system call | the supervisor is freestanding and the deck's program links musl; it must build both ways |
| No atomic wider than 32 bits | the deck's Cortex-A9 has no 64-bit atomics |
| No `usize` in a stored or sent value, or in arithmetic with a time or a frame count | a nanosecond count added to a `usize` compiles on a 64-bit host and not on the deck |
| 128-bit integer arithmetic is allowed | it is how the tempo and grid conversions stay exact on 32 bits |
| No float in any record, and none for a position, a time, a tempo or a count, anywhere | these are exact integers so every device agrees to the frame; a measured float (a clock's fit) stays inside the thread that measures it. Audio itself is the exception: samples and the state of the code that shapes them (a resampler, a filter) are `f32`, as a deck renders them |
| Every target in `build.zig`'s `targets` compiles, and the tests run in the deck's 32-bit build | a change that breaks the deck fails here, not there |

### Real-time

For everything a hot path may call ([spec/realtime.md](spec/realtime.md)).

| Rule | Because |
|---|---|
| No allocation: every buffer is the caller's, passed in | all memory is fixed at start and locked |
| No blocking: no lock, no wait, no I/O, no logging | a deck thread's one wait is its own ring |
| A constant, stated bound on the work of each call; no loop bounded by a file's or a device's input | a block has a deadline |
| No retrying read | a real-time reader that pre-empted the writer cannot succeed by retrying |
| No large value on the stack: a buffer over a few hundred bytes is the caller's | the disk thread's stack is 256 KiB, and a table copied onto it once ended the program |
| No clock is read: a time is an argument | the caller says which clock, and tests need none |
| No global state; no function pointer or interface table on a hot path | dispatch is chosen at compile time |
| Every queue, list and table has a capacity fixed at compile time; what does not fit is refused by a stated rule, never cut short and never grown | constant memory |

### Side effects

| Rule | Because |
|---|---|
| A function changes only what it is handed by pointer, and says which | effects are where the caller can see them |
| I/O is the caller's: a function that needs bytes takes a reader with `readAt(offset, buffer) error{ReadFailed}!usize`, chosen at compile time | the disk thread drives it from its ring, the desktop from `std.Io`, a test from memory |
| A change two threads can see is one atomic step: a ring's index, a published value's generation | a reader sees the old value or the new, never part of each |

### Lifetimes

Every public type and function states, in its doc comment, who owns each piece of memory
and for how long a result is valid. Three kinds:

| Kind | Rule | Example |
|---|---|---|
| Value | holds no pointer; copied freely; may cross threads | `MonoNs`, `Refusal`, `waveform.Column` |
| View | holds slices borrowed from its producer; valid until the producer says; never crosses a thread; copy to keep | `model.library.Track` |
| Placed | holds its own storage; placed once before its threads start, never moved or copied after | `rt.Ring`, `rt.Published` |

Static memory (an enum's tag name, a constant's bytes) is valid for the program's life and
is said to be.

### Cases and data

| Rule | Because |
|---|---|
| A stored or sent enum has an explicit number a case; none is renumbered or reused; a test pins them | a drive outlives a build |
| A number read from a drive or a wire becomes an enum through a function that returns null for an unknown one | a newer device's case is not a crash |
| A value that is one of several things is a tagged union, switched over with no `else` | a new case is a compile error where it matters |
| What differs between kinds, boards or modes is a table of data read by one piece of code | xzii's "data before code" |
| A list a user might extend (sorts, palette roles, a setting's options) is data, never an enum here | no hard-coded assumption to fight later |

## Vectors

A program that cannot import this package, and any second implementation written to check
one here, is held to the same vectors. So a vector is **data, in a file, in this
repository**, never only a literal in a Zig test.

| Rule | |
|---|---|
| Where | beside the code it checks, under a `testdata/` directory of that module |
| Format | text: `#` begins a comment; a line is a name and hexadecimal bytes, or as the directory's own `README` states. Nothing that needs this library to read |
| The Zig tests | embed the same files, so there is one set and it cannot drift |
| Made again | by a tool under `tools/`, named in the file's header, where the vectors were recorded or generated |
| Never changed | a vector that changes is a change of format, and Colin's to approve |

Not yet in this form: the audio key's vectors, which are literals in `src/audio_key.zig`
with their generator in the spec. Pairing's are the CFRG draft's own.

## How a piece arrives

What moves into this library from a program (`zlktr-xz`'s pieces, by Colin's direction of
2026-11-29: "as portable as possible", with final verification in the emulator) comes the
same way every time.

| Step | |
|---|---|
| 1. A plan, documents only | a branch adding its spec (`docs/spec/<piece>.md`) and a row of [plan.md](plan.md): what it is, its interface with lifetimes, which rules below it meets and how, what it leaves in the program. Reviewed here before any code |
| 2. The code | a branch in a worktree of this repository, the interface first where it is large, then the bodies; handed to this session with what ran |
| 3. Verified and merged here | `zig fmt --check`, `zig build` for every target, the deck's 32-bit tests in an ARMv7 container, and a read of the change |
| 4. Adopted | the program deletes its own copy in the change that takes this library's, and proves it in its emulator check |

Where a piece sits: a module a concern under `src/`, its directory and a map file of the same
name (`src/dsp.zig` and `src/dsp/`), reached from `src/root.zig`. A piece that links C (the
library's database) is a module of its own, never reached from `src/root.zig`.

What stays in the program, always: a board's facts (a frame's layout, a byte's offset, a
panel's geometry, a control map, an LED's place), its threads, rings and sockets, and every
number that is one machine's (it reaches this library as a compile-time parameter).

## Builds

| Step | Does |
|---|---|
| `zig build test` | the tests on this host, the library's database's among them |
| `zig build deck-tests` | the deck's 32-bit test binaries, `core-test`, `library-test` and `mp3-test`, into `zig-out/deck`, to run on the unit or in an ARMv7 container |
| `zig build check` | the library, and its tests, compiled for every target: the deck (`arm-linux-musleabihf`, Cortex-A9, ReleaseSafe), freestanding ARM (ReleaseSmall), WebAssembly (`wasm32-wasi`, ReleaseSmall, so that its tests compile too), macOS arm64 and x86_64, Linux x86_64, Windows x86_64 |
| `zig build` | both |
| `zig build test-deck -fqemu` | the tests in the deck's 32-bit build, where `qemu-arm` is installed |

This host has no `qemu-arm`. The deck's test binary is run in an ARMv7 container instead:

```sh
zig test src/root.zig -target arm-linux-musleabihf -mcpu cortex_a9 -OReleaseSafe \
    --test-no-exec -femit-bin=<dir>/core-test
docker run --rm --platform linux/arm/v7 -v <dir>:/t:ro alpine:3 /t/core-test
```

A consumer may take the package as a dependency
(`b.dependency("zlktr_core", .{ .target = target, .optimize = optimize }).module("zlktr_core")`),
pinned by hash once releases are pinned. `zlktr-xz` and the desktop do not: each pins core by
a commit in its own `core.lock`, takes that commit's `src` (and, for what links C, its
`third_party/` part) out of core's repository with `git archive`, and makes the module itself
from `src/root.zig`.

How a consumer finds core's repository, in this order:

| | |
|---|---|
| `-Dzlktr-core=PATH`, or the environment's `ZLKTR_CORE` | stated by whoever builds |
| the umbrella's `zlktr-core` | inside the umbrella repository (`ZLKTR`, which holds every component as a submodule): `git rev-parse --show-superproject-working-tree` names it; from a worktree of a submodule, the part of git's common directory before `/.git/modules/` does |
| `zlktr-core` beside the consumer's main checkout | a standalone checkout: the parent of git's common directory's parent |

Inside the umbrella, git's common directory of a submodule is `ZLKTR/.git/modules/<name>`,
so "the parent of the common directory's parent" alone finds `ZLKTR/.git`, not the
umbrella: the second row comes before the third. Core's own build finds nothing of another
project. Any checkout or worktree of core serves, since they share their commits; keep core's
whole history in it (the umbrella's README says so), since a `core.lock` may name any commit.

That holds only while:

| Rule | |
|---|---|
| `src/root.zig` and everything it reaches import only `std` and this repository's own files | the module needs nothing from this `build.zig` |
| The module `zlktr_core` has no imports and no build options | a module that needs C (the database module) is a module of its own, apart from it |
| A change to either is told to `zlktr-xz` and the desktop before it is merged | their build's wiring follows it |

## Gaps

| Gap |
|---|
| Nothing here has run on the unit. The 32-bit tests ran under emulation in a container, which proves the arithmetic and the layout, not the timing or the processor's memory ordering |
| The ring and the published value are tested between two threads on the host only; under a real-time class with a reader pre-empting the writer on one core, they are **unverified** |
| No consumer imports the package yet, so `build.zig`'s module has been exercised only by its own tests |
