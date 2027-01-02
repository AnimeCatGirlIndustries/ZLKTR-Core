# Development

How Core is built, tested and changed. The way of working for the whole project is the umbrella's
[docs/development/](../../docs/development/README.md), and what is next is the [plan](plan.md).

## Builds and tests

You need Zig 0.17.1. Nothing else is fetched.

| Command | Does |
|---|---|
| `zig fmt --check src build.zig` | the format |
| `zig build test -j2` | the tests on this computer |
| `zig build check` | the library and its tests compiled for every target: the player (`arm-linux-musleabihf`, Cortex-A9, ReleaseSafe), freestanding ARM and WebAssembly (`wasm32-wasi`), both ReleaseSmall, macOS arm64 and x86_64, Linux x86_64, Windows x86_64. On a computer that other work shares, by the umbrella's `tools/test core-check`, which bounds its width |
| `zig build test-deck-container` | the player's 32-bit tests, run in an ARMv7 container (Docker) whose image is named by its digest. Or `tools/test core-check test-deck-container` |
| `zig build test-deck -fqemu` | the same but for the MP3 decoder's, where `qemu-arm` is installed |
| `zig build deck-tests` | their two programs, `core-test` and `mp3-test`, in `zig-out/deck`, to run on a player |
| `zig build pictures` | a picture of each screen in `zig-out/pictures` ([scene.md](spec/scene.md#pictures)) |

GitHub runs the format, `zig build` and, on Linux, the player's tests in the container on each push ([the workflow](../.github/workflows/ci.yml)).

Programs fetch this repository as a Zig package, at the commit in their own `build.zig.zon`. This one's `build.zig.zon` lists the paths they receive: keep it complete. A change is tried in
a program built with `--fork` before it lands ([the umbrella's guide](../../docs/development/README.md)).

## Rules

Each holds for every public function. One that departs from a rule says so in its doc comment, with the reason.

### For every target

| Rule | Because |
|---|---|
| The standard library alone: no C library, no call of the operating system | the player's supervisor is freestanding, and its program links musl |
| No atomic wider than 32 bits | the player's Cortex-A9 has none |
| No `usize` in a stored or sent value, or in arithmetic with a time or a count of frames | a nanosecond count added to a `usize` compiles on a 64-bit computer and not for the player |
| Integers of 128 bits may be used | tempo and grid conversions stay exact with them on 32 bits |
| No float in a record, and none for a position, a time, a tempo or a count | every machine then agrees to the frame. A measured float, as a clock's fit, stays in the thread that measures it. Audio is the exception: samples, and the state of what shapes them, are `f32` |

### On a hot path

For everything that [an audio block or a frame may call](spec/realtime.md).

| Rule | Because |
|---|---|
| No allocation: each buffer is the caller's | all memory is fixed at the start, and locked |
| No lock, wait, I/O or logging | a deck's thread waits in one place alone, its own ring |
| A constant bound on each call's work, stated. No loop is bounded by what a file or a machine says | a block has a deadline |
| No read that tries again | see [between threads](architecture.md#between-threads) |
| No large value on the stack: a buffer over a few hundred bytes is the caller's | the player's disk thread has 256 KiB. A table copied there once ended the program |
| No clock is read: a time is an argument | the caller says which clock, and a test needs none |
| No global state, and no function pointer or table of functions | what is called is chosen when the program is compiled |
| Every queue, list and table has its room fixed when compiled. What does not fit is refused by a stated rule, never cut short | memory is constant |

### Effects

| Rule | Because |
|---|---|
| A function changes only what it is handed by pointer, and says which | effects are where the caller can see them |
| One that needs bytes takes a reader with `readAt(offset, buffer) error{ReadFailed}!usize`, chosen when compiled | the disk thread drives it from its ring, the desktop from `std.Io`, a test from memory |
| A type that crosses threads has its size checked as it compiles | it cannot grow unseen past the room it has |
| A change that two threads can see is one atomic step | a reader sees the old value or the new, never part of each |
| A path is bytes, and is never read as anything else | a drive's names need not be text |
| A change of state does no I/O: it gives back the effect that is wanted | one that fails has then changed nothing that nobody saw |

### Lifetimes

Every public type and function says who owns each piece of memory, and for how long a result is valid.

| Kind | Rule | Example |
|---|---|---|
| Value | holds no pointer. It is copied freely and may cross threads | `MonoNs`, `Refusal`, `waveform.Column` |
| View | holds slices borrowed from who made it, valid until they say. It never crosses a thread. Copy to keep | `model.device.Device` |
| Placed | holds its own storage. It is placed once before its threads start, and never moved or copied | `rt.Ring`, `rt.Published` |

Static memory, as a case's name or a constant's bytes, is valid for the program's life, and is said to be.

### Cases and data

| Rule | Because |
|---|---|
| A stored or sent enum has a number for each case, fixed by a test, and none is used again | a drive outlives a build |
| A number from a drive or the network becomes an enum through a function that gives null for one unknown | a newer machine's case is no crash |
| A value that is one of several things is a tagged union, switched over with no `else` | a new case is a compile error where it matters |
| What differs between kinds, boards or modes is a table of data, read by one piece of code | |
| A list that a person might extend, as sorts or a setting's options, is data, never an enum | |

### Files

| Rule | Because |
|---|---|
| A file named for a directory is its map alone, as `src/audio.zig` is for `src/audio/` | a thing is found by reading one short file |
| A file takes a number from `constants.zig`, never from another file's copy | a number has one place |
| A part that links C is a module of its own | a program that needs types alone links no C |
| A test is beside the code, in the same file | a type and what it promises are read together |
| A doc comment names the page in `docs/spec/` that it follows | |

## Vectors

A program that cannot import this package, and any second implementation that checks one here, is held to the same vectors. So a vector is **data, in a file**, never only a literal
in a Zig test.

| | |
|---|---|
| Where | under a `testdata/` directory beside the code |
| Form | text: `#` begins a comment, and a line is a name and hexadecimal bytes, or as the directory's `README` says. Nothing needs this library to read one |
| The Zig tests | embed the same files |
| Made | apart from the Zig code: by hand, by a program under `tools/` run with `uv run`, or by recording another program. The file's head says which. Two are this library's own output, read back by two other readers: `arrow_written.txt`, whose head says so, and `store.txt`, which has no head (`tools/store_vectors.py`) |
| Names, addresses and serial numbers in them | are made up |
| Changed | never. A vector that changes is a change of the format |

The audio key's vectors are still literals in `src/audio_key.zig`, their generator in [its page](spec/audio-key.md). Pairing's are the CFRG draft's own.

## A change

Write the failing test, then the code, then run the checks above and the program that uses it. Before a prototype's code is taken, compare what it assumes of ownership, of a queue's room and of what is kept with the pages here. Ask of a change to shared data or to who owns it:

| Could it be that | Then |
|---|---|
| a reader waits for a writer it has interrupted | stop the writer in the middle of a publication. The reader gives a whole value, or none, within its bound |
| two fields can say what cannot both be true | one tagged union, and a test of each refusal and reset |
| a buffer that is lent outlives what owns it | say how long it is valid, and test the storage used again |
| a hot loop walks past cold data | keep what it reads together. Measure on the player before changing an alignment or a width |
| two callers convert the same thing differently | put the conversion here, its limits fixed by vectors made apart |
