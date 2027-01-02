# A folder's names

Status: Built.
Source: `src/listing.zig`.

A folder's entries as values, whatever holds the folder, and a window of its names in order, kept
while it is shown. The bytes of a listing are 9P's own
([ninep.md](ninep.md#a-directorys-read)): what another machine sends is a listing as it stands,
and a drive's entries are written into the same form.

## Implements

| Definition | Here |
|---|---|
| spec:library/finding-a-track#hidden "A name that begins with a dot is never shown and never counted" | `hidden` says which. The caller leaves them out before `add` |
| spec:library/finding-a-track#by-the-bytes "A player puts names in the order of their bytes" | `Window`'s order, the only one it has |
| spec:library/finding-a-track#not-a-name "A name that cannot be shown is passed over and counted" | [`isName`](files.md#interfaces) says which, and the caller asks it of each entry and counts: an empty name, `.`, `..`, one with a `/` or too long. A drive's listing gives a name that it cannot carry as an empty one |

## Interfaces

| Call | Does |
|---|---|
| `next(listing, at)` | the entry at a place of a listing's bytes, and the place moved past it. `Malformed` for bytes that are no entry, or a name that is no text of 9P's: the place stays, and the folder cannot be read |
| `entryBytes(name_bytes)` | the room that an entry with a name that long takes |
| `put(into, entry)` | an entry written; null when it does not fit, `Malformed` for a name that is no text of 9P's |
| `stat(entry, path)` | an entry as 9P sends it |
| `hidden(name)` | whether it begins with a dot |
| `Window(shape)` | the names nearest a boundary, as many as its memory holds. Its shape is the program's: names, their text, and the most of both that one listing buffer adds. The text that a buffer adds holds at least one name, and the whole text that and one name more: it does not compile otherwise |

| `Window`'s | |
|---|---|
| `begin(boundary, backwards)` | begun again, for the names after the boundary, before it, or from the start. False, and nothing changed, for a boundary longer than a name holds |
| `add(entry)` | one entry of a listing, its name copied. False for a name too long |
| `merge()` | at each buffer's end: what was added becomes rows |
| `row(i)`, `count` | the names in order, each a view until the next `add`, and whether it is a folder |
| `before(i)`, `after(i)` | whether names lie that way, in the window or left out of it |
| `whole()` | whether the window is all of the folder |

## Behaviour

- Entries come in any order. A name come twice is kept once.
- Past its most names, or with its text full, the names farthest from the boundary are let go, and
  `overflow` says that some were. From then on a name farther than the farthest held is passed over.
- So a folder that fits costs one listing however it is paged, and a larger one a listing for each
  window. At the window's edge the caller lists again, from the edge's name.
- A window holds no length and no stamp: nothing that shows a folder reads them, and a load opens the
  file by its path.

## Limits and budgets

A window is placed once and allocates nothing. For one listing buffer its work is: the names added
sorted among themselves, each found its place by halving, and the rows moved once, or twice when some
are let go at the front. At most once in a buffer the text is full, and then the rows' places are
sorted and the text is moved together. On an Apple M1, with a window of 4,096 names and 256 KiB of
text, the longest buffer with its text closed up took 0.4 ms (names of 60 bytes, 2026-12-27).

## How it is checked

The tests beside the code: every page of a folder read from a window is the same page of its names
sorted, forwards and back, in any order of the listing, for folders under, at and over both limits;
names come twice; names and boundaries too long.

## Open

| Open | Settled by |
|---|---|
| How long a buffer takes on the unit, where it runs beside the loader's pages | a reading there with a full window. Too long is answered by a smaller window, or by the text closed up over several turns |
| How much of a listing is the look at each entry's length and time, which no list shown needs | the same reading, with a folder of 4,000 files |
| The order of a folder's rows | the owner: [proposed](folder-order.md) |
| A start from a folder's end, for its last names in a folder larger than the window | the key that asks for it |
