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
- The migration from xzii is under way (Colin, 2026-11-22): reviewed pieces one at a time,
  each landing here first through this session, then in xzii with xzii's copy deleted in
  the same change. A type xzii still defines is not written here a second time; xzii's is
  the source until its piece moves ([docs/open.md](docs/open.md), O1).
- Merging is this session's own (Colin, 2026-11-22: "I don't ever want to approve a merge
  again"). A branch handed over is merged once it is verified here: `zig fmt --check`,
  `zig build` for every target, the deck's 32-bit tests run, and a read of what it changes.
  Commits on `main` in this checkout follow the same rule. Pushing is still his to ask for.
- A stored enum's case is never renumbered; an audio-key vector never changes. Either is a
  change of format and is Colin's to approve.
- A number is declared once, in `src/constants.zig`.
- A fact is written in one document and linked from the others. A spec ends with its gaps.
