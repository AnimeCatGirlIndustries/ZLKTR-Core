# zlktr-core: documentation

Start with the [development guide](plan.md). The pure module owns portable state and real-time primitives. MP3 decoding lives in a separate module that links C.

| You want | Go to |
|---|---|
| How the pieces fit, and how the main mechanisms work | [architecture.md](architecture.md) |
| What belongs here, the rules the code is held to, the layout, the builds | [design.md](design.md) |
| Consumer constraints | [requirements.md](requirements.md) |
| Unresolved format decisions | [open.md](open.md) |
| The order of work, and what is built | [plan.md](plan.md) |
| The review of the data model, its state machines and its effects, here and in the deck | [review.md](review.md) |
| Where a number is declared, and which numbers may be | [spec/constants.md](spec/constants.md) |
| Frames, time, musical time, tempo, colour, identities | [spec/units.md](spec/units.md) |
| Waveforms, a track's grid and points, refusals | [spec/model.md](spec/model.md) |
| Time signatures, clocks and the board they are shared on, who is master, and the audio clock against the processor's | [spec/timing.md](spec/timing.md) |
| What identifies a file's audio | [spec/audio-key.md](spec/audio-key.md) |
| A pack: an entry's bytes, its check and its place, for what can be made again from a track's sound | [spec/pack.md](spec/pack.md) |
| An audio file's tags: where they are, Serato's objects in them | [spec/tags.md](spec/tags.md) |
| A file's facts read for a list, and a scan that is held in memory | [spec/import.md](spec/import.md) |
| Serato's beat grid and cues and loops, decoded | [spec/serato.md](spec/serato.md) |
| A deck's model: its state, what it is sent, an event applied, a block's step and what a block leaves; its cues and its loops, the plan across the projects (proposed) | [spec/deck.md](spec/deck.md) |
| Reverse, rev slip, instant start, search, track search, the tracks in memory and the prepare playlists (proposed) | [spec/deck-transport.md](spec/deck-transport.md) |
| The library, the one place for it: when two files hold the same audio, which drive it is, how much of it is here, what the owner has answered, the open questions and the order of work (proposed) | [spec/library.md](spec/library.md) |
| Files, tracks, songs and lists: what each is, how a list plays, a reference to a track, a drive with no library (proposed) | [spec/tracks.md](spec/tracks.md) |
| The scan: what is compared and opened, what moved or is gone, files copied to a drive, a library made on one (proposed) | [spec/scan.md](spec/scan.md) |
| The track cache: one entry a track, who holds it, what is read first and when it is released (proposed) | [spec/track-cache.md](spec/track-cache.md) |
| A track's points as the library keeps them: a place that comes back to the single sample, the file's and a person's, the order of hot cues, stored cue points, a start and an end (proposed) | [spec/points.md](spec/points.md) |
| Samplers as a profile keeps them: a bank of eight places, each an audio file with how it is played, what names one, and what it takes of memory (proposed) | [spec/samplers.md](spec/samplers.md) |
| The sizes of a track's waveform: which are kept, which each place draws, and where they lie (proposed) | [spec/waveform-sizes.md](spec/waveform-sizes.md) |
| A track's spectrogram: what it holds, how it is packed, and when it is made (proposed) | [spec/spectrogram.md](spec/spectrogram.md) |
| Audio served already in a deck's page form: the form, what a deck and a desktop do with it (the desktop's serving and a deck's byte path built) | [spec/audio-form.md](spec/audio-form.md) |
| A drive's `deck.conf`: the form of a configuration file | [spec/config-file.md](spec/config-file.md) |
| The ring and the published value; lifetimes; what a hot path may call | [spec/realtime.md](spec/realtime.md) |
| What a device says of itself to another: decks, clocks, channels | [spec/device-state.md](spec/device-state.md) |
| Records, 9P and the device tree: the rules | [spec/wire.md](spec/wire.md) |
| The tree a device serves: its files, `ctl`, `events`, `query`, sending files | [spec/tree.md](spec/tree.md) |
| The 9P2000 codec, pairing and the two connection machines: what they promise | [spec/ninep.md](spec/ninep.md) |
| A device's `ctl` commands parsed and written: `played` | [spec/ctl.md](spec/ctl.md) |
| What counts as a play, its report to the device that holds the file, and what that device keeps | [spec/plays.md](spec/plays.md) |
| 9P between the programs: the client's design, its steps and what is measured | [ninep-plan.md](ninep-plan.md) |
| Finding a 9P peer: multicast discovery, service announcements and remaining work | [spec/discovery.md](spec/discovery.md), [plan.md](plan.md#discovery-and-multicast) |
| The shared mDNS codec: records, classes, sections, bounds and caller-owned storage | [spec/mdns.md](spec/mdns.md) |
| The library database's tables, and what they mean (proposed) | [spec/tables.md](spec/tables.md), [spec/schema.sql](spec/schema.sql) |
| The database module: what the deck holds its API to (proposed) | [spec/schema.md](spec/schema.md) |
| How text is folded to a key that sorts | [spec/sort-key.md](spec/sort-key.md) |
| The settings a DJ chooses, one table for every program | [spec/settings.md](spec/settings.md) |
| Where settings live: the file in a drive's dot folder, a player's own file, the chosen drive, applying and saving (proposed) | [spec/settings-store.md](spec/settings-store.md) |
| The interface's state and its inputs, built for the menu, the browser, the decks' panels, the pairing box, a question's box, a tool's progress, the selection and a keyboard's keys; the on-screen keyboard (proposed) | [spec/ui.md](spec/ui.md) |
| The audit of the interface, settings, drawing, links and lights across the projects, and the order of work from it (proposed) | [ui-audit.md](ui-audit.md), [ui-plan.md](ui-plan.md) |
| What is ours on a drive; a track's artwork for a jog | [spec/drive.md](spec/drive.md) |
| Text held in a value; a browser's row and page and a socket's drive in words | [spec/browser.md](spec/browser.md) |
| The track store: a library's tracks as an Arrow file, a column a field. Its form and its first columns are built | [spec/store.md](spec/store.md) |
| Profiles: a drive, alone or tied to a desktop; its lists, how they are changed from both sides and kept alike (proposed) | [spec/profiles.md](spec/profiles.md) |
| Proposed device keys, a drive's access key, and visit records | [spec/device-keys.md](spec/device-keys.md) |

## Words

| Word | Means |
|---|---|
| Consumer | a program that imports this library: the deck program or desktop |
| Device | in the code and on the wire, a controller or a computer taking part. In the browser and in [profiles](spec/profiles.md), a drive or a shared library |
| Library | a set of audio files and the one database describing them: a drive, or a computer's own |
| Item | what a deck loads: a stem set (a plain file is a set of one) or a deck program |
| Format fact | a number true of what is stored or sent, the same on every device |
| Machine fact | a number true of one device: its decks, lanes, rate, queues |
| Hot path | code that runs once an audio block or once a frame, and everything it calls |
| View | a value whose slices are borrowed from someone else's memory |
| Provisional | written to a decision that is still open; [open.md](open.md) names it |

## Rules for these documents

Write each contract once and link to it. Keep open questions beside the contract.
