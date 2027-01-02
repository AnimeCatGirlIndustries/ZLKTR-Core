# A list of tracks

Status: Built.
Source: `src/list/value.zig`.

A list as a value: what anything that shows a prepare playlist, plays from it or converts ahead for it is handed. What changes one
is [list-edit.md](list-edit.md)'s, and how two machines' copies are brought together is [list-tie.md](list-tie.md)'s. No program uses it yet.

## Implements

None: a [prepare playlist](../../../docs/specs/glossary.md#the-library) has no definition yet.

## Interfaces

| Part | Is |
|---|---|
| `List` | its `uid`, its `revision`, and its entries in play order. Under 300 KiB, in memory its owner has set aside, and not on a stack. One thread changes it |
| `Entry` | its uid, the id of its place, a title and an artist to show when nothing of it can be opened, and [a reference to a track](track-reference.md) |
| `Revision` | a count and 64 random bits, compared for the same or not |

| Call | Does |
|---|---|
| `init(uid)` | an empty list |
| `copyFrom(other)` | the whole of another, its revision with it |
| `at(i)` | the entry at a place in play order, a view until the list is next changed |
| `uidAt(i)`, `placeAt(i)`, `find(uid)` | an entry's ids, and where an entry stands |
| `fits(entries, path_bytes)` | whether so many more go in |
| `insert(i, entry)`, `remove(i)`, `move(from, behind, place)` | the parts of [an edit](list-edit.md), for `edit.apply` alone. They do not move the revision |
| `Entry.valid()` | whether a list can hold it: text within its room and whole, and a valid reference |

## Behaviour

- The first entry plays first.
- An entry is known by its uid, never by its number in the list. The same track twice is two entries.
- Two copies of a drive have the same list, by its uid, each with changes of its own.
- The revision is another after every edit: an album added is one. It covers which entries there are, their order and what
  each one names. It says nothing of whether a file is there, and nothing of what a deck plays.
- The count of a revision orders nothing between two machines.

## Limits and budgets

| Limit | Value | Kind |
|---|---|---|
| entries | 500 (`list.entries_most`) | a choice |
| all paths together, a drive's own copies' among them | 64 KiB (`list.paths_bytes`), about 130 bytes an entry | a choice |
| a title | 128 bytes | a choice |
| an artist | 96 bytes | a choice |

Whichever of the first two fills first ends it. What does not fit is refused whole, so half an album is never added.

## How it is checked

- The tests in `src/list/value.zig`, by `zig build test -j2`: text, paths and order through inserts, moves and removals, and
  a copy that is its own.

## Open

None.
