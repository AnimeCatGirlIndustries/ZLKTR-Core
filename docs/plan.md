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
| 7 | Points and the grid as stored values, generic over nothing machine-sized | built ([spec/model.md](spec/model.md#the-grid)): the grid a union over its state with its anchors as two arrays, the points one value with a word of which are defined; with only what xzii's running program used, from `zlktr-xz`'s account | host tests, xzii's live tests carried; the deck's 32-bit build | |
| 8 | The device state and the remote command | proposed ([spec/device-state.md](spec/device-state.md)) | | the deck kinds (O3) |
| 9 | The schema module: SQLite built from source, create and open, the fixed statements, a write batch; and apart from it the desktop's migration and upkeep ([spec/schema.md](spec/schema.md)) | not started; its requirements are written, and a third consumer, the website through WebAssembly, has asked for it ([spec/server.md](spec/server.md)) | the desktop's `check-schema`; a drive the desktop made opened on the deck | the desktop's schema settled |
| 10 | Tag readers, Serato's grid and markers, the `deck.conf` codec | built and merged: the tag readers ([spec/tags.md](spec/tags.md)), Serato's decoders ([spec/serato.md](spec/serato.md)), the `deck.conf` codec ([spec/config-file.md](spec/config-file.md)) | xzii's tests, moved with them | xzii deletes its copies as it takes these (M2) |
| 11 | The device tree's files: records, requests, `ctl` | not started | | 5, 6, 8 |
| 12 | Asset kinds and their layouts, or the analysis-file codec | **held** by Library/Disk | | the container decision (O10) |
| 13 | The sort key: the fold from text to a key, with its version and vectors ([spec/schema.md](spec/schema.md#sorting-text-a-sort-key)) | specified in draft ([spec/sort-key.md](spec/sort-key.md)), accepted by the desktop for its order and by xzii's database position for the deck's cost: ready to build; pure, and needs no SQLite | vectors the desktop reviews for order and xzii's database position for the deck's cost | |
| 14 | A controller's uid from its factory values ([spec/units.md](spec/units.md#a-controllers-uid)) | built, with vectors made apart from the code; written into no library until Colin answers [open.md](open.md) O32 | host tests; the deck's 32-bit build | O32 |
| 15 | The sealed record: every 9P message inside a ChaCha20-Poly1305 record from `Tattach` on ([open.md](open.md), O30); xzii's 9P position writes it, in a branch merged here | not started; waits on the rethink of the handshake and keying ([open.md](open.md), O42) | its cost a page on the unit's Cortex-A9 first, on the thread that will do it at its class, sent to xzii's Timing and Library/Disk; host tests: a round trip, a tag that fails, a page opened in three parts against the same record opened whole | |
| 16 | The 9P server's connection machine: fids, tags, pairing's state, and dispatch to a tree's files answering bytes, a refusal or pending; generic over capacities, with no I/O, so the deck and the desktop run one ([spec/ninep.md](spec/ninep.md#the-server-machine)); and a directory's stat entries | built and merged, by xzii's 9P position; xzii's own `deck/remote/server.zig` is deleted when it adopts this | host tests with a tree in memory and a client made of the codec and pairing; the deck's 32-bit build | |
| 17 | The shared specs, moved from the desktop: the tables, sync, the tree, the filter grammar ([open.md](open.md), O14) | moved: [spec/tables.md](spec/tables.md), [spec/schema.sql](spec/schema.sql), [spec/sync.md](spec/sync.md), [spec/tree.md](spec/tree.md); the filter grammar, hiding, and devices and libraries into [spec/model.md](spec/model.md) and [spec/device-state.md](spec/device-state.md). The desktop's copies become links | the desktop's `check-schema` against `schema.sql` here | |
| 18 | Specs for what xzii documents and every program shares: the drive's layout, the artwork's format, discovery (O35), the controller lock, the visit record ([spec/server.md](spec/server.md#a-venues-visit)) | drafted: [spec/drive.md](spec/drive.md) (the layout, the artwork's form), [spec/lock.md](spec/lock.md) (**parked** with venue features, O42); discovery in [spec/tree.md](spec/tree.md#the-protocol); the visit record in [spec/server.md](spec/server.md#a-venues-visit). The sealed record is step 15's | | Library/Disk's and Display/GPU's review of drive.md; 9P Streaming's, Runtime/Supervisor's and the server's of lock.md |

## The migration from xzii

Started by Colin, 2026-11-22, and redirected the same day: xzii is wound down, its `main`
final, and its work lands in `zlktr-xz`, a fresh repository that takes this library's
module by path ([open.md](open.md), O40). A piece this library is to hold lands here first;
`zlktr-xz` then uses it, and never brings xzii's copy over. M1 to M4 below were written for
xzii and now name what `zlktr-xz` takes from here instead.

| | Piece | Position | Here |
|---|---|---|---|
| M1 | xzii takes this package as a dependency; the 9P codec is its first import | 9P Streaming | nothing to move: the codec is here. Not yet landed: xzii's `build.zig.zon` has no dependency; it comes with 9P Streaming's `ninep-server` branch |
| M2 | the tag readers, Serato's grid and markers, the `deck.conf` codec; xzii's `Published` replaced by `rt.Published` | Library/Disk | the readers, Serato's decoders and the codec are here; the grid's and the points' types are parameters, not moved (O2, O3). xzii's copies (`deck/library/tags.zig` and the rest) are still there |
| M3 | xzii's SPSC queue replaced by `rt.Ring` | Runtime/Supervisor | nothing to move: the ring is here. Its torn-read test runs on the emulator's four cores and then the unit, as xzii's first step |
| M4 | xzii's musical units reconciled with `units`; xzii's refusals with `Refusal` | Timing; Library/Disk | xzii's float conversions and its lane-shaped refusals stay in xzii |

Next for this session: step 13, the sort
key, whose draft both reviewers have accepted; then step 5, the record codec. Pairing, the
server machine and Serato's decoders are merged. Step 6's reference vectors are recorded
from plan9port ([spec/ninep.md](spec/ninep.md#how-it-is-checked)).

## The review

[review.md](review.md), asked by Colin on 2026-11-22. The bugs are fixed in `zlktr-xz`; this
library's findings with the step named; xzii's structural findings in `zlktr-xz`
([open.md](open.md), O34). Each owner tells this session when one lands, and its state is
written here.

| | Findings | Where | State |
|---|---|---|---|
| Bugs | R1, R2, R3 | `zlktr-xz` | R1 by never bringing xzii's seqlocks over (`rt.Published`, `rt.PublishedList`), R2 and R3 with the disk work. xzii's branch `disk-path-fixes` is kept for reference only |
| Here | R7, R8, R9, R13, R14, R25, R29 | this library | open |
| Here, with step 7 | R5, R6, R28 (their types) | this library | done with step 7: `Grid` a union over `GridState`, anchors as two arrays, `Points` without optionals, `Point.where()` |
| Here, with step 8 | R4 | this library | waits on O3 |
| With M3 | R12, R25: `zlktr-xz` uses `rt.Ring` and `rt.Published` and brings none of xzii's queues over; R19 for the thread frame is done there | Runtime/Supervisor | R19's frame done in `zlktr-xz` |
| In `zlktr-xz` | R10, R11, R12 (`model/published.zig`, with M2), R16 to R19, R21, R22, R26, R27 | the owners named in the review | at the move |
| The engine | R15, R20, R23, R24 | Audio/Deck | **held for Colin's word** |
| For Colin | R30 | the engine, when it moves | O33: yes, measured first |

