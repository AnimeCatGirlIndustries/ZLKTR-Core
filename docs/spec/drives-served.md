# Drives and lists on another machine

Status: Proposed.
Source: none yet.

The player's drives as a desktop sees them, and a list that one machine changes on another.

## Implements

None: profiles have no definition yet.

## Interfaces

Decided:

| | |
|---|---|
| The player's drives | can be looked into by the desktop: folders, databases, metadata. It shows their settings and never applies them. The drive tied to it is open to it at once, each other one after a yes on the player's screen |

The rest here is a proposal.

## Behaviour

### The player's drives, seen from the desktop

| | |
|---|---|
| Served | a drive's folders and files, its lists, its settings, and with the library its database by `query`, a screen at a time. All read only, but for [edits](list-edit.md) of its lists. `library.db` whole is read with the drive in the Mac: its 50 to 250 MB are 2.5 to 12 s of all that a drive reads, and would begin again at each commit |
| Never served | `access.key` and its copy |
| How the desktop is let in | by the grant of the drive that is tied to it, or by asking on the player's screen ([what a grant opens](grant.md)) |
| When | one piece of at most 64 KiB at a time, begun when nothing else waits for the drive. One is at a new place on the drive, so it holds it for 23 to 33 ms, worked out from [the readings](library.md#8-measured): 20 to 30 ms to reach a place, and 3 for the bytes. A load begun during a piece waits for it, so that much on a healthy drive. `busy` while a load or a track read ahead reads that drive, or a playing track on it is not whole in memory. It takes none of the memory for tracks |
| A query | runs on the library's thread, and its reads of the database follow the same rule as a served read |
| `busy` | the desktop shows what it has, with its date, and asks again after a wait |
| Asked for | a folder when a person opens it. A desktop never walks a drive unasked |

What is decided includes the databases. Until the player has the library, a desktop shows a drive's folders,
lists and settings and no database.

### A yes for each other drive

Decided: a desktop sees the drive that is tied to it as soon as that is enabled, and each other drive in
the player after one yes on the player's screen. Any drive may be tied to a stranger's desktop, and any other in the
player may be a guest's. The rest of this section is proposed. How the page looks is for the umbrella's
`docs/design/screens/browser.md`.

| | |
|---|---|
| Before it | the desktop is told that a socket has another drive, and nothing of it: not its name, nor what is on it |
| The yes | is one act on the player, on that drive's own page: show it to that desktop. It is off each time a drive is put in. The desktop cannot raise a question on the player's screen, so a DJ is never asked in the middle of a set |
| It covers | that one drive, for that one desktop, for as long as its grant: its folders and files, its lists and edits of them, its settings to look at, its database by `query`. Never `access.key`, and no other drive |
| It ends | when that drive is pulled or ejected, the grant that the desktop came in by ends, the player restarts, or a person takes it back. It is written nowhere, so each of these asks anew. A network lost and resumed within the grant's limit keeps it |
| While it stands | the drive's row on the player says that it is open, and to which desktop |
| Taken back | on the same page, by one act. It ends at once: a read under way is refused, and so is all that follows, the connection itself staying. What was read is the desktop's already, and an edit that was made stays |
| A desktop with no tied drive in the player | asks first, while a person there [has the page for it open](grant.md), and then each drive needs a yes |
| Two copies of its own drive | are both its own, and neither needs one |

### Asking the holder

For a device that is not the asker's own profile: a drive in the player that is not tied to this desktop, or
a desktop's library on a player whose drive is not tied to it. Its holder is the one writer of its lists. Any
machine that has it open may ask, and every one is told that a list moved.

| | |
|---|---|
| Asked and answered | by a file of the Request kind beside the list ([tree-rest.md](tree-rest.md#three-kinds-of-file)) |
| Refused | a move or an addition after an entry that is gone; a list over its most |
| Told | by an event. Until `events` is built, a `stat` about once a second while the list is on a screen |
| No link | the list is shown as last read, dated, and is not changed |
| A device that cannot be written | says so, and why. Its lists are shown and played, and edits are refused `read_only`, but for its prepare playlist: its holder keeps that in memory, and says that it is not kept |

## Limits and budgets

None beside those in [what is served](#the-players-drives-seen-from-the-desktop).

## How it is checked

By tests, written first, with made drives and a made desktop. A second drive in the player: no name, listing or read of it before the yes, and a read under way refused when it is pulled, the yes is taken back or the grant ends; a new grant asks again.

## Open

None.
