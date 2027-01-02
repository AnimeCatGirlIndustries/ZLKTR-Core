# Core

Read [development](docs/development.md) and the relevant [contract](docs/README.md).
Use a component branch. For cross-component work use one umbrella worktree
with independent clones. Keep edits in the active worktree.

- Reproduce a behavior change with a focused failing test. Make it pass, then
  simplify. Generate small deterministic fixtures and independent format vectors.
- Keep hot paths bounded. No allocation, blocking, I/O, clock reads or locks.
  State slice lifetimes and capacities, test overflow and keep atomics at most
  32 bits. [Real-time contracts](docs/spec/realtime.md) define publication.
- Keep machine choices in consumers. Define format constants once in
  `src/constants.zig`. Preserve stored enum numbers and audio-key vectors.
  Treat changes to either as format decisions requiring explicit approval.
- Keep source and tests independent of private data and machine paths. Exclude
  credentials, device identifiers, captures, firmware and vendor documents.
- Run `zig fmt --check src build.zig`, `zig build test -j2` and, before a push, the check for every
  target by the umbrella's `tools/test core-check`, not `zig build` by hand. For deck paths run the
  [ARM tests](README.md#building-and-testing). Update affected specs and open
  checks with the change.
- Land and push verified work without a separate approval round. Push the Core
  commit before a consumer names it in `build.zig.zon`. Follow the umbrella
  rules for recording tested pins. Never force a shared branch.
