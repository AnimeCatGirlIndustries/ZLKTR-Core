# zlktr-core: documentation

Core is what the deck program and the desktop's share: portable state and rules with no I/O, in one module, and MP3
decoding in another that links C. What the application means by a word and how it behaves is defined in the umbrella's
[docs/specs](../../docs/specs/README.md); the pages here say how Core does it.

| You want | Go to |
|---|---|
| How the parts fit, what belongs here, and where to find it | [architecture.md](architecture.md) |
| The builds, the tests, the rules the code is held to, and how a change is made | [development.md](development.md) |
| What is next, and what is not decided | [plan.md](plan.md) |

A page is **built** or **proposed**. Those marked below are proposed, and no program has them yet.

## Values every part uses

| Page | Is about |
|---|---|
| [constants.md](spec/constants.md) | where a number is declared, and which may be |
| [units.md](spec/units.md) | frames, time, musical time, tempo, colour, identities |
| [refusal.md](spec/refusal.md) | the words for what is refused |
| [grid.md](spec/grid.md) | a track's beat grid |
| [text.md](spec/text.md) | text held in a value |
| [sort-key.md](spec/sort-key.md) | text folded to a key that sorts |
| [realtime.md](spec/realtime.md) | the ring and the published value, lifetimes, what a hot path may call |

## Musical time

| Page | Is about |
|---|---|
| [bars.md](spec/bars.md) | a time signature, and where a track's bars begin |
| [clock.md](spec/clock.md) | a clock as a value: a tempo, and a beat at a moment |
| [clock-board.md](spec/clock-board.md) | a program's clocks side by side, for its threads |
| [audio-clock.md](spec/audio-clock.md) | the audio's clock against the processor's, and where each stream is on it |
| [master.md](spec/master.md) | which deck is the master, and which clock each follower follows |
| [clock-join.md](spec/clock-join.md) | the speed that keeps a deck to a clock, and how it is brought in |

## A deck

| Page | Is about |
|---|---|
| [deck.md](spec/deck.md) | the model: its state, what it is sent, the move, what is kept up, a track's end |
| [deck-step.md](spec/deck-step.md) | a block's step: the motor, direction, instant start |
| [deck-tempo.md](spec/deck-tempo.md) | the tempo, its range and its reset |
| [deck-points.md](spec/deck-points.md) | the cue point, hot cues, the pads, quantize |
| [deck-loops.md](spec/deck-loops.md) | loops, stored loops, a jump of beats |
| [deck-slip.md](spec/deck-slip.md) | slip and a rev slip |
| [deck-search.md](spec/deck-search.md) | search |
| [deck-emergency-loop.md](spec/deck-emergency-loop.md) | a track that can no longer be read |
| [deck-lights.md](spec/deck-lights.md) | what is shown of a deck, and its lights |
| [deck-rest.md](spec/deck-rest.md) | another track, a strip touched, key lock and more (proposed) |
| [marks.md](spec/marks.md) | a track's points and grid on a deck |
| [jog.md](spec/jog.md) | the jog: its tracker and its platter |
| [control.md](spec/control.md) | what a deck's controls mean |
| [sinc.md](spec/sinc.md) | a deck's sound at any speed |

## Audio files and what is made from them

| Page | Is about |
|---|---|
| [audio.md](spec/audio.md) | a file's container read: which audio it has and where |
| [decoders.md](spec/decoders.md) | its audio decoded |
| [aac.md](spec/aac.md) | AAC (proposed) |
| [audio-key.md](spec/audio-key.md) | what identifies a file's audio |
| [tags.md](spec/tags.md), [serato.md](spec/serato.md) | a file's tags, and Serato's objects in them |
| [import.md](spec/import.md) | a file's facts, for a list |
| [convert.md](spec/convert.md) | a track's frames made those of another rate |
| [audio-form.md](spec/audio-form.md), [audio-form-write.md](spec/audio-form-write.md) | the converted form's bytes, and a file written in it |
| [waveform.md](spec/waveform.md), [waveform-bands.md](spec/waveform-bands.md), [waveform-value.md](spec/waveform-value.md) | a waveform made, its bands and its spectral value |
| [waveform-sizes.md](spec/waveform-sizes.md) | what is kept of a waveform (proposed) |
| [spectrogram.md](spec/spectrogram.md) | a track's spectrogram (proposed) |
| [pack.md](spec/pack.md) | the file that keeps what was made from a track's sound |
| [reference/serato-library.md](reference/serato-library.md) | the library that Serato keeps on a drive |

## Files, tracks and lists

| Page | Is about |
|---|---|
| [files.md](spec/files.md) | a file's path, its operations and its answers |
| [listing.md](spec/listing.md), [folder-order.md](spec/folder-order.md) | a folder's names, and the order a player's folder is to have (proposed) |
| [browser.md](spec/browser.md) | a browser's page |
| [drive.md](spec/drive.md) | what is kept on a drive |
| [list.md](spec/list.md), [list-edit.md](spec/list-edit.md) | a list of tracks as a value, and a change to it |
| [list-tie.md](spec/list-tie.md), [list-file.md](spec/list-file.md), [list-place.md](spec/list-place.md) | a list that two machines change, a list as a file, and a deck's place in one |
| [prepare-playlists.md](spec/prepare-playlists.md) | the list a deck follows, and the prepare playlists (proposed) |
| [profiles.md](spec/profiles.md), [tied-profile.md](spec/tied-profile.md) | a drive, alone or tied to a desktop, and which is chosen (proposed) |
| [profile-files.md](spec/profile-files.md), [drives-served.md](spec/drives-served.md) | what a profile keeps on its drive; drives and lists on another machine (proposed) |
| [tracks.md](spec/tracks.md), [songs.md](spec/songs.md) | files and tracks, and the tracks that are one piece (proposed) |
| [lists.md](spec/lists.md), [track-list.md](spec/track-list.md) | albums and playlists, and the list of all tracks (proposed) |
| [track-reference.md](spec/track-reference.md), [track-open.md](spec/track-open.md) | what names a track to another machine; which file it opens (proposed) |
| [points.md](spec/points.md), [samplers.md](spec/samplers.md) | a track's points as the library keeps them, and samplers (proposed) |
| [plays.md](spec/plays.md) | what counts as a play, and its report |
| [library.md](spec/library.md), [scan.md](spec/scan.md) | the library, and the scan that fills it (proposed) |
| [drive-copy.md](spec/drive-copy.md), [drive-library.md](spec/drive-library.md) | files copied to a drive, and a library made on one (proposed) |
| [schema.md](spec/schema.md) | the library's database: a trial of it and the files beside it are built |
| [tables.md](spec/tables.md), [schema.sql](spec/schema.sql) | its tables (proposed) |
| [store.md](spec/store.md) | the library's tracks as one file, a column a field: its form and its first columns are built |
| [track-cache.md](spec/track-cache.md), [track-needs.md](spec/track-needs.md) | the tracks in memory; which part is read next and which let go (proposed) |
| [web-module.md](spec/web-module.md) | the library in a web page (proposed) |
| [shuttle.md](spec/shuttle.md) | one order for a link's reads and writes (proposed) |

## Between machines

| Page | Is about |
|---|---|
| [discovery.md](spec/discovery.md), [mdns.md](spec/mdns.md) | machines found on a network, and the codec for it |
| [discovery-rest.md](spec/discovery-rest.md) | what of discovery is not built (proposed) |
| [ninep.md](spec/ninep.md) | 9P's messages |
| [opening.md](spec/opening.md), [pairing.md](spec/pairing.md) | a connection's opening, and two machines paired |
| [link.md](spec/link.md) | a connection and its seal |
| [ninep-client.md](spec/ninep-client.md), [ninep-server.md](spec/ninep-server.md) | its two ends |
| [reach.md](spec/reach.md), [peer-files.md](spec/peer-files.md) | a machine reached, and its files as a volume's |
| [records.md](spec/records.md) | a value as bytes |
| [tree.md](spec/tree.md), [tree-rest.md](spec/tree-rest.md) | the files a machine serves, and those still to serve (proposed) |
| [ctl.md](spec/ctl.md) | commands sent to a machine |
| [device-state.md](spec/device-state.md) | what a machine says of itself (proposed) |
| [device-keys.md](spec/device-keys.md), [access-key-file.md](spec/access-key-file.md) | the keys on a drive, and its access key as a file (proposed) |
| [enable.md](spec/enable.md), [access-key-exchange.md](spec/access-key-exchange.md), [grant.md](spec/grant.md) | a request to enable a drive, its bytes, and what it opens (proposed) |
| [venue-key.md](spec/venue-key.md), [venue-visit.md](spec/venue-visit.md) | a venue's key, and a visit there (proposed) |
| [reference/connection-timings.md](reference/connection-timings.md) | what a connection was measured to take |

## Settings and the screen

| Page | Is about |
|---|---|
| [settings.md](spec/settings.md) | the settings' table |
| [config-file.md](spec/config-file.md) | a configuration file, read and written |
| [settings-store.md](spec/settings-store.md) | where settings are kept, and which are in force (proposed) |
| [ui.md](spec/ui.md) | the interface's state: what changes it, and what it leaves to be done |
| [selection.md](spec/selection.md) | the places a press acts on, and the one that is selected |
| [question.md](spec/question.md), [progress.md](spec/progress.md) | a question before what cannot be undone; a tool at work |
| [ui-rest.md](spec/ui-rest.md) | the interface's part that is not built (proposed) |
| [scene.md](spec/scene.md), [draw.md](spec/draw.md) | what is on a screen, and the drawing of it |
| [draw-reference.md](spec/draw-reference.md) | the painter that the others are checked against |

## Words

The application's words are the [glossary](../../docs/specs/glossary.md)'s. These are this code's:

| Word | Means |
|---|---|
| A consumer | a program that imports this library |
| A format fact | a number that is true of what is stored or sent, and the same on every machine |
| A machine fact | a number that is true of one machine: its decks, its rate, its queues |
| A hot path | code that runs once an audio block or once a frame, and everything it calls |
| A view | a value whose slices are borrowed from someone else's memory |
| Provisional | written to a decision that is open |
