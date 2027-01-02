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
| Files, tracks, songs and lists | [A reference to a track](spec/track-reference.md) as a value; the rest is a [proposal](spec/tracks.md) | The tables, with the library database |
| Profiles and lists | A list as a value, its edits and two machines' changes put together (`list`), used by no program yet; the rest is a [proposal](spec/profiles.md), with [the tie to a desktop](spec/device-keys.md#a-drives-access-key) | [The first step](#profiles): a drive's prepare playlist and its place, on the player |
| Interface and settings | [The scene](spec/scene.md) and [draw list](spec/draw.md), the [settings table](spec/settings.md) and its [file](spec/config-file.md), the [interface's model](spec/ui.md) of the menu, the browser, the decks' panels, the pairing box, a question's, a tool's progress, the selection and a keyboard's keys | The [audit](ui-audit.md) and its [order of work](ui-plan.md) are proposed: decide its questions, then one settings value in a drive's dot folder ([settings-store.md](spec/settings-store.md)) and the rest of the interface's model ([ui.md](spec/ui.md)). |
| Plays | [When a load counts, its report and the holder's answer and log](spec/plays.md). The deck meters and reports a play of a desktop's file, and Desktop keeps it in its log | A play from a drive is kept nowhere yet: [the drive's log](spec/drive.md#the-drives-log-proposed) waits for approval |

## Profiles

What is built is [a list as a value](spec/list.md), [its edits](spec/list-edit.md), [two machines' changes put together](spec/list-tie.md), [its file](spec/list-file.md) and [a deck's place in it](spec/list-place.md). [Profiles](spec/profiles.md) come in this order:

| | | Needs |
|---|---|---|
| 1 | A drive alone: its prepare playlist and its place, on the player | |
| 2 | The tie: the key, Enable, the desktop's profiles, the synchronising. With it, what a list's holder changes in an entry by itself: its source, its track's uid, its copy | 1, and the drive's page on the player |
| 3 | The player serving its drives, and edits asked of it | 1, 2, and several libraries under `lib/` |
| 4 | The other playlists, a drive's database by `query`, and a load by the same audio. A playlist's name, making and deleting one, and the selected one come with it | the library's tables, and an audio key on both sides |
| 5 | A drive in a Mac, opened by a player | 3's `lib/` |

## A drive's access key

Who changes what for [it](spec/device-keys.md):

| Where | What |
|---|---|
| Core | the file's name and size in `constants.drive`, its reader and writer; `files.whole` in a directory; C in the challenge; kinds 8 to 11 and the resume's name, with a response's length known by its kind; the digits; an opening that waits for a person; the refusal `not_enabled`, which is no word of [refusal.md](spec/refusal.md) yet; grants in place of `Pairs`, and the resume that names one; `end` in `ctl`; when each side seals; `Peer.proved` with the public key, library, profile and grant; `tie` and the tree as such a session sees it. Then the code's removal |
| Desktop | the requests, Enable, Not now, Block and the limits; the stored list; invalidating; ending a grant; the connection to a player by a grant |
| The player | making a key and writing the file; picking a desktop; the digits and the wait on its screen; a grant's end with the drive; a person's untying |

## The tracks in memory

What changes for [the track cache](spec/track-cache.md):

| Where | What |
|---|---|
| Core, new, no I/O | `Media`, the drive's identity and `Coverage` ([library.md](spec/library.md)). `src/residents.zig`: who holds what, the needs, the release rules, and the two answers: which page next, and which to give up. Desktop's player will use the same, with its own memory size |
| Core | the `stat` operation's type; the converted file's mark with its source's audio key |
| The player, disk thread | files, decoding, the pages' memory, publishing. `Loader.zig` loses its lanes, shares and the separate way for long tracks |
| The player, arena | pages by entry, not by lane. The reader's check is unchanged |
| The player, deck, draw and controls threads | match by the deck's load number; the screen shows what is missing |
| Desktop | writes the new mark when it converts. The tracks it converts for a deck are held by a cache of its own, which stays |

In this order:

1. Core: `Media` with an MP3's audio, the drive's identity, `Coverage`.
2. Core: the cache's rule and its tests.
3. The player's arena, loader and load number together, and the old way removed in the same change.
   Desktop's new mark with it.
4. [R1 to R4](spec/track-needs.md#when-a-track-is-released) are in the rule and its tests from step 2. Until TRACK SEARCH walks a list ([library.md](spec/library.md#4-the-list-a-track-came-from-outline)) the only list is the folder a track was loaded from: R2 to R4 work by it, and there
   are no neighbours.
5. A deck's changes kept with its track: the event `switched` of [deck-rest.md](spec/deck-rest.md#interfaces), in the deck's model.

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
