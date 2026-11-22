# zlktr-core: instructions for a session working here

The portable library every zlktr program shares: the data model, the units, the codecs and
the primitives between threads. Its consumers are `../xzii` (the deck program),
`../zlktr-desktop`, and a server to come. The way in is [docs/README.md](docs/README.md);
the rules the code is held to are [docs/design.md](docs/design.md).

## The stack, to confirm before acting

| Question | Claim | How to confirm |
|---|---|---|
| Repository and checkout | `/Volumes/PMD/Projects/zlktr-core`, on `main`, one checkout | `git rev-parse --show-toplevel --abbrev-ref HEAD` |
| Language | Zig 0.17.1, standard library only | `zig version` |
| Exclusive resources | none: no port, device, lock or lease. Docker is used only to run the deck's test binary | |
| Peers | the consumers' sessions: "xzii - Orchestrator" and xzii's positions, and the desktop's | `ListAgents` |

## Before a change is done

```sh
zig fmt --check src build.zig
zig build              # the host's tests, and the library and its tests compiled for every target
```

and, for anything a deck thread may call, the tests in the deck's own 32-bit build
([docs/design.md](docs/design.md#builds)).

## Rules

- Nothing is written in another project's tree. A change another project needs is asked of
  its owner by message.
- Nothing moves out of xzii until Colin starts the migration. Until then a type that xzii
  also defines is written here to match xzii's, and xzii's is the source
  ([docs/open.md](docs/open.md), O1).
- A stored enum's case is never renumbered; an audio-key vector never changes. Either is a
  change of format and is Colin's to approve.
- A number is declared once, in `src/constants.zig`.
- A fact is written in one document and linked from the others. A spec ends with its gaps.
