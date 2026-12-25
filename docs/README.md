# zlktr-core: documentation

Start with the [development guide](plan.md). The pure module owns portable state and real-time primitives. SQLite and MP3 decoding live in separate modules that link C.

| You want | Go to |
|---|---|
| How the pieces fit, and how the main mechanisms work | [architecture.md](architecture.md) |
| What belongs here, the rules the code is held to, the layout, the builds | [design.md](design.md) |
| Consumer constraints | [requirements.md](requirements.md) |
| Unresolved format decisions | [open.md](open.md) |
| The deck's review of the shared specs, and where each finding stands | [review-shared-specs.md](review-shared-specs.md) |
| The order of work, and what is built | [plan.md](plan.md) |
| The library: the schema, the database module, the container and how a platform supplies their I/O, as a plan with its questions | [library-plan.md](library-plan.md) |
| The review of the data model, its state machines and its effects, here and in the deck | [review.md](review.md) |
| Where a number is declared, and which numbers may be | [spec/constants.md](spec/constants.md) |
| Frames, time, musical time, tempo, colour, identities | [spec/units.md](spec/units.md) |
| The rows of a library, the stored enums, refusals, waveforms | [spec/model.md](spec/model.md) |
| What identifies a file's audio | [spec/audio-key.md](spec/audio-key.md) |
| An audio file's tags: where they are, Serato's objects in them | [spec/tags.md](spec/tags.md) |
| A file's facts as a library's rows, and what a scan found | [spec/import.md](spec/import.md) |
| Serato's beat grid and cues and loops, decoded | [spec/serato.md](spec/serato.md) |
| A deck's model: its state, what it is sent, an event applied, a block's step and what a block leaves; its cues and its loops, the plan across the projects (proposed) | [spec/deck.md](spec/deck.md) |
| Reverse, censor, instant start, search, track search, the tracks in memory and the prepare playlists (proposed) | [spec/deck-transport.md](spec/deck-transport.md) |
| Audio served already in a deck's page form: the form, what a deck and a desktop do with it (the desktop's serving and a deck's byte path built) | [spec/audio-form.md](spec/audio-form.md) |
| A drive's `deck.conf`: the form of a configuration file | [spec/config-file.md](spec/config-file.md) |
| The ring and the published value; lifetimes; what a hot path may call | [spec/realtime.md](spec/realtime.md) |
| What a device says of itself to another: decks, clocks, channels | [spec/device-state.md](spec/device-state.md) |
| Records, 9P and the device tree: the rules | [spec/wire.md](spec/wire.md) |
| The tree a device serves: its files, `ctl`, `events`, `query`, sending files | [spec/tree.md](spec/tree.md) |
| Sync and file transfer between two libraries | [spec/sync.md](spec/sync.md) |
| What sync moves: `changes`, `apply`, `events` | [spec/sync-records.md](spec/sync-records.md) |
| The 9P2000 codec, pairing and the two connection machines: what they promise | [spec/ninep.md](spec/ninep.md) |
| A device's `ctl` commands parsed and written: `played` | [spec/ctl.md](spec/ctl.md) |
| What counts as a play, its report to the device that holds the file, and what that device keeps | [spec/plays.md](spec/plays.md) |
| 9P between the programs: the client's design, its steps and what is measured | [ninep-plan.md](ninep-plan.md) |
| Finding a 9P peer: multicast discovery, service announcements and remaining work | [spec/discovery.md](spec/discovery.md), [plan.md](plan.md#discovery-and-multicast) |
| The shared mDNS codec: records, classes, sections, bounds and caller-owned storage | [spec/mdns.md](spec/mdns.md) |
| The library database's tables, and what they mean | [spec/tables.md](spec/tables.md), [spec/schema.sql](spec/schema.sql) |
| The database module: what the deck holds its API to | [spec/schema.md](spec/schema.md) |
| How text is folded to a key that sorts | [spec/sort-key.md](spec/sort-key.md) |
| The settings a DJ chooses, one table for every program | [spec/settings.md](spec/settings.md) |
| Where settings live: the file in a drive's dot folder, the primary drive, applying and saving (proposed) | [spec/settings-store.md](spec/settings-store.md) |
| The interface's state, its inputs, the hotkeys, the cursor, focus and the on-screen keyboard (proposed) | [spec/ui.md](spec/ui.md) |
| The audit of the interface, settings, drawing, links and lights across the projects, and the order of work from it | [ui-audit.md](ui-audit.md), [ui-plan.md](ui-plan.md) |
| What is ours on a drive; a track's artwork for a jog | [spec/drive.md](spec/drive.md) |
| Text held in a value; a browser's row and page and a socket's drive in words | [spec/browser.md](spec/browser.md) |
| The container: packs of waveforms, grids, artwork and sample indexes under `.zlktr/` (proposed) | [spec/container.md](spec/container.md) |
| The track store: a library's tracks as an Arrow file, a column a field (proposed) | [spec/store.md](spec/store.md) |
| A controller locked by a venue, as the wire carries it | [spec/lock.md](spec/lock.md) |
| Proposed device keys, a drive's access key, pairing keys kept in a file, and visit records | [spec/device-keys.md](spec/device-keys.md) |

## Words

| Word | Means |
|---|---|
| Consumer | a program that imports this library: the deck program or desktop |
| Device | a controller or a computer taking part |
| Library | a set of audio files and the one database describing them: a drive, or a computer's own |
| Item | what a deck loads: a stem set (a plain file is a set of one) or a deck program |
| Format fact | a number true of what is stored or sent, the same on every device |
| Machine fact | a number true of one device: its decks, lanes, rate, queues |
| Hot path | code that runs once an audio block or once a frame, and everything it calls |
| View | a value whose slices are borrowed from someone else's memory |
| Provisional | written to a decision that is still open; [open.md](open.md) names it |

## Rules for these documents

Write each contract once and link to it. Keep open questions beside the contract.

## Under review

[Library development](library-development.md) states what to prune and
consolidate, and the order of the remaining work across Core and
both consumers. It does not define the storage format.
