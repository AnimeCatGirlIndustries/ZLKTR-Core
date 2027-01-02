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

What every ZLKTR program shares: the player's for the XDJ-XZ, the desktop's, and a web page's to come. It
says what a library, a track, a machine and a deck are as data, and holds the code that reads, sends, plays
and draws them.

It is two Zig modules:

- **`zlktr_core`** (`src/root.zig`): types and pure functions. No I/O, no clock, no threads, no allocation
  of its own, no C. Every size is fixed when the program is compiled, and no atomic is wider than 32 bits,
  because the player's processor has none.
- **`zlktr_mp3`** (`src/mp3.zig`): the MP3 decoder, minimp3 compiled in from `third_party/minimp3`. It is
  apart because it links C.

| To find | Look in |
|---|---|
| how the parts fit, and which directory has what | [docs/architecture.md](docs/architecture.md) |
| the rules the code is held to, its builds and its tests | [docs/development.md](docs/development.md) |
| what a part promises | [docs/README.md](docs/README.md), which lists a page for each |
| what is next, and what is not decided | [docs/plan.md](docs/plan.md) |
| what a word of the application means | the umbrella's [docs/specs](../docs/specs/README.md) |

## Building and testing

You need Zig 0.17.1. Nothing else is fetched.

```sh
zig build test -j2   # the tests on this computer
zig build pictures   # a picture of each screen, to zig-out/pictures
zig fmt --check src build.zig
```

The check for every target and the player's 32-bit tests start as many compilers as a computer has processors. From the
umbrella, `tools/test core-check` and `tools/test core-check test-deck-container` run them with a bound. The rest is in
[docs/development.md](docs/development.md#builds-and-tests).
