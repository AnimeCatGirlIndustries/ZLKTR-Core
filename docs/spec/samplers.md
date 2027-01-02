# Samplers, as a profile keeps them

Status: Proposed.
Source: none yet.

A sampler is a bank of references to audio files, kept with a profile as its playlists are. Here is what is kept of one, where, and what it takes of memory. What it does on a deck is [the
definition](../../../docs/specs/deck/samples.md)'s. How its sounds are played is not designed here.

## Implements

| Definition | Here |
|---|---|
| spec:deck/samples#sampler-refers, spec:deck/samples#sample-keeps, spec:deck/samples#any-file | [a place](#a-place) |
| spec:deck/samples#of-a-profile | [where it is kept](#where-it-is-kept), [a tied profile](#a-tied-profile) |
| spec:deck/samples#of-a-track, spec:deck/samples#with-its-track, spec:deck/samples#chosen-by-hand | [what names one](#what-names-one) |
| spec:deck/samples#in-memory, spec:deck/samples#stays-in-memory, spec:deck/samples#old-one-sounds-on, spec:deck/samples#what-fits, spec:deck/samples#sample-no-room | [in memory](#in-memory) |
| spec:deck/samples#file-gone | [which file is opened](#which-file-is-opened) |

## Interfaces

| Word | Means |
|---|---|
| Place | one of a sampler's eight, from 0: empty, or a file with how it is played |
| Set | all the samplers of one profile |

### A sampler

| | |
|---|---|
| `uid` | its own, 64 random bits, made with it and never used again. A track, and a deck's choice, name it by this, so that a new name breaks nothing |
| `name` | 128 bytes of UTF-8 at the most. Two may be alike |

The name and each place, an empty one too, have an id: 64 random bits, drawn anew by whoever sets it. An edit carries the new id and the one it replaces.

### A place

| | |
|---|---|
| The file | [a reference](tracks.md#a-reference-to-a-track), as a list's entry has. Its audio's key and rate are always in it. Points that the file's own track has are not used |
| Frames | how long the file is, at the deck's rate, so that the sampler's size is known with the file's drive out. A file is read whole when it is put in, as an MP3's length is not known before |
| A title | 128 bytes, to show when the file cannot be opened |
| `start`, `end` | [places](points.md#a-place) in the file, the end after the start by a frame of the deck at least. None means the file's own |
| Cue points | four, each a place in the file or none. One that lies outside the start and the end is kept, and is as one that is not set until the start or the end is moved back past it. So to trim a sample loses nothing |
| `skip` | the samples left out at the file's start that these are counted under. It is the sampler's own, and no track's |
| How it plays | once 0, looped 1, for as long as it is kept up 2. The numbers are the owner's to approve |
| Tied | or not. Only with a length in beats |
| Length in beats | none, or one of 1/4, 1/2, 1, and from 2 to 512 each double and the one halfway between two (3, 6, 12 and so on), in quarters of a beat |
| Level | -24 to 6 dB, in tenths |

One file in two places may differ in all but the file. A track of the same file has points of its own, which are not touched. What cannot be (an end at or before the start, a cue point outside the file, a length that is
not one of these) is refused when it is set.

#### Which file is opened

It is [the one rule for a reference](tracks.md#a-reference-to-a-track), with one step more at its end: where none of its steps finds
a file, the one at the source's path is taken, whatever its length and its audio. A track is refused there, and a sample plays and says so.

| What is opened | |
|---|---|
| Has the audio's key of the reference | it is the same sound, as after a retag or a move. Nothing is said |
| Has another | the place says that its file changed, and plays. Its points that lie past the end are as not set. Where it no longer fits [the most](#in-memory) it is not ready |
| Nothing, as the file is gone or its drive is not in | the place is not ready |

In each case the place keeps what it holds. A player or a desktop changes nothing in it by itself, or that would stand against a person's own change made elsewhere. A person who puts the file in again makes the reference new.

## Behaviour

### Where it is kept

| | |
|---|---|
| One file | `.zlktr/samplers.list` on the profile's drive has the set, as [`prepare.list`](profiles.md#what-is-on-the-drive) has its list: one [record](records.md) with the form's number first, then the XxHash64 of its bytes. It is written whole, so a pull leaves the set as before the change or as after |
| What it has | a [revision](profiles.md#a-tied-profile) for the set; each sampler; and on a tied drive the revision last taken, and for each sampler the ids last taken and those sent and not answered, with the revision that a make was sent with |
| The most | 64 samplers and 64 KiB of paths, first values: about 240 KiB in all. What would go past either is refused |
| A file that cannot be read | no samplers are shown, and that is said. One of a form that is not known is never written over, and every change is refused. One that is damaged is left until a person makes a sampler, or the desktop's set is taken |
| A drive with no library | has samplers all the same, as it has a prepare playlist |
| Written when | as [a profile's other files](profiles.md#what-is-on-the-drive): soon after a change, when the drive can take it. An eject waits |
| A drive pulled before a change is written | as [its prepare playlist](profiles.md#which-is-chosen): the set stays in memory and can be changed, and what was changed goes on top of the set the drive has when it is back, and is written. So for a drive that is not the chosen one too, for as long as it has something to be written. It is lost when the player is switched off |
| A drive that cannot be written | a change is refused, and that is said. The samplers play |
| Files elsewhere | a place may name a file on any drive in the player, or one that a desktop serves. It is ready while that is there, or is in memory already |

**A change to a sampler that a deck has**, by whoever made it, is the deck's at once. Another file is read for that place, and what sounds goes on as it was. Another start, end, cue point or way of playing is for the next press. One that is
deleted stays on the deck, in memory, until the deck is given another.

### A tied profile

The set is the desktop's, with a copy on the drive, by [the rule for its lists](profiles.md#a-tied-profile). A desktop keeps a set for each profile that it has, with that profile's lists.

| Edit | Comes twice, or late |
|---|---|
| make a sampler, whole | carries the set's revision that its sender last read. Sent again after an answer that was lost, with the sampler not changed since, it carries the one it was first sent with. One that is there is left, and so is one that was deleted after that revision. One deleted before it is made again under its uid, so a track that names it still finds it |
| set a name or a place, or empty a place | made when the value has the replaced id; done when it has the new one; else dropped |
| delete a sampler | carries the nine ids its sender saw, and is refused if one is another. One that is gone is no error |

| Both sides changed | Then |
|---|---|
| different samplers, or different values of one | both stand |
| one value | the desktop's stands |
| a sampler, deleted on one side and changed on the other | it stays, as changed. Deleted at the desktop, the player has read that it is gone, and makes it again |
| one uid with other values, and nothing says who changed them: at a first tie, or at a revision that the desktop does not know | the desktop's stand, value by value |
| so that there are more than the most | the samplers made here that do not fit are refused, and a place whose path does not fit. They leave the player's set, and the player says how many |
| so that one sampler is more than a deck can hold | all its places are kept. A deck reads them in their order, and one that does not fit is not ready |

A desktop keeps with the uid of each sampler that was deleted the revision of that, as many as [it does for a list](profiles.md#an-edit). A sampler deleted on the player with the desktop away is one of those last taken that the set no longer has, and so is owed. It comes with [the lists' own steps](profiles.md#in-steps): 2 for a drive alone, 3 for the tie, and 4 for the desktop's edits of a drive in the player.

### What names one

| | |
|---|---|
| A track | may name one sampler, by its uid: a column of the track, [a person's](scan.md#what-is-a-persons) when it is set. A second track that a person makes of a file takes it with the rest |
| Where that is looked for | in the set of the drive that the track is opened from; then the chosen profile's; then that of the other drive in the player. A served track has no drive, and begins with the second. In none of them the load is as of a track that names none. A desktop's own decks are not covered yet |
| Set on a player | as [a point is](points.md#when-it-is-written): the same library, the same wait for the drive, the same when it is pulled or cannot be written. On a drive with no library no track can name one |
| A deck | has the one that a person chose for it or that a track brought, or none. Which each deck had is kept in the profile's `place.conf`, where it is of that profile, and put back at a start of the machine. It is the player's, and does not cross to a desktop with the place. Another profile that is chosen changes neither deck's |
| Sent to a drive | with a track that names it goes the sampler, and its files, or the track loads there without. Where the drive has that uid its own stands. Where its set is full the sampler is not sent, and that is said. Which files a person is asked for is the application's |

### In memory

A deck's sampler is a holder in [the track cache](track-cache.md), as a deck is.

| | |
|---|---|
| Holds | each of its files whole, by the cache's own key: one file in two places, in both decks' samplers, or on a deck as a track, is there once. With the sound go its overview and its detail rows, which the edit screen shows. A spectrogram is not made for it |
| The most of a sampler | 32 MiB, which is 1,365 pages with the rows' in them, and about 2 min 6 s of sound in all: a first value, not measured. It is no room set aside: the tracks have less by what is held. With both decks' full, two different tracks are whole to 14 min 48 s each in place of 16 min 54 s |
| Checked | when a file is put in, by the frames of all the places, each file to whole pages and its rows to whole pages, one file in two places once. What would leave it over the most, and no smaller than it was, is refused, and the sampler stays |
| Read | after needs 1 to 3 of both decks and before need 4, in the order of the places, the deck first whose sampler was asked for first |
| Given up | never while the deck has the sampler, a pull of its drive included. What was not read before a pull is not ready |
| A deck is given another | the old one's files that are not in use go at once. One that sounds over the track stays until its own sound ends, two at the most, as a deck sounds two. One on the record stays until it is taken off, heard or not, as a hand may hold it still |
| The most of a deck | 64 MiB, old files included. A file of the new sampler that does not fit beside them waits, and is read when an old one goes. Until then its place is not ready. No sound is cut for it |
| Always fits | needs 1 to 3 take 22 min 31 s [at their most](track-cache.md#what-is-read-first), and 64 MiB a deck 8 min 27 s: 30 min 58 s of the 33 min 49 s. That is checked when the program is built |
| Entries | 22 more than the 12 for tracks: eight places and three old files a deck. All 34 are alike, so a file that is a track's and then only a sample's keeps the one it has |

## Limits and budgets

| Limit | Value | Kind |
|---|---|---|
| a sampler's name, a place's title | 128 bytes each | a choice |
| places | 8 | the definition's |
| a set | 64 samplers and 64 KiB of paths, about 240 KiB in all | first values |
| a deck's sampler in memory | 32 MiB, and 64 MiB with old files still in use | first values, not measured |

## How it is checked

By tests, written first:

1. a set's file against vectors made apart from the Zig code: empty, full, one file in two places, tied with something sent, a field added at the end; cut at each length, and each byte changed: refused, or the set; one of a later form, and a change asked for: not written over
2. each value at its ends and past them: refused. A cue point that a trim leaves outside, and the trim moved back
3. a sampler deleted at the desktop and changed on the player, and then the make that is sent for it comes again after another deletion; a first tie, and a revision not known, with one uid in both sets; each edit twice, and each pair of edits in both orders; each row of "both sides changed"; a sampler deleted, and a place emptied, with the other side away and a restart between; a make whose answer was lost, the sampler then deleted at the desktop: it stays deleted, and changed on the player meanwhile it is made again
4. the file retagged, replaced, moved, gone, and back: which is opened, what the place says, and that nothing in it changed
5. the most, sound and rows: a file that just fits and one page over; the same file in two places counted once; an MP3 whose drive is out; two sides' files that fit alone and not together, and a place of such a sampler then made smaller
6. a track that names a sampler of its own drive, of the chosen profile, of the other drive, of two of them, of none
7. the cache: a sampler's files never given up for a track, read after both decks' needs 1 to 3; its drive pulled before it was whole; both decks given another full sampler while two sounds of each old one play; one changed to a second and a third while a full-sized sound of each plays; the same with a sample of the first held still on the record; every entry in use and a track loaded
8. a place changed, and the sampler deleted, while a deck has it and while it sounds
9. a drive pulled before a change is written: put back, the same in the other socket, and with the player switched off meanwhile

## Open

| Open | Decides it |
|---|---|
| Whether a sampler may have more than eight places, and whether 32 MiB, about two minutes of sound, is enough for it | the owner |
| How one is made, named, deleted, chosen for a deck and given to a track | the interface |
| Whether 32 MiB and two sounds at once hold | measured on the unit |
