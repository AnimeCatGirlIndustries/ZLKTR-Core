# The settings table

[`src/settings.zig`](../../src/settings.zig). The rows of a drive's `deck.conf`, defined once
so the deck and the desktop read and write one file the same way. The file's form is
[config-file.md](config-file.md); `Settings(decks)` is the table its `Codec` takes.

| Part | Is |
|---|---|
| A row | name (`group.key`), kind, default, scope (one, or one a deck), label and unit. A new setting is a line |
| A value | 32 bits: an integer as itself, a boolean as 0 or 1, a choice as its option's place in the row's list |
| Kinds | those a row uses: `integer` (min, max, step), `boolean` (`on`, `off`), `choice` (options as data, each a name and an optional integer; a file holds the name, a program the place. A list may change from one build to the next, and nothing is kept for an earlier one: a place means something only inside one build. A program that matches a list of its own to a row's by place checks it at compile time). A kind comes with its first row: `set`, `colour` |
| Decks | how many values a setting of a deck's scope has is the program's (a machine fact), the table's parameter |
| Checked at compile time | names unique; every default a value its kind takes |
| A board's own options | where a choice's options are the hardware's (a mixer's curves), they travel as data in its row, never as cases here |

## The rows

| Name | Kind | Default | Scope | Label | From |
|---|---|---|---|---|---|
| `vinyl.brake_ms` | integer, 0 to 5000 | 0 | deck | Brake (ms) | `zlktr-xz`'s controller; 0 to 5 s, 0 an exact cut |
| `vinyl.start_ms` | integer, 0 to 5000 | 0 | deck | Start (ms) | the same |
| `vinyl.lift_ms` | integer, 0 to 5000 | 100 | deck | Lift (ms) | `zlktr-xz`'s controls: a speed of one regained in this many ms when a hand lifts off the jog (D117, D118); set by ear |
| `vinyl.locked` | boolean | off | deck | Lock | the same |
| `jog.display` | choice: `info`, `simple`, `artwork` | simple | one | Jog display | `zlktr-xz`'s jog display; the menu's, default simple as the stock start sends it |
| `mixer.channel_fader_curve` | choice: `curve1`, `curve2`, `curve3` | curve2 | one | Channel fader curve | `zlktr-xz`'s links line: each mixer row moved alone in the mixer's frame on the unit within 2 ms under the stock utility menu (its links.md, "The mixer's settings"); the defaults are the unit's |
| `mixer.crossfader_curve` | choice: `curve1`, `curve2`, `curve3` | curve2 | one | Crossfader curve | the same |
| `mixer.master_attenuator` | choice: `0db`, `-6db`, `-12db`, standing for 0, -6 and -12 dB | 0db | one | Master attenuator (dB) | the same |
| `mixer.booth_attenuator` | choice: `0db`, `-6db`, `-12db` | 0db | one | Booth attenuator (dB) | the same |
| `mixer.eq_curve` | choice: `equalizer`, `isolator` | equalizer | one | EQ curve | the same |
| `mixer.master_eq` | choice: `master_out`, `master_out_and_booth`: which outputs the master equalizer acts on | master_out | one | Master EQ | the same |
| `mixer.peak_limiter` | boolean | on | one | Peak limiter | the same |
| `tempo.range` | choice: `6`, `10`, `16`, `50`, standing for the parts a hundred of the track's own speed the TEMPO slider asks at a stop | 10 | deck | Tempo range (%) | the TEMPO RANGE key, each deck's own ([deck.md](deck.md), "The tempo's range"); the owner's choice of ranges and of 10 |
| `quantize` | boolean | on | one | Quantize | the QUANTIZE key, one for every deck ([deck.md](deck.md), "Quantize"); on is a first value, nobody's reading |

A deck writes `deck.conf` a few seconds after a change, whole, by
[drive.md](drive.md)'s sequence, and only under its write rule. What a person wrote in the
file is kept by the rule of [config-file.md](config-file.md).

## Gaps

| Gap |
|---|
| The three defaults were proposed by the files session and confirmed by the controller's session |
| BEAT, its fraction and the time held come with the beat grid on the deck and are not rows until something holds and reads them |
| The view and palette rows come as their owners send them |
| An option has no unit of its own: the row's unit stands for each of its options. The mixer's requirement lets an option carry a unit beside its integer ([requirements.md](../requirements.md)) |
