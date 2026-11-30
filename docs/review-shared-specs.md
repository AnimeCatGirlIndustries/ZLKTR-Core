# The deck's review of the shared specs

Read by `zlktr-xz`'s coordinator (2026-11-22) at this library's `eb6c251`, against xzii's
documents at `bfd982e7`: one reader's findings, read and not run. Figures marked (arith.)
are arithmetic from xzii's "about 4 ms a page written", not measurements. `lock.md` is left
out: venue features are parked ([open.md](open.md), O42).

This file holds each finding and where it stands. A finding leaves it when the spec it
touches says the answer.

## The five the deck cannot build against

| | Finding | Proposed here | Who decides |
|---|---|---|---|
| D1 | `point`, `list_track`, `track_tag` and `track_file` have no `rev` and no `deleted`, so a deck cannot answer `changes` for them along one index range, nor send a cleared point as a delete | **Accepted by the desktop** (2026-11-29): each of the four gets its own `rev` and `deleted` with an index on `rev`. A point's identity across libraries is (track uid, kind, slot), so a cleared slot is a tombstone of that key; a list's change is found as the greatest `list_track.rev` a list since the peer's rev, so a deck never rewrites a list row for a track added during a set | this library, with the desktop |
| D9 | whether an `apply`'s commit or a pushed chunk runs while a stick's lanes play; if it does, the file and the database allocate during a set, which the deck's rule forbids | **Agreed with `zlktr-xz`**: neither runs while any lane of that stick holds audio; the job is `waiting` until that stick's lanes are idle. Stricter than the deck's write rule because both allocate. The deck's own small writes during a set (a play's rows, a point set or cleared, the session's anchor) stay under its write rule: a stick is written only while every loaded lane holds its write-ahead window resident (6 s inside the 8 s guaranteed), each write bounded and allocating nothing. A job waiting when the stick is pulled or the deck stops has touched nothing on the stick; its answer is this library's to state | settled |
| D13 | a reading deck copies another's `library.db` whole (O36), but xzii's sized library is 88.8 MB against a reservation of 64 MiB; the copy takes over 7 s (arith.), restarts at any commit, and plays commit every few seconds, so during a set it may never finish. Half the file is row waveforms | (a) row waveforms leave `library.db` for the assets (the container, O10), which roughly halves it; (b) the serving device makes the copy as a consistent snapshot at a moment none of its lanes plays, and the reading deck takes `changes` after it rather than a new copy at every commit | Colin, in a session of its own (O43) |
| D14 | `ctl scan`, `eject` and the `library` event name a library by uid; a drive with no library, an unknown schema or the wrong file system has none, so the scan that would create a library cannot be asked for, and that drive cannot be ejected | **Agreed with `zlktr-xz`**: a drive is named by its slot on the device wherever it may have no library, by uid where it has one; the `library` event carries both. A slot is a small index tied to a physical socket, stable while the drive stays in (on the XDJ-XZ, the two USB-A ports behind one hub; which socket is port 1 is still with Colin) | settled; into tree.md with the tree's files |
| D21 | `changes` never splits a rev, yet is held to the device's `changes_rows`; a desktop writing a mounted drive may put tens of thousands of rows in one transaction | **Changed by the desktop** (2026-11-29): the cap binds every library a deck may read and every writer, the local library's included (a deck may read it over 9P); and each split transaction is self-consistent on its own: what a row names (file before track, track before point and track_file, list before list_track) is committed in the same or an earlier transaction, so a reader stopping between any two sees nothing dangling. Its value is the least `changes_rows` a device may state, measured on the unit | this library, with the desktop |

## The deck's answers

From xzii's documents at `bfd982e7`, drawn by `zlktr-xz` with citations (storage spec,
stick, database, remote and container plans). Standing as xzii left it.

| | Answer | Standing |
|---|---|---|
| D27 | only the disk thread touches a stick; a pushed file is written into `incoming/` and committed; the one file a deck writes as built is `deck.conf`; points set on the deck are written nowhere as built | the first and `deck.conf` built; push and copy specified, not built. "Never edits an audio file in place" was proposed, never decided. In drive.md |
| D28 | the `.part`, `.new`, rename-over sequence, with repair at mount | built for `deck.conf`, host-tested only; unproven on the unit. In drive.md |
| D29 | `incoming/` removed at mount; a walk 65 ms a directory (measured, one stick); embedded art used only if already in the jog's form, read at selection | the walk measured; the rest specified. drive.md now makes `incoming/` flat and bounded |
| D2 | the deck dates nothing itself; `clock` dates the running session once; while a set plays it writes a play begun and ended, a point set or cleared, a grid edited, batched at most every few seconds and at eject, under the write rule | specified, not built. Measured on an earlier draft: eight plays 81 ms middle, 902 ms worst. Open: whether the anchor is a database write, when, and whether any other `*_ms` may be stamped after `clock`; proposed: the deck stamps nothing but the anchor. xzii disagrees with itself on a play's counters (D5's proposal to the desktop is unanswered) |
| D8 | a deck may create a library at the version it knows; 4 KiB pages (measured best on the unit); the deck's open as built: growth 1 MiB, journal limit 4 MiB | pages measured; growth and journal are guesses; creation specified, not built. Open: `auto_vacuum`'s value, and a deck-made library's name, `meta.created_ms` (absent until a device with a clock gives it) and `device` (O32) |
| D16 | a scan is asked from the screen, one stick, never at mount or in the background; a directory read a unit; `XZII/` skipped; rows committed at most `batch_rows` at a time; paused while that stick's lanes play; no merge, migration, index build, row waveforms or rotation | specified, not built. Not in xzii: marking missing files. A scan through the tree runs on a screen scan's terms (Colin: network disks behave like local, O45) |
| D19 | eject is asked on the screen, per stick: the stick's decks stopped, waiting writes made, the database closed, synced, unmounted; through `ctl` it becomes what a touch becomes, unloading that stick's decks first; a stick that cannot be written drops what would have been written | specified, not built. A network eject does what an eject at the screen does, a heard deck included (Colin: network disks behave like local, O44) |

## The desktop's answers to the rest (2026-11-29)

| | Answer |
|---|---|
| D22 | the writer is carried by sync's records, but recorded once a transaction, not a column on every row: a table `rev_writer (rev INTEGER PRIMARY KEY, device INTEGER NOT NULL)`, one row a commit, written by whoever commits, joined by `changes`, kept as tombstones are. The missing refusal words are accepted: `batch_too_large`, `file_not_in_place`, `venue_locked` (parked), a full drive, a WAL file present, a wrong `application_id` |
| D3 | accepted: the sort indexes cover `deleted`, `content` and `variation_rank`; `hide=played` still needs the session's plays and is not covered |
| D4 | accepted for the audio region's offset and length on `file` and the artwork's name; the grid's form waits on the container (O10) |
| D2's counters | a counted play on a drive writes its play rows alone; a track's counts are worked out later, by the desktop from the plays; the deck stamps no counter |

## The rest

| | Spec | Finding | Kind |
|---|---|---|---|
| D2 | tables | the deck dates the running session's anchor after `clock`, which "these transactions and no others" omits; whether it may stamp other `*_ms` columns after `clock` | mismatch |
| D3 | tables | no sort index covers `deleted`, `content` or `variation_rank`, so a tombstone or a hidden row skipped is a table page read (about 5 ms cold on a stick) | mismatch |
| D4 | tables | a load by row needs columns that are absent: the audio region's offset and length, the artwork's name, the grid | mismatch |
| D5 | tables | every transaction writes the `library` row too, and a play's end re-stamps `rev`, moving two indexes; xzii's 81 ms for eight plays was measured on an earlier draft | cost, to measure |
| D6 | tables | "in a lull" is undefined; each track updated costs its row and three indexes, and its new rev makes it changed on the drive to a merge | cost |
| D7 | tables | the 16 MiB heap is a guess now spread over up to six caches; a scanned track is about 18 pages written twice, about 0.14 s, so 43,669 tracks is about 1.7 h (arith.); `file.path` is uncapped, the deck's slot is 1,024 bytes | cost |
| D8 | tables | a deck may create a library (O13), so the page size (4 KiB measured best), growth step, journal size limit and `auto_vacuum` are format constants, not the caller's; what a deck-made library holds for its name, `meta.created_ms` and `device` | question |
| D10 | sync | no file carries a reading deck's play to the device that holds the library | question |
| D11 | sync | tombstones stay until every known peer has them: on a deck, never | cost |
| D12 | sync | a file resumed by file restarts whole when cut near its end; two drives in one session needs two sticks, unproven | cost |
| D15 | tree | a pushed file's mtime is the clockless kernel's and `Twstat` is refused, so the row's `mtime_ms` cannot match and a later scan reads every pushed file again (assumed, not tested) | blocker, assumed |
| D16 | tree | whether a remote `scan` is by hand only, whether the pause rule holds, and "mark what is missing", which xzii's scan did not do | question |
| D17 | tree | `query`: a playlist sorted by anything but position has no bounded plan; `lists` is the whole tree where xzii answered a level at a time; `track`, `plays`, `match`, `waveforms` have no cap or cursor; whether answers are capped records or whole text | cost |
| D18 | tree | `commit <library> <name> <hash>`: a name with spaces in a spaced line; who makes directories; exFAT's rename over a file is two changes; which thread hashes | question |
| D19 | tree | whether `eject` from the network may unload a deck that is heard | question |
| D20 | tree | `device` has `batch_rows` here, four fields in sync's records, none in the device state; the job states differ | mismatch |
| D22 | sync records | no column holds a row's writer; `batch_too_large`, `file_not_in_place`, `venue_locked` are not in `Refusal`, nor words for a full drive, a WAL file present or a wrong `application_id` | mismatch |
| D23 | sync records | `batch_rows` counts rows where the cost is pages: a track about 14, a play about 5, each written twice, uncuttable, behind a 1 to 6 s stall with 8 s ahead, and within the stop's four seconds a stick | cost |
| D24 | sync records | `apply` finds every conflict before any write (a lookup a row, about 10 ms cold); its answer may hold `batch_rows` whole rows; text has a `u16` length over uncapped columns; what a pending `apply` answers on a pulled stick or at power-off | cost |
| D25 | sync records | the content hash on a 32-bit core, with the seal, is unmeasured; confirm the deck never hashes a file it did not receive | cost |
| D26 | sync records | a file's key is its audio key, which is not unique | question |
| D27 | drive | "no audio file is written by a deck" against the tree, where the holding deck stores pushed audio: if it means never edited in place, say so | mismatch |
| D28 | drive | "written whole" leaves out xzii's sequence (`.part`, synced, `.new`, the directory synced, renamed over, synced, repaired at mount), which a desktop mounting a pulled stick must also follow | mismatch |
| D29 | drive | removing `incoming/` at mount is a walk (65 ms a directory, measured) and perhaps gigabytes unlinked; artwork "with no asset" is a tag walk at selection, against "reads no tags" | cost |

Agreed as written: `XZII/`, `library.db`, `incoming/`, `deck.conf`, version 1 and "ZLKT"
match xzii's code; exFAT only matches xzii's storage spec. No comment from the deck on
variations, rotation, filters, `host_ref`, the local library, the merge rules, matching,
the conflict list, merge order, the website, the desktop's port or larger artwork.
