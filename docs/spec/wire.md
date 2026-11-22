# Records, 9P and the device tree

**Outline; nothing here is in code.** What is decided is the desktop's `api.md` and
`sync.md` and xzii's remote plan; this says what the library will hold of it and the rules
its code will keep. Steps 5, 6 and 11 of [plan.md](../plan.md).

## Records

What a value or an answer in the tree holds: the model's types in a fixed layout.

| Rule | |
|---|---|
| Layout | little endian, fields in a stated order, no implied padding: a record's bytes are written field by field, never by copying a struct |
| Text | a `u16` length and UTF-8 bytes, as 9P's own strings |
| Optional | a presence byte, then the value |
| Enum | its stored number, in its tag's width |
| Growth | a record begins with its length, so a reader skips what it does not know; new fields go at the end |
| Version | a type's layout is fixed by its test vectors; a change is a new record kind, not an edit |

| The code | |
|---|---|
| Encode | into a caller's buffer: the bytes written, or `NoSpace`. No allocation |
| Decode | from a caller's buffer into a **view**: text fields are slices of that buffer, valid while it is. No allocation, no copy |
| Bound | one pass over the record; a length that runs past the buffer is `Malformed`, never followed |
| Unknown | an enum number this build does not know is reported, not guessed at |

## 9P2000

All thirteen requests of the original dialect and nothing added.

| Rule | |
|---|---|
| Shape | functions over whole messages: bytes in, a message out; a message in, bytes out |
| State | none between calls. Fids and tags are tables the caller owns, of a capacity it fixes |
| I/O | none: the deck drives it from its ring, the desktop from `std.Io` |
| A reply's payload | a view into the caller's buffer; a `read`'s data is never copied, so a page can be read straight into its place |
| Sizes | `msize` asked at 1 MiB and never accepted below 32 KiB |
| Errors | the reply's string is a `Refusal`'s word |
| Tested against | messages a reference client and server exchange |

## The tree

One tree a device serves; three kinds of file (a value, a request, bytes), with `ctl` and
`events` beside them. The library holds the names, the records each file carries, the
requests' grammar and `ctl`'s commands, as data: a file is a row of a table, not a branch
in a server.

## Gaps

| Gap |
|---|
| No record's layout is defined; each comes with its vectors |
| Pairing and `auth`, the port, and discovery are undecided ([open.md](../open.md), O11) |
| Whether rows cross as records or as the database's own pages is open with the container plan (O10) |
