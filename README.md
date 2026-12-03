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

The library every ZLKTR program shares: the deck program on the XDJ-XZ, the desktop
program, and a web page through a WebAssembly build. It says what a library, a track, a
device and a deck are as data, and holds the code that stores, sends and shares them.

It is two Zig modules:

- **`zlktr_core`** (`src/root.zig`): types and pure functions only. No I/O, no clock, no
  threads, no allocation of its own, no C. Every size is fixed when the program is
  compiled, and no atomic is wider than 32 bits, because the deck's processor has none.
- **`zlktr_library`** (`src/library.zig`): the library's database, with SQLite compiled in
  from `third_party/sqlite`. It is a module of its own because it links C.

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

The targets are the deck (32-bit ARM Linux, Cortex-A9), freestanding ARM, WebAssembly,
macOS, Linux and Windows. To run the tests as the deck's 32-bit build, without the unit:

```sh
zig build deck-tests    # writes zig-out/deck/core-test and library-test
docker run --rm --platform linux/arm/v7 -v "$PWD/zig-out/deck:/t:ro" alpine:3 \
    sh -c '/t/core-test; /t/library-test'
```

Or `zig build test-deck -fqemu` where `qemu-arm` is installed.

## Related projects

| Repository | What it is |
|---|---|
| [ZLKTR-XZ](https://github.com/AnimeCatGirlIndustries/ZLKTR-XZ) | The primary ZLKTR runtime on the XDJ-XZ: the deck program, the supervisor (PID 1), and the root images they live in (the utility image, the recovery image with its flash tools, and the system volume for the root on flash) |
| [ZLKTR-Core](https://github.com/AnimeCatGirlIndustries/ZLKTR-Core) | The core library shared across targets: the data model and its codecs, real-time primitives, 9P with pairing and encryption, mDNS discovery, settings, the library's database |
| [ZLKTR-Linux](https://github.com/AnimeCatGirlIndustries/ZLKTR-Linux) | The Linux kernel for the XDJ-XZ, with its drivers: the microcontroller links, the audio card, the display |
| [ZLKTR-UBoot](https://github.com/AnimeCatGirlIndustries/ZLKTR-UBoot) | The U-Boot loader and boot tooling for the XDJ-XZ: network boot by TFTP and the NAND slots |
| [ZLKTR-Emulation](https://github.com/AnimeCatGirlIndustries/ZLKTR-Emulation) | QEMU, its extensions and tooling for emulating the XDJ-XZ, used to test without the hardware |
| [ZLKTR-Services](https://github.com/AnimeCatGirlIndustries/ZLKTR-Services) | Development tools for the project's resources: image packaging, the TFTP server, unit and emulator leases, NAND writers |
