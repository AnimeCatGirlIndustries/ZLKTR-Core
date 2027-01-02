# Records

Status: Built.
Source: `src/record.zig`, `src/model/device.zig`.

What a value or an answer in a machine's tree holds, and what crosses between two libraries: a model's
type in a fixed layout. Built on it are a machine's own record, here, and a list's file
([list-file.md](list-file.md)).

## Implements

| Definition | Here |
|---|---|
| spec:link/machines-files#uid "who it is" | `Device`, with `kind`, `name`, `program` and `free` in the definition's order |
| spec:link/machines-files#later-fields "A record may have more at its end" | `Reader` passes over what follows the fields it knows |

## Interfaces

| Call | Does |
|---|---|
| `Writer.init(buffer)`, then `int`, `boolean`, `text`, `raw`, `enumeration`, then `finish()` | a record into the caller's buffer, field by field; `finish` gives its bytes. `NoSpace`, or `Malformed` for a value a record cannot hold |
| `Reader.init(bytes)`, then the same calls | a record's fields in their order, and the record's length. Texts are slices of `bytes` |
| `Reader.ended()` | whether the record has no more, for a field added later: its default is then taken |
| `Device.encode(buffer)`, `Device.decode(bytes)` | a machine's own record |

## Behaviour

| Of a record | Its bytes |
|---|---|
| The whole | its length as a `u32`, and then that many bytes |
| A number | little endian, at its width |
| A text | a `u16` length and UTF-8 |
| Bytes that need not be text, as a path | a `u16` length, and they as they are (`raw`) |
| A value that may be absent | a byte, 0 or 1, and then the value |
| One of a set | its stored number, at its tag's width |

- Fields are written one by one. Nothing is padded and no struct is copied.
- A field may be added at a record's end and nowhere else. Any other change is a new record.
- A number this build has no case for is given as null, and never guessed at. A machine of a kind not
  known is listed by its name. It cannot be written.
- A length that runs past the buffer is `Malformed`, and never followed.

Between two libraries records cross, and not a database's pages, which would tie the two to one file
format, one page size and one writer's state.

## Limits and budgets

One pass over the record, and no memory taken.

## How it is checked

The tests beside the code. Each record has vectors made apart from it: `src/testdata/device.txt` by
`tools/device_vectors.py`, and `src/testdata/list.txt` by `tools/list_vectors.py`.

## Open

None.
