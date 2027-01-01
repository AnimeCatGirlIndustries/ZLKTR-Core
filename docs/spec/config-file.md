# A configuration file

[`src/config_file.zig`](../../src/config_file.zig). Moved from the deck's
`deck/library/config_file.zig`: the form of `deck.conf`, the file on a drive that holds
the settings a DJ chose. The table of settings (each setting's name, kind, scope,
default, and how its kind is read and written) is given to `Codec` as a compile-time
parameter: for `deck.conf` it is [`Settings(decks)`](settings.md), with the count of decks the
program's. This is the file's form alone.

## The form

| Rule | |
|---|---|
| A line | `group.key = value`, spaces around either side passed over; the setting by its name in the table, the value as the table reads its kind |
| A deck's own | a setting of `.deck` scope given to one deck as `deckN.group.key` (N one digit, from 1); without the prefix it is given to every deck |
| Comments | `#` begins one, to the line's end, wherever it stands; before the `=` it leaves no setting. Blank lines, Windows' line ends and a byte-order mark before the first line are passed over |
| What is not named | keeps its value from the base, the program's defaults |
| A wrong line | sets nothing, and is named with its number (from 1) and why. Every other line stands, so one mistyped line never costs a DJ the rest |
| A setting given twice | the first line that gives it stands; the later one is wrong. A wrong line gives nothing, so a right one after it stands |
| Its size | at most `constants.drive.settings_max_bytes` (16 KiB); a longer file sets nothing (`error.TooLong`) |

| Why a line is wrong (`Why`) | When |
|---|---|
| `not_a_setting` | neither a comment nor `name = value` |
| `unknown_setting` | a name the table does not have |
| `no_such_deck` | `deckN.` before a setting there is one of, or with a number that is no deck the table has |
| `wrong_value` | the value is not one the setting's kind takes |
| `given_twice` | the setting given again, for a deck it was already given for. A second line whose value is wrong as well is `wrong_value` |

`Codec.parse` counts the lines that set a value and the wrong ones, and names as many of
the wrong as the caller has room for. `Why.words` is each as a sentence for a log or a
screen. The set is every program's, the desktop's own file included. When a configuration
is written through the 9P tree, they cross as words, a group of the shared refusal set
(`Refusal`) to be added then, with a word for the file's size that is not a track's
`too_long` ([open.md](../open.md)).

## What a save writes

`Codec.write` is given the values, the base and the file they are to take the place of, or
no bytes where there is none. It goes through that file's lines in their order, then adds
a line for every other setting whose value differs from the base, in the table's order, one
that differs between decks a line a deck.

| A line of the file before | In the file saved |
|---|---|
| A comment | its text, where it stands |
| A wrong line | its text, where it stands, with `# ` before it: a comment from then on, so what a DJ meant is still there to put right, and it is not named again |
| A right line, its value unchanged | its text, with the comment after it |
| A right line, its value changed | the setting's line or lines written anew in its place, without the comment that stood after the old value |
| A right line, its value now the base's | goes, and the comment after the value with it |
| A blank line | goes |

Spaces and tabs at a line's ends and a carriage return are no part of its text. The rows
always have their room: `Codec.rows_bytes_most` is the most they take, and a comment or a
wrong line that would leave less than all of it is left out: a file comes to that whose
lines, each wrong one two bytes longer, take all but that much of the most. With that much room a write cannot fail, and it never writes
more than `constants.drive.settings_max_bytes`. A file saved and read again gives the same
values and no wrong line, and is saved as the same bytes.

The file it takes the place of is the caller's to hold, apart from the buffer written to.
For a file that `parse` refused it gives no bytes: none of its lines set anything.

## What a table gives

`Codec(Table)` takes, at compile time: `decks` (1 to 8); `rows`, each with `name`, `scope`
(`.one` or `.deck`) and `kind`; `find(name)`;
`parseValue(kind, text) !u32` and `formatValue(kind, value, buffer)`; `max_value_bytes`, the
longest text `formatValue` writes, which is the buffer it is given; and `Values`, a
struct with `v: [rows.len][decks]u32` and `set(row, ?deck, value)`, a null deck setting
every deck's. A value is a `u32` whatever its kind.

## A program whose values are text

`Lines` is the form without a table: each line that is neither blank nor a comment, with its
number, as a key and a value or as `not_a_setting`. `nextText` gives the comments too, as
text, for a program that writes them back. A `#` at a line's start makes it a
comment. A line with no `=`, or with a `#` before its first one, is `not_a_setting`. After
the `=` a value runs to the line's end with any `#` in it, since a folder's name may hold one
(`/Music/C# sets`). `Codec` reads through it and cuts the comment from each value.
A value cannot hold a line's end, begin with a space or a tab, or end with a space, a tab or
a carriage return: a program refuses such a text before it writes it. The size check and
the keys are the program's; why a line is wrong is `Why`. It is for the desktop's own file,
`desktop.conf`.

## How it is checked

[`src/testdata/config_file.txt`](../../src/testdata/config_file.txt): twenty-seven files,
what reading each gives, and what each is saved as, some after a change, written by hand
for the small table its header names (two decks; two colours for the machine, a gain a
deck). The test checks every value and every wrong line, compares what is saved byte for
byte, and reads and saves that again.

## Gaps

| Gap |
|---|
| No file a DJ wrote is among the vectors |
| A file longer than the most sets nothing, and what a program does with it is the program's |
| `venue_locked` is not in the set: a drive's line for a setting a venue has pinned on the controller is to be wrong by it ([device-keys.md](device-keys.md#a-venues-visit)). Which settings are pinned is the venue's, given to the deck at run time, so the codec would take it beside the table |
