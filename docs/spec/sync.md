# Sync and file transfer

**Draft 1; nothing is built.** How changes and files move between two libraries. The tables
are [tables.md](tables.md); the files in a device's tree that carry them are
[tree.md](tree.md); what crosses in `changes`, `apply` and `events`, field by field, is
[sync-records.md](sync-records.md).

## What sync is

Between two **libraries**, not two devices: the local library and a drive, wherever the
drive is (mounted on this computer, or in a deck on the network). Each direction is the same
operation.

| Step | Does |
|---|---|
| 1. Changes | rows written since the peer last had them are sent, by `rev` |
| 2. Matching | tracks are joined across the two libraries |
| 3. Merge | each incoming row is applied by its table's rule |
| 4. Files | audio and analysis the receiver lacks, for the tracks it was asked to hold, are copied and verified |

A drive does not hold the whole local library: which tracks it holds is the DJ's choice, the
playlists and tracks put on it. Steps 1 to 3 run over what both hold.

## Changes: a counter, not a clock

Every library has a change counter, `library.rev` of its own row (a `u64`,
ordered within one library only). A transaction that writes takes the next value and stamps
it on every row it touches. A delete of a synced row sets `deleted = 1` with a new `rev`;
the row stays until every known peer has it.

For each peer a library keeps two numbers: the peer's `rev` it holds up to, and its own
`rev` the peer holds up to. "What changed since" is then one index range a table
(`WHERE rev > ?`), on either side, with nothing compared. A counter and not a wall clock,
because the deck has none and a computer's clock that jumps would lose or resurrect edits.

## Matching

| Case | Joined by |
|---|---|
| The row was copied from one library to the other before | `uid` |
| Both scanned the same audio independently | `audio_key` of stem 0, with equal `frames`; the receiver's track takes the sender's `uid` |
| Neither | a new track on the receiver |

## Merge rules

One rule a table, each chosen so that no question is put to the DJ in the ordinary case.
These are the desktop's proposal, not yet approved policy ([open.md](../open.md), O8).

| Rows | Rule | Because |
|---|---|---|
| `play` | union by `uid`; never changed once ended | a play happened; both sides keep it. `play_count`, `last_played_rev` and `last_played_ms` are worked out from the union, so counts made on a drive and on the computer add up |
| `session` | union by `uid`; `name` from the side that changed it; `started_ms` from whichever side has one | the desktop is what dates a session the deck wrote |
| `note` | union by `uid`; a body edited on one side only since the last sync, that side's; on both, the local library's | notes are added far more than edited, and the deck cannot stamp an edit with a time |
| `track`'s descriptive fields, `rating`, `colour`, variation | changed on one side only since the last sync: that side. On both: the local library's, and the drive's value kept in a conflict list the desktop shows | the computer is where editing is done |
| `point` | by slot: changed on one side only, that side's; on both, the local library's, and the drive's to the conflict list | a cue set at a gig must not be lost to an unrelated edit at home |
| `list`, `list_track` | changed on one side only: that side, whole. On both: the local library's, the other kept as a copy named for its drive | merging two reorderings invents an order nobody made |
| `tag`, `track_tag` | union; a delete wins over no change. Two tags whose names are equal under the fold's tables alone ([tables.md](tables.md#the-tables)) are one: the receiver's tag takes the sender's uid, as matching does for a track, and its `track_tag` rows follow, so a tag both libraries made is never refused | |
| `file`, `root`, `library`, `device`, `asset` | not merged: each library describes its own files and peers | |
| `library.sign_alg`, `library.sign_key` | never carried by sync, in either direction: written when a drive is prepared and by nothing else | one key a library, and each drive is a library of its own, so a lost drive is invalidated alone |

### Who merges, and in what order

A merge is the desktop's alone. The deck appends plays to the library on its stick and never
merges; a batch arriving for a stick in a deck was merged by the desktop before it was sent.


The desktop writes merged plays in play order, setting each track's `last_played_rev` as it
goes, so that the receiving library's `rev` order is play order as far as anything knows it:

| Order | By |
|---|---|
| Sessions that have a `started_ms` | that time |
| Plays within a session | `loaded_at_ms` |
| Sessions with no `started_ms` | after those that have one, in their origin library's `rev` order |

Agreed with the disk subsystem.

## Files

| Topic | Rule |
|---|---|
| What is copied | a track's audio files, its analysis, and its rows |
| Where it lands on a drive | audio under one directory the desktop owns on that drive, laid out as `Artist/Album/file` from the tags; the DJ's own folders already on the drive are indexed where they are and never moved. Analysis where the container plan puts it (O10) |
| Who sends, who stores | the sender writes the file into the holder's `incoming/`; the device that holds the drive stores it. On a deck the bytes reach the stick only through its disk thread ([tree.md](tree.md#sending-files-to-a-library)) |
| Written how | not settled: [drive.md](drive.md#a-tracks-file-added-to-a-drive-proposed) proposes the file at its own path with a note beside it, and no rename |
| Committed | one way only: `ctl commit` with the file's hash, which the holder compares with what it wrote before the file is the drive's; `Twstat` is refused. The rows that name a file are applied after the file is in place |
| Answered when | `commit` and `apply` answer once synced to the drive, which on a deck may take a whole set: the reader sets no deadline on them |
| Resumed | by file: a file is whole or absent, so a broken sync restarts at the first file not there |
| While a set plays | on the deck, a transfer is the disk thread's lowest-priority work, cut into chunks, under the deck's rule for writing a stick ([schema.md](schema.md#what-the-decks-stick-costs)) |

## Over 9P

files and frames move by 9P2000, the original dialect, not
HTTP; and a device's state, a screen of rows, a change batch, a load asked for and a job's
progress are files in the one tree a device serves ([tree.md](tree.md)). The codec, pairing
and the server's connection machine are [ninep.md](ninep.md); every connection is sealed end
to end from `Tattach` on ([ninep.md](ninep.md#the-seal)). A transfer is verified by the file's hash before its rename
and resumed by file.

How a deck's disk thread drives a 9P read as it drives a stick's page read (one `Tread` in
flight a connection, a reply read into its arena page, a missed deadline dropping the
connection with the pulled stick's answer) is the deck's, in its
`docs/components/deck/notes/streaming-plan.md`.

A device may have no drive of its own, and the far end of a connection is as likely another
deck as a computer. So nothing names a track by a path: a track is named by
library and track `uid`; a device's decks are a list; `DeviceKind` grows by a case; plays
are written to the library the track is in, by the device that holds it.

## Gaps

| Gap |
|---|
| Nothing here is measured: a 9P read's round trip on the unit, a sync of 1,000 tracks, the merge's cost on the deck |
| The merge rules are the desktop's proposal (O8) |
| What a person set against what a file said ([import.md](import.md#what-is-a-persons), proposed). The rules above do not know the two apart, and must before a library that has both is synced: `edited` and `origin` cross with their row; a person's value wins over a file's, on whichever side; of two values files gave, which file is newer is not known to the other side, so the local library's stays; and a point or grid a person cleared is kept as long as its track, not until every peer has it, or the next reading of the file brings it back |
| Two libraries' `file_plays` for one track: where one read from a file what the other has as plays, neither adding them nor taking the higher is right ([C16](../library-plan.md#decisions)) |
| A row sent whose track the receiver does not have, as one it has [forgotten](import.md#when-a-track-is-forgotten): the sender includes the track with any row that names it, or the receiver asks for it |
| Deleting from a drive: when a track removed from the local library is removed from a drive, and whether its file goes with it |
| The conflict list: where the desktop keeps the losing side's values |
| Discovery and multicast announcements have a shared draft, [discovery.md](discovery.md); O35 remains open. Sync uses TCP/9P, not multicast |
