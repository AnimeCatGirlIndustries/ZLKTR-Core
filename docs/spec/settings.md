# The settings' table

Status: Built.
Source: `src/settings.zig`.

A player's settings as one table, for every program that reads, writes or shows them. Each is a row of data:
a new setting is a line. What each setting means, and when it is kept, is
[its definition](../../../docs/specs/drive/settings.md). The file they are kept in is read and written by
[config-file.md](config-file.md).

## Implements

| Definition | Here |
|---|---|
| spec:drive/settings#brake to spec:drive/settings#peak-limiter, each of a player's settings | `rows`: each name, kind, span, default and scope of that table |

## Interfaces

| Part | Is |
|---|---|
| `Row` | `name`, as the file spells it; `kind`; `default`; `scope`, `.one` for the machine or `.deck` for each deck; `label` and `unit`, for a screen |
| `Kind` | `.integer`, from `min` to `max`; `.boolean`, written `on` or `off`; `.choice`, one of a list |
| `Option` | of a choice: its name in the file, and the number that it stands for where it stands for one, such as its decibels |
| `rows` | every setting |
| `valid(kind, value)` | whether a value is one that the kind takes |
| `Settings(decks)` | the table for a program with that many decks, 1 to 8, in the form that `config_file.Codec` takes: `find`, `parseValue`, `formatValue`, `max_value_bytes` and `Values` |
| `Values` | each row's value, for each deck. One for the machine uses the first. `defaults()`; `set(row, deck, value)`, no deck being all of them |

## Behaviour

- A value is 32 bits: a whole number as itself, `on` and `off` as 1 and 0, a choice as its option's place.
- A place means something within one build alone. A file has the option's name. So a list may change from one
  build to the next. A program that matches a list of its own to a row's by place checks it at compile time.
- Two rows with one name, and a default that its kind does not take, do not compile.
- An option whose meaning is a machine's, as a mixer's curves are, is data in its row, and never a case in
  this code.

## Limits and budgets

Finding a row walks the table once. Nothing allocates.

## How it is checked

The tests beside the code: values read from a file and written back as they were; one deck's and every
deck's; a value out of its span, and a word that is no option, refused.

## Open

| Open | Settled by |
|---|---|
| A whole number is read more widely than [the file's form](../../../docs/specs/drive/config-file.md) says: `+700`, `1_500` and `-0` are taken | `parseValue`, which is to take digits alone |
| An option has no unit of its own: its row's stands for all of them | the first row whose options need it |
| The mixer's own values when it starts are not measured. The defaults are what was recorded of its settings on the unit | a measure on the unit |
