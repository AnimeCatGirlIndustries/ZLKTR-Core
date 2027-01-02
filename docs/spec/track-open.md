# Which file a reference opens

Status: Proposed.
Source: none yet.

A deck is given [a reference to a track](track-reference.md), and finds the file to play: the track's own, or another of the same sound.

## Implements

None: the definition of [a load](../../../docs/specs/deck/load.md) has one file, the one that was chosen.

## Interfaces

None yet.

## Behaviour

The first of these that can be opened is taken:

1. by `track`: the file that a library which is open here says the track has now, when that file is on a drive in the player. The library of the source's
   drive is asked first, then the profile's own. The file is as its row has it in length and time, or else its audio is checked against the row's: [three reads of 64 KiB at the most](library.md#1-when-two-files-hold-the-same-audio), by the thread that loads and in the time of the load, so that a press is answered before it
2. the source, at its path and length, on a drive in the player
3. the copy, at its path and length
4. any file on a drive in the player with the same `audio`
5. from the desktop that serves the source's library: the file it has for `track` now, else the source at its path and length

| A step | Then |
|---|---|
| finds nothing, or no device to ask | the next |
| finds a file of another length, other audio, or one no deck plays | the next. Where none is left, the first such reason is what the screen says |
| finds the file, and a read of it fails | the load ends there and says so. More files on a failing drive only take longer |

**It is done once for a load:** when the track is read ahead, or at the press where it was not. The file it gave is kept with the track in memory, so a drive
put in meanwhile changes nothing for it. It is done again only when the entry changes, or when the file's drive leaves before the track is whole in memory and it is not yet
loaded. What is in memory is known by the file that was opened, its drive, path, length and stamp, and by its audio ([the cache's key](track-cache.md#the-key)), and never by the
reference: two entries that open one file share it, and what is kept of a file at another stamp is used for it only once its audio is found to be the same.

### What is the track's

| | |
|---|---|
| Its cues, loops and grid | are the track's, by `track`, from the library that answered in step 1, else from the profile's, moved by [the track's `skip` less the opened file's](library.md#1-when-two-files-hold-the-same-audio). With no library that knows it: those in the tags of the file that was opened. Which beats and which bars that gives, with what was found in the audio of the file that was opened, is [the library's rule](library.md#what-is-found-in-a-tracks-audio) |
| Its plays | are counted for `track`, in one library: that of the drive the file was opened from, if it has the track; else the one the file is served from, if it has; else the profile's. With none that has it, nowhere |
| The library knows the track, and its file is gone | steps 3 and 4 still find the sound |
| No `track` in the entry | the track is the file's: [below](tracks.md#a-drive-with-no-library) |
| The track was deleted there | the entry stays and is shown as missing. Steps 2 to 5 are not for it |
| Another file now lies at the path | it is refused by its length, or by its audio where the reference has one. Another stamp alone refuses nothing. One of the same length, where no audio is known to compare, is not seen |

### An entry of a list

| | |
|---|---|
| Is | a uid, 64 random bits drawn by whoever adds it; its place's id; [a reference to a track](track-reference.md); a title and an artist to show, at most 128 and 96 bytes |
| Names | a track on a drive, or one that a desktop serves, whose path is then `<root>/<path>` under its library's `audio/` |
| May name beside it | the drive's own copy of a served file, by its path, length and stamp on the drive. The desktop writes it with the drive in the Mac, when a person has put the file there or it has matched the two. So a track added on the desktop while the drive is in a player names the served file alone until then |
| Is refused | when its file is neither on a drive in the player nor served by the desktop. A desktop takes one on a drive that it cannot see unchecked |
| Whose track or file has gone | stays, and is shown as missing |

Another stamp alone refuses no file: what that lets
through is a file changed in place at the same length, such as edited tags.

The file is chosen when the track is read ahead, and not at the press: an audio key is checked by at most three
reads of 64 KiB. It is fixed when the load begins. A link that drops during a long track does not go over to
the drive's copy, since a converted file is not shown to line up with it, frame for frame. A play counts for
the track that the entry names.

## Limits and budgets

None beside the three reads.

## How it is checked

By tests, written first:

- a reference: each step of the load with each part absent, and each failing by a read, by a length and by its audio; a track deleted; another file at the path, of the same length and of another; a drive put in after it was read ahead

## Open

| Open | Decides it |
|---|---|
| Steps 1 and 4 need the library's tables, and 4 an audio key in the reference. Until then a reference has a source alone and is opened by 2, 3 and 5. | those tables, and [the scan](scan.md) |
