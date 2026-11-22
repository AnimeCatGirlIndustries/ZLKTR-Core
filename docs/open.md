# Open: what disagrees, what is undecided

Found on 2026-11-21 by reading xzii's `main` and the desktop's specs, and from what each
session answered ([requirements.md](requirements.md)). An item leaves this list when it is
settled, and the spec it touches then says the answer.

## For Colin

Each with a recommendation; none is taken as decided.

| | Question | What is known | Recommended |
|---|---|---|---|
| O3 | What a deck loads: xzii's deck-kinds decisions D1 to D7 | They wait on you. `ItemKind`, `Stem`, the deck state's kind union and "8 stems" all rest on them | Decide them in xzii; this library follows. Meanwhile each is marked provisional |
| O7 | A musical key's cases and their order | `Track.key` is stored as its number, provisional; no session has proposed the cases | The desktop proposes them with Library/Disk, from what tags carry (ID3's `TKEY`, Serato's): 0 for unknown, then a fixed stored numbering, never renumbered. The order a screen shows (Camelot, Open Key) is a setting, not the numbering |
| O8 | The desktop's proposals you have not reviewed: tags (D7), the sync merge rules ("the local library wins", the conflict list), whether a remote may load with nobody at the deck (D5), an undated session (D10), the desktop's toolkit (D3) | Only D1, D2, D6, D9 and D11 of its findings are yours. The model here already carries `Tag` and the play and session shapes those rules assume | Review them in the desktop's findings; nothing here blocks on D3 |
| O9 | The name of the directory on a drive, `XZII/` (D8) | It is what a DJ sees. One constant here, so a change is one line | |
| O10 | The container: are a track's assets rows of a database, with no analysis file? | Library/Disk's container plan, in xzii's `docs/components/deck/notes/container-plan.md` on its `main`, awaits your word and one measure on the unit. As revised it is two files: `library.db` for what cannot be made again and `assets.db` for what can, the grid a row of the first. It has asked this library to hold the analysis-file codec. If it stands, this library owns the closed set of asset kinds and each kind's layout, and `constants.drive`'s analysis names go | Decide it before step 5's records are written: whether rows cross as records or as pages depends on it |
| O35 | The port and discovery | Pairing is settled (O11, below). Proposed by xzii's 9P position (its `streaming-plan.md`, "Finding a device"): an address typed by hand first, then mDNS/DNS-SD `_zlktr._tcp` with the uid, kind and name in its TXT record. The deck serves on 564, 9P's registered port; a desktop on a port above 1024, which it announces or is typed as `host:port`. mDNS waits on Timing's measure of multicast through the unit's switch | Take it as proposed. The service name is `constants.ninep`'s; the port joins it when the tree's files are written (step 11) |
| O32 | Is a controller's uid allowed to give away its serial number? | xzii's rule keeps a unit's Ethernet address and serial number out of every commit and message. Runtime/Supervisor's design derives the uid by a one-way hash of the two, and only the uid leaves the unit. But the two hold little to guess (the address's last 24 bits, and serials that run in sequence), so anyone with a uid, in a library or a session's row, can recover them by search in minutes | Accept it and say so. Runtime/Supervisor's facts: xzii's rule (its `AGENTS.md`) is about not publishing the values, not about making them unknowable; the address is in every Ethernet frame the deck sends on the network it plays on, and the serial is on the unit's label. A uid from a secret kept in the settings volume would hide nothing a person on the network or at the unit cannot read, and would lose the uid's stability across a reflash, which is what it is for. Both of us recommend the design as it stands, with this written beside it |

## Between sessions

Two owners say different things. Each is theirs to settle together.

| | Disagreement | One says | The other says | This library does meanwhile |
|---|---|---|---|---|
| O3b | Is "8 stems" a format fact? | Library/Disk: yes | Orchestrator: maybe a machine fact, since the deck-kinds plan ties it to a deck's lanes; ask Audio/Deck | declares it, marked provisional. **No Audio/Deck session is running to ask** |

## Settled

| | Was open | Answer |
|---|---|---|
| O2 | Whether the grid and the points may move | Restated (2026-11-22, with `zlktr-xz`'s coordinator), since xzii's `main` is final and its condition can no longer be met. On xzii's main the grid's data ran (read from a file's tag by the disk thread, published a lane, drawn by the screen); its newer functions for following a clock ran nowhere. So this library takes the **stored forms** now: the grid and the point as the unions the review gives (R5, R6, R28), the grid's anchors as two arrays, with what xzii's running program used of them and nothing that ran nowhere. A stored point (cue, hot cue, loop) does not wait on the deck kinds; what a deck loads still does (O3). `zlktr-xz`'s disk stream uses these from its first branch and never brings xzii's `model/grid.zig` or `model/points.zig` over |
| O4 | A stored tempo | `MicroBpm`, as `tempo_micro_bpm`: the desktop's schema took it ([spec/units.md](spec/units.md#musical-time)) |
| O6 | A track's gain | `gain_mdb`: thousandths of a decibel, an integer, here and in the desktop's schema. xzii's loader's linear `f32` is its own, made from it at the load |
| O12 | What the server is | Superseded by Colin's decisions, relayed by the server's session on 2026-11-22: it talks to browsers and desktops over HTTPS, speaks no 9P, keeps a library as objects it does not open, and no controller reaches it ([spec/server.md](spec/server.md#decided)). Its first brief is kept in [requirements.md](requirements.md#the-server) |
| O41 | How a lock is freed when its venue cannot free it | A lock is kept on the unit, which has no clock; a venue that lapses, closes or loses its desktop leaves the unit locked with nobody to reset it, against your "a venue that stops paying frees its hardware" ([spec/lock.md](spec/lock.md)) | The server's proposal: the unit drops a lock its venue's desktop has not renewed within a number of starts, and a person at the unit can clear a lock by a hold of buttons that also wipes the pins, so no unit is bricked. The wire then needs a renewal (`lock` again, signed by the venue's key). Yours and `zlktr-xz`'s to decide |
| O14 | Where the shared specs live | Colin, in this session (2026-11-22): core takes part, chaired jointly with `zlktr-xz` on the shared APIs. Earlier, in this library's bridge session: "make sure core contains the key specs, docs, and anything that relates to the application side", and "nothing has been locked down; we can change the schema as needed". So here, now, not at step 9. The desktop's `schema.md`, `schema.sql`, `sync.md`, the tree from its `api.md` and the filter grammar moved here, reconciled with this library's model ([spec/tables.md](spec/tables.md), [spec/sync.md](spec/sync.md), [spec/tree.md](spec/tree.md)); the desktop links to them and asks for changes by message. Nothing in the schema is locked |
| O5 | Whether the detail waveform's row of 441 frames is a format fact | Display/GPU and Library/Disk together: the format is 100 rows a second of the track's own audio, a row being the file's rate over 100 frames; 441 stays the deck's own, a pixel a row at its rate |
| O27 | How text sorts the same on every device, when `NOCASE` folds ASCII only | the desktop and xzii's database position: no collation. A sort-key column beside each sorted text column, made by one function here, under a binary index ([spec/schema.md](spec/schema.md#sorting-text-a-sort-key)). The fold is drafted in [spec/sort-key.md](spec/sort-key.md) |
| | Which SQLite build options the programs share | the same two: one version, 3.54.1; identical where an option changes what SQL means or what a file holds; each program's own otherwise ([spec/schema.md](spec/schema.md#the-sqlite-build)) |
| O1 | When the migration starts, and how | Colin (relayed by xzii's Orchestrator, 2026-11-22): "Start the migration to core." Reviewed pieces one at a time, each deleting xzii's copy in the same change; each lands here first, through this session, then in xzii through the Orchestrator. xzii's `projects.md` says so |
| O34 | Where xzii's refactoring is done | Colin (2026-11-22, in the review's session): a new project, `zlktr-xz`, takes over xzii, and the refactoring is done at that step. The review's bugs are fixed in xzii now; the engine's purity waits for his word ([review.md](review.md)) |
| O22, O23 | xzii's library plan on the audio key and the grid's stored form | moot: the plan is retired for xzii's `stick-plan.md` (xzii `bfd982e7`); the audio key is [spec/audio-key.md](spec/audio-key.md), the grid's stored form comes with step 7 |
| O13 | Whether a scan on the deck may create a library on a stick that has none | Colin (relayed by xzii's database position, 2026-11-22): yes, at the schema version the deck knows. Creating is in the `library` module the deck links; migration stays in `library_admin` ([spec/schema.md](spec/schema.md#two-modules)) |
| O31 | Whether a library's objects are sealed before they leave a computer | Colin, in this session (2026-11-22): yes, by the method there is for the wire: "if we have a method to encrypt over the wire, let's try to do that". So the server stores bytes it cannot read, and the snapshot and the batch are sealed from the start, a page at a time so pages can be read by range. Open: with what key the page opens them. The server's proposal, as a starting point: a sealing key a library, apart from its signing key, made by one of the owner's desktops and kept by each of them; a browser, or a second desktop, gets it by a code shown there and typed on a desktop, the key crossing sealed under that exchange (pairing's CPace serves), never readable by the server; kept for the session or until revoked |
| O33 | Whether a deck's hot state may hold a track's frames as `u32` | Colin, in this session (2026-11-22): yes. What is stored and sent stays `u64`; the engine's per-block state may hold `u32`, refusing a longer track at the load. Measured first ([review.md](review.md), R30) |
| O38 | What "the extensions" in this library are, over which devices sync | Colin, in this session (2026-11-22): the device tree plus encryption, over unmodified 9P2000. No new 9P messages ([spec/tree.md](spec/tree.md), [spec/wire.md](spec/wire.md)) |
| O39 | Publishing the website's build | Colin, in this session (2026-11-22): deferred; the server is a development build for now, built from a core checkout |
| O40 | Where xzii's code goes | Colin, in `zlktr-xz`'s session (relayed by it, 2026-11-22): xzii is wound down, its `main` final at `bfd982e7`, and nothing more merges there. Its unlanded work lands in `zlktr-xz`, which takes this library's module by path; pieces this library is to hold come here first |
| O30 | What protects a connection | Colin, in xzii's 9P position's session (2026-11-22), choosing from the options it put to him, and recorded under "What is fixed" in xzii's `streaming-plan.md` on xzii's `main`: **every connection is sealed end to end** once its pairing or resume has checked: from `Tattach` on, each 9P message crosses inside a record sealed with ChaCha20-Poly1305 under keys from that exchange, on a local network and inside the server's relay alike. A deck never reaches a server on the internet; two desktops may be joined through the relay, which passes what they send unread. The sealed record is to be this library's, beside the codec and pairing (xzii's task `deck.ninep-seal`), first measured on the unit's Cortex-A9 |
| O36 | How another device's library reaches a reading deck | Colin, in xzii's 9P position's session (2026-11-22): as its whole `library.db`, copied into a fixed reservation and opened read-only, so browsing costs no round trips and runs the deck's own statements and bounds. What sync moves (`changes`, `apply`) still crosses as records ([spec/wire.md](spec/wire.md#records)) |
| O37 | One key a library, or one a copy | Colin, in the server's session (his words relayed by it, 2026-11-22): a key belongs to a library, can be invalidated at any time and made again, may expire, and is judged online through a desktop; without a valid key nothing syncs and the drive still plays. Each drive is a library of its own, so a drive carries its own key ([spec/server.md](spec/server.md#a-librarys-key)). The exchange that makes the traffic's key is the sealed record's (O30) |
| O29 | Whether xzii's 9P position may commit in this repository | Colin, in that position's session (relayed by it, 2026-11-21): yes, in its own worktree on a branch from `main`, handed to this session to merge |
| O11 | Pairing | Colin, in the 9P position's session (relayed by it): the serving device shows a code and the person types it on the device that wants access. It is checked through 9P2000's `Tauth`; the key is held in memory until the server stops and never stored. No TLS and no signing of each request. The refusal is `not_paired`. First as an HMAC-SHA256 challenge and response; then, once it was shown that a recorded exchange gave up the code offline and an attacker in the middle could pair in the client's place, **as a PAKE**: CPace over ristretto255, after the CFRG draft and its vectors, with confirmation both ways, so an attacker gets one guess online and nothing offline, and the client knows it reached the device that showed the code. Six digits, a minute, three tries, and a code issued only by a person at the device, are unchanged. Built by xzii's 9P position and merged: [spec/ninep.md](spec/ninep.md) |
| O24 | xzii's `projects.md` said projects never import another's code | the Orchestrator has written this library in as the one exception, xzii importing nothing until the migration begins |

## Found wrong, and replaced here

To be confirmed by the owner of each. The desktop confirmed O15 to O18, O20 and O21 on 2026-11-22; its specs that still show the old shapes are moving here (O14).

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

Not this library's to edit; told to their owners. An audit of every project's documents against this library's, on 2026-11-22, sent each owner its list: xzii's Orchestrator routed its own to its positions, and the desktop and the server corrected theirs.

| | Document | Says | Is |
|---|---|---|---|
| O25 | the desktop's `model.md` | "Draft 1"; settings with no class | its shared parts moved here (O14) and it marks the rest stale; xzii's settings have a user or system class since today, and a choice's options are to be board data with an optional integer and unit |

## Unknown, to be fixed by a test

| | Unknown | Test |
|---|---|---|
| O26 | Whether `file.path` stored as NFC is byte for byte what the deck's kernel returns on exFAT | names with accents and Japanese written on macOS, opened on the unit. Until then a path here is bytes and nothing normalises it, and the desktop writes a name to a drive exactly as it read it. To run before any real drive is written |
| O28 | The ring and the published value under a real-time reader pre-empting the writer on one core | on the unit. Run on four A9 cores, in the emulator and on the unit, and passed ([spec/realtime.md](spec/realtime.md#gaps)); the pre-empting case on one core is still to run |
