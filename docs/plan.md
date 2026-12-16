# The order of work

Whether something is built is here and nowhere else.

| | Step | State | Shows it works | Needs |
|---|---|---|---|---|
| 1 | Constants, units, identities, the stored enums, the refusal set | built | host tests; the deck's 32-bit build | |
| 2 | The ring, the published value and the published list | built | host tests between two threads; the deck's 32-bit build | Runtime/Supervisor's review |
| 3 | The audio key, with vectors | built; the vectors agree with Library/Disk's second implementation | host tests; vectors | real files on the unit, for where each container's region begins |
| 4 | Library rows as views; the waveform column | built, parts provisional | host tests | the desktop's and Library/Disk's review |
| 5 | The record codec: a stated little-endian layout a type, with vectors | begun: the writer and reader (`src/record.zig`) and the first record, `Device`, with vectors; the sync records follow ([spec/wire.md](spec/wire.md#records)) | vectors; a round trip of every type | 4 settled |
| 6 | The 9P2000 codec over whole messages ([spec/ninep.md](spec/ninep.md)) | built | host tests; messages plan9port's client and server exchanged | |
| 7 | Points and the grid as stored values, generic over nothing machine-sized | built ([spec/model.md](spec/model.md#the-grid)): the grid a union over its state with its anchors as two arrays, the points one value with a word of which are defined; with only what xzii's running program used, from `zlktr-xz`'s account | host tests, xzii's live tests carried; the deck's 32-bit build | |
| 8 | The device state and the remote command | proposed ([spec/device-state.md](spec/device-state.md)) | | the deck kinds (O3) |
| 9 | The schema module: SQLite built from source, create and open, the fixed statements, a write batch; and apart from it the desktop's migration and upkeep ([spec/schema.md](spec/schema.md)) | begun: SQLite 3.54.1 built from source as the module `zlktr_library` (`src/library.zig`, `third_party/sqlite`), with the shared options and this repository's own, its declarations moved from xzii, for every target but freestanding. The schema in code, version 1 (`src/library/schema.zig`, with D1, D3, D4, D21's cap, D22's `rev_writer` and the `asset` table; `spec/schema.sql` its copy, held by a test), and `create`, `openDrive` and `openLocal` (`src/library/connection.zig`), with host and deck 32-bit tests: create, reopen, refusals by name, and the plans of every sort's screen. Not started: the fixed statements, the capped `Listing`, the write batch, `library_admin` | the desktop's `check-schema`; a drive the desktop made opened on the deck | the desktop's schema settled |
| 10 | Tag readers, Serato's grid and markers, the `deck.conf` codec | built and merged: the tag readers ([spec/tags.md](spec/tags.md)), Serato's decoders ([spec/serato.md](spec/serato.md)), the `deck.conf` codec ([spec/config-file.md](spec/config-file.md)) | xzii's tests, moved with them | xzii deletes its copies as it takes these (M2) |
| 11 | The device tree's files: records, requests, `ctl` | not started | | 5, 6, 8 |
| 12 | Asset kinds and their layouts, or the analysis-file codec | **held** by Library/Disk; O10 is settled and the layouts are proposed in step 24 | | the container decision (O10) |
| 13 | The sort key: the fold from text to a key, with its version and vectors ([spec/schema.md](spec/schema.md#sorting-text-a-sort-key)) | built ([spec/sort-key.md](spec/sort-key.md)) | vectors the desktop reviews for order and xzii's database position for the deck's cost | |
| 14 | A controller's uid from its factory values ([spec/units.md](spec/units.md#a-controllers-uid)) | built, with vectors made apart from the code; written into no library until Colin answers [open.md](open.md) O32 | host tests; the deck's 32-bit build | O32 |
| 15 | The sealed record: every 9P message inside a ChaCha20-Poly1305 record from `Tattach` on ([open.md](open.md), O30); xzii's 9P position writes it, in a branch merged here | the record built (`src/ninep/seal.zig`, [spec/ninep.md](spec/ninep.md#the-seal)): sealed and opened in place, checked against RFC 8439's vector and records made apart by `tools/seal_vectors.py`. Its keys are made by both machines (H1: a resume of its own kind with a fresh exchange, one HKDF schedule, checked against vectors made apart by `tools/resume_vectors.py`), and the link seals every message from the attach on, both sides, with no unsealed mode (H3). Not yet run between a deck and a desktop on the new core (H5). Its cost on the unit (M5, 2026-11-29): about 1.1 ms a page sealed or opened, 22.5 MB/s, a fifth of a core at sixteen lanes ([ninep-plan.md](ninep-plan.md#readings)). O42 is answered (Colin, 2026-11-29) and the design is [ninep-plan.md](ninep-plan.md#the-handshake-and-keying-o42) | its cost a page on the unit's Cortex-A9 first, on the thread that will do it at its class, sent to xzii's Timing and Library/Disk; host tests: a round trip, a tag that fails, a page opened in three parts against the same record opened whole | |
| 16 | The 9P server's connection machine: fids, tags, pairing's state, and dispatch to a tree's files answering bytes, a refusal or pending; generic over capacities, with no I/O, so the deck and the desktop run one ([spec/ninep.md](spec/ninep.md#the-server-machine)); and a directory's stat entries | built and merged, by xzii's 9P position; xzii's own `deck/remote/server.zig` is deleted when it adopts this | host tests with a tree in memory and a client made of the codec and pairing; the deck's 32-bit build | |
| 17 | The shared specs, moved from the desktop: the tables, sync, the tree, the filter grammar ([open.md](open.md), O14) | moved: [spec/tables.md](spec/tables.md), [spec/schema.sql](spec/schema.sql), [spec/sync.md](spec/sync.md), [spec/tree.md](spec/tree.md); the filter grammar, hiding, and devices and libraries into [spec/model.md](spec/model.md) and [spec/device-state.md](spec/device-state.md). The desktop's copies become links | the desktop's `check-schema` against `schema.sql` here | |
| 18 | Specs for what xzii documents and every program shares: the drive's layout, the artwork's format, discovery (O35), the controller lock, the visit record ([spec/server.md](spec/server.md#a-venues-visit)) | drafted: [spec/drive.md](spec/drive.md) (the layout, the artwork's form), [spec/lock.md](spec/lock.md) (**parked** with venue features, O42); discovery has a shared [profile](spec/discovery.md) and [completion work list](#discovery-and-multicast); the visit record is [spec/server.md](spec/server.md#a-venues-visit). The sealed record is step 15's | | Library/Disk's and Display/GPU's review of drive.md; 9P Streaming's, Runtime/Supervisor's and the server's of lock.md |
| 19 | The 9P client's connection machine, the mirror of the server's: sans-I/O, fixed tables of fids and outstanding tags (several legal), a token a request, deadlines the caller's with the machine saying whether the session survives, a session's end told as one thing, room for the seal, and the session's opening (version, auth, attach) a part that can be replaced when the handshake is rethought (O42) | the reading requests (ninep-plan.md's C1: `src/ninep/client.zig`, open, read, stat, close, a request given up flushed) and the opening (C2: `src/ninep/opening.zig`, pairing by a code and resume by a key) are built, and a late read is flushed with the session kept (C8); agreed with the file-interface session and read by the desktop; of the writing requests (C5), `write` is built (for a play reported over 9P, ninep-plan.md P1); `create` and `remove` are not. For a play written back: the client's `write` (P1), and `played` parsed with `not_kept` and the rule of what counts (P2, [spec/ctl.md](spec/ctl.md)) are built; no holder answers `played` yet. Run on the unit over Wi-Fi to the desktop's `zlktr serve`, two lanes stream with room ([ninep-plan.md](ninep-plan.md#readings)); a wired path and a pulled cable are still to read. Its design, steps and measures are [ninep-plan.md](ninep-plan.md). Proposed by `zlktr-xz`'s file-interface session (its `files-plan.md`). Colin, 2026-11-22, to the session he gave 9P to: it is built now, and today's pairing opens its first sessions. | host tests against the server machine; the emulator's runner as the far end; the rate and the round trip measured on the unit | 16. The opening is today's pairing, replaced when the handshake is rethought (O42) |
| 20 | The settings table, `src/settings.zig`: the rows of `deck.conf` as one definition the deck and the desktop both use, with the Codec's table interface ([spec/settings.md](spec/settings.md)) | built with its first three rows (a deck's brake, start and lock); kinds come with their first rows | host tests through the Codec; the deck's 32-bit build | |
| 21 | The link: a connection as a value on either side, the socket's bytes and the machine in the middle, with a server holding several requests for its host at once ([spec/ninep.md](spec/ninep.md#the-link)); the first stage of [ninep-plan.md](ninep-plan.md#the-remediation-2026-11-26) | built, on main (sealed since H3); `zlktr-xz` and `zlktr-desktop` took it on their branches `net-async`, their own copies deleted ([ninep-plan.md](ninep-plan.md#the-stages), R2 and R3) | host tests of the two links joined; the deck's 32-bit build | |
| 22 | The windowed-sinc resampler, `src/sinc/` ([spec/sinc.md](spec/sinc.md)): the kernel at a comptime shape, the walk and fill a deck's block and a file's conversion call, moved from zlktr-xz's `dsp/` and `sinc/` with every test; `constants.sinc` the shape both programs play with | built, on main; xz deleted its copy in the change that imported it | host tests; the deck's 32-bit tests in the ARMv7 container | |
| 23 | Cues and loops over stored points: `Points.clear` and `Grid.loopOf`, a loop of beats from a frame ([spec/model.md](spec/model.md#a-cleared-point-and-a-loop-of-beats)); the live behaviour stays each program's | built, on main | host tests; the deck's 32-bit tests in the ARMv7 container | 7 |
| 24 | The container: packs under `.zlktr/` holding what can be made again (overview, detail by chunk, the analysed grid, the jog's artwork, a sample index), each entry named by the assets table's path, offset and length; appended past a pack's live end into space grown ahead, compacted by the desktop alone ([spec/container.md](spec/container.md)). Takes the place of step 12 | proposed: the plan, documents only; Colin's answers to its questions Q1 to Q7 come first | vectors made apart from the code; host tests; the deck's 32-bit tests in the ARMv7 container; then on the unit, a write beside playing lanes and a pull during an append | O10's shape (Colin's); the assets table, proposed, in [spec/tables.md](spec/tables.md) |
| 25 | The audio formats' reading side, `src/audio/` ([spec/audio.md](spec/audio.md)): a WAV's, an AIFF's, a FLAC's and an MP3's header through a `readAt` source, where the audio lies and what it is, the audio key's region, and the embedded JPEG found as a file is read; moved from zlktr-xz's `codec/`, sharing one chunk walk, one FLAC block walk and the ID3v2 frames with `tags`; a new refusal `not_mp3`. The decoders, waveforms and conversion follow as their own plans | built, merged from the branch `audio` of zlktr-xz's disk and library line: 54 header and 16 picture vectors from `tools/audio_vectors.py`, the host tests and the deck's 32-bit tests in the ARMv7 container passing; zlktr-xz deletes its copy in the change that takes this | vectors made apart from the code, with made-up bytes; host tests; the deck's 32-bit tests in the ARMv7 container; after adoption, zlktr-xz's drive area and its `tests/encoded/` | 3, 10 |
| 26 | The library, taken up by the session Colin started for it (2026-11-29): the schema read with him and settled, step 9's rest, step 24's container, and the database as ops handed over and results taken later, with a platform supplying its storage and its owner ([library-plan.md](library-plan.md)) | planned: the plan is merged, documents only; L1 is built (`tools/library_size.py`: the database as proposed is 246 MiB at 43,669 tracks, 50 MiB with the plan's S1 and S2). Its questions for Colin (C1 to C8) and for the deck (B1, B2) come before any code | the plan's steps L1 to L10, each with its own | 9, 24; Colin's reading of the tables |
| 27 | Discovery's machine, `src/discovery.zig` ([spec/discovery.md](spec/discovery.md#the-machine)): one device's side of discovery on an interface, its own records announced and answered and others' kept, for IPv4 and IPv6; the deck's `net/discovery.zig` moved as it stands, the desktop's hand-made records replaced by it | built and merged (`c300b00`): the machine, its tests and its vectors, with the interface as the desktop agreed it (O14). The deck runs it (`zlktr-xz` `927b482`, its own `net/discovery.zig` deleted); the desktop runs it too (its `a080274`, by the desktop's session) | the deck's pure tests moved, and new ones for both families; the desktop's old announcement as a vector; then each program's own checks at adoption | 6 (the codec, with AAAA: built) |
| 28 | What a serving device keeps of pairing, `src/ninep/pairs.zig` ([spec/ninep.md](spec/ninep.md#what-a-server-keeps)): the code shown, the session keys kept by uid, the view; the deck's `net/pairing.zig` moved, the desktop's two hand-kept tables replaced by it. A full table gives up the key kept longest ago, where the deck's gave up a place | built and merged (`833c3ea`); both programs use it (`zlktr-xz` `b482d90`, the desktop `7fbdabf`). Then the code handed to the server machine became a copy and its judging an outcome the host applies (`Host.judged`, `Shown.apply`): the machine had judged through a pointer into the host after the host's lock was let go, so two connections of the desktop raced on a code's tries | the deck's pure tests moved, and one for the order keys are given up in and one for what the server machine is given; each program's own tests over it | 16 (the server machine) |
| 29 | The waveforms, `src/audio/waveform.zig` ([spec/waveform.md](spec/waveform.md)): a track's overview in a fixed count of columns and a window of detail rows, each made from its frames a chunk at a time in any order, the window moved with a playhead; the column's peak (`level`), its bands 0. Moved from zlktr-xz's `src/deck/waveform/`, the load a view is of left in the program; the columns, the window's rows and a chunk's frames compile-time, a row's frames given at its start (the desktop's follow each file's rate) | built, on the branch `waveform` of zlktr-xz's disk and library line: the deck's pure tests moved with the load taken out, and tests of a later first row, a row of another rate, a row waveform of fewer columns, a track past 32 bits of frames and a sample that is not a number; zlktr-xz deletes its copy in the change that takes this | the deck's pure tests moved, the load taken out, and one for a window begun at a later row; after adoption, zlktr-xz's drive area (the overview finished, the detail rows following the playhead) | 4, 25 |
| 30 | The decoders ([spec/decoders.md](spec/decoders.md)): a WAV's or an AIFF's frames unpacked (`audio.pcm.unpack`), a FLAC frame decoded (`audio.flac.decode`, `frameHeader`), and an MP3's frames through the vendored minimp3 (`zlktr_mp3.Decoder`, a module of its own, since it links C); moved from zlktr-xz's `codec/` and `vendor/minimp3/`, the loader's decoding left in the program | built, on the branch `decoders` of zlktr-xz's disk and library line: the deck's pure tests moved, `zlktr_mp3` registered beside `zlktr_library`, compiled for every target and its tests a third deck binary, `mp3-test`; zlktr-xz deletes its `codec/` and `vendor/minimp3/` in the change that takes this | the deck's pure tests moved; after adoption, zlktr-xz's drive area and its `tests/encoded/` (every page from the reference encoders' FLACs and MP3s, and resumed) | 25 |
| 31 | The conversion between rates ([spec/convert.md](spec/convert.md)): which of a file's frames a chunk of the converted track needs, and the chunk made from them through `sinc` at `[2]f32`, exact at its edges in any order; the target rate and the chunk compile-time. Moved from zlktr-xz's `disk/convert.zig`, its 24-bit page left in the program; for the desktop's playback, which converts once at load to its engine's 44,100 Hz as the deck does | built, on the branch `convert` of zlktr-xz's disk and library line: the deck's pure tests moved, read as `[2]f32`, and one of a length one past the walk's 32 bits refused by `fits`; zlktr-xz deletes its `disk/convert.zig` in the change that takes this, its 24-bit page and its clipping kept | the deck's pure tests moved, read as `[2]f32`; after adoption, zlktr-xz's drive area (48,000 Hz and MPEG-2 at 22,050 Hz loaded) and its `tests/encoded/` (the 48,000 Hz tones) | 22, 30 |
| 32 | The jog: a platter's tracker from a jog's replies and the platter's state machine, `src/jog/` ([spec/jog.md](spec/jog.md)): moved from zlktr-xz's `jog/tracker.zig` and `engine/platter.zig`, the jog's numbers compile-time, the thresholds a run-time value | built on the branch `jog` by zlktr-xz's jog line, for verifying here: the tracker's 16 tests and the platter's 7 on the host and in the deck's 32-bit build; Colin, 2026-12-10: the code moves now, the thresholds later from the recording sitting | the tracker's and the platter's tests moved; the deck's transitions through its `next` and step after adoption; the unit's recorded traces replayed to the same blocks before and after; the deck's 32-bit tests | zlktr-xz's three refactors landed (tracker-sample, platter-limits, render-split) |
| 33 | The files ([spec/files.md](spec/files.md)): an act on a file as a value and its result (`files.Op`, `Done`, `Fault`), the table of what is in flight (`files.Flights`), a file written whole and read back by drive.md's rule (`files.whole`), and a page of a directory, sorted and bounded, from a listing in any order (`listing.Page`); moved from zlktr-xz's `files/op.zig`, `files/Flights.zig`, `disk/whole.zig` and its navigator's paging, the ring that performs the ops and the navigator's machine left in the program | built, on the branch `files` of zlktr-xz's disk and library line: the deck's pure tests moved, a page's own tests, and a whole write cut at every step on a model drive (exFAT's rename over a file two changes, bytes not synced lost) with what a mount reads back after each; zlktr-xz deletes its copies in the change that takes this | the deck's pure tests moved; after adoption, zlktr-xz's drive area (the settings written whole and read back, the navigator's pages) | 6 |
| 34 | What a deck's controls mean ([spec/control.md](spec/control.md)): an absolute control's catch-up, a key held with its cool-down, a tempo slider's line given a calibration, and a deck's vinyl times, lock and presets, `src/control/`; moved from zlktr-xz's control/settings.zig, surface.zig's Hold and tempo.zig, every machine number a parameter | built: `src/control.zig` and `src/control/` (catchup, hold, tempo, vinyl) moved from zlktr-xz's `main` at `14342a4` with their tests at its numbers as values, the vinyl kept through the settings table's `vinyl.*` rows; zlktr-xz deletes its copies in the change that adopts these | the pure tests moved with their code; the deck's 32-bit tests; zlktr-xz's emulator check at the adoption | |
| 35 | Drawing apart from any display ([spec/draw.md](spec/draw.md)): a frame as a list of commands (fill, glyphs, a whole track's and a window's waveform), text placed from UTF-8 against a face, the waveform's arithmetic, a frame's pacing, and what a display is (its limits, what it says of a frame shown), `src/draw/`; moved as it is from zlktr-xz's `src/draw/`, every display left in the program | built, copied from zlktr-xz 7aa0f38; zlktr-xz deletes its copy at adoption | draw's own tests moved; the deck's 32-bit tests; after adoption, zlktr-xz's display area (the pictures, the display's rate) | |
| 36 | The screen as data ([spec/scene.md](spec/scene.md)): the deck's screen built from a model of plain fields, `Scene(comptime layout)`, the machine's numbers one `Layout`, its face (Spleen 8x16) under `src/scene/face/`; moved from zlktr-xz's `src/deck/scene/`, the screen's model of the program, the menu's meaning and the display left in the program | built, copied from zlktr-xz 066372d; zlktr-xz deletes its copy at adoption | the scene's own tests moved at zlktr-xz's layout; the deck's 32-bit tests; after adoption, zlktr-xz's display area | 35; zlktr-xz's two refactors (the menu's meaning, done; the numbers through one `Layout`) |
| 37 | The deck's model ([spec/deck.md](spec/deck.md)): a deck's state, what it is sent, an event applied (`next`), a block's step (`step`) and what a block leaves (`after`), `src/deck/`, generic over a program's track, jog and numbers; moved from zlktr-xz's `engine/deck.zig` and `engine/command.zig`, the block made from the arena, the ring, the report and the thread left in the program. Colin, 2026-12-16: most of the work in core, one plan across the projects | built: `src/deck.zig`, `deck/model.zig`, `deck/sent.zig`, and a deck's block as a walk, `sinc.Resampler(shape).block`, with `begins` from zlktr-xz's `engine/block.zig`. Of the 56 tests of zlktr-xz's `engine/deck.zig`, 48 moved whole and 6 split, their model's part here; the 2 that are a block's audio stay. zlktr-xz deletes its copy in the change that adopts it | the deck's tests moved, a block walked by `sinc.Resampler(shape).block`; the deck's 32-bit tests; at adoption, the unit's recorded turns replayed to the same trace byte for byte, and zlktr-xz's `deck` and `far` areas | 32 |
| 38 | A track's marks ([spec/deck.md](spec/deck.md#step-38-a-tracks-marks)): its stored points and its grid as one value (`model.marks.Marks`), made from Serato's markers and beat grid, converted to another rate's frames, and an MP3's tag found by `tags.readObject` and `tags.tempo` | built | `model/marks.zig`'s tests on bytes they make (each rule of the making, the conversion between rates, a read from a tag) and `tags.zig`'s MP3 case and its find over a file that arrives, on the host and in the deck's 32-bit build; at adoption, a tagged file loaded in zlktr-xz's `drive` area says its points | |
| 39 | Hot cues on the deck's model ([spec/deck.md](spec/deck.md#hot-cues-step-39)): set, played, held on a stopped deck, cleared; a jump tells the platter (`jog.platter.cued` ends a nudge); `next` reads the track's marks and says what it asks changed of them (`Next.edit`) | built | `deck/model.zig`'s tests, a row of the spec's table each, on the host and in the deck's 32-bit build; at adoption, zlktr-xz's `far` area pressing the pads | 37, 38 |
| 40 | Beat loops ([spec/deck.md](spec/deck.md#beat-loops-step-40)): a loop of beats from where the deck is, from a grid or a tempo alone (`Grid.loopOf` over `Grid.tempo`, a part of a beat a length), 4 BEAT, IN held, halved and doubled by the grid's beats where the loop is one (`Grid.expOf`) and by its frames where not; a hold's place goes round the loop that plays | built | `model/grid.zig`'s and `deck/model.zig`'s tests, a row of the spec's table each, on the host and in the deck's 32-bit build; at adoption, zlktr-xz's `far` area pressing the keys | 37, 38 |
| 41 | Quantize ([spec/deck.md](spec/deck.md#quantize-step-41)): a level on the surface; a point set on the grid's nearest beat (`Grid.beatNear`); a hot cue or a reloop on a playing deck waits for the beat the deck is coming to (`Grid.beatFrom`, `Playing.waiting`) and is taken at the block that would reach it, so the beat lands on the point (`Stepped.taken`); `Deck` 216 bytes | built | `model/grid.zig`'s and `deck/model.zig`'s tests on the host and in the deck's 32-bit build; at adoption, zlktr-xz's `far` area | 39, 40 |
| 42 | Stored loops and the beat jump ([spec/deck.md](spec/deck.md#stored-loops-and-the-beat-jump-step-42)): MEMORY keeps the deck's loop (`Edit.loop`), CALL goes to the stored loop next or last and stops on its start, DELETE clears the place the deck's loop is kept in; a jump of beats on or back (`Grid.frameOn`), the loop that plays moved with it | built | `model/grid.zig`'s and `deck/model.zig`'s tests on the host and in the deck's 32-bit build; at adoption, zlktr-xz's `far` area | 38, 40 |

## Discovery and multicast

Started 2026-11-25 at Colin's request: specification first, then development and
coordination with the other 9P sessions. [spec/discovery.md](spec/discovery.md)
owns the proposed service profile; [spec/mdns.md](spec/mdns.md) owns the codec API.
The desktop and XZ sessions both reviewed the gaps and accepted the MC4 codec
interface. Desktop adopted core `895459b` in `b009c79`; XZ adopted it in
`383b829`, with full build, test and affected emulator checks passing. The wider
profile, including optional TXT versioning, is still a draft.

### First development slice

Core's shared codec is `src/mdns.zig`, exported as `core.mdns`. It preserves the
original packet vectors, adds section/class/flag validation, validates complete
TXT payloads, distinguishes valid oversized TXT, handles full-length mDNS names,
and offers caller-placed `decodeInto` storage. All shared constants are in
`constants.mdns`. No cache, responder scheduler, socket or new 9P message is
introduced in this slice.

The desktop's follow-up exposed a compile error with zero question capacity;
zero record capacity had the same issue. Decoding now iterates validated table
slices, so either capacity may be zero. Four regression cases cover empty
tables, overflow without partial output and `Writer(0)`'s uncompressed output.

| Verification | Result |
|---|---|
| `zig build --summary all` | 18/18 steps; 169/169 host tests; all configured target libraries and tests compile |
| ARMv7 Cortex-A9 ReleaseSafe, run in the documented ARM container | 169/169 tests passed |
| Independent vectors | All original 6 preserved byte for byte; 7 new reference/field-layout cases; pinned generator reproduces the complete file |
| Adversarial input | Every cut of the reference response and every one-byte mutation of reference query/response; failures expose no partial message |
| Formatting and patch checks | `zig fmt --check src build.zig` and `git diff --check` pass |

`tools/mdns_cost.zig` makes the layout/frame probe reproducible. At core
`895459b`, Zig 0.17.1, ARMv7 Cortex-A9 ReleaseSafe: `Name` 258 bytes, `Txt` 256, `Question` 264,
`Record` 536; placed `Message(8,16)` 10,696 and `Message(16,32)` 21,384 bytes;
`Writer(16)` 88 bytes. Assembly for the exported decoding wrappers has an
88-byte deck frame and 96-byte desktop frame; `readNameInto` has a 48-byte frame
(saved registers included). These local frames exclude callees such as memory
copy and the caller's own work; they are not a stack high-water or timing test.
The table stays in caller storage with `decodeInto`; the convenience `decode`
still returns it by value. Physical network-turn costs remain MC7.

Desktop's `ninep-resume` commits `a3568d2` and `b009c79` implement discovery retry
isolation and adopt the shared codec. The owner reports 11/11 application tests,
native build, Linux cross-compilation and the current XZ decoder contract passing;
the five removed local codec tests now belong to core. A separate native process
kept one TCP stream working across actual multicast send failures and exited on
SIGTERM with an idle peer. Discovery retries no longer restart identity or lose
paired sessions. Desktop's `7b323f2` records a later Network.framework TCP probe
reporting `localNetworkDenied`, establishing an OS permission blocker for
native LAN access from that agent session. A later successful user-terminal
check is recorded below; it does not establish access from other launch
contexts. The earlier Bonjour browser's ready state did not establish
permission.

XZ's `ninep-browser` commit `383b829` uses placed decoding storage and removes
its copied codec, vectors and generator. It adds confirmed membership state,
join/send retries, carrier-change handling, candidate/browse reset on rejoin,
shutdown goodbye and the confirmed-server UID check before browsing. Its final
logs show formatting passed, 69/69 build steps and 33/33 test steps succeeded.
The affected emulator areas (deck, drive, supervisor, boot and root) passed on
the first run: eight test binaries, boot and root including 17 SSH checks.
Consumer tests cover class/section/TXT cases, retry/goodbye, rejection of a
wrong confirmed UID, and preserving a live session across discovery withdrawal
or a conflicting endpoint.
These checks are not physical discovery evidence.

The desktop owner's final independent peer-contract check passed 1/1 against
desktop `7b323f2`, XZ `383b829` and core `895459b`; the relevant XZ source
hashes matched the commit.

Desktop's second MC5 slice is committed in `2d1e8fe`, using core `7dc9718`
and XZ `61ec87c`. Its handoff records 20/20 tests, 5/5 native build steps,
5/5 Linux compile steps and a 1/1 peer contract pass. It follows the selected
interface name/index/address through loss and address changes, checks at most
one second apart during idle receives and delayed replies, and rebuilds only
discovery state. Receive metadata retains source/port, destination, ingress
index, TTL and payload/control truncation; unknown or foreign receive scope
is rejected. A separate unavailable-interface process retains one TCP stream
across retries and exits zero on SIGTERM with an idle peer.

The staged executable matches both the tested native
build and recorded executable hash; the desktop owner prepared it for Colin's
manual restart. Physical interface changes and discovery-to-LOAD remain
unverified, as does Linux runtime behavior. Polling can miss a brief macOS
down/up cycle with the same address; route-event monitoring remains open.
The shared codec API is unchanged; cache and scheduler interfaces still need
both consumers' review.

The native host multicast recheck passed from Colin's terminal using the pinned
`2d1e8fe` executable. The independent
python-zeroconf check received two startup announcements and a PTR query reply,
matched the advertised UID to the 9P challenge, then observed a complete
TTL-zero goodbye and clean shutdown with an idle TCP peer. Inspection here
confirmed each capture's PTR/SRV/TXT/A bundle, consistent UID/port, expected
TTLs and the executable hash. Desktop documents this in `7c03abc`; runtime
code is unchanged. This clears the host multicast gate for that launch context.

The preceding `terminal.nY9H72` run failed with `HostUnreachable`; a fresh
agent-context probe also reported `localNetworkDenied` before the successful
user-terminal run. The cause of the changed outcome is not established.
Permission must not be inferred for a different process context. Physical
delivery to the XZ, reciprocal pairing, browsing, LOAD and playback remain
unverified by this host-only check.

The first physical attempt, using XZ runtime `383b829` and desktop `2d1e8fe`,
stopped before code pairing: touch tabs worked, but PAIR did nothing. Source
inspection confirmed that fresh `Net.Shared.pairing` had never been published;
Controls kept its pairing state null and refused PAIR, while Draw showed
readiness from a non-null publication pointer. Net only published after a
pairing change. Core's [published-value contract](spec/realtime.md#the-published-value)
intentionally returns null before the first publication and already tests this
case. The shared API is unchanged.

The desktop stayed at the code prompt, so unit-side desktop discovery, reciprocal
pairing, browsing and LOAD were not reached. The owners report the installed
app restored and the unit lease released. The native host multicast pass remains
valid.

XZ `c42909a` fixes startup publication after listener/socket setup succeeds and
before `inPlace`; Draw now stays null until its first successful snapshot and
retains the last valid one across interrupted reads. The real Controls/Net
regression fails on the old code and passes with the fix, including PAIR and
CANCEL. An occupied-listener check leaves generation zero and PAIR inactive;
the Draw machine test checks disabled/enabled pixels around first publication.
Formatting, 69/69 build steps, 33/33 test steps and the affected emulator areas
passed: nine test binaries plus boot/root checks.
The staged candidate matches its recorded hash. Core `452eab9` used for those
checks has the same source as `7dc9718`.

The corrected `c42909a` candidate ran on the unit from 04:54:44 to 05:09:44 UTC
on 2026-11-26, with verified activation and no recorded runtime warnings or
failures. No operator result or PAIR, CANCEL, pairing, outgoing-connection or
LOAD event was recorded; the desktop stayed at its code prompt. The physical
user flow was unexercised. At the deadline the installed `/usr/bin/deck` was
restored with its original hash, verified at 05:09:47 UTC; overrides, owned RAM
and staging paths were absent, cleanup was normal and the lease was released.
Evidence is `trial-20261126T0454Z-result.json` and
`trial-20261126T0454Z-restoration.log` in the sitting above. XZ records it in
`65303e8`, desktop in `d72eb85`; runtime code is unchanged. The desktop owner
held the pending operator question at that point; the window was not renewed
automatically.

The next coordinated window began at 05:14:44 UTC with the same corrected
candidate. Its logs now establish physical PAIR/code display, completed code
pairing, and a subsequent PAIR/CANCEL sequence. Evidence is
`trial-20261126T0514Z-result.json`, `trial-20261126T0514Z-dmesg-paired.log` and
`trial-20261126T0514Z-dmesg-reciprocal.log` in the sitting above. The window
ended normally; restoration of the installed app with its original hash was
verified at 05:29:51 UTC, temporary paths were absent and the lease released.
The automatic return connection was not observed, so browsing and 9P LOAD remain
unverified. Direct multicast delivery/identity association remains under
investigation by both owners.
The shared [scope](spec/discovery.md#scope) records the direct-LAN-only
constraint relayed by the desktop owner; diagnostics follow the same constraint.

Source review found two consumer scheduling gaps: Net published its peer list
without waking an otherwise idle Disk, and a failed connection set a retry
deadline without scheduling a wake for it. XZ `9d0bf27` fixes both: Net signals
Disk's existing eventfd after successful publication; Disk uses a separate
retry timeout so its ordinary tick remains available for new work and stopping.
The borrowed descriptor outlives Net, and Controls remains the sole producer
of Disk's request ring. Socket-creation failure also backs off.

Two real Disk machine regressions fail with the old behavior and pass with the
fix: a late eligible peer arriving while idle, and a refused endpoint becoming
available without another publication, UI action or loaded track. The final
focused pass took 8,218 ms. Formatting, 69/69 build steps, 33/33 test steps and
the affected emulator areas passed: eight test binaries plus boot/root checks,
with no retry.
The staged `9d0bf27` executable matches its recorded hash. The desktop owner
prepared a fresh code prompt for the next coordinated physical activation.

The fourth window started at 05:53:48 UTC on 2026-11-26, with a deadline of
06:08:48 UTC, using `9d0bf27`. Its recorded unit uptime shows pairing complete
at 6038.870340 s, connection starting at 6038.907420 s and authenticated peer
presence at 6038.966627 s: 96.287 ms from pairing to peer presence in that run.
Evidence is `trial-20261126T0553Z-result.json` and
`trial-20261126T0553Z-dmesg-start.log` in the sitting above. This establishes
direct discovery, association with the retained pairing key and the reciprocal
9P session on the tested path.

The completed trial recorded eight `lib/` loads across five distinct files,
each followed by whole-track residency. Both lanes were exercised. The raw
load/residency log agrees with the private desktop checks, which match each
served WAV header. The tested files were 20.56–22.36 seconds at 44,100 Hz:

| Lane | Completed library loads | Cache evidence |
|---|---|---|
| 0 | 5 | Whole-track residency after each load |
| 1 | 3 | Whole-track residency after each load |

Colin explicitly confirmed selected-track audible playback, loading another
deck while one played, encoder/touch selection, and navigation through three
pages and back.
The final capture records zero warning/error/panic markers. This establishes
the main physical discovery, pairing, browser-selected 9P LOAD, whole-track
caching and selected-track audio path for this bounded short-file trial.

The deadline ended the trial normally. The installed app and original hash
were verified restored at 06:09:10 UTC; overrides, owned RAM/staging paths and
the detached wrapper log were removed. The lease was released at 06:09:45 UTC
and recorded free. `trial-20261126T0553Z-result.json` and
`trial-20261126T0553Z-restoration.log` retain that evidence; no forced kill was
needed. Desktop records the completed handoff in `48ee512`.

Separate second-lane audible confirmation, comparison of every pagination
boundary entry, selection/replacement during an in-flight load, cached
playback through link loss and actual reconnection remain unverified. Longer
files and full cache/stack/traffic/turn limits also remain to be measured.

Core's published values intentionally make no system calls, and its source
remains identical to `7dc9718`. The consumer lifecycle fixes are separate from
MC2's record cache and MC3's mDNS responder scheduling.

### Review baseline and remaining work

| Snapshot | What is established | Limit |
|---|---|---|
| Core `7ac1136` | `constants.ninep.service`, 9P codec, pairing and connection machines | No shared mDNS module; discovery was a provisional row in tree.md |
| Desktop `ninep-resume`, `e7df294`, worktree `../zlktr-desktop/.tmp/ninep-resume` | `Advertisement.zig` sends the four-record service bundle; `platforms/posix/Network.zig` owns the native socket. The owner reports native build and 14 tests, reciprocal pairing/read/reconnect, current-XZ decoder compatibility, idle-TCP SIGTERM and Linux cross-compilation | No desktop browser: pairing still takes an explicit address. Native announcement fails with `HostUnreachable`; Python sends with the same interface/options. Cause unknown; permission is a hypothesis. No successful live query/withdrawal or Linux runtime check |
| XZ `ninep-browser`, handover `2225801` | `src/deck/net/mdns.zig`, `discovery.zig` and `threads/Net.zig` supply the deck's codec, browser/responder and socket integration. The handover records pure/system/emulator checks and selected-file loading against a test peer | A complete PTR/SRV/TXT/A bundle is required. The physical discovery-to-browser-to-LOAD path remains unproven. The XZ handover repeats the desktop's send failure; it is not an independent XZ multicast failure |

The earlier 9P/Wi-Fi read measurements
prove direct peer reads, not multicast discovery or navigator LOAD.

| Work | Source finding / gap | Owner and completion evidence |
|---|---|---|
| MC1 Native discovery | **Host check passed** from Colin's terminal with desktop `2d1e8fe`: startup announcements, query/reply, UID consistency, goodbye and idle-peer shutdown, with independent packet evidence above | Complete for the tested launch context. Earlier agent-context denial remains separate; physical receipt and the full user flow are MC7 |
| MC2 Cache and resolver | XZ `Discovery.learn` uses only PTR/SRV TTLs, ignores TXT/A expiry and learns only complete bundles. A PTR-only goodbye cannot identify the cached instance; cache-flush replacement and split-record assembly are absent | XZ first, then the desktop browser: per-record/interface cache, missing-record queries, individual expiry, withdrawal/rescue and replacement tests. Keep complete sender bundles until this is adopted |
| MC3 Responder scheduling | Neither endpoint probes/defends names, handles QU/legacy destinations, or applies known-answer/duplicate suppression. XZ replies immediately and browses on a fixed period; desktop replies after a fixed delay and rate limit. Neither is a complete mDNS scheduler | Core defines the pure contract with both consumers; endpoint owners implement it. Test conflicts, jitter, backoff, TC, suppression and coalescing. Do not enable response omission ahead of MC2 |
| MC4 Codec extraction | **Built, adopted and validated**: core `895459b` supplies `core.mdns`, `constants.mdns`, independent vectors and [codec contract](spec/mdns.md). Desktop `b009c79` and XZ `383b829` remove their copies and pass their consumer checks | Complete for this slice. Shared cache and responder work remains separate |
| MC5 Interface and error lifecycle | Desktop `a3568d2` isolates discovery retries; `2d1e8fe` adds selected-interface recovery and receive metadata with passing tests. XZ `383b829` adds confirmed membership, join/send retry, carrier-change handling, candidate/browse reset and shutdown goodbye, with host/emulator checks passing | XZ ingress interface/source/truncation handling remains open. Platform owners still own complete source/TTL policy, route events, multihoming and system-mDNS coexistence. Desktop polling has the limits above; XZ's interface lookup is bounded to 16 IPv4 address rows and refuses a full or ambiguous list |
| MC6 Identity and peer selection | Advertisements are untrusted. XZ `383b829` compares `Files.Told.opened.server` with the selected UID before browsing; wrong-UID and live-session withdrawal/conflicting-endpoint tests pass. Desktop has no discovery browser; XZ selects the first discovered desktop with a retained key | Both consumers still need duplicate-UID selection policy/tests before connection. Peer-choice UI remains the consumer's |
| MC7 Physical path and resource cost | Main physical discovery/pair/browser-selected LOAD/cache/audio flow passed with XZ `9d0bf27`: eight completed loads, five distinct short files, both lane caches, operator-confirmed selection/paging and loading another lane during playback. Normal restoration and lease release are verified | Remaining edge cases are above: second-lane audio, pagination boundaries, in-flight selection/replacement, offline cached playback and reconnect. Verify remaining switch-path/wired/Wi-Fi, late-join, address-change and withdrawal cases; measure longer-file/full-cache/stack/traffic/turn limits. All traffic and diagnostics stay on the direct LAN |
| MC8 Profile decisions | `uid`, `kind`, `name` and the four record types already interoperate. IPv6 is in the profile (Colin, 2026-11-30): core reads and writes AAAA and holds `constants.mdns.group6`; neither consumer uses them yet. New `txtvers`, multiple interfaces and any application-data broadcast are not agreed extensions | Core with both consumers: review the profile and optional version tag. Both reviews report no requirement for a separate broadcast/data bus. O35 stays open until review and acceptance evidence are reconciled |

At the review baseline the owners confirmed these limits: XZ keeps 8 peers and decodes at most
8 questions/16 records; desktop decodes 16 questions/32 records. Both receive
into 9000-byte buffers and use the copied codec's 255-byte total TXT cap. XZ's
peer name is truncated to 32 bytes today; the target profile requires validation.
XZ's network stack reservation is 256 KiB after a 64 KiB overrun in earlier work.
These are implementation budgets, not DNS-SD limits; adoption must account for
the shared codec's measured layout above before expanding the cache. XZ's system test uses loopback, including a test
multicast route on the emulator; two-guest switched multicast/IGMP coverage is
still to be established with the emulator owner.

Desktop `2d1e8fe` corrects `requirements.md` P1 to say application traffic
uses 9P/TCP, with mDNS discovery as in P8. All application events continue
through per-peer 9P reads; adding discovery is not a change to the 9P dialect.

## The migration from xzii

Started by Colin, 2026-11-22, and redirected the same day: xzii is wound down, its `main`
final, and its work lands in `zlktr-xz`, a fresh repository that takes this library's
module at the commit its `core.lock` names, out of this repository by `git archive`, since
2026-11-29 ([open.md](open.md), O40): a merge here reaches it only when it moves the lock. A piece this library is to hold lands here first;
`zlktr-xz` then uses it, and never brings xzii's copy over. M1 to M4 below were written for
xzii and now name what `zlktr-xz` takes from here instead.

| | Piece | Position | Here |
|---|---|---|---|
| M1 | xzii takes this package as a dependency; the 9P codec is its first import | 9P Streaming | nothing to move: the codec is here. Not yet landed: xzii's `build.zig.zon` has no dependency; it comes with 9P Streaming's `ninep-server` branch |
| M2 | the tag readers, Serato's grid and markers, the `deck.conf` codec; xzii's `Published` replaced by `rt.Published` | Library/Disk | the readers, Serato's decoders and the codec are here; the grid's and the points' types are parameters, not moved (O2, O3). xzii's copies (`deck/library/tags.zig` and the rest) are still there |
| M3 | xzii's SPSC queue replaced by `rt.Ring` | Runtime/Supervisor | nothing to move: the ring is here. Its torn-read test runs on the emulator's four cores and then the unit, as xzii's first step |
| M4 | xzii's musical units reconciled with `units`; xzii's refusals with `Refusal` | Timing; Library/Disk | xzii's float conversions and its lane-shaped refusals stay in xzii |

## Where this stands, for whoever picks it up

Written 2026-11-22, before the machine was restarted and this library's session ended.
`main` is clean; every branch handed over is merged except `ninep-binding`, kept unmerged
for the rethink of the handshake (O42). Other sessions' worktrees of this repository are theirs, not this one's.

| Next, in order | Notes |
|---|---|
| Step 5, the record codec | sync's records are [spec/sync-records.md](spec/sync-records.md); the deck's review asks D1, D21, D22 first ([review-shared-specs.md](review-shared-specs.md)) |
| R9 | `Frames`, `BeatNs`, `BeatFrames`, `FrameNs`, `MicroBpm`, `Rev` as distinct types in one commit; tell `zlktr-xz` before it lands, since it builds against them |
| R7, R8, R13, R14, R25, R29 | the review's findings for this library ([review.md](review.md)) |
| The deck's review | D20 and the costs, with the desktop; D1, D3, D4, D21 and D22 are answered by schema.sql (step 9) and review-shared-specs.md is to be marked so ([review-shared-specs.md](review-shared-specs.md)) |
| Step 9, the database module, its rest | **held** (2026-11-29): the schema is a proposal Colin has not drawn up, and he is starting library sessions of his own; a worker's partial branch is kept, not merged. the schema, `create`, `openDrive` and `openLocal` are built; next the fixed statements (each sort read as two ranges, and a range for NULLs), the capped `Listing` copy, the write batch with its `rev_writer` row, reading the fold version and articles from `meta` at open, and `library_admin` ([spec/schema.md](spec/schema.md)) |
| Step 24, the container | held with the schema: `Entry` and the packs, once Colin has read the plan and answered Q1 to Q7 ([spec/container.md](spec/container.md)) |
| Waiting on Colin | container Q1 to Q7; O43 in its own session; and his rule for `zlktr-xz`'s test data, whose specifics he does not know (2026-11-29): this library's vectors stay as they are, generated or recorded with their source named, every value made up |

How work reaches `main`: a session hands a branch over by message; this session verifies it
(`zig fmt --check`, `zig build` for every target, the deck's 32-bit tests in an ARMv7
container) and merges it without asking Colin, by his word ([CLAUDE.md](../CLAUDE.md)).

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

