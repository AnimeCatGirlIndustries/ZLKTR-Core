# Lists

Status: Proposed.
Source: none yet.

Tracks in an order: an album, an EP, a playlist. They are one thing under several names. Decided: a list refers to tracks and never to songs, how it plays can be set for it, and one may be made from a folder by default. A list as a value, which is built, is [list.md](list.md), and [list-edit.md](list-edit.md) has what changes one.

## Implements

None: a list has no definition yet.

## Interfaces

None yet: what is stored of one is [the tables'](tables.md#lists-and-filter-views).

## Behaviour

### What a list is

| | |
|---|---|
| A list | a uid, a name, what it is called (album, EP, playlist or nothing), how it plays, and its entries. What it is called changes nothing but the word shown |
| An entry | a uid of its own and a [reference to a track](track-reference.md). One track may stand in a list twice |
| A list from a folder | made for each folder that holds audio itself, named by it. It is called an album when all its tracks name the same one |
| Its entries | are worked out from the folder: each file's [own track](scan.md#a-files-own-track), by disc and track number where every file has one, else by file name. A file that comes or goes does so in the list. They have no uid of their own: such an entry is known by its track |
| On a drive | they are stored when the drive is written or scanned, as a [filter view](tables.md#lists-and-filter-views)'s are, so that the player reads them as any list's |
| A person changes the entries | the list becomes an ordinary one, its entries stored as they stand, each with a uid, and the folder no longer changes it. It goes on standing for the folder, so no scan makes a second. A person can have it made from the folder again. Renaming it, or setting how it plays, does none of this |
| A person deletes it | its row says so, and no scan makes it again until a person asks |
| The folder is moved or renamed | its list follows when more than half of the files that [went from it unopened](scan.md#the-scan-in-order) are in one folder that has no list a person changed, and the old one has no audio left. The scan writes that before it writes what moved, so a stop between them loses nothing |
| The folder is gone, and followed by none | its list goes with it, unless a person changed anything of it: then it stays as an ordinary one, with the tracks that are still known |
| A filter view | is a rule and has no entries to change |

A track number and a disc number are [not read from tags](tags.md#open) yet, and are needed for this.

### How a list plays

A list may set any of a closed set, each of which is a [setting](settings.md) when it is built. None changes
what is heard of a track that plays.

| | |
|---|---|
| Auto play | the next track begins at the end of this one |
| Time mode | time played, or time left |
| Cue mode | the cue point at the track's start, or where its sound begins |
| Wrap | [TRACK SEARCH](deck-rest.md#another-track) at the list's end goes to its other end |

| For one deck, the first that applies | |
|---|---|
| 1. a key pressed on that deck, where its list sets that value | until the deck loads from another list. It is saved neither in the list nor as a setting |
| 2. the list's own value | from the load of a track out of the list, until the deck loads from another list |
| 3. the chosen profile's setting for that deck | as it is now, not as it was when the list began. Each of the four is a setting with a value for each deck, as `tempo.range` is |

Where no list sets the value, in a folder or a search too, the key changes that deck's setting, as the TEMPO RANGE key does.

So nothing has to be put back when a list ends: the deck reads the third line again. Two decks may play from
two lists, each by its own. A setting that is changed in the menu while a list decides is saved, and the
menu says that the list decides for that deck. A browsed folder, a search and a drive with no library set none of
these.

**Auto play is heard.** When another profile is chosen, its value waits for each deck until that deck does not play, as
[`tempo.range`'s](settings-store.md#the-chosen-drive) does. Changed by hand it is in force at once. The other three are not heard, and change at once.

## Limits and budgets

None.

## How it is checked

By tests, written first:

- a deck's four values through a key, a list, a change of list and a change of profile while it plays and while it does not, against a plain model
- a folder's list through a new file, a rename of the folder, a change by a person, a deletion, and a scan stopped after each write

## Open

| Open | Decides it |
|---|---|
| How a track number and a disc number are [read from tags](tags.md#open) | that reader, when it is written |
