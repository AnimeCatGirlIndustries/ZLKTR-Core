# A configuration file

[`src/config_file.zig`](../../src/config_file.zig). Moved from the deck's
`deck/library/config_file.zig`: the form of `deck.conf`, the file on a drive that holds
the settings a DJ chose. The table of settings (each setting's name, kind, scope, class,
default, and how its kind is read and written) is the program's, given to `Codec` as a
compile-time parameter; this is the file's form alone.

## The form

| Rule | |
|---|---|
| A line | `group.key = value`, spaces around either side passed over; the setting by its name in the table, the value as the table reads its kind |
| A deck's own | a setting of `.deck` scope given to one deck as `deckN.group.key` (N from 1); without the prefix it is given to every deck |
| Comments | `#` begins one, to the line's end, wherever it stands; before the `=` it leaves no setting. Blank lines and Windows' line ends are passed over |
| What is not named | keeps its value from the base: the program's defaults, or the system's configuration under a drive's |
| A wrong line | refuses the whole file, naming its line (from 1) and why; the values are then the base's: half a configuration is nobody's choice |
| Who may set what | the system's own file (`Source.system`) may set any setting; a drive's (`Source.drive`) a user's only |
| Its size | at most `constants.drive.settings_max_bytes` (16 KiB); longer is refused whole |
| Written | every user's setting whose value differs from the base, a line each in the table's order; one that differs between decks a line a deck |

| Refusal (`Why`) | When |
|---|---|
| `too_long` | the file is over the size |
| `not_a_setting` | a line that is neither a comment nor `name = value` |
| `unknown_setting` | a name the table does not have |
| `no_such_deck` | `deckN.` before a setting there is one of, or a deck the table does not have |
| `wrong_value` | the value is not one the setting's kind takes |
| `given_twice` | the setting given again, for a deck it was already given for |
| `system_setting` | a system setting in a drive's file |

These are the file's own closed set. When a configuration is written through the 9P tree,
they cross as words, a group of the shared refusal set (`Refusal`) to be added then, with
a word for the file's size that is not a track's `too_long` ([open.md](../open.md)).

## What a table gives

`Codec(Table)` takes, at compile time: `decks` (1 to 8); `rows`, each with `name`, `scope`
(`.one` or `.deck`), `class` (`.user` or `.system`) and `kind`; `find(name)`;
`parseValue(kind, text) !u32` and `formatValue(kind, value, buffer)`; `max_value_bytes`, the
longest text `formatValue` writes, which is the buffer it is given; and `Values`, a
struct with `v: [rows.len][decks]u32` and `set(row, ?deck, value)`, a null deck setting
every deck's. A value is a `u32` whatever its kind.

## A program whose values are text

`Lines` is the form without a table: each line that is neither blank nor a comment, with its
number, as a key and a value or as `not_a_setting`. A `#` at a line's start makes it a
comment. A line with no `=`, or with a `#` before its first one, is `not_a_setting`. After
the `=` a value runs to the line's end with any `#` in it, since a folder's name may hold one
(`/Music/C# sets`). `Codec` reads through it and cuts the comment from each value.
A value cannot hold a line's end, begin with a space or a tab, or end with a space, a tab or
a carriage return: a program refuses such a text before it writes it. The size check, the
keys and what a wrong line does are the program's. It is for the desktop's own file, which
the desktop still reads with its own parser.

## How it is checked

[`src/testdata/config_file.txt`](../../src/testdata/config_file.txt): seventeen files and
what reading each gives, written by hand for the small table its header names (two decks;
two colours for the machine, a gain a deck, a system setting). The test reads every case,
checks the result and every value, and writes each drive's back to a file that reads the
same.

## Gaps

| Gap |
|---|
| No file a DJ wrote is among the vectors |
| Comments a DJ wrote are not kept when a program writes the file back: whether they should be is open with the owner |
| `venue_locked` is not in the set: a drive's file naming a setting a venue has pinned on the controller is to be refused as `system_setting` refuses a system row ([device-keys.md](device-keys.md#a-venues-visit)). Which settings are pinned is the venue's, given to the deck at run time, so the codec would take it beside the table |
