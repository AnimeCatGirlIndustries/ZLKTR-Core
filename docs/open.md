# Open decisions

The numbered questions in the specs identify related constraints. The active
decisions below determine what can be built next.

| Area | Decision | What waits |
|---|---|---|
| O3 and O3b | Which deck kinds are portable, and is the stem count a format limit? | Freezing stored kinds and the device-state union |
| O7 | Musical key values and ordering | Persisting interoperable key numbers |
| O8 | Tags, merge precedence, conflict handling and undated sessions | Final schema and sync behavior |
| O10 | The form of the container for what can be made again from the audio | [What is kept beside the database](spec/library.md#6-what-is-kept-beside-the-database) and the `asset` table |
| O26 | NFC paths versus bytes returned by exFAT | A round trip through the target filesystem |
| O28 | Preemption during publication | ARM scheduling checks under load |
| O35 | [Discovery](spec/discovery.md) on both consumers | Late peers, replacement and expiry tests |
| O43 | Can a deck hold a peer's database in memory? | Its size: 50.4 MiB for 43,669 tracks as [proposed](spec/tables.md#to-settle-before-the-tables-are-fixed), copied whole in over 4 s at the wired port's 12.5 MB/s, worked out, and begun again at each commit. Reading a [store](spec/store.md) by ranges needs no copy |
| O47 | Track catalogue, pack placement and SQLite boundaries | [The tables](spec/tables.md#to-settle-before-the-tables-are-fixed), agreed after [tracks](spec/tracks.md) and [the scan](spec/scan.md) |
| O48 | [Profiles](spec/profiles.md) and [a drive's access key](spec/device-keys.md#a-drives-access-key), agreed by Desktop, the deck and the interface; how long an Enable lasts, and the typed code's removal, are working choices | The review of the handshake by itself, then [the steps](spec/profiles.md#in-steps) |
| Audio | The bytes an MP3's [audio key](spec/audio-key.md) is made of, built with vectors. And whether the same three tags are left off a FLAC's end: today one put there makes another key and a longer file, so its track is parted from its cues, though only a tag changed. Leaving them off costs nothing until a key is stored. An MP3's Lyrics3 tag is the same question | They are fixed when the first library stores a key, with [the tables' stored numbers](spec/tables.md#to-settle-before-the-tables-are-fixed) |
| Deck | Reverse motion and loop-start handling | [Deck behavior](spec/deck.md) and physical checks |
| Interface | Where the row `pointer.speed` is kept ([the interface's plan](ui-plan.md#decisions-for-the-owner), decision 7); the counts of a pointing device's motion that move the selection a place and the least time between two motions a caller sends for motion alone, first values | The pointer's speed as a setting; `constants.ui`'s two provisional values, settled on the unit: by the owner's hand, and for the time between motions by its counters with the ball rolling |

See [development](plan.md) for current capabilities and verification boundaries.
