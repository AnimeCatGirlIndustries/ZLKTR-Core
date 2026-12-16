# zlktr-core: instructions for a session working here

The portable library every zlktr program shares: the data model, the units, the codecs and
the primitives between threads. Its consumers are `../zlktr-xz` (the deck program),
`../zlktr-desktop`, and the website through a WebAssembly build. The way in is [docs/README.md](docs/README.md);
the rules the code is held to are [docs/design.md](docs/design.md).

## The stack, to confirm before acting

| Question | Claim | How to confirm |
|---|---|---|
| Repository and checkout | `zlktr-core` inside the umbrella repository `ZLKTR` (a submodule; Colin, 2026-12-12), on `main`. The standalone checkout beside it is retired | `git rev-parse --show-toplevel --abbrev-ref HEAD --show-superproject-working-tree` |
| Language | Zig 0.17.1, standard library only | `zig version` |
| Exclusive resources | none: no port, device, lock or lease. Docker is used only to run the deck's test binary | |
| Peers | whoever else is working in the umbrella or a worktree of it; the sessions of the standalone folders are retired | `ListAgents` |

## Before a change is done

```sh
zig fmt --check src build.zig
zig build              # the host's tests, and the library and its tests compiled for every target
```

and, for anything a deck thread may call, the tests in the deck's own 32-bit build
([docs/design.md](docs/design.md#builds)).

## Rules

- A piece of work that crosses the projects is one plan, made by one session in a worktree
  of the umbrella, each project's part on a branch of that project and landed by that
  project's rules (Colin, 2026-12-16: "We are no longer siloing ourselves to just one
  subsystem. If we need to make changes to core, xz, and the emulator; that needs to be part
  of a cohesive plan, and done in this session as well"). Nothing is written in another
  checkout's working tree: a session works in its own clones.
- xzii is wound down (its `main` final at `bfd982e7`); its work lands in `zlktr-xz`, which
  builds this library's module from `src/root.zig` at the commit its `core.lock` names, taken from this repository by `git archive` (zlktr-xz's main 3c3bff4): what merges here reaches it only when it moves the lock. A piece this library is to hold
  lands here first, and `zlktr-xz` never brings xzii's copy over ([docs/open.md](docs/open.md),
  O40). An API both the deck and another program speak is agreed with `zlktr-xz` before it
  is fixed (O14).
- Merging is the working session's own (Colin, 2026-11-22: "I don't ever want to approve a merge
  again"). A branch handed over is merged once it is verified here: `zig fmt --check`,
  `zig build` for every target, the deck's 32-bit tests run, and a read of what it changes.
  Commits on `main` in this checkout follow the same rule. `main` is pushed to GitHub
  (`origin`, public) after each verified merge without asking (Colin, 2026-12-03), since
  `zlktr-xz`'s CI builds core from there at its `core.lock`; each push is first checked
  for anything private (no Ethernet address, serial, host address, key, local path, or
  anything from a deck's own software). A branch worth keeping is pushed
  too, never forced (Colin, 2026-12-13).
- The umbrella `ZLKTR`'s pointers are kept by the session in its main checkout (the umbrella's
  `AGENTS.md`): a component's pointer is moved when a commit is on its origin's main: recorded on `ZLKTR`'s `main` with
  git's plumbing (a temporary index, `commit-tree`, `update-ref`) and pushed, never by
  switching the umbrella's checkout or a submodule's working tree, which others may be on. Its submodules are fetched and pushed over SSH.
- A change to a public signature a consumer already calls (`zlktr-xz`, the desktop) is
  told to that consumer before it lands, with the commit, so its build is not broken by
  surprise.
- A stored enum's case is never renumbered; an audio-key vector never changes. Either is a
  change of format and is Colin's to approve.
- Never in a commit or a message: a unit's Ethernet address or serial number, or any
  host's address; anything taken from a deck's own software or storage; and no reference
  to where private material is kept (Colin, 2026-12-12: nothing here points at a store of
  evidence, by path or by name). That removes the path, never the data: a reading is
  written here outright, its numbers and results with the builds, the date and who took it.
  What stays out is identity values, raw logs and captures, manuals, firmware and backups,
  and any path to where they are kept. A test's bytes are made by the test or by a tool here and say what they
  are for; every address and serial in this library's vectors is made up.
- A number is declared once, in `src/constants.zig`.
- A fact is written in one document and linked from the others. A spec ends with its gaps.
