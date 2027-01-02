# Profiles

Status: Proposed.
Source: none yet.

A DJ chooses a profile by number, and gets back their settings, their lists and the place they left. It is in essence a drive, alone or tied to one desktop.

| Page | Has |
|---|---|
| This one | what a profile is, and which is chosen |
| [tied-profile.md](tied-profile.md) | a drive and a desktop that are one profile |
| [profile-files.md](profile-files.md) | what a profile keeps on its drive, and when that is written |
| [drives-served.md](drives-served.md) | the player's drives as a desktop sees them, and lists changed on another machine |
| [device-keys.md](device-keys.md) | the key that ties a drive, and a person's Enable |
| [list.md](list.md), [list-edit.md](list-edit.md), [list-tie.md](list-tie.md), [list-file.md](list-file.md), [list-place.md](list-place.md), [track-reference.md](track-reference.md) | a prepare playlist as a value, what changes it, its file, and a deck's place in it, which are built |

## Implements

None: profiles have no definition yet. What is there for a person is [the design's](../../../docs/design/screens/browser.md#profiles).

## Interfaces

| Word | Means |
|---|---|
| Device | what the browser opens from its first page: a drive, or the library a desktop shares. Core's `Device` type is another thing, [a machine](records.md) |
| Profile | what is chosen by number: a drive, alone or tied to one desktop |
| Holder | the machine that has a device now |

Decided:

| | |
|---|---|
| A profile | is in essence a drive, chosen by [a key](#the-keys). It has its settings, a prepare playlist, the selected playlist, the place in its folders, and the browser's view and layout |
| Samplers | each profile keeps [samplers](samplers.md) as it keeps playlists, and a track may name one |
| The prepare playlist | one a drive. SHIFT + USB 1 shows the one of the drive in USB 1, SHIFT + USB 2 the other's. Adding goes to the chosen profile's, either deck plays from either, and it is kept when the player is switched off |
| Lists | are changed from both sides, and the other side shows it, for anything that opens as a device |
| An entry | is a reference to a track, by the file it was found in: one the desktop serves, or one on any drive in the player |

The rest here is a proposal.

## Behaviour

| | A drive alone | A drive tied to a desktop |
|---|---|---|
| Its lists, the selected one, its place | the drive's | the desktop's, with a copy on the drive |
| Its entries name | files on any drive in the player | those, and files the desktop serves |
| Who writes the lists | the drive's holder | the desktop its own, the drive's holder the copy |
| Its number | its socket: 1 is USB 1, 2 is USB 2 | the same |
| Its settings and look | files on the drive | files on the drive |

A drive is tied to one desktop. A desktop may have many drives tied, each its own profile. A desktop
with no drive in the player is a device to open and no profile, so there is then no prepare playlist to
add to, at first. A drive behind a hub counts as the socket the hub is in. Of two behind one hub the one mounted first is
the socket's, and the other can be opened but is no profile. The chosen drive, put back, is the socket's again.

One profile is chosen at a time, for the whole player. Choosing one changes the settings in force, the
lists shown and added to, the library a search is in, and the browser's place. It changes nothing that a
deck has loaded, plays or follows, and not where a play is counted.

### Which is chosen

Remembered while the machine runs, by the drive's [identity](library.md#2-which-drive-it-is) and not
by its number.

| Case | |
|---|---|
| The machine's start | the profile of the drive in the socket looked at first, which is [a setting of the player's own](settings-store.md#the-players-own-settings), or of the next socket's where that one has no present drive, and so on round. Nothing else is remembered over a power-off or a restart of the machine |
| The program started again alone | is no start: the profile that was chosen still is ([settings-store.md](settings-store.md#the-chosen-drive)). A prepare playlist whose last changes are not on its drive is kept in the same place, so an addition made while the drive was out is not lost. A drive with no identity is not known again |
| A number with no present drive | nothing changes, and the screen says so |
| The chosen drive is pulled | its settings stay in force, and no other takes over, neither one that is in the player nor one put in after it. Put back in either socket, it is the chosen one. Its prepare playlist stays in memory and can be added to. Once it is back, what was changed since the last write goes on top of the list it has, by [the rule for a tied profile](tied-profile.md), and is written |
| It is ejected | the same, but that nothing can be added to its prepare playlist until it is back: the screen says so |
| A drive arrives | is chosen only where no drive has been since the machine's start. So swapping drives changes nothing until a person chooses |
| A drive with no identity (a volume serial of 0, no uid) | is not known again when it is put back: a person chooses it by its number |
| Two drives of one identity | are kept apart by their sockets |
| The drive is read-only | it can be chosen. What is changed is not kept |
| A setting is not yet saved when another is chosen | its save to the old drive is begun at once, and the new drive's file is read when that has ended or failed |
| SHIFT + USB with no drive in that socket | the browser at its first page. A drive that was pulled, its list still in memory, shows that list |
| Adding with no profile chosen | is refused, and the screen says so |
| By touch | as by [the key](#the-keys), on the browser's first page |

### The keys

Which keys they are is decided, and [ui-rest.md](ui-rest.md#keys) binds them.

| Asked by | Chooses |
|---|---|
| command and a number, on a keyboard | the profile of that number |
| SHIFT with LOAD 1 or LOAD 2, on the player | profile 1 or 2. Nothing is loaded |
| command and tab, on a keyboard | the next: of the sockets after the chosen drive's, and round to the first, the first with a present drive. A chosen drive that is out counts as in the socket it was last in, and that socket is then looked at last, as another drive may be in it. With none chosen, the first from the socket looked at first at a start |
| `USE` on a drive's row, or `USE THIS DRIVE` on its page, by whatever presses it | that drive's. Entering a drive chooses nothing |

| Case | |
|---|---|
| The chosen one again, its drive present | its file is not read again, and a row that waits goes on waiting. Mixer settings that were left out come in force by [their rule](settings-store.md#the-mixers-rows) |
| The next, with no other present drive | nothing changes, and the screen says so |
| Who works it out | the settings' keeper, which knows what is in each socket. It is asked for a number or for the next, and it answers, also where nothing changed |
| A question is on the screen | no key chooses, as what it would change may be covered |
| The pairing box is | it is chosen, beneath the box, as the keys for the views act there |
| During a start, before the start has chosen | the person's choice stands, and the start makes none |
| While a deck plays | it is chosen at once. Its settings that change what is heard come in force by [their own rules](settings-store.md#the-chosen-drive) |

Which settings then come in force, and when, is [settings-store.md](settings-store.md#the-chosen-drive)'s:
the mixer's at once or not at all, [by whether a deck plays and unless the mixer is
locked](settings-store.md#the-mixers-rows), a deck's own by that deck, and every other at once.

## Limits and budgets

None.

## How it is checked

None yet.

## Open

| Open | Decides it |
|---|---|
| The order of the work: a drive alone, its prepare playlist and its place on the player; then the tie; then the player serving its drives; then the other playlists, a drive's database by `query` and a load by the same audio; then a drive in a Mac, opened by a player | [the plan](../plan.md#profiles) |
