# The order of work

Whether something is built is here and nowhere else.

| | Step | State | Shows it works | Needs |
|---|---|---|---|---|
| 1 | Constants, units, identities, the stored enums, the refusal set | built | host tests; the deck's 32-bit build | |
| 2 | The ring, the published value and the published list | built | host tests between two threads; the deck's 32-bit build | Runtime/Supervisor's review |
| 3 | The audio key, with vectors | built; the vectors agree with Library/Disk's second implementation | host tests; vectors | real files on the unit, for where each container's region begins |
| 4 | Library rows as views; the waveform column | built, parts provisional | host tests | the desktop's and Library/Disk's review |
| 5 | The record codec: a stated little-endian layout a type, with vectors | specified in outline ([spec/wire.md](spec/wire.md)) | vectors; a round trip of every type | 4 settled |
| 6 | The 9P2000 codec over whole messages ([spec/ninep.md](spec/ninep.md)) | built | host tests; messages plan9port's client and server exchanged | |
| 7 | Points and the grid as stored values, generic over nothing machine-sized | not started | xzii's own tests, taken with the types | the grid: the Orchestrator's word that its first two users are on xzii's `main` ([open.md](open.md), O2). Points: the deck kinds (O3) |
| 8 | The device state and the remote command | proposed ([spec/device-state.md](spec/device-state.md)) | | the deck kinds (O3) |
| 9 | The schema module: SQLite built from source, create and open, the fixed statements, a write batch; and apart from it the desktop's migration and upkeep ([spec/schema.md](spec/schema.md)) | not started; its requirements are written, and a third consumer, the website through WebAssembly, has asked for it ([spec/server.md](spec/server.md)) | the desktop's `check-schema`; a drive the desktop made opened on the deck | the desktop's schema settled |
| 10 | Tag readers, Serato's grid and markers, the `deck.conf` codec | not started; they exist in xzii | xzii's tests, moved with them | the migration (O1) |
| 11 | The device tree's files: records, requests, `ctl` | not started | | 5, 6, 8 |
| 12 | Asset kinds and their layouts, or the analysis-file codec | **held** by Library/Disk | | the container decision (O10) |

| 13 | The sort key: the fold from text to a key, with its version and vectors ([spec/schema.md](spec/schema.md#sorting-text-a-sort-key)) | specified in draft ([spec/sort-key.md](spec/sort-key.md)), accepted by the desktop for its order and by xzii's database position for the deck's cost: ready to build; pure, and needs no SQLite | vectors the desktop reviews for order and xzii's database position for the deck's cost | |

Next for this session: step 13, the sort key, whose draft both reviewers have accepted;
then step 5, the record codec. Pairing is built and merged ([spec/ninep.md](spec/ninep.md)).
Step 6's reference vectors are recorded from plan9port ([spec/ninep.md](spec/ninep.md#how-it-is-checked)).
