# Core development

Use the [spec index](README.md) for contracts and [design](design.md) for
module boundaries. XZ and Desktop each name the commit they build
with in `build.zig.zon` and take a newer one when they need it. Try a change in
an affected consumer built with `--fork` (the umbrella's guide says how) before landing it here.

| Area | Available | Next check or dependency |
| --- | --- | --- |
| Deck and audio | [Deck](spec/deck.md) state, hot cues, loops, quantize, beat jumps and slip. MP3 decoding is a separate C-backed module. | Move the deck's turn, report, controls and master tempo here, per the [deck foundation plan](https://github.com/AnimeCatGirlIndustries/ZLKTR-XZ/blob/main/docs/components/deck/foundation-plan.md) and [Key lock](spec/deck.md#key-lock). Verify physical feel separately from deterministic model tests. |
| Real-time transfer | [Published values and rings](spec/realtime.md) with fixed capacity | Check reader preemption on one core at real-time priority. Host concurrency tests cannot establish scheduling latency. |
| Library database | Nothing. A first module that made and opened a SQLite file was removed unused; the proposal stands in [schema.md](spec/schema.md) and [tables.md](spec/tables.md) | The [questions](spec/library.md#questions-for-the-owner) for the library |
| Library track store | A [proposal](spec/store.md) only | [Question 9](spec/library.md#questions-for-the-owner) before the Arrow reader. Reject truncated footers and invalid offsets before indexing. |
| Library import | Text extraction (`tags.texts`), Serato's markers and sort keys (`sortkey`). `import.read` gives a track's facts from one open file ([import.md](spec/import.md)); Desktop's scan and list use it and the sort keys | What a store keeps of a scan waits for the library's questions |
| Library identity | Audio keys for WAV, AIFF and FLAC (`audio_key.compute`), called by no program yet: the [track cache](spec/track-cache.md) is built on them | Define the MP3 audio region before generating MP3 keys. Decoding support alone cannot identify the stable byte range. |
| 9P | [Pairing, sealed links, client and serving state machines](spec/ninep.md) | Verify cancellation, loss and reconnect across the two consumers. Check timing separately on the target. |
| Profiles and lists | A [proposal](spec/profiles.md) only, with [the tie to a desktop](spec/device-keys.md#a-drives-access-key) | A list as a value and its edits, pure, then [the steps](spec/profiles.md#in-steps) |
| Interface and settings | [The scene](spec/scene.md) and [draw list](spec/draw.md), the [settings table](spec/settings.md) and its [file](spec/config-file.md), the [interface's model](spec/ui.md) of the menu, the browser, the decks' panels, the pairing box, the selection and a keyboard's keys | The [audit](ui-audit.md) and its [order of work](ui-plan.md) are proposed: decide its questions, then one settings value in a drive's dot folder ([settings-store.md](spec/settings-store.md)) and the rest of the interface's model ([ui.md](spec/ui.md)). |
| Plays | [When a load counts, its report and the holder's answer and log](spec/plays.md). The deck meters and reports a play of a desktop's file, and Desktop keeps it in its log | A play from a drive is kept nowhere yet: [the drive's log](spec/drive.md#the-drives-log-proposed) waits for approval |

## Discovery and multicast

Use the [shared profile and acceptance checks](spec/discovery.md). Test
publication, wake-up of a waiting consumer, endpoint selection and expiry
separately. Check a late announcement while idle and a replacement peer with
a different address. A successful pairing on loopback covers only the
connection path.

## The review

Use [open issues](open.md) for unresolved format decisions and
[the model review](review.md) for failure modes. Before adopting a prototype,
compare its assumptions about ownership, queue limits and persistence with
the current contracts.
