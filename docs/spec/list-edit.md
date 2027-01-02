# A change to a list

Status: Built.
Source: `src/list/edit.zig`.

One definition, `apply`, gives [the list](list.md) after an edit, or why not. It serves what a person does, [two machines that keep one list](list-tie.md), and what one machine
[asks of another](drives-served.md#asking-the-holder). What comes twice, or late, does no harm. Built for a list's entries; no program uses it yet.

## Implements

None: a prepare playlist has no definition yet.

## Interfaces

| Edit | Is |
|---|---|
| `add` | entries, put in directly behind the entry `after` in their order, or first |
| `remove` | entries taken out, by their uids. A clear is a removal of the entries that its sender saw |
| `move` | an entry, put directly behind `after` or first: the id of its new place, and the one that it replaces, which is the one its sender last had from the list's holder |

`apply(list, removed, edit, id)` makes an edit whole or not at all, and says whether the list changed. Where it did, the list's revision is the next, by `id`'s 64 random bits.

| Refused | When |
|---|---|
| `Malformed` | it is no edit: an entry that no list can hold, a uid added twice, an entry moved behind itself, more entries than a list has |
| `Gone` | the entry to go behind is not in the list |
| `Full` | the entries or their paths do not fit |

`Seen` is the last ids that a holder had, in the caller's memory: entries removed from a list, or the revisions of it. Past its room the oldest is forgotten.

## Behaviour

An entry is known by its uid on both sides, after a restart, and when it was added with the link down. An entry's place has an id of its own, 64 random bits drawn by
whoever set it. So:

| Edit | Comes twice, or late |
|---|---|
| `add` | those there are left, and so are those removed since. With none left to add it is no error, though the entry they go after has gone |
| `remove` | those gone are no error, and are remembered as removed all the same, so that an addition which comes after its removal is left |
| `move` | done when the place has the new id; made when it has the replaced one; else dropped |

A person's edit is made whole or not at all: half an album is never added. [What two machines owe each other](list-tie.md) is judged entry by entry. A filter view has no entries to edit.

### Proposed

Each other value that can be set gets an id in the same way: a playlist's name and its place among the others, the selected playlist, and the browser's place.

| Edit | Comes twice, or late |
|---|---|
| rename or select | as `move` |
| make a playlist | one that is there, or was deleted since, is left |
| delete a playlist | names the revision its sender saw, and is refused if the list has moved. One that is gone is no error |

What was sent of them is kept as [an entry's](list-tie.md#an-answer-that-is-lost) is, by the new id of each value. To test: a rename and a selection
whose answer was lost, each then undone or done again on the player: the last act stands.

What is remembered of the entries removed from a list, so that nothing depends on which copy of a drive was last seen or on what a pull left on it:

| By | The last | Kind |
|---|---|---|
| a desktop | 65,536, 512 KiB | a first value |
| a player that holds a list | 500, which an edit that comes late over one link needs | follows |

## Limits and budgets

| Limit | Value | Kind |
|---|---|---|
| an edit's entries | 500, a list's most | follows |

How many removed entries are remembered is the caller's: `Seen` takes the memory it is given. Past what is remembered a removed track may be back. Each of an edit's entries is looked for in the list
and among those removed, so it is not for an audio turn.

## How it is checked

The tests in `src/list/edit.zig`:

- each edit, and the same edit again; two edits of one list in both orders, and each again: the second time changes nothing
- a move made on an older place is dropped, and the place set since stands
- a removal stands against an addition that comes after it, for as long as it is remembered
- a list full by its entries or by its paths: an edit one over is refused whole

## Open

| Open | Decides it |
|---|---|
| The edits of playlists and of the place | [the steps](../plan.md#profiles) that they come with |
