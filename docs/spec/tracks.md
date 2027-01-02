# Files and tracks

Status: Proposed.
Source: none yet.

What a library is made of, and how its parts name each other. How a library learns what is on a disk is [scan.md](scan.md), and [the tables](tables.md) and [the store](store.md) follow both.

| Page | Has |
|---|---|
| This one | files and the tracks on them, a file met in a second place, live and explicit, and a drive with no library |
| [songs.md](songs.md) | the tracks that are forms of one piece, and how plays are counted |
| [lists.md](lists.md) | albums, EPs and playlists, and how one plays |
| [track-list.md](track-list.md) | the list of all tracks, its top results, and what is found by typing |
| [track-reference.md](track-reference.md) | how a track is named to another machine, which is built |

## Implements

None: the library has no such definition yet.

## Interfaces

| Word | Means |
|---|---|
| File | one audio file, at a path in a library's folder or on a drive |
| Track | what a deck loads and a list names. It refers to one file, and has its own cues, loops, grid and bars, rating and plays |
| Song | the tracks that are forms of one piece: the album's version, the EP's, a club mix, a live one. It is for finding, and is never loaded or put in a list |
| List | tracks in an order: an album, an EP, a playlist. They are one thing under several names |
| Version | the words that tell a song's tracks apart: "Club Mix", "Live", "EP version" |
| Audio | the sound in a file, whatever its name and tags: its [media](library.md#1-when-two-files-hold-the-same-audio) |
| Stamp | a file's last modified time in whole seconds, by [one rule](files.md), which calls it the file's version. Here "version" is a track's alone |

Decided:

| | |
|---|---|
| A track | refers to a file, and must. It has its own cues, loops and the like |
| A file in the library | has at least one track |
| Live and explicit | can each be filtered by |
| A file whose tags change | stays the same track |
| A track whose file is gone | goes only when nothing of a person's is on it |

The rest here is a proposal.

## Behaviour

### The audio, and the track on it

**The audio finds the sound. The track's uid finds the cues, the plays and the places in lists.** So one
audio may have several tracks, and nothing that finds a file by its audio may take that for the track.

| | File | Track |
|---|---|---|
| Known by | its folder or drive and its path | a uid, 64 random bits, the same in every library it is copied to |
| One audio in two files | two files | two tracks, each with its own cues, under one song |
| One file, two tracks | | a person makes the second. It begins with a copy of the first's texts, cues, loops, grid, sections and sampler, and from then on each goes its own way |
| Moved or renamed | its path changes | nothing changes |
| Retagged | its texts are read again | the file's [own track](scan.md#a-files-own-track) takes the new texts, but for [what a person set](scan.md#what-is-a-persons) |
| Other audio put at its path | another file | its file is gone ([scan.md](scan.md#a-file-that-is-gone)) |
| A person leaves a file out of the library | its row says so, so that no scan brings it back | its tracks go, after a yes that names what is lost. To remove a file's last track is to leave the file out, and is asked as that |

A track that plays may take its sound from any file of the same audio, as the [track
cache](track-cache.md) does. Its cues stay the track's.

A file that no deck plays [has a track too](scan.md#a-files-own-track), shown with the reason. A desktop may convert it.

### The same file met in a second place

A file with audio that is known is found. The first row that holds says what its tracks are:

| | Its tracks are |
|---|---|
| 1. The desktop put it there, its rows written or [still to be](drive-copy.md) | those of the file it was copied from, by their uids, with their cues, versions and song |
| 2. In the same library a file of that audio is gone | those of the one that is gone: it moved ([which, of several](scan.md#which-file-is-which)) |
| 3. It is on a drive of this computer's library, and the desktop scans it | all the tracks of the computer's file of that audio, where none of them is on the drive yet |
| 4. Any other | one of its own, under the same song. Its cues are those in its own tags |

A drive is of this computer's library when it is tied to it, or when a person says so as they ask for a scan, which lasts until they say otherwise. A
guest's drive is not, whatever was copied there, and gets no cue from here but with a track that was sent.

Where the computer has several files of that audio, it is the one that says the same in its tags; of those, the one with the same file name; if that leaves none or
several, row 4. Where the drive has several and the computer one, [the same order](scan.md#which-file-is-which) chooses which of them gets the tracks, and the others are by row 4.

**A track made before the computer met it**, on a drive scanned in recovery: when the desktop next has the drive and row 3 would hold, a track with nothing
of a person's but plays becomes the computer's. Its plays move to the computer's track, and the drive's lists and prepare playlist name that one from then on,
in the same change. A track with more of a person's on it stays as it is, under the same song.

So a cue crosses from one file to another only on a drive of the same library, or when a file is gone. A person can copy cues from one track of a
song to another, as an act of its own.

### Live and explicit

Each is unknown, no or yes, on the track.

| | Read from | |
|---|---|---|
| Explicit | the advisory value that stores write (`ITUNESADVISORY`), and the version words "Explicit" or "Clean" in the title | |
| Live | the release's type where a tagger wrote one (`RELEASETYPE`, `MusicBrainz Album Type`), and the version words "Live" or "Live at …" in the title, [in brackets or after a dash at its end](songs.md), as "Live" is a word in titles | |
| By hand | wins over both, and stays | |

The names of these tags and their values are to be checked against files of several stores before the reader
is written.

| A filter | Shows |
|---|---|
| Hide explicit | every track but those that are marked explicit. Unknown is shown, and marked as unknown while this filter is on |
| Clean only | those marked clean, and so none that is unknown |
| Hide live | every track but those marked live |
| Live only | those marked live |

One of the first two, and one of the last two, can be on at once.

### A drive with no library

The player plays from it, and browses it by folder. It makes no library and formats nothing: both are done
[in recovery](drive-library.md), and a library can be made on the desktop too.

| | |
|---|---|
| A list's entry for a file on it | has a source and no `track`. The drive is known by its volume, so the entry is found again after a pull |
| Its cues and grid | those in the file's tags. What is set on a deck is not kept |
| Its plays | are counted nowhere |
| A prepare playlist on it | can be made: it is [a file of its own](profile-files.md) and needs no library |
| When a library is made later | the drive's holder gives each entry the uid of the track that the scan made for its file, if the path and the length still agree. The list's revision moves once |
| A new uid for the drive | the volume id still matches, as [which drive it is](library.md#2-which-drive-it-is) says |

What the player says, where the library's lists, its sorts and its search would be: that this drive has no library,
that it is browsed by folder, and that one is made in the maintenance menu or on the desktop. It is on the
drive's page and in those sections, never in front of a deck. On a drive whose [first scan did not
end](drive-library.md) it says that the library is not finished, and the same two places.

A file with no row on a drive that has a library, put there by another program since, is shown in its folder by its name
and can be browsed there, played and listed as above. It is not in the library's lists or its search until the next scan, in recovery or on the desktop.

## Limits and budgets

None beside [the tables'](tables.md).

## How it is checked

By tests, written first:

- each filter over unknown, no and yes
- each row of "the same file met in a second place", several files on either side, a guest's drive, and one a file was sent to

## Open

| Open | Decides it |
|---|---|
| The names of the tags for live and explicit, and their values | files of several stores |
