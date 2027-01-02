# Constants

Every number and name the library fixes is declared once, in
[`src/constants.zig`](../../src/constants.zig), with what it bounds and where it comes
from. No other file in `src/` holds a literal for a size, a count, a limit, a rate or a
name on a drive. The values are not repeated here: the file is the one place.

## What may be declared there

| Kind | Is | Declared |
|---|---|---|
| Format fact | true of what is stored or sent: every device must agree or a drive means something else | in `constants.zig` |
| System fact | true of every device that takes part: the tempo range a Link session allows | in `constants.zig` |
| Machine fact | one program's choice: decks, lanes, the audio rate, a page, a queue's length, a stack | in that program; a generic type here takes it as a compile-time parameter. One that a second program must agree with is here, said to be whose: the rates of the files a deck takes (`audio.file_rates_hz`), which a desktop converts by |
| A user's choice | a default, a threshold, a palette role, a setting's options | a row of the settings table: data, not a constant |
| A number of an outside format | a container's magic, a 9P message's type | in the file for that format, once |

## Groups

| Group | Holds | Source |
|---|---|---|
| `audio` | how far the audio readers look, what a file must be for a deck to play it (a FLAC's largest block, the rates taken), and the bits of a sample as a word | [audio.md](audio.md); [convert.md](convert.md#a-sample-as-a-word) |
| `tags` | how far the tag readers look: chunks, frames, blocks, comments, a comment's longest value | [tags.md](tags.md) |
| `points` | hot cues, loops | Serato's format; the deck `deck/model/points.zig` |
| `grid` | the most anchors, and the most sections | the deck `config.stream.grid_anchors`; Timing; [timing.md](timing.md#a-tracks-bars) |
| `signature` | the most units in a bar, the shortest note, the most groups | [timing.md](timing.md#a-signature) |
| `tempo` | micro-beats a beat, the fraction of frames a beat, the tempo range | the Link SDK; the deck `deck/timing/units.zig` |
| `waveform` | a column's bytes, the overview's columns | the deck's library plan; Display/GPU |
| `audio_form` | a file in a deck's page form: its rate, the two chunks' names, layouts and fixed sizes, the most bytes of tags before the audio, the converter's version | [audio-form.md](audio-form.md) |
| `audio_key` | the window, the windows, the seed | [audio-key.md](audio-key.md) |
| `device` | a controller's uid: its context string, an Ethernet address's length | [units.md](units.md#a-players-uid) |
| `browser` | the bytes kept of a row's name, a page's most rows | [browser.md](browser.md) |
| `sort_key` | a key's length, the tables' bound | [sort-key.md](sort-key.md) |
| `drive` | the names of what a drive holds. Provisional | [drive.md](drive.md) |
| `arrow` | the room for an Arrow file's footer or its batch's head, the most columns, the most rows | [store.md](store.md#the-profile) |
| `store` | the form of a library's tracks, how many keys are read as one is looked for, the most rows gone through for one key, the greatest number of a pack | [store.md](store.md#the-columns-built) |
| `pack` | an entry's mark and layout, its hashes' seed, a block, the longest body, a pack's length and the step it grows by | [pack.md](pack.md) |
| `files` | the longest name and the longest path a device asks for, sends or holds | [files.md](files.md) |
| `ninep` | the dialect, the message sizes, the service name, the default port | [tree.md](tree.md); the deck's streaming plan |
| `mdns` | DNS wire limits and bits, multicast endpoint, copied TXT and receive bounds | [mdns.md](mdns.md); [discovery.md](discovery.md) |
| `time` | conversions between units of time | |
| `ui` | an input's size, a model's most, the most tabs a menu has, the room for one input's effects, the most places one motion moves the selection. Provisional: the counts of a pointing device's motion that move it one place, the least time between two motions a caller sends for motion alone, how long a question is in sight before its act takes a press and how long it says why it ended, and how long `back` is kept up for the browser's first page | [ui.md](ui.md), [selection.md](selection.md), [question.md](question.md) |
| `rt` | the "never published" generation, the widest atomic | Runtime/Supervisor |

## A provisional constant

One marked `PROVISIONAL` waits on a decision in [the plan](../plan.md#not-decided). It is declared anyway,
in the one place, so that the decision changes one line.
