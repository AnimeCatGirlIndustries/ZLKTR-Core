# zlktr-core: documentation

The library shared by every zlktr program: what a library, a track, a device and a deck
*are* as data, the units they are measured in, the codecs that store and send them, and the
primitives real-time threads share them through. It holds types and pure functions and
nothing else: no I/O, no clock, no thread, no allocation of its own.

| You want | Go to |
|---|---|
| How the pieces fit, and how the main mechanisms work | [architecture.md](architecture.md) |
| What belongs here, the rules the code is held to, the layout, the builds | [design.md](design.md) |
| What each consumer asked for, and who said it | [requirements.md](requirements.md) |
| What disagrees, what is undecided, and what is Colin's to decide | [open.md](open.md) |
| The deck's review of the shared specs, and where each finding stands | [review-shared-specs.md](review-shared-specs.md) |
| The order of work, and what is built | [plan.md](plan.md) |
| The library: the schema, the database module, the container and how a platform supplies their I/O, as a plan with its questions | [library-plan.md](library-plan.md) |
| The library, 9P and the file path read across the projects: what is written twice, what is vestigial, the gaps, and the consolidation proposed (a reading, not merged into the plan) | [library-9p-files-audit.md](library-9p-files-audit.md) |
| The review of the data model, its state machines and its effects, here and in xzii | [review.md](review.md) |
| Where a number is declared, and which numbers may be | [spec/constants.md](spec/constants.md) |
| Frames, time, musical time, tempo, colour, identities | [spec/units.md](spec/units.md) |
| The rows of a library, the stored enums, refusals, waveforms | [spec/model.md](spec/model.md) |
| What identifies a file's audio | [spec/audio-key.md](spec/audio-key.md) |
| An audio file's tags: where they are, Serato's objects in them | [spec/tags.md](spec/tags.md) |
| Serato's beat grid and cues and loops, decoded | [spec/serato.md](spec/serato.md) |
| A deck's model: its state, what it is sent, an event applied, a block's step and what a block leaves; its cues and its loops, the plan across the projects (proposed) | [spec/deck.md](spec/deck.md) |
| A drive's `deck.conf`: the form of a configuration file | [spec/config-file.md](spec/config-file.md) |
| The ring and the published value; lifetimes; what a hot path may call | [spec/realtime.md](spec/realtime.md) |
| What a device says of itself to another: decks, clocks, channels | [spec/device-state.md](spec/device-state.md) |
| Records, 9P and the device tree: the rules | [spec/wire.md](spec/wire.md) |
| The tree a device serves: its files, `ctl`, `events`, `query`, sending files | [spec/tree.md](spec/tree.md) |
| Sync and file transfer between two libraries | [spec/sync.md](spec/sync.md) |
| What sync moves: `changes`, `apply`, `events` | [spec/sync-records.md](spec/sync-records.md) |
| The 9P2000 codec, pairing and the two connection machines: what they promise | [spec/ninep.md](spec/ninep.md) |
| A device's `ctl` commands parsed: `played`; what counts as a play | [spec/ctl.md](spec/ctl.md) |
| 9P between the programs: the client's design, its steps and what is measured | [ninep-plan.md](ninep-plan.md) |
| Finding a 9P peer: multicast discovery, service announcements and remaining work | [spec/discovery.md](spec/discovery.md), [plan.md](plan.md#discovery-and-multicast) |
| The shared mDNS codec: records, classes, sections, bounds and caller-owned storage | [spec/mdns.md](spec/mdns.md) |
| The library database's tables, and what they mean | [spec/tables.md](spec/tables.md), [spec/schema.sql](spec/schema.sql) |
| The database module: what the deck holds its API to | [spec/schema.md](spec/schema.md) |
| How text is folded to a key that sorts | [spec/sort-key.md](spec/sort-key.md) |
| The settings a DJ chooses, one table for every program | [spec/settings.md](spec/settings.md) |
| What is ours on a drive; a track's artwork for a jog | [spec/drive.md](spec/drive.md) |
| The container: packs of waveforms, grids, artwork and sample indexes under `.zlktr/` (proposed) | [spec/container.md](spec/container.md) |
| The track store: a library's tracks as an Arrow file, a column a field (proposed) | [spec/store.md](spec/store.md) |
| A controller locked by a venue, as the wire carries it | [spec/lock.md](spec/lock.md) |
| The server, as far as this library is concerned | [spec/server.md](spec/server.md) |

## Words

| Word | Means |
|---|---|
| Consumer | a program that imports this library: the deck program (xzii), the desktop, a server |
| Device | a controller or a computer taking part |
| Library | a set of audio files and the one database describing them: a drive, or a computer's own |
| Item | what a deck loads: a stem set (a plain file is a set of one) or a deck program |
| Format fact | a number true of what is stored or sent, the same on every device |
| Machine fact | a number true of one device: its decks, lanes, rate, queues |
| Hot path | code that runs once an audio block or once a frame, and everything it calls |
| View | a value whose slices are borrowed from someone else's memory |
| Provisional | written to a decision that is still open; [open.md](open.md) names it |

## Rules for these documents

Taken from xzii's (`../xzii/docs/README.md`): one place a fact, the current state only, and
every spec ends with its gaps. Whether something is built is in [plan.md](plan.md) and
nowhere else.
