# The order of work

Whether something is built is here and nowhere else.

| | Step | State | Shows it works | Needs |
|---|---|---|---|---|
| 1 | Constants, units, identities, the stored enums, the refusal set | built | host tests; the deck's 32-bit build | |
| 2 | The ring, the published value and the published list | built | host tests between two threads; the deck's 32-bit build | Runtime/Supervisor's review |
| 3 | The audio key, with vectors | built; the vectors agree with Library/Disk's second implementation | host tests; vectors | real files on the unit, for where each container's region begins |
| 4 | Library rows as views; the waveform column | built, parts provisional | host tests | the desktop's and Library/Disk's review |
| 5 | The record codec: a stated little-endian layout a type, with vectors | specified in outline ([spec/wire.md](spec/wire.md)); sync's records' fields and rules are the desktop's ([spec/sync-records.md](spec/sync-records.md)) | vectors; a round trip of every type | 4 settled |
| 6 | The 9P2000 codec over whole messages ([spec/ninep.md](spec/ninep.md)) | built | host tests; messages plan9port's client and server exchanged | |
| 7 | Points and the grid as stored values, generic over nothing machine-sized | not started | xzii's own tests, taken with the types | the grid: the Orchestrator's word that its first two users are on xzii's `main` ([open.md](open.md), O2). Points: the deck kinds (O3) |
| 8 | The device state and the remote command | proposed ([spec/device-state.md](spec/device-state.md)) | | the deck kinds (O3) |
| 9 | The schema module: SQLite built from source, create and open, the fixed statements, a write batch; and apart from it the desktop's migration and upkeep ([spec/schema.md](spec/schema.md)) | not started; its requirements are written, and a third consumer, the website through WebAssembly, has asked for it ([spec/server.md](spec/server.md)) | the desktop's `check-schema`; a drive the desktop made opened on the deck | the desktop's schema settled |
| 10 | Tag readers, Serato's grid and markers, the `deck.conf` codec | not started; they exist in xzii | xzii's tests, moved with them | the migration (O1) |
| 11 | The device tree's files: records, requests, `ctl` | not started | | 5, 6, 8 |
| 12 | Asset kinds and their layouts, or the analysis-file codec | **held** by Library/Disk | | the container decision (O10) |

| 13 | The sort key: the fold from text to a key, with its version and vectors ([spec/schema.md](spec/schema.md#sorting-text-a-sort-key)) | specified in draft ([spec/sort-key.md](spec/sort-key.md)), accepted by the desktop for its order and by xzii's database position for the deck's cost: ready to build; pure, and needs no SQLite | vectors the desktop reviews for order and xzii's database position for the deck's cost | |
| 14 | A controller's uid from its factory values ([spec/units.md](spec/units.md#a-controllers-uid)) | built, with vectors made apart from the code; written into no library until Colin answers [open.md](open.md) O32 | host tests; the deck's 32-bit build | O32 |
| 15 | The sealed record: every 9P message inside a ChaCha20-Poly1305 record from `Tattach` on ([open.md](open.md), O30); xzii's 9P position writes it, in a branch merged here | not started | its cost a page on the unit's Cortex-A9 first, on the thread that will do it at its class, sent to xzii's Timing and Library/Disk; host tests: a round trip, a tag that fails, a page opened in three parts against the same record opened whole | |
| 16 | The 9P server's connection machine: the fid table, tags, pairing's state, and dispatch to a tree's files answering bytes, a refusal or pending; generic over capacities, with no I/O, so the deck and the desktop run one | agreed with the desktop's streaming session and xzii's 9P position, which writes it here, interface first; xzii's own (`deck/remote/server.zig`, all of it pure machine) is deleted when it adopts this; the deck keeps the I/O around it: its thread, ring and sockets, the tree's node module, and the capacities as parameters | | 6, 15 |

## The migration from xzii

Started by Colin, 2026-11-22. Each piece lands here first, from the position that owns it
in xzii, through this session; then in xzii through its Orchestrator, with xzii's copy
deleted in the same change.

| | Piece | Position | Here |
|---|---|---|---|
| M1 | xzii takes this package as a dependency; the 9P codec is its first import | 9P Streaming | nothing to move: the codec is here |
| M2 | the tag readers, Serato's grid and markers, the `deck.conf` codec; xzii's `Published` replaced by `rt.Published` | Library/Disk | the readers move here; the grid's and the points' types are parameters, not moved (O2, O3) |
| M3 | xzii's SPSC queue replaced by `rt.Ring` | Runtime/Supervisor | nothing to move: the ring is here. Its torn-read test runs on the emulator's four cores and then the unit, as xzii's first step |
| M4 | xzii's musical units reconciled with `units`; xzii's refusals with `Refusal` | Timing; Library/Disk | xzii's float conversions and its lane-shaped refusals stay in xzii |

Next for this session: step 13, the sort key, whose draft both reviewers have accepted;
then step 5, the record codec. Pairing is built and merged ([spec/ninep.md](spec/ninep.md)).
Step 6's reference vectors are recorded from plan9port ([spec/ninep.md](spec/ninep.md#how-it-is-checked)).
