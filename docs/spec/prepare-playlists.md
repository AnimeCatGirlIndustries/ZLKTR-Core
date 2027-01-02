# The list a deck follows, and the prepare playlists

Status: Proposed.
Source: none yet.

How a deck finds the track after its own, and how a drive's list of tracks to play next is played from, made ready and read by
another machine. The list itself is [a value](list.md), and whose it is, its edits and its file are in
[profiles.md](profiles.md).

## Implements

| Definition | Here |
|---|---|
| spec:deck/track-search#next, spec:deck/track-search#previous | [what a list answers](#the-list-a-deck-follows) |

## Interfaces

A list, as whoever holds the tracks has it for a deck:

| Part | Is |
|---|---|
| its kind | a folder, a library's view, a playlist or a prepare playlist |
| its volume | where the kind has one |
| what made it | for a library's view: the sort, and what narrowed it. The order is made again from it and never remembered |
| a position | the entry's own identity in that list, never its number and never the track's. A folder's is the name. A playlist and a prepare playlist, which may hold a track twice, have a uid for each entry, which stays through a rearrangement |
| its answers | the entry after and the one before; for an entry since removed, the nearest still there; `end` at either end; `changed` when the list is gone |

## Behaviour

### The list a deck follows

A deck's list is the view its track was loaded from, in the order that view showed. What becomes of the deck's place when
the list changes under it is [profiles.md](profiles.md#a-list-that-changes-under-a-deck-or-a-screen)'s.

### Playing from a prepare playlist

Tracks in it play before the followed list is returned to. A track, an album, a playlist or a selection is added as
references to files, made then: it refers to no album or playlist afterwards, and may hold tracks of several volumes. What
is added goes to the chosen profile's, and either deck plays from either drive's.

### What is made ahead of a deck

| | |
|---|---|
| Which entries | a desktop converts an entry only when its device and its library are both its own. Others stay in the list and are passed over |
| In what order | the list's, the chosen profile's before the other's. Nothing tells a desktop which track a deck plays next |
| How much of each | about 5 s from the start and from each cue point and loop start, which the desktop has from the file's tags, or from the library's row once there is one |
| A point moved, or set on a deck alone | does not move the revision, and is not prepared for |
| The same track twice, in one list or two | converted once |
| A file that is missing, or whose disk is away | passed over, and looked for again at the next revision. Its entry stays |
| A file changed since it was added | converted as it is now, as that is what an open serves |
| An entry gone from the list | its conversion stops, unless a deck has the file open or another list has it. What is made is the desktop's to keep or let go |

### An entry without a track's uid

Every entry is one until a library is stored. It means the file at its path with its length, by
[the rule for a reference](tracks.md#a-reference-to-a-track), so a tag that changes the file's length makes it another. When
the library has the track later, and the file still has that length, the holder may give the entry the track's uid. What it
names is then replaced, and the revision moves.

### A player's list, read by a desktop

The list of a tied drive is its desktop's own, and the player sends it [what was changed](profiles.md#a-tied-profile). Any
other list of a drive in a player is a value file of the player's [tree](tree.md), under the drive's `lists/`:

| | |
|---|---|
| Served by | the network's thread, from a copy that the list's holder publishes. No request reaches the thread that changes the list, or the one that reads drives |
| One revision | an open has the copy it began with until its clunk, however many reads it takes |
| That it moved | the file's qid version moves with the revision, so a `stat` says so without a read. Once the tree has `events`, an event does |
| A lost connection | is mended by reading again. Nothing is owed or sent again |
| Changed by the desktop | by [asking the holder](profiles.md#asking-the-holder) |
| Who may read it | a desktop with [a grant](device-keys.md#what-a-grant-opens) |

A desktop keeps one connection to the player while it prepares for it, and that is its place among the connections that the
player serves. A player serves two at once, a desktop and another player, so with two desktops the other player waits. So it closes a
connection whose other end no longer answers, and the number it serves is raised before two desktops may prepare for one
player.

## Limits and budgets

| Limit | Value | Kind |
|---|---|---|
| a list's copy for reading | about 228 KiB: 64 KiB of paths and at most 335 bytes an entry, one for each connection, set aside at the start | worked out from [the list's limits](list.md#limits-and-budgets) |
| a second list opened on a connection before the first is clunked | refused as busy | a choice |

## How it is checked

None yet.

## Open

| Open | Decides it |
|---|---|
| What a prepare playlist's end does: the followed list goes on, or the setting for wrap is obeyed | the owner |
| Whether a deck plays from it as soon as it holds a track, as above, or only when it is the list chosen | the owner |
| Whether an entry that has played leaves the list | the owner |
| Whether playing on at a track's end passes over an entry whose file is missing. The key does not | the owner |
| Whether the copy a desktop reads has the layout of the drive's [`prepare.list`](profiles.md#what-is-on-the-drive) without its tie | the design of the file |
| Prepare playlists have no definition yet | [the index](../../../docs/specs/README.md) |
