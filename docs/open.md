# Open decisions

The numbered questions in the specs identify related constraints. The active
decisions below determine what can be built next.

| Area | Decision | What waits |
|---|---|---|
| O3 and O3b | Which deck kinds are portable, and is the stem count a format limit? | Freezing stored kinds and the device-state union |
| O7 | Musical key values and ordering | Persisting interoperable key numbers |
| O8 | Tags, merge precedence, conflict handling and undated sessions | Final schema and sync behavior |
| O10 | The form of the container for what can be made again from the audio | [Container](spec/container.md), the `asset` table and the tree's analysis paths |
| O26 | NFC paths versus bytes returned by exFAT | A round trip through the target filesystem |
| O28 | Preemption during publication | ARM scheduling checks under load |
| O35 | [Discovery](spec/discovery.md) on both consumers | Late peers, replacement and expiry tests |
| O43 | Can a deck hold a peer's database in memory? | Bounded reads and fallback when it cannot fit |
| O47 | Track catalogue, pack placement and SQLite boundaries | [Library decisions](library-plan.md) C9, C1 and C6 |
| O48 | A drive's access key: proposed in [device keys](spec/device-keys.md#a-drives-access-key) | Agreement of Desktop, the library and the deck, then pairing kinds 8 and 9 |
| O49 | Pairing keys kept across a restart: proposed in [device keys](spec/device-keys.md#pairing-keys-across-a-restart) | The owner's yes to the deck's use of its `config` volume and to what a stolen deck then opens, then the file in Core |
| Audio | Exact MP3 audio region | Stable [audio keys](spec/audio-key.md) |
| Deck | Reverse motion and loop-start handling | [Deck behavior](spec/deck.md) and physical checks |

See [development](plan.md) for current capabilities and verification boundaries.
