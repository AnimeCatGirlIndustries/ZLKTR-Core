# Profiles: a drive, and the desktop it may be tied to

**Built: [step 1](#in-steps) alone**, the list as a value and what changes it, in [`src/list.zig`](../../src/list.zig); no program uses it yet. A DJ chooses a profile by number, and gets back their settings, their
lists and the place they left. What is decided is in one table; the rest is proposed, and the
deck, Desktop and the interface agree to it.

| Word | Means |
|---|---|
| Player, desktop | the two kinds of machine that take part. Core's `device` file and `Device` type still mean a machine |
| Device | what the browser opens from its first page: a drive, or the library a desktop shares |
| Profile | what is chosen by number: a drive, alone or tied to one desktop |
| Tied | the drive has a [key](device-keys.md#a-drives-access-key) that one desktop knows, and the two are one profile. A tie is kept for good, and opens nothing by itself |
| Grant | what one click on Enable in the desktop's application gives: this drive, in this player, until [it ends](device-keys.md#how-long-an-enable-lasts) |
| Primary | of a tied profile, the desktop: its lists are the profile's, and the drive has a copy |
| Holder | the machine that has a device now |

## What is decided

| | |
|---|---|
| A profile | is in essence a drive, chosen by [a key](#the-keys). It has its settings, a prepare playlist, the selected playlist, the place in its folders, and the browser's view and layout |
| Samplers | each profile keeps [samplers](samplers.md) as it keeps playlists, and a track may name one (relayed, 2027-01-02) |
| The prepare playlist | one a drive. SHIFT + USB 1 shows the one of the drive in USB 1, SHIFT + USB 2 the other's. Adding goes to the chosen profile's, either deck plays from either, and it is kept when the player is switched off |
| Lists | are changed from both sides, and the other side shows it, for anything that opens as a device |
| An entry | is a reference to a track, by the file it was found in: one the desktop serves, or one on any drive in the player |
| A tie | joins a drive and a desktop into one profile. The desktop is primary, and the drive is synchronised from it |
| The key | is on the drive and not in the player, is a key pair, and is invalidated if the drive is lost or stolen. An invalidated one is not even asked about |
| A drive that is put in | only starts the handshake. The person clicks Enable in the application, every time: after each pull and each restart, on any player |
| The player's drives | can be looked into by the desktop: folders, databases, metadata. It shows their settings and never applies them. The drive tied to it is open to it at once, each other one after a yes on the player's screen |

## What a profile is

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
the socket's, and the other can be opened but is no profile. The chosen drive, put back, is the socket's again (proposed).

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
| The chosen drive is pulled | its settings stay in force, and no other takes over, neither one that is in the player nor one put in after it. Put back in either socket, it is the chosen one. Its prepare playlist stays in memory and can be added to. Once it is back, what was changed since the last write goes on top of the list it has, by [the rule for a tied profile](#a-tied-profile), and is written |
| It is ejected | the same, but that nothing can be added to its prepare playlist until it is back: the screen says so |
| A drive arrives | is chosen only where no drive has been since the machine's start. So swapping drives changes nothing until a person chooses |
| A drive with no identity (a volume serial of 0, no uid) | is not known again when it is put back: a person chooses it by its number |
| Two drives of one identity | are kept apart by their sockets |
| The drive is read-only | it can be chosen. What is changed is not kept |
| A setting is not yet saved when another is chosen | its save to the old drive is begun at once, and the new drive's file is read when that has ended or failed |
| SHIFT + USB with no drive in that socket | the browser at its first page. A drive that was pulled, its list still in memory, shows that list |
| Adding with no profile chosen | is refused, and the screen says so |
| By touch | as by [the key](#the-keys), on the browser's first page |

#### The keys

Which keys they are is decided, and [ui.md](ui.md#actions) binds them. What the next one is, and the rest here, is proposed.

| Asked by | Chooses |
|---|---|
| command and a number, on a keyboard | the profile of that number |
| SHIFT with LOAD 1 or LOAD 2, on the player | profile 1 or 2. Nothing is loaded |
| command and tab, on a keyboard | the next: of the sockets after the chosen drive's, and round to the first, the first with a present drive. A chosen drive that is out counts as in the socket it was last in, and that socket is then looked at last, as another drive may be in it. With none chosen, the first from the socket looked at first at a start |
| `USE` on a drive's row, or `USE THIS DRIVE` on its page, by whatever presses it | that drive's. Entering a drive chooses nothing |

| Case | |
|---|---|
| The chosen one again, its drive present | its file is not read again, and a row that waits goes on waiting. Mixer settings that were left out come in force by the rule below |
| The next, with no other present drive | nothing changes, and the screen says so |
| Who works it out | the settings' keeper, which knows what is in each socket. It is asked for a number or for the next, and it answers, also where nothing changed |
| A question is on the screen | no key chooses, as what it would change may be covered |
| The pairing box is | it is chosen, beneath the box, as the keys for the views act there |
| During a start, before the start has chosen | the person's choice stands, and the start makes none |
| While a deck plays | it is chosen at once. The mixer's settings are left as they are, and those that wait do so |

Which settings then come in force, and when, is [settings-store.md](settings-store.md)'s. While a deck
plays the mixer's are left as they are, and with none playing they come at once, unless [the mixer is
locked](settings-store.md#the-mixers-rows); one changed by hand comes at once always (decided). Those left
out do not come by themselves when the music stops, but at the next choice with no deck playing and the
mixer not locked (proposed). Those of a deck's own that change what is heard wait until that deck does not
play, or the DJ presses the waiting row.

## A tied profile

The player works on the drive's copy, always. Nothing waits for the link, and a deck never notices one
that drops. Beside the list as it is now, the player keeps which entries the list had when it was last
taken from the desktop, and where. The difference is what was changed on the player. **The list shown is
the desktop's, with the changes that the desktop has not yet taken put on top.**

| Case | |
|---|---|
| Linked, by a [grant](device-keys.md#how-long-an-enable-lasts) | a change shows at once where it is made, and within about a second on the other side (a goal, not measured) |
| The desktop away, or its person has not clicked Enable | the copy serves in full, and is changed as ever |
| The desktop back | the player reads its list, puts its own changes on top, and sends them as [edits](#an-edit), one at a time: the next is sent when the last is answered. What it removed goes first, then the rest in its list's order, so that what an entry goes behind is there. When nothing more is owed and something was sent, it reads the list once more: the desktop may have left a part of an edit, as an entry that was removed there since, and its list then has not moved. It does one of the two at a time: a list read while an edit was on its way is thrown away, and nothing is put on top of it. After an edit that is refused, or whose answer is lost, it reads the list and puts its changes on top again before it asks what is owed |
| An answer is lost | the player kept what it sent, beside the list as last taken: each entry's uid and each value's new id. What it finds of them in the desktop's list was taken, and counts as last taken from then on. So what is changed again meanwhile is a change to that, and neither comes back nor loses to itself. An edit of a link that is over is not taken once its successor is open. What was sent is on the drive only after the next write: if the power goes before that, a change made again with the desktop away can lose to the one that was sent |
| The drive in the Mac | the desktop does the player's part for it: it reads the drive's file, puts its changes on top of a copy of its own list, which also settles an answer that was lost, asks what is owed, applies each edit to its own list (after one that is refused, the changes are put on top of a new copy first), saves that, and only then writes the copy. Its own list is changed by edits alone: the list with changes on top is never kept as the desktop's. It knows the drive by its key file, and no Enable is asked for, as the drive is at the desktop itself. A drive that is blocked there is neither read for its lists nor written, and the application says so |
| A copy of the drive | is the same profile, and each has its own last-taken list. In two players one is linked and the other works as with the desktop away; in one player both are linked |
| A revision the desktop does not know (its data was lost, or put back from a backup; or it let the id go, below) | the two lists are joined by their entries' uids: the desktop's in its order, and each entry it lacks after the one it follows on the drive. A track removed before may be back |
| The tie ends | the drive keeps its last copy and is a drive alone |

A revision is a count and 64 random bits, so a desktop that has counted on from a backup is not taken
for one that knows. It remembers the ids of the last 65,536 revisions it had of a list, 1 MiB, a first value: so
a copy that lay in a drawer for a year is still known, and its old list brings nothing back.

| Both sides changed | Then |
|---|---|
| different entries | both stand |
| one entry, removed on one side | it is removed |
| one entry, moved on both | the desktop's place stands |
| a playlist, deleted on one side and changed on the other | it stays, as changed |
| an addition or a move after an entry that is gone | goes after the nearest before it that is there, else to the start |
| the selected playlist, or the place | the desktop's stands. It is used when the browser is next opened, and never moves an open one |
| more than a list holds | the additions that do not fit are refused, each by itself, as are files that the desktop does not serve. They leave the player's list as well, or they would be sent for ever: the player says how many, and the desktop keeps their names for a person to see |

### The first tie

| | |
|---|---|
| The prepare playlist, the place | the desktop has none for this drive, so the drive's become its own |
| A playlist that both have, by its uid, and that differs | the desktop's stands, and the drive's is kept beside it under the drive's name and a uid of its own. All others are added |
| An entry for a track on the drive | goes on naming it |
| The profile | is a new one, or one the desktop has whose drive is gone: the person says which at Enable. With one it has, the lists are joined as [above](#a-tied-profile), and nothing is removed |
| A drive tied to another desktop | a person is asked on the player. With no answer nothing changes |

### What is synchronised

| | |
|---|---|
| The prepare playlist, the selected playlist, the place | both ways, and compared whole at each link |
| The other playlists | the same, once a library has [tables](tables.md#to-settle-before-the-tables-are-fixed) |
| [Samplers](samplers.md#a-tied-profile) | both ways, by the lists' rule |
| The tracks' rows | from the desktop, with the library |
| Plays | to the desktop ([plays.md](plays.md)) |
| Audio files | never. The desktop shows which listed tracks are on no drive, and a person copies what they want to play without it |
| Settings and look | never |

### The link

| | |
|---|---|
| Which | a tied drive's, to its desktop. It is asked for when that drive's profile is chosen |
| Held | from Enable for as long as the drive is in the player, whichever profile is chosen, so that choosing between two asks for no click. Two at the most: a third tied drive works from its copy, and the screen says so. Today a player holds one; two are not measured |
| The drive is pulled | the drive's key and the grant's are wiped at once. The link stays for the reads that had begun and nothing else: no new load, no edit. A track only read ahead has not begun: it is let go, and its entry opened again as any [load](#an-entry). The desktop is told. It closes when each such track is whole in memory or let go. If it drops, it is not made again |
| The grant is ended, or the drive invalidated, at the desktop | the link ends at once, in the middle of a read too. The track plays on as far as it is in memory |
| The desktop refuses | the screen says so, and the profile goes on as with the desktop away. A refusal is not signed, so the player neither removes the tie nor writes the refusal down. It asks again when the drive is put in again, the player starts, or a person asks |
| A person unties the drive on the player | after a yes, the key and its copy are removed from the drive |

For the interface the holder of the profile publishes its number, whether it is tied, the desktop's name, whether
that is linked, lost and being resumed, waiting for Enable (at a first tie with its digits), waiting for a person
here, away or refusing, and whether changes wait for the drive. Also how the last tie that was asked for ended (refused, too many
asking, the link lost, a no at the player, out of time), until another is asked for, the drive is linked, or it leaves.

## An entry

| | |
|---|---|
| Is | a uid, 64 random bits drawn by whoever adds it; its place's id; [a reference to a track](tracks.md#a-reference-to-a-track); a title and an artist to show, at most 128 and 96 bytes |
| Names | a track on a drive, or one that a desktop serves, whose path is then `<root>/<path>` under its library's `audio/` |
| May name beside it | the drive's own copy of a served file, by its path, length and stamp on the drive. The desktop writes it with the drive in the Mac, when a person has put the file there or it has matched the two. So a track added on the desktop while the drive is in a player names the served file alone until then |
| Is refused | when its file is neither on a drive in the player nor served by the desktop. A desktop takes one on a drive that it cannot see unchecked |
| Whose track or file has gone | stays, and is shown as missing |

Which file a load opens is [one rule](tracks.md#a-reference-to-a-track), and another stamp alone refuses none: what that lets
through is a file changed in place at the same length, such as edited tags.

It is chosen when the track is read ahead, and not at the press: an audio key is checked by at most three
reads of 64 KiB. It is fixed when the load begins. A link that drops during a long track does not go over to
the drive's copy, since a converted file is not shown to line up with it, frame for frame. A play counts for
the track that the entry names.

## An edit

Core has one definition: `apply(list, edit)` gives the list, or why not. It serves the synchronising and
what one machine asks of another.

An entry is known by its uid on both sides, after a restart, and when it was added with the link down. Each
value that can be set has an id of its own, 64 random bits drawn by whoever set it: an entry's place, a
playlist's name and its place among the others, the selected playlist, the browser's place. An edit carries
the new id and the one it replaces, which is the one last taken. So an edit that comes twice, or late, does no harm:

| Edit | Comes twice, or late |
|---|---|
| add entries after an entry, or at the start | those there are left, and so are those removed since. With none left to add it is no error, though the entry they go after has gone |
| remove entries | those gone are no error, and are remembered as removed all the same, so that an addition which comes after its removal is left |
| move an entry, rename or select | done when the value has the new id; made when it has the replaced one; else dropped |
| clear | is a removal of the entries its sender saw |
| make a playlist | one that is there, or was deleted since, is left |
| delete a playlist | names the revision its sender saw, and is refused if the list has moved. One that is gone is no error |

A desktop remembers the uids of the last 65,536 entries removed from a list, 512 KiB, a first value. So nothing
depends on which copy of a drive was last seen, or on what a pull left on it. Past that a removed track may be back.
A player that holds a list remembers the last 500, which an edit that comes late over one link needs.

A person's edit is made whole or not at all: half an album is never added. The synchronising judges entry by
entry. A filter view has no entries to edit.

### Asking the holder

For a device that is not the asker's own profile: a drive in the player that is not tied to this desktop, or
a desktop's library on a player whose drive is not tied to it. Its holder is the one writer of its lists. Any
machine that has it open may ask, and every one is told that a list moved.

| | |
|---|---|
| Asked and answered | by a file of the Request kind beside the list ([tree.md](tree.md#three-kinds-of-file)) |
| Refused | a move or an addition after an entry that is gone; a list over its most |
| Told | by an event. Until `events` is built, a `stat` about once a second while the list is on a screen |
| No link | the list is shown as last read, dated, and is not changed |
| A device that cannot be written | says so, and why. Its lists are shown and played, and edits are refused `read_only`, but for its prepare playlist: its holder keeps that in memory, and says that it is not kept |

## A list that changes under a deck or a screen

| | |
|---|---|
| The track a deck plays is removed | it plays on. Once that entry is gone, the deck's place is between two entries: where the fewest change sides, of those that stood before it and those that followed. So a track moved past it does not take the deck along. What a person puts there is next. An entry that is back, as after [a join](#a-tied-profile), has the deck again, wherever it stands. The order that is kept does not say which entry was moved: of two neighbours that changed places the one to come stays next, and another removed entry that is back counts as put there. So one that has played can play again. One that nobody moved is passed over only where several were moved in one change |
| It is moved | the deck goes with it |
| Another track is now next, or before | it is chosen again at once and read ahead |
| The list is deleted | the deck plays on. TRACK SEARCH to another track is refused. Back still goes to the start of the track that plays |
| The drive of the list leaves | the list stays in memory for the deck |
| The next track, or the one before, cannot be opened now: its drive is not there, or the desktop that serves it is away | the key is refused and counted, and the deck stays on its track. It does not walk on to an entry that can be loaded, which may be far down the list |
| On a screen | the page comes again as the same list, met at the entry that was chosen, or at the one that followed. The row keeps its height where the list allows it |

## What is on the drive

| File | Is | Written |
|---|---|---|
| `.zlktr/access.key` | the key and the tie ([device-keys.md](device-keys.md#the-file)) | by the player, when a person ties or unties the drive |
| `.zlktr/prepare.list` | the prepare playlist as it is now, and the uids and place ids of its entries as last taken. Also the uid and the new ids of what was sent and not answered; a removal that was sent is not in it, and is owed again. At most 249,096 bytes for 500 entries (`list.file.bytes_most`): 64 KiB of paths, the drive's own copies' among them, 335 bytes an entry, 16 an entry of the last taken and 16 of the edit that was sent. One [record](wire.md), then the XxHash64 of its bytes, so that a file cut short or changed is refused | soon after each change |
| `.zlktr/place.conf` | the selected playlist, by its uid; the folder, by its drive or library and its path; the chosen row of each, by uid or name; the browser's section; the songs [opened or closed](tracks.md#what-is-kept), 32 at most; [the sampler](samplers.md#what-names-one) each deck had | when the profile is left: another chosen, an eject, a standby, a stop. And after 60 s with no further move, a first value |
| `.zlktr/samplers.list` | the profile's [samplers](samplers.md#where-it-is-kept), all of them | soon after each change |

Each is written whole ([drive.md](drive.md#what-a-drive-holds)), so a pull leaves an older state and never a
mix, and an older state is safe: what the desktop has taken is taken once. A desktop has taken an edit when it
has saved it. It saves first, and then the drive gets its new copy.

| | |
|---|---|
| Who writes | the drive's holder alone: in a player, the player |
| When the drive can take it | every playing track is whole in memory, or on another drive; one too long to be whole has at least N seconds in memory the way it plays; and no load or refill reads the drive. N waits for a measurement on the player |
| In parts | no longer than a track's read |
| Until then | which may be minutes, the screen says that the change is not on the drive yet. An eject waits for it, or asks. With no answer nothing changes |
| Browsing alone | never makes `.zlktr/`. An addition to the prepare playlist does |
| What was kept is gone, or on a device that is not there | the nearest folder above that is there; no playlist selected; the first row |
| The browser's view and layout | each choice is a [setting](settings.md) when it is built. The songs a person [opened or closed](tracks.md#what-is-kept) are in `place.conf` |
| A search | is not kept |
| A browser that is closed | stays closed when a profile is chosen |

A drive seen for the first time has the default settings, an empty prepare playlist, and shows its playlists if
it has a library, else its top folder. Nothing is written to it.

## The player's drives, seen from the desktop

| | |
|---|---|
| Served | a drive's folders and files, its lists, its settings, and with the library its database by `query`, a screen at a time. All read only, but for the edits above. `library.db` whole is read with the drive in the Mac: its 50 to 250 MB are 2.5 to 12 s of all that a drive reads, and would begin again at each commit |
| Never served | `access.key` and its copy |
| How the desktop is let in | by the grant of the drive that is tied to it, or by asking on the player's screen ([what a grant opens](device-keys.md#what-a-grant-opens)) |
| When | one piece of at most 64 KiB at a time, begun when nothing else waits for the drive. One is at a new place on the drive, so it holds it for 23 to 33 ms, worked out from [the readings](library.md#8-measured): 20 to 30 ms to reach a place, and 3 for the bytes. A load begun during a piece waits for it, so that much on a healthy drive. `busy` while a load or a track read ahead reads that drive, or a playing track on it is not whole in memory. It takes none of the memory for tracks |
| A query | runs on the library's thread, and its reads of the database follow the same rule as a served read |
| `busy` | the desktop shows what it has, with its date, and asks again after a wait |
| Asked for | a folder when a person opens it. A desktop never walks a drive unasked |

What is decided includes the databases. Until the player has the library, a desktop shows a drive's folders,
lists and settings and no database: that is a stage, and [step 5](#in-steps) ends it.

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
| A desktop with no tied drive in the player | asks first, while a person there [has the page for it open](device-keys.md#what-a-grant-opens), and then each drive needs a yes |
| Two copies of its own drive | are both its own, and neither needs one |

## In steps

| | | Needs |
|---|---|---|
| 1 | Core: a list as a value, its edits, `apply`, and a list with changes put on top. **Built** for a list's entries; a playlist's name, making and deleting one, the selected one and the place come with step 5 and step 2 | |
| 2 | A drive alone: its prepare playlist and its place, on the player | 1 |
| 3 | The tie: the key, Enable, Desktop's profiles, the synchronising. With it, what a list's holder changes in an entry by itself: its source, its track's uid, its copy | 1, 2, the drive's page on the player |
| 4 | The player serving its drives, and edits asked of it | 1, 2, 3, several libraries under `lib/` |
| 5 | The other playlists, a drive's database by `query`, and a load by the same audio | the library's tables, and an audio key on both sides |
| 6 | A drive in a Mac, opened by a player | 4's `lib/` |

## Tests, written first

Core, pure:

1. each edit twice, and each pair of edits in both orders: the second time changes nothing
2. an edit that carries a replaced id, after another has set the value: dropped
3. each row of "both sides changed", and the join, against a plain model of two lists
4. an addition whose answer was lost, its entry then removed at the desktop: it stays removed. The same past the
   cap: it is back, and nothing else differs. An addition, a move, a rename and a selection whose answer was lost,
   each then undone or done again on the player: the last act stands
5. a list at 500 entries, and at its most of paths: an edit one over is refused whole, and the synchronising adds
   what fits
6. `prepare.list` cut at each length, and with each byte changed: refused, or the list
7. a deck's place, through each removal and move around it

zlktr-xz, with made drives and a made desktop: a link dropped at each step of an edit; a pull between the
desktop's save and the drive's; a player stopped with changes waiting, and started with the desktop back; two
copies of a drive; a drive that cannot be written. A second drive in the player: no name, listing or read of it before
the yes, and a read under way refused when it is pulled, the yes is taken back or the grant ends;
a new grant asks again. A drive put in with its desktop there: nothing of the library before Enable, and the copy
serves meanwhile.
