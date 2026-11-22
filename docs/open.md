# Open: what disagrees, what is undecided

Found on 2026-11-21 by reading xzii's `main` and the desktop's specs, and from what each
session answered ([requirements.md](requirements.md)). An item leaves this list when it is
settled, and the spec it touches then says the answer.

## For Colin

Each with a recommendation; none is taken as decided.

| | Question | What is known | Recommended |
|---|---|---|---|
| O3 | What a deck loads: xzii's deck-kinds decisions D1 to D7 | They wait on you. `ItemKind`, `Stem`, the deck state's kind union and "8 stems" all rest on them | Decide them in xzii; this library follows. Meanwhile each is marked provisional |
| O8 | The desktop's proposals you have not reviewed: tags (D7), the sync merge rules ("the local library wins", the conflict list), whether a remote may load with nobody at the deck (D5), an undated session (D10), the desktop's toolkit (D3) | Only D1, D2, D6, D9 and D11 of its findings are yours. The model here already carries `Tag` and the play and session shapes those rules assume | Review them in the desktop's findings; nothing here blocks on D3 |
| O9 | The name of the directory on a drive, `XZII/` (D8) | It is what a DJ sees. One constant here, so a change is one line | |
| O10 | The container: are a track's assets rows of a database, with no analysis file? | Library/Disk's container plan, on xzii's branch `container-plan`, awaits your word and one measure on the unit. As revised it is two files: `library.db` for what cannot be made again and `assets.db` for what can, the grid a row of the first. It has asked this library to hold the analysis-file codec. If it stands, this library owns the closed set of asset kinds and each kind's layout, and `constants.drive`'s analysis names go | Decide it before step 5's records are written: whether rows cross as records or as pages depends on it |
| O11 | The port and discovery | Pairing is decided (Settled, below). Proposed by xzii's 9P position: port 564, an address typed by hand first, then mDNS | |
| O12 | The server: **superseded** by your later decisions ([spec/server.md](spec/server.md)); kept for what was said | You said (2026-11-21): it is a remote link that syncs playlists and starts and ends sessions, and holds no files besides checksums. Taken into the model: `DeviceKind.server`, `LibraryKind.remote`, and the rule that a file's row never promises its bytes ([spec/model.md](spec/model.md#a-library-with-no-audio)). Still open: (a) which checksums it holds: the audio key, the whole-file content hash, or both; (b) what it speaks: the same 9P tree as every device, or something a server on the internet suits better, since 9P here has no encryption or authentication yet (O11); (c) who talks to it: the desktop only, or a deck directly; (d) "start and end a session": whether the server is then what dates a session a deck wrote, which the deck cannot (it has no wall clock); (e) whether it merges, which today is the desktop's alone | (a) both: the key to match, the hash to verify. (c) and (e): the desktop only at first, so a deck never merges and never needs the internet. (d): yes, a server has a clock, and a session started through it is dated by it. The desktop agrees with (a), (c) and (e) and asks nothing more. (c) was reopened by your larger brief and is **answered** (in the server's session, relayed by it, 2026-11-22): a controller never reaches the server; a venue runs a desktop, always on, that does ([spec/server.md](spec/server.md#a-controller-never-reaches-the-server)). (b) is answered: it speaks 9P. Backup may be rows or a whole database file kept as a blob: this library's view is rows, by `rev`, as sync already moves them, with a snapshot only as the desktop's own copy, since a database file carries paths and `root.host_ref`, which is never to leave the computer |
| O30 | Across the internet, what protects a connection? | Pairing was decided for a local network: no TLS, and nothing after the attach authenticated or encrypted. Your brief for the server now has a venue's deck streaming a visiting DJ's collection from their computer **through the internet**, found and relayed by the server. On that path every message, the audio included, crosses in the clear and whatever relays it can read and change it; and "the server never holds audio" is then a promise the wire does not keep | Two layers: TLS between a device and the server; and between the two devices, every message protected under the key CPace already gives them, so the relay carries bytes it cannot read. The second is the one that keeps the promise. Decide before the relay is designed. The first is now plain: every client of the server is a desktop, which has a clock. **Part answered** (in the server's session, relayed by it, 2026-11-22): a drive carries a public signing key, one a library in the wild, known to the server and able to be invalidated; the keys can be used to encrypt traffic ([spec/server.md](spec/server.md#a-librarys-key)). Since settled the same way: the private half stays with the desktop that prepared the drive; the key lets a deck ask and the account's word begins the session; the server judges a key, online; a key may expire; without a valid key sync is not tried and the drive still plays. Still open: one key a copy or a library, and the exchange that makes the traffic's key |
| O31 | Are a library's objects sealed before they leave a computer? | You decided a library's data stays out of the server's database, and that the website opens and edits a library with this library's code in the page; you did not say the server must be unable to read an object (the server's session corrected its relay). Unsealed: the server opens nothing, but whoever operates the store could read a DJ's library, and pages can be read by range. Sealed: nobody but the owner reads it; the page needs a key the owner brings to a browser (a library's signing key cannot encrypt, and its private half is on one desktop), and range reads need more design | The server recommends unsealed at first, said plainly, with sealing added later; its side parses nothing either way. This library agrees, on one condition: the snapshot's and the batch's forms leave room for a sealed one from the start, so that sealing later is not a new format |
| O32 | Is a controller's uid allowed to give away its serial number? | xzii's rule keeps a unit's Ethernet address and serial number out of every commit and message. Runtime/Supervisor's design derives the uid by a one-way hash of the two, and only the uid leaves the unit. But the two hold little to guess (the address's last 24 bits, and serials that run in sequence), so anyone with a uid, in a library or a session's row, can recover them by search in minutes | Accept it and say so. Runtime/Supervisor's facts: xzii's rule (its `AGENTS.md`) is about not publishing the values, not about making them unknowable; the address is in every Ethernet frame the deck sends on the network it plays on, and the serial is on the unit's label. A uid from a secret kept in the settings volume would hide nothing a person on the network or at the unit cannot read, and would lose the uid's stability across a reflash, which is what it is for. Both of us recommend the design as it stands, with this written beside it |
| O33 | May a deck's hot state hold a track's frames as `u32`? | `units.Frames` is `u64`. On the A9 that makes every frame's arithmetic two registers and every hot position and grid anchor twice its size; a `u32` holds 24 hours at 48 kHz ([review.md](review.md), R30) | Keep `u64` in what is stored and sent; let the engine's per-block state hold `u32`, refusing a longer track at the load. Measure it first |
| O14 | Where the shared specs live | The desktop offers to move `model.md`, `schema.md`, `schema.sql`, `api.md` and `sync.md` here and link to them, rather than keep two copies; it is asking you. Today this library's specs say only where they differ from those | Move them here when the schema module starts (step 9): the code and its spec in one repository |

## Between sessions

Two owners say different things. Each is theirs to settle together.

| | Disagreement | One says | The other says | This library does meanwhile |
|---|---|---|---|---|
| O3 | Is "8 stems" a format fact? | Library/Disk: yes | Orchestrator: maybe a machine fact, since the deck-kinds plan ties it to a deck's lanes; ask Audio/Deck | declares it, marked provisional. **No Audio/Deck session is running to ask** |
| O4 | A stored tempo | the desktop: `bpm_x100`, deliberate, an integer column sorted along an index | Timing: hundredths are not a tempo; micro-BPM for a column | uses `MicroBpm`, which sorts the same; the desktop's schema is to follow or say why not |
| O6 | A track's gain | the desktop: millibels | xzii's loader carries a linear `f32` today | carries `gain_mdb`, provisional; no float is stored either way |

## Settled

| | Was open | Answer |
|---|---|---|
| O2 | Whether the grid is stable enough to move | Timing, whose file it is: the data is stable, but its four functions are new and nothing follows by them yet. This library takes the grid when xzii's Orchestrator says a deck following a clock (`deck.timing-follow`) and one grid a stem set (the deck kinds' step 2) are on `main`. The units are taken now |
| O5 | Whether the detail waveform's row of 441 frames is a format fact | Display/GPU and Library/Disk together: the format is 100 rows a second of the track's own audio, a row being the file's rate over 100 frames; 441 stays the deck's own, a pixel a row at its rate |
| O27 | How text sorts the same on every device, when `NOCASE` folds ASCII only | the desktop and xzii's database position: no collation. A sort-key column beside each sorted text column, made by one function here, under a binary index ([spec/schema.md](spec/schema.md#sorting-text-a-sort-key)). The fold itself is still to specify |
| | Which SQLite build options the programs share | the same two: one version, 3.54.1; identical where an option changes what SQL means or what a file holds; each program's own otherwise ([spec/schema.md](spec/schema.md#the-sqlite-build)) |
| O22, O23 | xzii's library plan on the audio key and the grid's stored form | Library/Disk is correcting both |
| O1 | When the migration starts, and how | Colin (relayed by xzii's Orchestrator, 2026-11-22): "Start the migration to core." Reviewed pieces one at a time, each deleting xzii's copy in the same change; each lands here first, through this session, then in xzii through the Orchestrator. xzii's `projects.md` says so |
| O34 | Where xzii's refactoring is done | Colin (2026-11-22, in the review's session): a new project, `zlktr-xz`, takes over xzii, and the refactoring is done at that step. The review's bugs are fixed in xzii now; the engine's purity waits for his word ([review.md](review.md)) |
| O13 | Whether a scan on the deck may create a library on a stick that has none | Colin (relayed by xzii's database position, 2026-11-22): yes, at the schema version the deck knows. Creating is in the `library` module the deck links; migration stays in `library_admin` ([spec/schema.md](spec/schema.md#two-modules)) |
| O29 | Whether xzii's 9P position may commit in this repository | Colin, in that position's session (relayed by it, 2026-11-21): yes, in its own worktree on a branch from `main`, handed to this session to merge |
| O11 | Pairing | Colin, in the 9P position's session (relayed by it): the serving device shows a code and the person types it on the device that wants access. It is checked through 9P2000's `Tauth`; the key is held in memory until the server stops and never stored. No TLS and no signing of each request. The refusal is `not_paired`. First as an HMAC-SHA256 challenge and response; then, once it was shown that a recorded exchange gave up the code offline and an attacker in the middle could pair in the client's place, **as a PAKE**: CPace over ristretto255, after the CFRG draft and its vectors, with confirmation both ways, so an attacker gets one guess online and nothing offline, and the client knows it reached the device that showed the code. Six digits, a minute, three tries, and a code issued only by a person at the device, are unchanged. Built by xzii's 9P position and merged: [spec/ninep.md](spec/ninep.md) |
| O24 | xzii's `projects.md` said projects never import another's code | the Orchestrator has written this library in as the one exception, xzii importing nothing until the migration begins |

## Found wrong, and replaced here

To be confirmed by the owner of each.

| | Was | Is | Owner to confirm |
|---|---|---|---|
| O15 | The desktop's `Transport`: nine cases, among them `at_start`, `at_end`, `reversed`, `scratched` | not one enum: a load state, a transport of three cases, flags, and a position ([spec/device-state.md](spec/device-state.md)) | the desktop; UI/Interaction said it |
| O16 | The desktop's `TimingState`: one clock source for the machine | several clocks at once, each follower choosing its own | the desktop; Timing said it |
| O17 | `Play.heard_ms` with no word on what "heard" means | `heard_basis` stored beside it; today's basis is "the fader is not at the bottom" and knows nothing of the crossfader or the input selector | the desktop's schema gains a column; Mixer said it |
| O18 | Colour as `u24` in the desktop's draft | `0x00RRGGBB` in a u32, top byte reserved | the desktop |
| O19 | Three seqlock values in xzii with three contracts: `Latest` (four tries), `Published` (one), `grid.Table` and the waveform table by hand | one `Published` and one `PublishedList`, one attempt, no retrying read | Runtime/Supervisor asked for it; the swap is at the migration |
| O20 | Refusals spread over `disk.Refusal`, the desktop's `StickRefusal` and words written in `api.md` | one `Refusal`, numbered in groups | confirmed by Library/Disk, UI/Interaction and the desktop |
| O21 | A device's deck, lane and channel counts written into types | lists with lengths; a deck holds an optional channel | all |

## Stale in another project's documents

Not this library's to edit; told to their owners.

| | Document | Says | Is |
|---|---|---|---|
| O25 | the desktop's `model.md` | "Draft 1"; settings with no class | it carries today's changes; xzii's settings have a user or system class since today, and a choice's options are to be board data with an optional integer and unit |

## Unknown, to be fixed by a test

| | Unknown | Test |
|---|---|---|
| O26 | Whether `file.path` stored as NFC is byte for byte what the deck's kernel returns on exFAT | names with accents and Japanese written on macOS, opened on the unit. Until then a path here is bytes and nothing normalises it |
| O28 | The ring and the published value under a real-time reader pre-empting the writer on one core | on the unit. Run on four A9 cores, in the emulator and on the unit, and passed ([spec/realtime.md](spec/realtime.md#gaps)); the pre-empting case on one core is still to run |
