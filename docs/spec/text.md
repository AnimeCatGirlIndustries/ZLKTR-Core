# Text held in a value

Status: Built.
Source: `src/text.zig`.

`Text(most)` keeps a text past what it was read from. It is copied whole and points nowhere. A browser's
row, a device's name and a track's details are held so.

## Implements

None.

## Interfaces

| Part | Is |
|---|---|
| `bytes`, `len` | `most` bytes, and how many of them are the text. `most` is at most 65,535, held at compile time |
| `max` | `most` |
| `of(text)` | the text, or null when it is longer than `most`: for a name that is used as a name |
| `cut(text)` | as much as fits, cut at a character's end: for text that is only shown |
| `slice()` | the text |

## Behaviour

- The bytes past `len` are zero. So two of one text are equal field by field, whatever either held before.
- They are not equal as raw memory. With an odd `most` the value ends in a byte that nothing sets.
- Bytes that are no text are cut to nothing at the worst.

## Limits and budgets

The value is `most` bytes and a length of two. A copy is the whole of it.

## How it is checked

The tests beside the code: a text at the limit and one past it, by `of` and by `cut`; a cut within a
character of two, three and four bytes; two of one text equal, one of them made over a longer one.

## Open

None.
