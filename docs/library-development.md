# Library development: pruning, refactoring and order of work

A library is not yet built in any program. Core can create and open a SQLite
file and check its version. Desktop serves one folder, the files a deck plays
converted to its page form. The deck browses folders. What is built is in
[plan.md](plan.md) and each consumer's development page. This document states
what to delete, what to consolidate and the order of the remaining work.

Read at Core `548fe48`, XZ `0444bc7` and Desktop `df693eb`. The rows about
building and linking Core were read again at Core `025115b`, XZ `ab79a3c` and
Desktop `00b4533`. The prune table, the rows of piece A1, the lost device event
and the documentation defects were read again at Core `99a7424`, Desktop
`0f7f399` and XZ's prune, on `d465719`. Findings come from reading source, and
[what the unit gives](#what-the-unit-gives) from the board's documents and
readings on the unit. Paths use `core:` for Core `src/`, `xz:` for XZ
`src/deck/` and `dt:` for Desktop's root. A path with no prefix is from the root
of the repository the row names.

Storage design is in [library decisions](library-plan.md). This document
orders the work and does not restate that design.

## Decisions that gate the work

The last column says what each decision gates. Decisions 1 and 2 are settled, 4
is built but for its SQLite options and 3 is answered. Phases 0 to 2 wait for
nothing but the folder's order in decision 14, and one [documentation
defect](#documentation-defects) that waits for decisions 5 and 6. Decisions 9 to
13 are the library's reach beyond its own store. Decision 14 comes from the
proposed [deck transport](spec/deck-transport.md) and decision 15 from the
[audio form](spec/audio-form.md).

| | Decision | Recommended | Gates |
|---|---|---|---|
| 1 | Restore the decision record. The documents cited questions, steps and answers they no longer defined | Settled and done in Core: the answered decisions are a table in [library-plan.md](library-plan.md#answered), restored from the text at Core `632f4e2`, and every label Core cites is defined or gone. The same is done in XZ and Desktop | Phase 0 |
| 2 | Start consolidation before the catalogue layout is chosen | Settled: yes. None of it depends on storage | Phase 1 |
| 3 | The deck's play report has no caller outside one machine test | **Answered: play counts stay.** The report is kept, and phase 6 gives it a caller and a holder | Phase 6 |
| 4 | How a consumer builds Core's C-backed modules | Settled and built for the package: Core's `build.zig` is the one definition, each consumer takes Core as a Zig package at the commit its `build.zig.zon` names, and the package offers `zlktr_library` and `zlktr_mp3`. Open for phase 4: no consumer imports `zlktr_library`, and the package builds it with the test's SQLite flags, which leave out the write-ahead log and threads, while Desktop's local library needs both. Recommended: the package takes a program's own SQLite options from the consumer and keeps the shared flags fixed | Phase 4's linking |
| 5 | C9: the Arrow track store is the catalogue of tracks, and where it lies | The catalogue: every track of a library is a row there, and SQLite keeps the playlists, the points and the history beside it. A file of its own under `.zlktr`, not an entry of a pack, so any Arrow reader opens it by path. How the two files change together, and how a deck pages it, is [below](#the-track-store-beside-sqlite) | Phase 4 |
| 6 | C1 and C6: the tables of version 1 and the two-part version | Version 1 holds tracks and their files, points, grids, playlists and the history of plays. Tags, notes and filter views come after as additions. The owner chooses among those features, and the tables follow without a sitting. The version is in two parts, settled: a reader opens its own major at any minor, and a minor only adds | Phase 4 |
| 7 | C5: an MP3's audio region | As [audio](spec/audio.md) proposes, with vectors | Phase 4: an MP3's row |
| 8 | Whether a deck ever creates a library. One recorded answer says a deck scan may. The plan's C7 answers not in the first build, and its C11 says a deck never writes the store | Not in the first build | Phase 5 |
| 9 | Whether a drive prepared for the stock program is read | No. The stock program's behaviour and formats are not a requirement. A collection reaches a drive through Desktop's import alone | Phase 3 |
| 10 | What a deck writes to a drive. C11 forbids every deck write to the store. A commit on a drive measured near 200 ms, worst near 2 s, with stalls of 1 to 6 s | The store stays read-only on a deck. Plays, and later cues and a kept prepare playlist, go to [the drive's log](#the-drives-log), written by the deck beside the store and folded in by Desktop. A write to it is a request to the deck's shuttle | Phase 5 |
| 11 | Filesystems | exFAT alone: one filesystem to test, read and written by macOS | Phase 5 |
| 12 | AAC in QuickTime: 3,478 of the 43,669 files of one private collection, 8%, a reading the repository cannot repeat. Core's header knows PCM, FLAC and MP3 | A phase after phase 5, which the [order](#order-of-work) does not yet number, unless the owner wants it sooner: the desktop can convert it before any of the library is built ([below](#aac-converted-by-the-desktop)). Until then such a file is listed and refused by name | That later phase |
| 13 | The drive's one folder. Decided: every setting and the library live in the one dot folder on the drive, settings a file there, none on the unit. Settings are specified by the proposed settings store (Core `topic/ui-plan`, `docs/spec/settings-store.md`). The file is `deck.conf` today (`constants.drive.settings_file`); its new name comes with that work | `.zlktr/settings.conf` and `.zlktr/drive.conf`, both text in Core's line form, beside the database, the packs, `incoming/` and decision 10's log. `drive.conf` holds the drive's uid, the layout's version and the name and build of what prepared it. A desktop writes it. A folder without it is not a library. A deck makes the folder for settings alone and never makes `drive.conf`, the database or a pack. A newer layout: the library is refused and the drive is browsed by folder | Phase 5 |
| 14 | The list a deck's next and previous track come from, and the prepare playlists. Decided in outline: the view the track was loaded from, in its order; two prepare playlists that a track, an album, a playlist or a selection is added to and that are rearranged; a wrap at a list's end that a playlist may set for itself. The library owns the list's value, a prepare playlist's rows, storage and screen | One Core interface: a list (a folder, a library view with its sort and what narrowed it, a playlist, a prepare playlist) and an entry's own number give the entry after and before, "end" or "changed". A prepare playlist is a playlist row of its own kind, shown and edited on Desktop with the rest. On a deck it holds copied sources up to a fixed capacity, in memory, and what a deck adds or reorders goes to the log of decision 10, never the store. The wrap is a playlist column Desktop writes. Proposed for Desktop's server, which converts ahead: each prepare playlist's revision number and its entries in order, each a path under the shared folder, read again when the revision is another | The folder's order in phase 2. The rest in phases 4 and 5 |
| 15 | Audio in the deck's page form ([audio form](spec/audio-form.md), a WAV of 44,100 Hz, stereo, 24 bits, known by its own header and the conversion's mark in it, with no field in any record). A deck takes such a file's bytes as pages from a desktop or from a drive; a WAV without the mark is decoded. A served or stored file in that form is derived: its audio key cannot be made again from it, and its file version changes when the source's tags are written | The library's row is keyed by the source's audio key and says the stored form. Path and version name a file, never a count: the library resolves a `played` line to a row when it receives it and counts against the row, so a tag edit, a rename or a converter's release moves no play count. A row is the authority for its marks' rate and frames; a served file whose own mark differs loads and plays with the row's marks not applied, the deck says so, and the play is still reported. The library calls playable what a deck plays from a drive. Whether a rate a deck refuses is converted is open in the audio form; this document recommends one answer: the desktop converts it, preparing a drive converts the same from its first build, and one converter in Core does both. [Drive](spec/drive.md) says where a stored file of this form lies, its name and that it may be remade | Phase 5 |

## The track store beside SQLite

Proposed, for decisions 5 and 6. Desktop alone writes both.

| | |
|---|---|
| A change to both | each writing of the store is a new file, its generation in its name, written and synced first. One SQLite transaction then names it and makes every change that goes with it, and the file before is removed after. A pull at any point leaves the old pair or the new one |
| Edits between writings | none are laid over the store in version 1: a reader reads a track in one place. Desktop writes the store again a short while after the last edit. At 17 MB for 43,669 tracks that is nothing on a Mac's disk; on a stick it is to be measured before this is fixed. Past what a stick bears, the edits are rows of SQLite laid over the store, and that table must be in version 1 |
| A row of SQLite whose track is not in the store | shown as missing, never an error |
| A page on a deck | the columns a list shows, and the order it is sorted by, are read whole into memory once after the drive is mounted, and every page is then memory. A text is two reads at new places and a sort scatters its rows, so 12 rows of two texts read cold are up to 48 reads; at the 20 to 30 ms of the [reading below](#measurements-to-reuse) that is about 1 s, against the 58 ms of phase 5. That limit is from SQLite, whose index keeps a page together |
| Its memory | bounded at compile time; 8 MiB proposed, not measured. For 43,669 tracks two texts of about 25 bytes, their offsets and one order come to about 2.7 MB, about 0.13 s at 19.5 MiB/s. A library that does not fit is paged from the drive, slower, and the deck says so |
| Before the store's form is fixed | one page read cold, and the columns read whole, timed in the deck's program on the unit |

## The drive's log

Proposed, for decision 10. What a deck adds to a drive that has a library: plays first; cues and
a kept prepare playlist later, if the owner has them. It is not called a journal, which is the
name of SQLite's own file in the same folder. A deck writes it nowhere on a drive with no library.

| | |
|---|---|
| An entry | its length, kind, a uid of its own and a check over it. One that is cut short or fails its check is ignored with whatever follows it, so a pull during an append loses what was being added and nothing before it. The next entry is written over that tail, never after it, or it would be ignored too |
| Its track | by the row's uid, or its audio key; never by path and version |
| Written | appended by the deck's shuttle after its urgent reads, entries gathered, one sync an append: the sync is what stalls a drive |
| Its greatest size | a constant, not chosen. At it the deck adds no more, says so once on the drive's row, and goes on playing |
| Folded in | by Desktop, in one SQLite transaction, and the log is emptied after. Cut between the two, the same uids are folded again and change nothing. A play that also came over the network has the same uid and counts once |
| A kind Desktop does not know | kept: the log is not emptied while it holds one, so an older Desktop loses nothing of a newer deck's |
| Preparing a drive | folds its log first. A library is never written over a log not folded in |
| A cue, when they come | says which version of the points it was made on, so that one also edited on Desktop is seen. What is done then is settled with cues |

## AAC converted by the desktop

Proposed, for decision 12. The desktop serves an AAC file in the deck's page form, as it does
an MP3 or a FLAC, so a deck needs no decoder. It waits for no other phase.

| Needed | |
|---|---|
| A decoder on the desktop | the Mac's own (AudioToolbox), a C interface called from `dt:platforms/macos`. No third-party code. Core takes it as a type beside the MP3 decoder's, begun with the file's configuration bytes and given a packet at a time: unlike an MP3's frame, an AAC packet does not say where it begins or ends. A program with none passes a type that says so and serves the file as it is |
| The header in Core | the QuickTime container read for the rate, the channels, the configuration, the place of each packet and the count of frames, without the encoder's delay and padding. The served size must be exact before a sample is made. The packets' tables are about 4 bytes a packet, some 600 KB for an hour, and may lie at the file's end: read in pieces, every offset and count checked |
| Which files | AAC-LC at first. HE-AAC, which states half the rate it decodes to, and ALAC, which lies in the same container, are refused by name until decided for |
| The tags in Core | the container's own text, its picture, and Serato's objects where they lie in it, written into the served file as they are for the other formats |
| An audio key | over the packets as they lie in the source, never over decoded samples; defined with vectors before a library holds such a row, as decision 7 is for an MP3 |
| The decoder's own version | it is the system's and may change with it, so one source may give other samples after an update. The conversion's mark takes the decoder's version in, or the audio form says that such a change is not seen. Tests compare within a tolerance |

Read on 2026-12-28 on an M1 with the Mac's own tools, one generated stereo file of 420 s at
44,100 Hz and 256 kbit/s: the file states 18,522,137 frames, 2,112 of delay and 935 of padding;
that many frames were decoded; a click written at frame 200,000 was decoded at frame 200,000;
all of it took 0.4 s. The delay was in the encoder's `iTunSMPB` text. Not looked at: the decoder
fed one packet at a time, a file by another encoder, one that states no delay, and where Serato's
points lie against the decoded frames. An error there moves every cue, so real files are compared before this is offered.

| Still refused by a deck | |
|---|---|
| An AAC file on a drive, put there by hand or on a drive prepared without conversion | the deck decodes none |
| A protected file, HE-AAC and ALAC, a mono one, a rate no deck takes | on a drive and from a desktop alike |

A drive prepared by the desktop may hold the converted file in place of the source: 264,600
bytes a second, so 79 MB for five minutes against about 10 MB at 256 kbit/s. For 3,478 tracks of
five minutes, a length assumed, that is 276 GB. Preparing a drive therefore converts AAC for the
tracks put on it and never for a whole collection unasked. A decoder on the deck would avoid the
size; none has been looked at.

## What the unit gives

The design answers to the unit's hardware and to readings taken on it. What
the stock host program did with a library is recorded privately and is not a
reason for anything here.

| | The unit | Bearing |
|---|---|---|
| USB | One high-speed host port on the SoC. One two-port hub on the board carries both jacks, switches each jack's 5 V and takes its over-current line. A hub plugged into a jack is a second tier | Two drives always share one 480 Mbit/s link |
| Reads, measured | A flash drive alone: 19.5 MiB/s on a jack, 19.3 MiB/s behind an external four-port hub. Two at once: 28.3 MiB/s in all, 14.2 each. One 4 KiB read at a new place: 20 to 30 ms. The kernel caps a request at 120 KiB | A hub costs nothing measurable. Reading two drives together costs each about a quarter of its speed, so reads are ordered across the link, not for each drive. A page of rows must be a few reads, each 20 to 30 ms cold |
| Input | A USB keyboard with a pointer appears as keyboard, system, consumer and mouse input devices beside the touch screen, with no driver of ours | Text for a search can come from a keyboard. No document yet says which thread reads it |
| Card | The SoC's card bus goes to an unfitted debug header. There is no card socket | Drives are USB alone |
| Filesystems | Whatever the kernel is built with. [Drive](spec/drive.md) takes exFAT | Decision 11 |

## Prune

Delete in the change that proves no caller, with the owning tests.

| Where | Remove | Reason |
|---|---|---|
| `dt:tools/check-discovery.py` | Run it on a network or remove it | Run on 2026-12-27 where the process may send no multicast: no packet was seen, so none is checked. It needs a session macOS lets onto the local network |

Hold these. Each waits for a named phase and is removed there if it gains no caller.

| Held | Until |
|---|---|
| `model.library` rows, the stored enums, `audio_key.compute`, `sortkey`, `Play.counts`, the `constants.drive` names but the settings file's two | Phase 3 gives them a caller |
| Unused SQLite wrappers (`bindInt`, `bindText`, `bindBlob`, `columnBlob`, `reset`) | Phase 4 statements |
| `Device` fields `tree_version`, `schema_version`, `batch_rows`, `changes_rows`, `write_ahead_ms`, zero in every program | Phase 6. Removing them changes a record on the wire and needs approval as a format change |
| The deck's play report: `Request.played`, `Disk.counted`, `Loader.played`, `net/plays.zig` and the write access in `Files.submitPeer` | Phase 6. Kept by decision 3 |
| Refusal numbers with no user, the gap at 130, and 162, which `core:refusal.zig` keeps for `batch_too_large` | Never renumbered. Release 162 if phase 4 gives it no user |

## One definition for each shared rule

Every row was duplicated at the revisions above. A row says where part of it
is closed since, and leaves the table when all of it is. The third column is
the one definition. The last column names the piece of phase 1, or the later
phase, that closes the row.

| Concept | Definitions today | One definition | Closed by |
|---|---|---|---|
| A uid as 16 hex digits | Core, the deck and Desktop's Zig use the one pair. Left: the Mac window's Swift writes its own (`Device.uidText`, `dt:platforms/macos/App/Sections.swift`) | `ids.Uid.text` and `parse`, handed over the C boundary | A1 |
| A file's version | Core has the rule: the time in seconds, 32 bits, clamped, as Desktop's qid has it. Left: the deck's open (nanoseconds, cut by the loader), the deck's listing (seconds, cut) and Desktop's own function take it; and `Opened` gives a drive's whole time, when the residents need it ([files](spec/files.md)) | `files.op.versionOf` | A2 |
| A path and a name | Core has the rules and both caps (a name 765 bytes, a path 4,096), and the deck's navigator, its plays, Desktop's server and its `list` and `fetch` use the path's. The shared folder's own path is the computer's, which this rule does not cover. Left: the deck's navigator and Desktop's server take `files.op.isName` for the check each has beside `wellFormed` | `files.op.isName`, `files.op.wellFormed`, `constants.files` | A1 |
| The keys a server keeps | 4 in the deck's configuration (`xz:config.zig`), 4 in Desktop's server and 4 in its test host | A value in `constants.ninep`, or [ninep.md](spec/ninep.md) saying that it is each program's own | A1 |
| The served tree's names | `lib`, `audio`, `device` built in Desktop, parsed in the deck's loader, copied in each test host | Constants with one builder and parser | A3 |
| The root and `device` nodes | The deck, Desktop and Desktop's test host. The fixed qid path and the open-mode rule differ between them | A host of fixed nodes in Core, embedded by each program | A3 |
| A listing entry as sent | `listing.put` writes qid path and time as zero, so Desktop encodes its own | `listing.put` carrying both | A3 |
| Pairing glue | The deck, Desktop and Desktop's test host | `link.Server` takes `Pairs` | A4 |
| Reaching a peer and resuming | The reach's state in `xz:threads/Disk.zig` and the functions of `dt:src/app/net/Outward.zig` | One machine in Core | A5 |
| A session as a volume | The peer half of `xz:files/Files.zig` and `dt:src/app/net/Remote.zig` | One piece over `link.Client` and `files.op` | A5 |
| Refusals and faults | `xz:disk/volume.zig` has its own `Refusal`. Fault mappings in the deck and in Desktop | `core.Refusal` and one mapping | A5 |
| Fixed-size text | `listing.Name`, three types in the deck, `State.Text` in Desktop | `listing.Name` | A6 |
| A browser's row | `listing.Window.Row` copied to the deck's `browser.Row`, then to `scene.browser.Row` | One row type that a listing and a library page both fill | A6 |
| A drive's state in words | The deck's INFO table and the browser's kinds, which show five states as empty | One table from one enum | A6 |
| The settings file | Core's codec on the deck. Desktop's parser ignores a bad line where Core's refuses | Core's codec | Phase 3, with Desktop's roots |
| Audio facts | `audio.Header` cannot fill `model.library.File`: no channel count, bitrate or container | Import, phase 3 | Phase 3 |

## Two paths to one result

| Path | Today | One path |
|---|---|---|
| A desktop for a test | Four hand-built hosts: Desktop's test controller, the deck's system peer test, its machine peer test and the rig in `xz:net/tree.zig`. None is the real server and their trees differ | Core's host of fixed nodes, and one test where the deck's peer half meets Desktop's real server |
| Validating a setting | `Store.parse` and `Command.parse` check the same fields separately in Desktop | One |

## Defects found

| Defect | Where | Phase |
|---|---|---|
| The drive counters `swept`, `passed_over` and `overlooked` are counted and never read | `xz:threads/Disk.zig`, `xz:disk/volume.zig` | 2 |
| A random source that fails is retried without bound, holding a core | `xz:threads/Net.zig`, `Disk.zig` | The deck's thread work |
| 48 random bytes are drawn for every 9P message | `xz:threads/Net.zig` | The deck's thread work |
| `Files.put` asserts its queue has room | `xz:files/Files.zig` | The deck's thread work |
| A stalled peer holds a lane for 10 s. No keepalive on the deck, no read deadline on Desktop | both | 1, with the reach |
| A directory's whole listing is allocated without bound for each open fid | `dt:src/app/net/Serve.zig` | 2 |
| A qid's path is a hash of the path | `dt:src/app/net/Serve.zig` | 1 |
| Blocking file and network calls on the owner's task | `dt:src/app/App.zig` | 3 |

## Documentation defects

| Defect | Repair |
|---|---|
| Store, container and schema disagree on the catalogue, stored sort keys, signed numbers, the detail chunk's rows, where an edited grid lives, and `list_track`'s key | Settle with decisions 5 and 6 |

## Order of work

Each Core piece lands on a Core branch. Each consumer adopts it and deletes
its copy in the change that advances Core in its `build.zig.zon`. Test both consumers before
moving the umbrella pins. Phases 1 and 2 can run together in separate
worktrees. Phase 3 needs phase 1's identity, version and path pieces.

| Phase | Work | Done when |
|---|---|---|
| 0. Documents | Left: the [defect above](#documentation-defects), which waits for decisions 5 and 6. No source change | Every cited label resolves. Build state is in one document a repository |
| 1. Consolidation | Pieces A1 to A6 as the [table](#one-definition-for-each-shared-rule) labels them, in that order. A6 also moves the navigator to Core | Every row labelled A1 to A6 has one definition and the copies are deleted. One test runs the deck's peer half against Desktop's real server |
| 2. Prune and browse | Built: a listing kept across pages, a bad name skipped and counted, a folder's fault shown, a file's version and length checked at a refill. Left: the prune table. A drive's state shown. An order for rows. The [defects](#defects-found) marked 2: the drive counters read or removed, and Desktop's listing bounded | Every name in the prune table is gone or has a caller, and every held name has its phase. A page turn costs one page's reads. A file replaced during play is refused by name |
| 3. Import and Desktop's files | Core: import as a pure function from header, tags, markers and audio key to a row, with a test tying each row field to a schema column. A scan's reconciliation with no I/O. Desktop: several roots, a cancellable scan, a bounded channel to the owner, a published window of sorted rows held in memory, a root change that keeps other connections | A generated directory of 50,000 files scans, cancels and restarts while a controller lists and reads. Proposed limit: no served read or listing takes longer than 1 s during the scan, against the deck's 10 s peer deadline. Past the limit the scan yields to serving. A stale result cannot fill a removed root. Track text is on Desktop's screen |
| 4. Storage | After decisions 5 to 7, decision 4's SQLite options and the list's storage in decision 14. Consumers link `zlktr_library`. The store's reader, then its writer, with vectors from a second implementation and refusals for a truncated footer and a false offset. Schema version 1. Statements with their query plans tested. The service with `submit`, `turn` and `take` | Desktop writes a library that reopens. The deck's 32-bit build reads it in the ARM tests |
| 5. A prepared drive | A path's bytes round-tripped between macOS and the deck's exFAT first. Desktop writes `.zlktr` on a drive. The deck opens it on a library thread and pages tracks by a sort. Track text on the deck's screen | A drive made on Desktop browses and loads on the unit. Proposed limits, twice the [earlier readings](#measurements-to-reuse): open within 36 ms cold, a page of 12 rows within 58 ms cold and 0.62 ms warm. A write to the drive's log is the shuttle's, after its urgent reads, and delays no load. Past a limit the phase is open and the page's shape or the schema is revisited |
| 6. The library over 9P | The tree's library nodes. A `ctl` holder on Desktop and the tag writer. A play meter on the deck. A deck reading a peer's store by ranges | A play heard for 30 s is counted once across a retry and a restart of the link. The play report has a caller |

## Dependencies on other work

| Work | Shared ground | Ownership |
|---|---|---|
| The deck's control surface plan (XZ `wip/surface-api-plan`) | The browser's page and row, and what the screen says for a fault and a drive's state | This work owns the row type, the page's state and the listing. The surface owns navigation events, selection and scroll. Agree the page's interface before A6 or phase 2 changes a row |
| The settings store and the screen (Core `topic/ui-plan`) | The drive's folder, the whole-file write, the browser's row and page | That work owns `settings.conf`, the settings' keeper in Core and text entry. This work owns the folder's layout, `drive.conf`, the row type and the page's summary. A settings save and a write to the drive's log are requests to the deck's shuttle, ordered with its reads |
| The deck's transport and resident tracks ([deck transport](spec/deck-transport.md), proposed) | The loader, lanes and arena, the load request, the listing a deck's track came from | The deck work owns `xz:disk/Loader.zig`, `lane.zig`, the arena and Core's deck model, and lands first. This work owns the listing, its order and the row, `xz:files/Files.zig`'s peer half and Core's files, 9P, link and listing. In the loader it takes only the version comparison, the tree's names and the play meter, after the rework. A resident track keeps the whole version it was opened with and says that it was heard. Track search has one implementation, to the deck work's contract |
| Deck thread work in `xz:threads/Disk.zig` and `Net.zig` | The reach in A5 with its stalled peer, and the random source, random bytes and queue assert defects | Whichever change lands second rebases. The three [defects](#defects-found) marked for that work are handed to it before phase 2 starts |

The step that handles navigation reads the page by value today for LOAD,
clamping and paging. The agreed interface must give it those answers without
the copy.

## Measurements to reuse

| Reading | Conditions | Limit |
|---|---|---|
| On the unit: a database opened in 17.9 ms cold. A screen of 12 rows in 28.7 ms cold and 0.31 ms warm. A commit of eight plays near 200 ms, worst near 2 s. The drive stalls 1 to 6 s every 25 to 30 commits. A directory read near 65 ms | 2026-11-22, an earlier schema, 43,669 generated tracks, one exFAT drive. The revision and the test's name were not recorded | One drive. No scan, no second drive |
| On a host: the database is 246.3 MiB as proposed and 50.4 MiB without row waveforms and with one detail entry a track. The Arrow file is 16.9 MiB | 2026-11-30, `tools/library_size.py`, Python's SQLite 3.50.4 | Not the vendored SQLite. Nothing on the unit |
| On the unit, raw reads of two identical flash drives, one on a jack and one behind an external hub: 64 MiB in 3,280 and 3,320 ms alone, 4,520 ms for both at once. 4 KiB at a new place 20 to 30 ms | 2026-12-24, kernel 7.3.4, read with `dd` on the unit, the deck program running with no track playing, no underrun during the reads | One run, a 10 ms clock. No filesystem, no write, no deck playing, no drive on each jack without the external hub |
| A play count is in the file's tag and in the database of the program the collection was kept in. Where they differ the file holds more | 2026-12-04, a private collection | WAV and QuickTime not examined. Not repeatable from the repository |

Phase 5 repeats the unit readings against the schema of version 1.
