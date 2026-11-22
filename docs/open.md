# Open: what disagrees, what is undecided

Found on 2026-11-21 by reading xzii's `main` and the desktop's specs, and from what each
session answered ([requirements.md](requirements.md)). An item leaves this list when it is
settled, and the spec it touches then says the answer.

## For Colin

Each with a recommendation; none is taken as decided.

| | Question | What is known | Recommended |
|---|---|---|---|
| O1 | When does the migration start, and until then may this library define what xzii also defines? | The Orchestrator: nothing moves out of xzii until you say. Library/Disk: never a second definition of something xzii defines, since two definitions of the grid or the refusals are worse than none. But the first cut both sessions asked for (units, the refusal set, the ring, the published value) is exactly what xzii defines today, so it exists twice from now until the migration | Keep the window short: start the migration with the pieces that are built and reviewed (units, refusals, `rt`), one at a time, each deleting xzii's copy in the same change. Until then this library writes nothing that xzii's owner has not reviewed against xzii's, and takes no type that is still moving (O2) |
| O3 | What a deck loads: xzii's deck-kinds decisions D1 to D7 | They wait on you. `ItemKind`, `Stem`, the deck state's kind union and "8 stems" all rest on them | Decide them in xzii; this library follows. Meanwhile each is marked provisional |
| O8 | The desktop's proposals you have not reviewed: tags (D7), the sync merge rules ("the local library wins", the conflict list), whether a remote may load with nobody at the deck (D5), an undated session (D10), the desktop's toolkit (D3) | Only D1, D2, D6, D9 and D11 of its findings are yours. The model here already carries `Tag` and the play and session shapes those rules assume | Review them in the desktop's findings; nothing here blocks on D3 |
| O9 | The name of the directory on a drive, `XZII/` (D8) | It is what a DJ sees. One constant here, so a change is one line | |
| O10 | The container: are a track's assets rows of a database, with no analysis file? | Library/Disk's container plan, on xzii's branch `container-plan`, awaits your word and one measure on the unit. As revised it is two files: `library.db` for what cannot be made again and `assets.db` for what can, the grid a row of the first. It has asked this library to hold the analysis-file codec. If it stands, this library owns the closed set of asset kinds and each kind's layout, and `constants.drive`'s analysis names go | Decide it before step 5's records are written: whether rows cross as records or as pages depends on it |
| O11 | The port and discovery | Pairing is decided (Settled, below). Proposed by xzii's 9P position: port 564, an address typed by hand first, then mDNS | |
| O12 | The server: what is still open | You said (2026-11-21): it is a remote link that syncs playlists and starts and ends sessions, and holds no files besides checksums. Taken into the model: `DeviceKind.server`, `LibraryKind.remote`, and the rule that a file's row never promises its bytes ([spec/model.md](spec/model.md#a-library-with-no-audio)). Still open: (a) which checksums it holds: the audio key, the whole-file content hash, or both; (b) what it speaks: the same 9P tree as every device, or something a server on the internet suits better, since 9P here has no encryption or authentication yet (O11); (c) who talks to it: the desktop only, or a deck directly; (d) "start and end a session": whether the server is then what dates a session a deck wrote, which the deck cannot (it has no wall clock); (e) whether it merges, which today is the desktop's alone | (a) both: the key to match, the hash to verify. (c) and (e): the desktop only at first, so a deck never merges and never needs the internet. (d): yes, a server has a clock, and a session started through it is dated by it. The desktop agrees with (a), (c) and (e) and asks nothing more |
| O13 | May a scan run by hand on the deck create `library.db` on a stick that has none? | Asked by xzii's database position. The deck otherwise never creates or migrates a library: creation and migration are in a module it does not link ([spec/schema.md](spec/schema.md)) | If yes, creation alone becomes callable by the deck; migration stays the desktop's |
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
| O28 | The ring and the published value under a real-time reader pre-empting the writer on one core | on the unit |
