# ZLKTR-Core

> [!WARNING]
> **Here be dragons.** ZLKTR replaces the software on a Pioneer DJ XDJ-XZ. Using it
> means building and flashing your own boot images, kernels and root filesystems, and
> writing to the unit's NAND flash. **You need to know what you are doing: a mistake can
> brick your controller.** Back up the stock flash before you touch it, and keep a way
> to restore it.
>
> This is **very much a work in progress**. Interfaces, formats and procedures change
> without notice, much is unfinished or unproven on hardware, and nothing here is
> supported by or affiliated with Pioneer DJ / AlphaTheta.

Shared library for the XDJ-XZ deck and desktop applications. It says what a library, a track, a
device and a deck are as data, and holds the code that stores, sends and shares them.

The build exports three Zig modules.

- **`zlktr_core`** (`src/root.zig`): types and pure functions only. No I/O, no clock, no
  threads, no allocation of its own, no C. Every size is fixed when the program is
  compiled, and no atomic is wider than 32 bits, because the deck's processor has none.
- **`zlktr_library`** (`src/library.zig`): the library's database, with SQLite compiled in
  from `third_party/sqlite`. It is a module of its own because it links C.

- **`zlktr_mp3`** (`src/mp3.zig`) wraps the bundled minimp3 decoder.

## Where things are

| Path | What it holds |
|---|---|
| `src/root.zig` | the map of `zlktr_core`: one line for each part |
| `src/constants.zig` | every number and name the formats fix, declared once |
| `src/rt/` | what threads share without waiting: the ring and the published value |
| `src/ninep/` | 9P2000 between devices: the codec, pairing, the client and server machines, the link and its encryption |
| `src/mdns.zig`, `src/discovery.zig` | finding other devices on the local network |
| `src/settings.zig`, `src/config_file.zig` | the settings a DJ chooses, and the text file on a drive that holds them |
| `src/model/`, `src/units.zig`, `src/ids.zig` | the data model, the units it is measured in, and identities |
| `src/audio/`, `src/tags.zig`, `src/audio_key.zig` | reading audio files' headers and tags, and what identifies a file's audio |
| `src/sinc/`, `src/sortkey/` | the resampler, and the sort key for text |
| `src/library/` | the database module |
| `src/testdata/`, `src/*/testdata/` | test vectors, made by the tools in `tools/` apart from the Zig code |
| `tools/` | the scripts that make the vectors (run with `uv run`) |
| `docs/` | the documentation: start at [docs/README.md](docs/README.md) |

The documents that matter most:

- [docs/architecture.md](docs/architecture.md): how the pieces fit and how the main
  mechanisms work.
- [docs/design.md](docs/design.md): the rules the code is held to, and the builds.
- [docs/spec/](docs/spec/): one specification for each part, each ending with its gaps.
- [docs/plan.md](docs/plan.md): the order of work, and what is built.
- [docs/open.md](docs/open.md): what is undecided.

## Building and testing

You need Zig 0.17.1. Nothing else is fetched.

```sh
zig build test      # the tests on this machine
zig build check     # the library and its tests compiled for every target
zig build           # both
zig fmt --check src build.zig
```

On a machine that other work shares, `check`, `zig build` alone and the container below start as many
compilers as it has processors. From the umbrella `tools/test core-check` runs the check in the machine's
one build place, `tools/test core-check test-deck-container` the container's tests too; type
`zig build test -j2` here.

Origin runs the format check and `zig build` on every pushed branch and tag, on
Linux and macOS, and the deck tests below on Linux ([workflow](.github/workflows/ci.yml)).

The targets are the deck (32-bit ARM Linux, Cortex-A9), freestanding ARM, WebAssembly,
macOS, Linux and Windows. To run the tests as the deck's 32-bit build, without the unit:

```sh
zig build test-deck-container   # runs them in an ARMv7 container (Docker), the image named by its digest
zig build deck-tests    # or writes zig-out/deck/core-test, library-test and mp3-test, to run on a unit
```

Or `zig build test-deck -fqemu` where `qemu-arm` is installed.
