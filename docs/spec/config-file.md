# A configuration file, read and written

Status: Built.
Source: `src/config_file.zig`.

The codec of the [configuration file](../../../docs/specs/drive/config-file.md), whose form, reading
and saving are defined there. Of a table's file, as a drive's `deck.conf`, the table is given at
compile time: [`Settings(decks)`](settings.md) for a player's. Of a file of text, as a desktop's
`desktop.conf`, it reads the lines and no more.

## Implements

| Definition | Here |
|---|---|
| spec:drive/config-file#costs-itself "A wrong line sets nothing, and every other line stands" | `Codec.parse` counts both, and names as many of the wrong as its caller has room for |
| spec:drive/config-file#first-stands "Of two right lines that give one setting, the first stands and the later is wrong" | the same |
| spec:drive/config-file#too-long "A file over 16 KiB sets nothing" | `error.TooLong`. What a program does with such a file is its own |
| spec:drive/config-file#always-fits "A table's settings always have their room in the 16 KiB" | `Codec.rows_bytes_most` is the most they take, known at compile time, so a save cannot fail |
| spec:drive/config-file#comment-after "In a table's file no value holds a `#`" | `Lines.uncommented`, which a file of text does not call |

## Interfaces

| Call | |
|---|---|
| `Codec(Table).parse` | a file's bytes over a base, the program's defaults: the values, how many lines set one and how many are wrong |
| `Codec(Table).write` | the values, the base, and the file they are to take the place of, or no bytes where there is none. That file is the caller's to hold, apart from the buffer written to |
| `Lines.next` | each line that is neither blank nor a comment, with its number: a key and a value, or `not_a_setting` |
| `Lines.nextText` | the comments too, for a program that writes them back |
| `Why` | why a line is wrong, and `words` for it, as a sentence for a log or a screen. Every program's, the desktop's among them |

`Table` gives: `decks`, 1 to 8; `rows`, each with `name`, `scope` (`.one` or `.deck`) and `kind`;
`find(name)`; `parseValue(kind, text) !u32` and `formatValue(kind, value, buffer)`;
`max_value_bytes`, the longest text `formatValue` writes; and `Values`, with `v:
[rows.len][decks]u32` and `set(row, ?deck, value)`, a null deck for every deck's. A value is a `u32`
whatever its kind.

## Behaviour

- A save goes through the old file's lines in their order, and then adds a line for each setting that
  differs from the base and has none, in the table's order.
- For a file that `parse` refused, `write` is given no bytes: none of its lines set anything.
- Spaces and tabs at a line's ends and a carriage return are no part of its text.

## Limits and budgets

`constants.drive.settings_max_bytes`, 16 KiB, read and written. One pass over the bytes to read.
Nothing allocates.

## How it is checked

[`src/testdata/config_file.txt`](../../src/testdata/config_file.txt): 27 files, what reading each
gives, and what each is saved as, some after a change, written by hand for the small table its header
names. The test checks every value and every wrong line, compares what is saved byte for byte, and
reads and saves that again. No file a DJ wrote is among them.

## Open

| Open | Settled by |
|---|---|
| A whole number is read more widely than its definition says: `+700`, `1_500` and `-0` are taken | `settings.zig`, which takes digits alone |
| A configuration written through another machine's tree: its words cross as refusals, a group of `Refusal` to be added, with a word for the file's size that is not a track's `too_long` | the [tree's](tree-rest.md) settings, [open.md](../open.md) |
| A line for a setting that a venue has fixed is to be wrong by a reason of its own, and the codec would take the fixed ones beside the table | [device-keys.md](device-keys.md#a-venues-visit) |
