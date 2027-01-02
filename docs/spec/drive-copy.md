# Files copied to a drive

Status: Proposed.
Source: none yet.

The desktop copies a track's file to a drive and writes its rows with it. It knows the track already, so the drive needs no [scan](scan.md) after it: that is decided, and the rest is a proposal.

## Implements

None.

## Interfaces

None yet: the writer of the drive's files is the desktop's, and the rows are written through [the tables](tables.md).

## Behaviour

### A file put on a drive

| | Step |
|---|---|
| 1 | The note, the folders and the bytes, as [a file added to a drive](drive.md#a-tracks-file-added-to-a-drive-proposed) has it |
| 2 | After the last byte the source's time is set, and then the last sync. Only the bytes and the time are written, no extended attributes, which macOS would put in a second file |
| 3 | It is checked: the source's length and time are asked again, and must be those of its row when it was opened and now. They are not: the copy is removed by its note, the source is scanned, and the copy made again. Then the copy: its length, and its audio key from three reads that pass over the system's cache. It differs: the file is removed by its note, and the person told. This does not prove a copy whole, as a fault between the three pieces passes it ([the fingerprint](../../../docs/specs/audio/fingerprint.md)), and that is accepted. Comparing every byte is a choice, and takes as long again as the copy |
| | Past the cache on macOS: the pages are let go by `msync` with `MS_INVALIDATE` over a mapping of the file, and then read with `F_NOCACHE`. `F_NOCACHE` alone gave the old bytes (measured on an exFAT disk image, 2027-01-02; no drive is tried). A drive may still answer from a memory of its own |
| 4 | The file's length and time are asked of the drive. They go into the row, whatever the source's were |
| 5 | The note is removed and its folder synced |
| 6 | The rows, for a few files at once: the file, its tracks with their uids, cues, grid, sections and version, the song, and the entries of the lists that were asked for |

| Pulled | On the drive | Then |
|---|---|---|
| before 5 | a note, and a file that may be unfinished | the file is removed by [the note's rule](drive.md#a-tracks-file-added-to-a-drive-proposed). It has no row |
| between 5 and 6 | whole files with no row | the next scan finds them as new. The desktop that sent them gives them [the tracks they were copied from](tracks.md#the-same-file-met-in-a-second-place). In recovery they get tracks of their own, until that desktop has the drive again |
| after 6 | the files and their rows | they are unchanged at the next scan |

So no row is ever without its file. Until step 6 is done the desktop keeps, in [its own library](tables.md#to-settle-before-the-tables-are-fixed), which files it is putting on which drive. When the drive is back it writes the
rows of those that arrived whole, known by their paths, lengths and audio, before it scans.

| Where the drive already has that audio | |
|---|---|
| in the form that is to be sent | nothing is copied. The tracks sent refer to that file. Its own track goes as it would for [one that comes back](scan.md#a-file-that-is-gone) |
| as it is, and a converted copy is sent | the tracks refer to the converted one from then on. The file they leave gets a track of its own, under the same song, as any copy has |

A converted copy has its own length and its source's time.

### A file taken off

A note is left first here too, one that says it is a removal. The drive's log is folded in, then the rows go, then the file, then the note.
Whoever next holds the library to write it, which a running player never does, finds the note and does what is left, in the same order. The player leaves the note and the file alone. So no file that was taken off comes back as new.

## Limits and budgets

None beside [the tables'](tables.md#changes-and-their-writers).

## How it is checked

By tests, written first: "pulled after any step there is no row without its file"; "a file copied with its rows is unchanged at the next scan, on the Mac's rule and on the player's"; "one pulled before its rows becomes the tracks it came from"; "a source changed while it is copied is not taken"; "a file taken off, pulled after any step, is off".

## Open

| Open | Decides it |
|---|---|
| Whether a drive answers a check from a memory of its own | a copy read back from a drive, with it unplugged between |
