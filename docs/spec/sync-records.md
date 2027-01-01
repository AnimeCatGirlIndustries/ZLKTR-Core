# Sync's records: what crosses in `changes`, `apply` and `events`

**Requirements. Of them, the fields `device` gains alone are in code**
([below](#what-device-gains)). The fields and rules are the desktop's, from its
data-streaming session (2026-11-22, its `docs/streaming/records.md`, uncommitted there and
sent here by message). This library owns the layouts, the codec and the vectors;
the rules they carry are [sync.md](sync.md), the tree's files that carry them
[tree.md](tree.md); the codec's rules are [wire.md](wire.md).

## `changes`

A request is one line on a fresh fid: `since <rev> [limit <rows>]`. The answer is read by
`Tread`s at rising offsets on that fid.

| Part | Fields |
|---|---|
| Header | the library's uid; `from_rev`, the rev asked; `upto_rev`: every row with `from_rev < rev <= upto_rev` is in this answer; `library_rev`, the library's rev now (ask again from `upto_rev` while it is behind); the count of rows |
| A row | its table; upsert or delete (a delete is a row with `deleted = 1`); its key ([below](#a-rows-key)); its `rev` in the answering library; the device that wrote it; its body, the table's row record, absent for a delete |

An answer **never splits a rev**: a limit is rounded up to a whole rev, so a merge sees whole
transactions. On a deck the limit is held to the device's `changes_rows`, since the disk
thread builds the answer in bounded units.

## `apply`

| Part | Fields |
|---|---|
| Request header | the library's uid; the count of rows, at most the device's `batch_rows` |
| A row | its table; upsert or delete; its key; its body; `seen_rev`, the target's rev of this row its writer last saw, 0 for a new row; the device that wrote it first (not the desktop relaying a merged row) |
| Answer | taken or not; `upto_rev`, the target's rev after, when taken; then each conflict: its table, its key, the refusal (`changed`), and the row as it now is |

A batch is **one transaction, all or none**: any conflict writes nothing, every conflict
comes back, and the desktop merges again and resends. `play` and `session` rows never
conflict: they are a union by uid. The answer comes only once the transaction has committed
and synced; on a deck that may wait out a whole set, so a reader puts no deadline on it.

## A row's key

Rows with a uid of their own (track, file by its audio key, list, tag, session, play, note)
are keyed by it. Rows that are a pair or a slot have no uid, and are given none: their key is
what names them in the schema, as a tagged value the codec writes with its table.

| Table | Key |
|---|---|
| `track_file` | the track's uid and the stem's index |
| `point` | the track's uid, the point's kind and its slot |
| `list_track` | the list's uid and the track's uid |
| `track_tag` | the track's uid and the tag's uid |
| `grid` | the track's uid (provisional: whether the grid is a row waits on [open.md](../open.md), O10) |

Proposed here instead of a uid derived from the parent: nothing is hashed, nothing can
collide, and a key reads as what it is.

## `events`

One tagged record each; a read returns every event since that fid's last read.

| Case | Fields |
|---|---|
| `library` | the library's uid; appeared, scanning, ready, read-only, refused or gone; a refusal if refused; its rev |
| `library_rev` | the library's uid and its new rev: a desktop syncs on it |
| `play` | the library's uid, the play's, the track's; begun or ended |
| `job` | its number; scan, incoming, commit, apply or asset; queued, running, waiting (held by the stick's write rule), done or failed; done and total; a refusal if failed |
| `fault` | the fault, raised or cleared |
| `settings`, `resync` | none |
| `deck` | a deck's state: waits on [device-state.md](device-state.md) and O3 |

## What `device` gains

`batch_rows`, the most rows an apply may carry; `changes_rows`, the most a changes answer
holds; `write_ahead_ms`, the audio ahead a stick's write rule wants, so a desktop can explain
a wait; `connections_free`. They are fields of the record
([`src/model/device.zig`](../../src/model/device.zig)). The deck and the desktop fill
`connections_free`; the other three are 0 in both until `changes` and `apply` are served.

## A file's content hash

Agreed with the desktop: `file.content_hash` is XxHash64, seed 0, over the whole file's
bytes in order, worked out by the holder as it writes them and compared at `commit`. Its
work is to catch a write cut short or spoiled on a stick, not an adversary: the sealed
connection already authenticates what crossed. Its cost on the Cortex-A9 is to measure with
the seal's.

## Refusals proposed

| Word | Refuses |
|---|---|
| `batch_too_large` | an `apply` of more rows than the device's `batch_rows` |
| `file_not_in_place` | an `apply` whose rows name a file whose bytes are not yet committed to the library |

Neither is `no_audio`, which is a library that holds no audio at all. Both go into
`Refusal`'s sync group with the codec.

## Gaps

| Gap |
|---|
| Assets cross as bytes through a writable node of their own, never in `apply`, each commit carrying every asset written since the last, up to a cap: agreed by the desktop and Library/Disk, and waiting on the container (O10) |
| The tables' enum and each table's row record are written with the codec |
| A `file` row's key is given as its audio key, which two copies share; its root and path are what name it, if such rows cross at all |
