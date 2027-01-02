# A deck's place in a list

Status: Built.
Source: `src/list/place.zig`.

Where a deck is in [a list](list.md) that changes under it, and so which track is next. No program uses it yet.

## Implements

None: a prepare playlist has no definition yet.

## Interfaces

| Part | Is |
|---|---|
| `Order` | a list's uids in play order: what a deck keeps of a list to find its place in the next |
| `Place` | at an entry, wherever it stands; or where an entry that is gone was, between two that stand together or at an end |
| `next(list)`, `previous(list)` | the entry to play next, and the one before, in the list that the place was last followed to |
| `follow(was, list)` | the place in `list`, where it was this one in the list whose order was `was` |

## Behaviour

| | |
|---|---|
| The track a deck plays is removed | once that entry is gone, the deck's place is between two entries: where the fewest change sides, of those that stood before it and those that followed. So a track moved past it does not take the deck along. What a person puts there is next. An entry that is back, as after [a join](list-tie.md#both-sides-changed), has the deck again, wherever it stands. The order that is kept does not say which entry was moved: of two neighbours that changed places the one to come stays next, and another removed entry that is back counts as put there. So one that has played can play again. One that nobody moved is passed over only where several were moved in one change |
| It is moved | the deck goes with it |

What a deck then does is proposed:

| | |
|---|---|
| The track it plays is removed | the deck plays on |
| Another track is now next, or before | it is chosen again at once and read ahead |
| The list is deleted | the deck plays on. TRACK SEARCH to another track is refused. Back still goes to the start of the track that plays, where that can be read |
| The drive of the list leaves | the list stays in memory for the deck |
| The next track, or the one before, cannot be opened now: its drive is not there, or the desktop that serves it is away | the key is refused and counted, and the deck stays on its track. It does not walk on to an entry that can be loaded, which may be far down the list |
| On a screen | the page comes again as the same list, met at the entry that was chosen, or at the one that followed. The row keeps its height where the list allows it |

## Limits and budgets

Each entry of the list is looked for once in the order before it: at most 500 by 500 comparisons, which is not for an audio turn.

## How it is checked

The tests in `src/list/place.zig`: a place goes with its entry, and stands between its neighbours once that is gone; entries moved past it leave it where it is; an entry that is back has its deck again; and a place at each end.

## Open

None.
