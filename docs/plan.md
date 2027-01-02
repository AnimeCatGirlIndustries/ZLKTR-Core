# Core development

Use the [spec index](README.md) for contracts and [design](design.md) for
module boundaries. XZ and Desktop each name the commit they build
with in `build.zig.zon` and take a newer one when they need it. Try a change in
an affected consumer built with `--fork` (the umbrella's guide says how) before landing it here.

| Area | Available | Next check or dependency |
| --- | --- | --- |
| Deck and audio | [Deck](spec/deck.md) state, hot cues, loops, quantize, beat jumps and slip. MP3 decoding is a separate C-backed module. | Move the deck's turn, report, controls and master tempo here, per the [deck foundation plan](https://github.com/AnimeCatGirlIndustries/ZLKTR-XZ/blob/main/docs/components/deck/foundation-plan.md) and [Key lock](spec/deck-rest.md#key-lock). Verify physical feel separately from deterministic model tests. |
| A load's cost | The change of rate is most of it: 18 s and 32 s for four minutes at 48,000 and 96,000 Hz ([the readings](spec/shuttle.md#limits-and-budgets)). A file in the [converted form](spec/audio-form.md) has none | A converter for a fixed ratio; a path for the record's own speed on whole frames; the waveform that comes with a converted file taken, or made once from the samples in hand and kept |
| Several tracks in memory | The model has one track. The [track cache](spec/track-cache.md), the [shuttle](spec/shuttle.md) and [another track](spec/deck-rest.md#another-track) are proposed | In this order: the track's own state apart from a block's motion, with the event `switched`; the lanes as a pool and loads together, in the player's program; track search; the prepare playlists |
| Real-time transfer | [Published values and rings](spec/realtime.md) with fixed capacity | Check reader preemption on one core at real-time priority. Host concurrency tests cannot establish scheduling latency. |
| Library database | Nothing. A first module that made and opened a SQLite file was removed unused; the proposal stands in [schema.md](spec/schema.md) and [tables.md](spec/tables.md) | What [tracks](spec/tracks.md) and [the scan](spec/scan.md) ask of the tables, agreed, and the schema written again |
| Library track store | [Its form, its first columns](spec/store.md), its writer and its reader, used by no program | The database that names it. Its other columns, with the tables. What opening it and reading a page cost on the unit |
| Library import | Text extraction (`tags.texts`), Serato's markers and sort keys (`sortkey`). `import.read` gives a track's facts from one open file ([import.md](spec/import.md)); Desktop's scan and list use it and the sort keys | [The scan](spec/scan.md)'s rule, pure: what is unchanged, what moved, what is let go |
| Library identity | Audio keys (`audio_key.compute`) over each container's audio, an [MP3's](spec/library.md#1-when-two-files-hold-the-same-audio) too, called by no program yet: the [track cache](spec/track-cache.md) is built on them | The rule's number, stored with the first key |
| 9P | [Pairing, sealed links, client and serving state machines](spec/ninep.md) | The keys handed out with a session are wiped by neither program yet ([opening.md](spec/opening.md)). Verify cancellation, loss and reconnect across the two consumers. Check timing separately on the target. |
| Files, tracks, songs and lists | [A reference to a track](spec/tracks.md#a-reference-to-a-track) as a value; the rest is a [proposal](spec/tracks.md) | The tables, with the library database |
| Profiles and lists | A list as a value, its edits and two machines' changes put together (`list`), used by no program yet; the rest is a [proposal](spec/profiles.md), with [the tie to a desktop](spec/device-keys.md#a-drives-access-key) | [Step 2](spec/profiles.md#in-steps): a drive's prepare playlist and its place, on the player |
| Interface and settings | [The scene](spec/scene.md) and [draw list](spec/draw.md), the [settings table](spec/settings.md) and its [file](spec/config-file.md), the [interface's model](spec/ui.md) of the menu, the browser, the decks' panels, the pairing box, a question's, a tool's progress, the selection and a keyboard's keys | The [audit](ui-audit.md) and its [order of work](ui-plan.md) are proposed: decide its questions, then one settings value in a drive's dot folder ([settings-store.md](spec/settings-store.md)) and the rest of the interface's model ([ui.md](spec/ui.md)). |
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
