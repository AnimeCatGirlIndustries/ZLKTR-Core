# A list that two machines change

Status: Built.
Source: `src/list/tie.zig`.

A [tied drive's](tied-profile.md) list is its desktop's, the **primary**, and the player works on a copy. Beside the list as it is now, the copy's holder keeps which entries the list had when it was
last taken from the primary, and where. The difference is what was changed here. The list to show is the primary's, with the changes that it has not yet taken put on top. Built for a
list's entries; no program uses it yet.

## Implements

None: a prepare playlist has no definition yet.

## Interfaces

| Part | Is |
|---|---|
| `Tie` | what is kept beside the list: the primary's revision that it was last taken at, its entries then, and those of the edit that was sent and is not answered. About 16 KiB |
| `Mark` | an entry's uid, and the id of where it stood |
| `Room` | what `owed` and `putOnTop` work in, about 106 KiB, in its owner's memory and not on a stack. What either gave is gone when the other is called |

| Call | Does |
|---|---|
| `take(primary)` | as the primary's list stands, with nothing changed here and nothing sent |
| `owed(mine, room)` | the next [edit](list-edit.md) that the primary is owed, or none |
| `sending(edit)` | keeps what is about to be sent |
| `answered()` | the primary has made what was sent, or found it made |
| `putOnTop(primary, mine, id, room)` | puts what was changed here on top of a copy of the primary's list, which is then the list to show and to keep. It gives the uids of the entries that did not fit |
| `join(primary, mine, id, room)` | puts two lists together where there is no telling what was changed in which |

## Behaviour

### In order

- What was removed here is owed first, for the room that it gives. Then the rest in the list's order, so that what an entry goes behind is there.
- Edits go one at a time, the next when the last is answered. Nothing is asked of `owed` while one is on its way.
- When nothing more is owed and something was sent, the list is read once more. The primary may have left a part of an edit, as an entry that was removed there since, and its list then has not moved.
- A list that was read while an edit was on its way is thrown away, and nothing is put on top of it.
- After an edit that is refused, or whose answer is lost, the list is read and the changes put on top again before anything more is owed.
- The primary's own list is changed by edits alone. The list with changes on top is never kept as the primary's.

### An answer that is lost

What was sent is kept beside the list as last taken: each entry's uid and the new id of its place. What is found of them in the primary's list was taken, and counts as last taken from then on. So what is
changed again meanwhile is a change to that, and neither comes back nor loses to itself. An edit of a link that is over is not to be taken once its successor is open.

### Both sides changed

| Both sides changed | Then |
|---|---|
| different entries | both stand |
| one entry, removed on one side | it is removed |
| one entry, moved on both | the primary's place stands |
| an addition or a move after an entry that is gone | goes after the nearest before it that is there, else to the start |
| more than a list holds | the additions that do not fit are left out, each by itself, and said |

Where the primary does not know the revision that was last taken, the two lists are joined by their entries' uids: the primary's in its order, and each entry that it lacks after the one it follows here. A track that
was removed before may be back.

## Limits and budgets

Each entry of either list is looked for a few times in the other, a walk of at most 500, so it is not for an audio turn.

A revision is [a count and 64 random bits](list.md#behaviour), so a primary that has counted on from a backup is not taken for one that knows.

## How it is checked

The tests in `src/list/tie.zig`, over a desktop's list and a player's copy and what goes between them:

- each row of "both sides changed"; two lists joined
- an answer that was lost: the last act stands, and nothing comes back
- what does not fit is left out, by its entries and by its paths, each entry by itself
- two machines at any edits, with answers and edits lost: they end alike, and what one side alone changed stands
- what is owed goes in an order that the primary can take

## Open

None.
