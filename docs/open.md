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
| O43 | Can a deck hold a peer's database in memory? | Its size: 50.4 MiB for 43,669 tracks as [proposed](spec/tables.md#to-settle-with-question-9), copied whole in over 4 s at the wired port's 12.5 MB/s, worked out, and begun again at each commit. Reading a [store](spec/store.md) by ranges needs no copy |
| O47 | Track catalogue, pack placement and SQLite boundaries | [Question 9](spec/library.md#questions-for-the-owner) |
| O48 | A drive's access key: proposed in [device keys](spec/device-keys.md#a-drives-access-key) | Agreement of Desktop, the library and the deck, then pairing kinds 8 and 9 |
| O49 | Pairing keys kept across a restart: proposed in [device keys](spec/device-keys.md#pairing-keys-across-a-restart) | The owner's yes to the deck's use of its `config` volume and to what a stolen deck then opens, then the file in Core |
| Audio | Exact MP3 audio region | Stable [audio keys](spec/audio-key.md) |
| Deck | Reverse motion and loop-start handling | [Deck behavior](spec/deck.md) and physical checks |
| Interface | Where the row `pointer.speed` is kept ([the interface's plan](ui-plan.md#decisions-for-the-owner), decision 7); the cursor's hiding, a wheel's rows and the least time between two motions a caller sends for motion alone, first values | The pointer's speed as a setting; `constants.ui`'s four provisional values, settled on the unit: by the owner's hand, and for the time between motions by its counters with a pointer moving |

See [development](plan.md) for current capabilities and verification boundaries.
