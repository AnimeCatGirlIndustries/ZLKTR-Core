# Library development: state, pruning, refactoring and order of work

A library is not yet built in any program. Core can create and open a SQLite
file and check its version. Desktop serves one folder raw. The deck browses
folders. This document states what exists, what to delete, what to consolidate
and the order of the remaining work.

Read at Core `548fe48`, XZ `0444bc7` and Desktop `df693eb`. The rows about
building and linking Core were read again at Core `025115b`, XZ `ab79a3c` and
Desktop `00b4533`. Findings come from reading source, and
[what the unit gives](#what-the-unit-gives) from the board's documents and
readings on the unit. Paths use `core:` for Core `src/`, `xz:` for XZ
`src/deck/` and `dt:` for Desktop's root. A path with no prefix is from the
root of the repository the row names.

Storage design is in [library decisions](library-plan.md). This document
orders the work and does not restate that design.

## Decisions that gate the work

The last column says what each decision gates. Decisions 1 and 2 are
settled, 4 is built but for its SQLite options and 3 is answered, so phases 0 to 2 wait for nothing but the folder's
order in decision 14. Decisions 9 to 13 are the library's reach beyond its own
store. Decision 14 comes from the proposed [deck transport](spec/deck-transport.md)
and decision 15 from the proposed [audio form](spec/audio-form.md).

| | Decision | Recommended | Gates |
|---|---|---|---|
| 1 | Restore the decision record. The current documents cite questions, steps and answers they no longer define ([below](#documentation-defects)) | Settled: yes. One table of answered decisions in [library-plan.md](library-plan.md), restored from the text at Core `632f4e2`, and every cited label either defined or removed | Phase 0 |
| 2 | Start consolidation before the catalogue layout is chosen | Settled: yes. None of it depends on storage | Phase 1 |
| 3 | The deck's play report has no caller outside one machine test | **Answered: play counts stay.** The report is kept, and phase 6 gives it a caller and a holder | Phase 6 |
| 4 | How a consumer builds Core's C-backed modules | Settled and built for the package: Core's `build.zig` is the one definition, each consumer takes Core as a Zig package at the commit its `build.zig.zon` names, and the package offers `zlktr_library` and `zlktr_mp3`. Open for phase 4: no consumer imports `zlktr_library`, and the package builds it with the test's SQLite flags, which leave out the write-ahead log and threads, while Desktop's local library needs both. Recommended: the package takes a program's own SQLite options from the consumer and keeps the shared flags fixed | Phase 4's linking |
| 5 | C9: the Arrow track store is the catalogue of tracks, and where it lies | The catalogue. A file of its own under `.zlktr`, so any Arrow reader opens it by path | Phase 4 |
| 6 | C1 and C6: the tables of version 1 and the two-part version | A sitting per table group. Two-part version before any drive is written | Phase 4 |
| 7 | C5: an MP3's audio region | As [audio](spec/audio.md) proposes, with vectors | Phase 4: an MP3's row |
| 8 | Whether a deck ever creates a library. One recorded answer says a deck scan may. The plan's C7 answers not in the first build, and its C11 says a deck never writes the store | Not in the first build | Phase 5 |
| 9 | Whether a drive prepared for the stock program is read | No. The stock program's behaviour and formats are not a requirement. A collection reaches a drive through Desktop's import alone | Phase 3 |
| 10 | What a deck writes to a drive. C11 forbids every deck write to the store. A commit on a drive measured near 200 ms, worst near 2 s, with stalls of 1 to 6 s | The store stays read-only on a deck. Plays, and later cues and a kept prepare playlist, go to a deck-written journal beside the store that Desktop folds in, appended on the library thread | Phase 5 |
| 11 | Filesystems | exFAT alone: one filesystem to test, read and written by macOS | Phase 5 |
| 12 | AAC in QuickTime: 3,478 of the 43,669 files of one private collection, 8%, a reading the repository cannot repeat. Core's header knows PCM, FLAC and MP3 | A phase after phase 5, which the [order](#order-of-work) does not yet number. Until then such a file is listed and refused by name | That later phase |
| 13 | The drive's one folder. Decided: every setting and the library live in the one dot folder on the drive, settings a file there, none on the unit. Settings are specified by the proposed settings store (Core `topic/ui-plan`, `docs/spec/settings-store.md`). The file is `deck.conf` today (`constants.drive.settings_file`); its new name comes with that work | `.zlktr/settings.conf` and `.zlktr/drive.conf`, both text in Core's line form, beside the database, the packs, `incoming/` and decision 10's journal. `drive.conf` holds the drive's uid, the layout's version and the name and build of what prepared it. A desktop writes it. A folder without it is not a library. A deck makes the folder for settings alone and never makes `drive.conf`, the database or a pack. A newer layout: the library is refused and the drive is browsed by folder | Phase 5 |
| 14 | The list a deck's next and previous track come from, and the prepare playlists. Decided in outline: the view the track was loaded from, in its order; two prepare playlists that a track, an album, a playlist or a selection is added to and that are rearranged; a wrap at a list's end that a playlist may set for itself. The library owns the list's value, a prepare playlist's rows, storage and screen | One Core interface: a list (a folder, a library view with its sort and what narrowed it, a playlist, a prepare playlist) and an entry's own number give the entry after and before, "end" or "changed". A prepare playlist is a playlist row of its own kind, shown and edited on Desktop with the rest. On a deck it holds copied sources up to a fixed capacity, in memory, and what a deck adds or reorders goes to the journal of decision 10, never the store. The wrap is a playlist column Desktop writes | The folder's order in phase 2. The rest in phases 4 and 5 |
| 15 | Audio in the deck's page form ([audio form](spec/audio-form.md), proposed: a WAV of 44,100 Hz, stereo, 24 bits, known by its own header, with no field in any record). A deck takes such a file's bytes as pages from a desktop or from a drive, so a stick's own WAV in that form gains too. A served or stored file in that form is derived: its audio key cannot be made again from it, and its file version changes when the source's tags are written | The library's row is keyed by the source's audio key and says the stored form. Path and version name a file, never a count: the library resolves a `played` line to a row when it receives it and counts against the row, so a tag edit, a rename or a converter's release moves no play count. A row is the authority for its marks' rate and frames; a served file whose own mark differs loads and plays with the row's marks not applied, the deck says so, and the play is still reported. The library calls playable what a deck plays from a drive. Whether a rate a deck refuses is converted is open in the audio form; this document recommends one answer: the desktop converts it, preparing a drive converts the same from its first build, and one converter in Core does both. [Drive](spec/drive.md) says where a stored file of this form lies, its name and that it may be remade | Phase 5 |

## What exists

This table is the snapshot the order of work was derived from. [plan.md](plan.md)
and each consumer's development index remain the home of build state. Phase 0
moves these rows there and removes the table.

| Area | State |
|---|---|
| Database | `zlktr_library` exports `create`, `openDrive`, `openLocal`, `refusal` and thin SQLite wrappers. No code outside tests reads or writes a row. `openLocal` has never run to success because the test build omits WAL |
| Schema | 18 tables as text, equal to `spec/schema.sql` by a test. Headed proposed while `user_version = 1` is enforced |
| Row types | `model.library` has no importer but `Point.Where`. No test ties a column to a field, and they have drifted: `file` has `content_hash`, `region_offset`, `region_bytes`, `artwork` and `rev`, which `File` lacks |
| Import inputs | `tags.texts`, `audio_key.compute` and all of `sortkey` are built and tested. No program calls them |
| Track store, container | Specifications only |
| Linking | Core's package offers `zlktr_library` and `zlktr_mp3` through its own `build.zig`. No consumer imports `zlktr_library` yet |
| Desktop | One folder, any file, read-only, under `lib/<16 hex>/audio/`. The library's identity is a hash of the folder's path. No scan, table, tags or track text. Changing the folder closes every connection |
| Deck | Folder browser over two drives and one desktop. A row is a name and whether it is a folder. No library code or schema constant exists in the deck |
| Served trees | The deck serves the root and `device`. Desktop adds the folder. Neither serves `ctl`, a database or a writable node |
| Play report | Parsed in Core, written in the deck, taken by no holder |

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
| `dt:src/app/net/Remote.zig` | `uname` | No caller. Core formats the name in `ninep/opening.zig` |
| | `Challenged` and `error.NoCode` | Every call passes null |
| | `readPath`, `close` | Tests alone call them. Move to the test helper |
| `dt:platforms/macos` | `Share.library` copied to the window | The window never reads it |
| `dt:tools/check-discovery.py` | Run it or remove it | Nothing runs it |
| `core:ninep/header.zig` | `decodeHeader`, `decodeReadReply`, `decodeTwriteHeader`, `encodeTwriteHeader` | Only `encodeRreadHeader` is called |
| `core:ninep/client.zig` | `restart` | Test only |
| `core:ids.zig` | `AudioKey.shard` | Names the layout before the container |
| `core:units.zig` | `BeatNs`, `FrameNs` and their five conversions | Own tests only |
| Core `tools/mdns_cost.zig` | Wire it into the build or remove it | Not built by anything |
| `xz:disk/browser.zig` | `Row.bytes` | Written, read by tests alone |
| XZ `tests/machine/drive/peer_test.zig` | The header describing the removed first-loadable-file rule | Stale |

Hold these. Each waits for a named phase and is removed there if it gains no caller.

| Held | Until |
|---|---|
| `model.library` rows, the stored enums, `tags.texts`, `audio_key.compute`, `sortkey`, `Play.counts`, the `constants.drive` names but the settings file's two | Phase 3 gives them a caller |
| Unused SQLite wrappers (`bindInt`, `bindText`, `bindBlob`, `columnBlob`, `reset`) | Phase 4 statements |
| `Device` fields `tree_version`, `schema_version`, `batch_rows`, `changes_rows`, `write_ahead_ms`, zero in every program | Phase 6. Removing them changes a record on the wire and needs approval as a format change |
| `xz:` `browser.View.fault` | Phase 2 shows it. The screen says one sentence for every fault today |
| The deck's play report: `Request.played`, `Disk.counted`, `Loader.played`, `net/plays.zig` and the write access in `Files.submitPeer` | Phase 6. Kept by decision 3 |
| Refusal numbers with no user, the gap at 130, and 162, which `core:refusal.zig` keeps for `batch_too_large` | Never renumbered. Release 162 if phase 4 gives it no user |

## One definition for each shared rule

Every row was duplicated at the revisions above; a row says where part of it
is closed since. The third column is the one definition. The last column names
the piece of phase 1, or the later phase, that closes the row.

| Concept | Definitions today | One definition | Closed by |
|---|---|---|---|
| A uid as 16 hex digits | Core's own sites use the one pair. Left: the deck's play line and about fifteen sites in Desktop, whose two parsers disagree on length | `ids.Uid.text` and `parse` | A1 |
| A file's version | `u64` nanoseconds at a drive's open, `u32` seconds in a listing and in `ctl.Played`, truncated again by the loader, seconds clamped in Desktop's qid | One function from times and size to one width | A2 |
| A path and a name | Core has the one rule and both caps (a name 765 bytes, a path 4,096), and its 9P client and `ctl` are built on it. Left: Desktop's 1,024 bytes, the deck's own 4,096 and its `validName` | `files.op.wellFormed`, `constants.files` | A1 |
| A hidden name | Core's `ctl` uses the one rule. Left: the deck's navigator, Desktop twice | `listing.hidden` | A1 |
| The served tree's names | `lib`, `audio`, `device` built in Desktop, parsed in the deck's loader, copied in each test host | Constants with one builder and parser | A3 |
| The root and `device` nodes | The deck, Desktop and Desktop's test host. The fixed qid path and the open-mode rule differ between them | A host of fixed nodes in Core, embedded by each program | A3 |
| A listing entry as sent | `listing.put` writes qid path and time as zero, so Desktop encodes its own | `listing.put` carrying both | A3 |
| Pairing glue | The deck, Desktop and Desktop's test host | `link.Server` takes `Pairs` | A4 |
| `link.Client` set up | Desktop sets its fields by hand | An init function | A4 |
| Reaching a peer and resuming | The reach's state in `xz:threads/Disk.zig` and the functions of `dt:src/app/net/Outward.zig` | One machine in Core | A5 |
| A session as a volume | The peer half of `xz:files/Files.zig` and `dt:src/app/net/Remote.zig` | One piece over `link.Client` and `files.op` | A5 |
| Refusals and faults | `xz:disk/volume.zig` has its own `Refusal`. Fault mappings in the deck and in Desktop | `core.Refusal` and one mapping | A5 |
| Fixed-size text | `listing.Name`, three types in the deck, `State.Text` in Desktop | `listing.Name` | A6 |
| A browser's row | `listing.Page.Row` copied to the deck's `browser.Row`, then to `scene.browser.Row` | One row type that a listing and a library page both fill | A6 |
| A drive's state in words | The deck's INFO table and the browser's kinds, which show five states as empty | One table from one enum | A6 |
| Wire numbers | Core has the one default port, `constants.ninep.port`. Left: the deck's own 564 until it reads the constant, and key capacity 4, twice. The message size each program serves with (64 KiB, 128 KiB) is its own choice above `constants.ninep.msize_min` and stays in the program | `constants` | A1 |
| A `played` line | Core writes and parses it. Left: the deck's own writer in `xz:net/plays.zig` | `ctl.writePlayed` | A1 |
| The settings file | Core's codec on the deck. Desktop's parser ignores a bad line where Core's refuses | Core's codec | Phase 3, with Desktop's roots |
| An offset and a length | Core's public ones are `units.Span`: a chunk's body, a tag, the audio key's region and its windows, where a PCM file's frames lie. `audio/picture.zig` keeps a private record of a found picture, its length `u32` beside a flag | `units.Span` for a public one | A1 |
| Audio facts | `audio.Header` cannot fill `model.library.File`: no channel count, bitrate or container | Import, phase 3 | Phase 3 |

## Two paths to one result

| Path | Today | One path |
|---|---|---|
| A desktop for a test | Four hand-built hosts: Desktop's test controller, the deck's system peer test, its machine peer test and the rig in `xz:net/tree.zig`. None is the real server and their trees differ | Core's host of fixed nodes, and one test where the deck's peer half meets Desktop's real server |
| Validating a setting | `Store.parse` and `Command.parse` check the same fields separately in Desktop | One |
| Build state | Stated in five Core documents | [plan.md](plan.md) alone |

## Defects found

| Defect | Where | Phase |
|---|---|---|
| A page turn lists the whole directory again, one `statx` an entry. A load from the same drive waits behind it | `xz:disk/browser.zig` | 2 |
| A refill reopens a file by path and never compares the version first seen. A file replaced during play goes undetected | `xz:disk/Loader.zig` | 2 |
| One name that fails the name rule fails the whole folder | `xz:disk/browser.zig` | 2 |
| A device event lost when the kernel's buffer overflows is read as nothing waiting. A missed removal leaves a drive present | the deck's device events | 2 |
| The drive counters `swept`, `passed_over` and `overlooked` are counted and never read | `xz:threads/Disk.zig`, `xz:disk/volume.zig` | 2 |
| A random source that fails is retried without bound, holding a core | `xz:threads/Net.zig`, `Disk.zig` | The deck's thread work |
| 48 random bytes are drawn for every 9P message | `xz:threads/Net.zig` | The deck's thread work |
| `Files.put` asserts its queue has room | `xz:files/Files.zig` | The deck's thread work |
| A stalled peer holds a lane for 10 s. No keepalive on the deck, no read deadline on Desktop | both | 1, with the reach |
| A directory's whole listing is allocated without bound for each open fid | `dt:src/app/net/Serve.zig` | 2 |
| A qid's path is a hash of the path, and its version is whole seconds | `dt:src/app/net/Serve.zig` | 1, with the version |
| Blocking file and network calls on the owner's task | `dt:src/app/App.zig` | 3 |

## Documentation defects

| Defect | Repair |
|---|---|
| [open.md](open.md) defines nine labels. Specifications and source still cite at least fourteen others | Define or remove each |
| Library steps L1 to L17 are cited and defined nowhere. Numbered plan steps are cited in nine specifications and [plan.md](plan.md) has none | Cite this document's phases |
| The recorded answers to C4, C10, C14, C15 and C17 appear as numbers alone | Decision 1 |
| `C9` names the Arrow store in [library-plan.md](library-plan.md) and the seal in [ninep-plan.md](ninep-plan.md) | Rename the seal's |
| The seal is called unbuilt in [spec/wire.md](spec/wire.md) and [ninep-plan.md](ninep-plan.md). A read's data is copied in one and never copied in the other | State what the code does |
| [spec/tree.md](spec/tree.md) describes one tree on every device in the present tense | Mark proposed |
| [design.md](design.md)'s layout omits a third of the modules | Regenerate from `core:root.zig` |
| `core:library/schema.zig` cites a Desktop `check-schema` that does not exist | Remove |
| Store, container and schema disagree on the catalogue, stored sort keys, signed numbers, the detail chunk's rows, where an edited grid lives, and `list_track`'s key | Settle with decisions 5 and 6 |
| The `tags.texts` reading rests on a private collection and cannot be repeated | State it as a reading. The generated vectors are the check |
| XZ, under `docs/components/deck/spec/`: `library.md` cites `config.library`, says a loaded track is whole in memory, and lists stale Core states. `screen.md` waits for a Core listing the deck already uses | Rewrite to the code |
| Desktop: `docs/architecture.md` describes a scan, a library thread and a track table in the present tense. `docs/spec/net.md` gives a `played` grammar without the version. `docs/spec/library.md` wants threads and the write-ahead log, which the package's module is built without | Mark proposed, correct the grammar, settle the options with decision 4 |

## Order of work

Each Core piece lands on a Core branch. Each consumer adopts it and deletes
its copy in the change that advances Core in its `build.zig.zon`. Test both consumers before
moving the umbrella pins. Phases 1 and 2 can run together in separate
worktrees. Phase 3 needs phase 1's identity, version and path pieces.

| Phase | Work | Done when |
|---|---|---|
| 0. Documents | Repair the defects above across the three repositories. No source change | Every cited label resolves. Build state is in one document a repository |
| 1. Consolidation | Pieces A1 to A6 as the [table](#one-definition-for-each-shared-rule) labels them, in that order. A6 also moves the navigator to Core | Every row labelled A1 to A6 has one definition and the copies are deleted. One test runs the deck's peer half against Desktop's real server |
| 2. Prune and browse | The prune table. A listing kept across pages. The version checked at a refill. A bad name skipped and counted. The fault and a drive's state shown. An order for rows. The [defects](#defects-found) marked 2: the lost device event, the drive counters read or removed, and Desktop's listing bounded | Every name in the prune table is gone or has a caller, and every held name has its phase. A page turn costs one page's reads. A file replaced during play is refused by name. A removal whose event was lost is still seen |
| 3. Import and Desktop's files | Core: import as a pure function from header, tags, markers and audio key to a row, with a test tying each row field to a schema column. A scan's reconciliation with no I/O. Desktop: several roots, a cancellable scan, a bounded channel to the owner, a published window of sorted rows held in memory, a root change that keeps other connections | A generated directory of 50,000 files scans, cancels and restarts while a controller lists and reads. Proposed limit: no served read or listing takes longer than 1 s during the scan, against the deck's 10 s peer deadline. Past the limit the scan yields to serving. A stale result cannot fill a removed root. Track text is on Desktop's screen |
| 4. Storage | After decisions 5 to 7, decision 4's SQLite options and the list's storage in decision 14. Consumers link `zlktr_library`. The store's reader, then its writer, with vectors from a second implementation and refusals for a truncated footer and a false offset. Schema version 1. Statements with their query plans tested. The service with `submit`, `turn` and `take` | Desktop writes a library that reopens. The deck's 32-bit build reads it in the ARM tests |
| 5. A prepared drive | A path's bytes round-tripped between macOS and the deck's exFAT first. Desktop writes `.zlktr` on a drive. The deck opens it on a library thread and pages tracks by a sort. Track text on the deck's screen | A drive made on Desktop browses and loads on the unit. Proposed limits, twice the [earlier readings](#measurements-to-reuse): open within 36 ms cold, a page of 12 rows within 58 ms cold and 0.62 ms warm. A commit runs on the library thread alone and delays no load. Past a limit the phase is open and the page's shape or the schema is revisited |
| 6. The library over 9P | The tree's library nodes. A `ctl` holder on Desktop and the tag writer. A play meter on the deck. A deck reading a peer's store by ranges | A play heard for 30 s is counted once across a retry and a restart of the link. The play report has a caller |

## Dependencies on other work

| Work | Shared ground | Ownership |
|---|---|---|
| The deck's control surface plan (XZ `wip/surface-api-plan`) | The browser's page and row, and what the screen says for a fault and a drive's state | This work owns the row type, the page's state and the listing. The surface owns navigation events, selection and scroll. Agree the page's interface before A6 or phase 2 changes a row |
| The settings store and the screen (Core `topic/ui-plan`) | The drive's folder, the whole-file write, the browser's row and page | That work owns `settings.conf`, the settings' keeper in Core and text entry. This work owns the folder's layout, `drive.conf`, the row type and the page's summary. A settings save and the play journal are requests to the deck's shuttle, ordered with its reads |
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
