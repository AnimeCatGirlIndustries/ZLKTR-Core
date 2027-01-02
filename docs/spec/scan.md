# The scan: how a library learns what is on a disk

**Nothing of it is built but [reading one file](import.md).** One rule in Core for everyone who scans: the
application over its own folders, the application over a drive in the Mac, and recovery over a drive in the
player. What the rows mean is [tracks.md](tracks.md).

Decided: a scan compares each file's last modified time with the database and opens what is new or changed. It can be
done in the application too, and a file that the application copied to a drive needs none. Making a library and
formatting, on the player, are done in recovery, and the running player never scans. The rest is proposed.

## Who scans

| | Scans | When |
|---|---|---|
| The application | its folders | when one is added, at a start, when a disk comes back, and on asking |
| | a drive in the Mac that has a library of ours | when it is put in, if it is tied to this desktop; any other when a person asks |
| Recovery | the drive a person chose | on [that row of its menu](#a-library-made-on-a-drive), and after a format that they asked for there |
| The running player | nothing, ever | it browses by folder, and plays, what a scan has not seen |

One program holds a drive at a time, so two never scan it at once.

## What is compared

A file is **unchanged** when its path, its length and its last modified time are those of its row, and the row was made by
the present reader (`file.reader`, a number raised when Core reads a file otherwise than before). It is not opened.

The time alone is not enough: some programs put the old time back after they write a tag. The length then mostly
differs. A file changed with both kept is not seen, and only a [full check](#a-full-check) finds it.

| The time | |
|---|---|
| The row holds | what the disk gives back once the file is finished, in milliseconds, never what was asked to be set |
| On a computer's own disk | compared as it is |
| On a drive | compared in steps of 10 ms, rounded down, as exFAT keeps it. The Mac rounds so (measured on a disk image, 2027-01-02), and the player's kernel by its source |
| Between the Mac and the player | the same moment. Each writes the offset from UTC that exFAT has room for, marked valid, and each reads it. By the kernel's source and the measurement on the Mac; one stick written on one and read on the other is not tried |
| Written by a program that leaves the offset out | the Mac takes the time for its own local time and the player for UTC, so the two differ by whole quarters of an hour, and by another number after the clocks change. The player's half is by its kernel's source; the Mac's is taken so and not tried |
| Before 1980 | exFAT has no such time. The row holds what the disk gives |

**A shift is not a change.** When at least 8 files (a first value) have their row's path and length, and times that differ from it by one
same number of whole quarters of an hour, at most 26 hours (the most that two zones differ by), those files are unchanged, and their rows stay as they
are. Fewer are read: it costs 2 s. This is known before any file is opened, as the walk comes first.

## The scan, in order

| | Step | Opens |
|---|---|---|
| 1 | **Walk** every folder of the root, taking each audio file's name, length and time ([which names](import.md#interfaces)). Names that begin with a dot, links and folders of another volume are passed over | folders |
| 2 | **Compare** with the rows. What is left is files that are new, files that changed, and rows whose file is [gone](#a-file-that-is-gone) | nothing |
| 3 | **Pair** what moved without being changed: a row whose file is gone and a new file, when both have one name, length and time, no other of either has them, and the time is not the first that exFAT has, which a device with no clock gives to all it writes | nothing |
| 4 | **Read** each file that is left: its header, its tags, and three pieces of its audio for the [audio key](audio-key.md). One whose audio is that of another row that is gone or changed waits for step 5, and nothing of it is written yet. So does one at a known path that has other audio than its row, or none. Every other is settled at once | those |
| 5 | **Settle** the files that wait, by [one rule](#which-file-is-which), and then what is [gone](#a-file-that-is-gone) | those that moved and were retagged, again |

The count of files to open is known when step 4 begins. Before that, a scan can say only how many it has found.

| | |
|---|---|
| One transaction | at most 32 files or 5 s of reading (first values), and under the [cap](tables.md#changes-and-their-writers), with all that they change in their tracks. A row that would not change is not written, so a scan that finds nothing leaves the library's `rev` as it was |
| Stopped or pulled at any point | what was committed stands, nothing is gone but a row [whose path another took](#which-file-is-which), and the next scan does the rest. A file that waited is read again, as nothing was written of it. So the library ends as if the scan had never stopped |
| A file whose length or time is another after it was read than before | is not taken. What was known of it stays. It counts as one that failed |
| A file that cannot be read | is counted, named, and read at the next scan. What was known of it stays. It ends nothing |
| What is held in memory | a name, a length, a time and a mark for each file, at most 200,000 files, a first value; and for one that waits its audio and its facts. Past that the scan says so, adds no more, and lets nothing go |

### A file's own track

A file has one track that is its **own**, named in its row: the one a scan made for it, or the one that moved with it. It takes what
the file's tags say, its cues and its count of plays, and stands for the file in [its folder's list](tracks.md#lists). Any other track on the
file was made by a person, or came to it when [its own file went](#a-file-that-is-gone), and takes nothing from the tags.

| A file is read | Its own track |
|---|---|
| new | is made, with what the tags say. Tags that do not hold together give what they hold before the fault |
| changed, and its [facts](#what-the-tags-said) are those of its row | nothing of the track changes. The row takes what else is new of the file, its `skip` among it |
| changed, and its facts are others | a retag: the track takes the new texts and the file's cues, but for what a person set. Points from tags are [put under the track's `skip`](library.md#1-when-two-files-hold-the-same-audio) as they are taken, and may be stored below 0 |
| read by another reader than its row's, whether or not it changed | its facts cannot be compared with the row's. It takes what the new reader reads only if the track's own `facts` were the row's, so that its texts are of this file. Texts that came from elsewhere, such as an edit at home carried to a drive, stay. The row gets the new number either way |
| with tags that do not hold together | changes nothing. The row keeps its facts |

`track.facts` is the number of the tags its texts were taken from, and is never sent to another library.

**A file that no deck plays**, by its header or for want of audio, has a row with the word for it, and a track as any other,
which is shown with that word. It is not opened again until it changes. At a path that was known it has no audio to compare: unless the
file that was there is found elsewhere, the row and its tracks stay and say the word.

### Which file is which

One rule for every move, rename, swap and retag. For each audio: on one side the rows that have it and whose file is gone
or changed, on the other the files that have it and are new or changed. They are paired one to one, by the first of these that tells two apart:

1. the file lies at the row's own path. Not where it says the facts of another of these rows, whose own facts differ: two names were swapped
2. the file says the facts that the row has. Where the row is of another reader this says nothing
3. the file's name is the same
4. the longest end of their paths in common
5. the order of the rows, and of the paths as bytes

Then, for a file that lies at a row's path when neither has found another: **they are one still when the audio is as long in bytes, at the same
rate and [`skip`](library.md#1-when-two-files-hold-the-same-audio), and the file says the facts its row has, by the same reader, a title and an artist among them.** A program changed the sound in place, its loudness mostly, and every point still lies where it lay. The
row takes the new key. Anything else told otherwise, a clean version put over the explicit one or an instrumental of another album, makes it another file.

| | So |
|---|---|
| A file retagged or touched | keeps its row, by its path, with or without a copy made before that still says what the row has |
| Moved or renamed, its time kept | step 3 has found it unopened: a folder renamed with 4,000 files in it costs no more than the walk |
| Renamed, moved and retagged, or taken to another root | is read, and its audio pairs it |
| Two names swapped, of two songs | each audio is found under the other name |
| Two names swapped, of two copies of one song | each is known by what its tags say. Copies whose tags are the same too cannot be told apart, and each track stays at its path |
| Moved and copied at once | one file takes the row, and the others get tracks of their own |
| Another song put at a known path | no row of its audio is left for it: it is a new file, and the one that was there is gone |

A row that is paired keeps its tracks and takes the path, length, time and facts. Rows that trade paths do so in one transaction. Where more trade than one may hold, as in a folder numbered anew, the row whose path was taken is marked as gone in the same transaction, until its turn: a stop leaves it so, its track shown as missing, and the next scan finds its file by its audio.

One thing this cannot know: step 3 opens nothing, so another song with the same name, length and time to 10 ms as one that
went takes that one's tracks. A full check finds it.

### A file that is gone

A file is gone only when its folder was read to its end without it, or when a folder above was and the one below it was
not there. A folder that could not be read and a root that is away make nothing gone.

| A root | Is there when |
|---|---|
| on a volume with an id | the volume at its path has the id in the root's row, so an empty mount point is a root that is away. Asked again after each folder's listing, as a disk that drops out and comes back leaves folders that read as empty |
| a drive's own | the drive's library is open, asked again in the same way |
| on a volume with no id, such as some network shares | the walk met a file at a path, length and time that its rows had. Until it has, nothing there is gone |

What becomes of its tracks, once the walk of **every** root of the library has ended, no folder and no file failed, no root is
away, none was left out past the most a scan holds, and nothing has paired with it:

| | |
|---|---|
| Nothing on a track is a person's | the track goes, and the row with the last of them. Another library that has a file for it keeps it: what was let go here is no deletion by a person, and is not sent as one. Plays that it had from its file's tag and that another file of the audio tells too [pass to that one's track](tracks.md#songs) |
| Something is, and the library has another file of the same audio, not one left out | the track refers to that file from now on. Of several, the one that [the rule above](#which-file-is-which) puts first. Where that file's own track has nothing of a person's, it goes, and the one that came is the file's own, with its texts as they were. Else both are on the file. So a person who deletes a spare copy loses no cue, and a file that was moved while its disk was away has its track again |
| Something is, and there is none | the track stays, its file shown as missing. It can be found by hand, comes back when its audio does, and goes when a person removes it |

Until then all of them stay as missing. One file that can never be read keeps them so, which the application says by the file's name. Before a prepared drive's tracks go, its
[log](drive.md#the-drives-log-proposed) is read to its end and folded in, as a play in it keeps its track. A log that cannot be lets nothing go.

**A folder that a person takes out of the library** makes its files gone, and the same rule holds: tracks with nothing of theirs go,
and the others stay as missing and come back when their audio does, under a folder added later too. The folder's own row stays as long as a file's does. The application says first how many of each there are.
To remove those as well is a second act, with a yes of its own.

### What is a person's

| | Is theirs |
|---|---|
| A text, the version, live, explicit, a rating, a colour | when a person set it, to nothing as well. One bit a field (`edited`). A file read again changes only the others |
| A cue, a loop, the grid, [where a bar begins](library.md#what-is-found-in-a-tracks-audio) | when a person set, moved, named or cleared it (`origin`). One they cleared stays cleared. The cue point that a deck left is theirs, but does not count where a rule here or in [tracks.md](tracks.md#the-same-file-met-in-a-second-place) asks whether a track has anything of a person's ([points.md](points.md#on-the-decks)); a grid is made, moved or taken back, and never cleared. A file read again replaces its own and leaves theirs |
| [The sampler](samplers.md#what-names-one) it names | always: no file says one |
| A play | always. A count that a file told is not |
| A place in a list | in a list whose entries a person made or changed, and in a prepare playlist that the library's holder has. Not in one [worked out from a folder](tracks.md#lists), nor in a filter view |
| The song | when a person put the track there |
| A note, a tag of their own | always, when the library has them |

Cues that came in a file's tags go to the file's [own track](#a-files-own-track). A second track that a person made took a copy
when it was made, and all of that is the person's.

Whoever writes a tag into a file first compares its length and time with its row. Where they agree, the row is written anew with
the tag. Where they do not, somebody else changed the file since, and the row is left, so that the next scan reads it.

### What the tags said

`file.facts`: one number over what the file says of itself, XxHash64, seed 0, of each text with its field's
number and its length, the version and whether it says explicit, clean or live, the rating, the tempo, each point, the grid, and the picture's kind, length and first 64 KiB. Not the
count of plays, which a library writes into files, and not the values a gain tool writes. It tells a retag from a file that was only touched, and [which of
several files of one audio is which](#which-file-is-which). It is fixed with vectors, as the audio key is.

### A converted file

A file in the [page form](audio-form.md) says in its mark which audio it was made from ([library.md](library.md#1-when-two-files-hold-the-same-audio)).
Its audio is its source's. Its texts may be cut short, so they make a new track and change nothing of one that is there, which
keeps its count and its rating too. `quality` is never taken from it: the encoding is its source's, and unknown where the source is not in the library. Its
row has the length and time of the converted file, and the source's rate and frames as its mark gives them, so that the row and the mark are equal, as a deck asks. A row's
version is compared with the file's stamp, and a mark only with another mark, whole.

## A full check

A person asks for it, in the application or in recovery. Every file is opened as if it were new, its audio key made again and compared, so it trusts no time
and no length, and takes as long as a first scan. It changes nothing of a person's. A file whose audio turns out to be another than its row's is settled as a changed one. It does not read the whole audio: damage between the three
pieces is not seen.

One that is stopped goes on where it was: the library's `meta` has the check's number, and each file's row the number of the check that last
opened it, written with no new `rev`. The next full check goes on with that number until it has ended, and a check after that begins a new one.

## How long

For a flash drive in the player. **Worked out, none of it measured as a scan**, from [the readings](library.md#8-measured): 65 ms to read a folder,
20 to 30 ms to reach a place, 19.5 MiB a second.

| | 4,000 files in 500 folders | 44,000 files in 5,500 folders |
|---|---|---|
| The first scan, or a full check, at 0.15 to 0.25 s a file | 10 to 17 minutes | 2 to 3 hours |
| Writing what it found, by the [readings](library.md#8-measured) of other writes: 0.2 s a transaction, and a stall of 1 to 6 s each 25 to 30. At least: those writes were smaller | 1 minute more | 7 to 12 minutes more |
| An MP3 that does not say its length is read whole | 5 minutes of music: 0.6 s more. An hour: 7 s | the same |
| Nothing changed: the walk, and reading the rows | about half a minute | about 6 minutes |
| Each file that is new or changed | 0.15 to 0.25 s more | the same |
| A folder renamed, with its files' times kept | as with nothing changed | the same |

Eight files a folder is a guess at how music is kept, and the time for an unchanged drive goes with the folders and not with the
files. One folder of some thousand files is slower than this by an amount not known.

Measured, on a computer and not on a drive: the application's scan over 50,000 small made files on an external disk took 10 s at first and 0.1 s
with nothing changed, without audio keys (`zlktr-desktop`, `docs/spec/library.md`).

## Files the application copies to a drive

The application knows the track already, so the drive needs no scan: the file goes over with its time, and the rows are written with it.

| | Step |
|---|---|
| 1 | The note, the folders and the bytes, as [a file added to a drive](drive.md#a-tracks-file-added-to-a-drive-proposed) has it |
| 2 | After the last byte the source's time is set, and then the last sync. Only the bytes and the time are written, no extended attributes, which macOS would put in a second file |
| 3 | It is checked: the source's length and time are asked again, and must be those of its row when it was opened and now. They are not: the copy is removed by its note, the source is scanned, and the copy made again. Then the copy: its length, and its audio key from three reads that pass over the system's cache. It differs: the file is removed by its note, and the person told. Comparing every byte is a choice, and takes as long again as the copy |
| | Past the cache on macOS: the pages are let go by `msync` with `MS_INVALIDATE` over a mapping of the file, and then read with `F_NOCACHE`. `F_NOCACHE` alone gave the old bytes (measured on an exFAT disk image, 2027-01-02; no stick is tried). A stick may still answer from a memory of its own |
| 4 | The file's length and time are asked of the drive. They go into the row, whatever the source's were |
| 5 | The note is removed and its folder synced |
| 6 | The rows, for a few files at once: the file, its tracks with their uids, cues, grid, sections and version, the song, and the entries of the lists that were asked for |

| Pulled | On the drive | Then |
|---|---|---|
| before 5 | a note, and a file that may be unfinished | the file is removed by [the note's rule](drive.md#a-tracks-file-added-to-a-drive-proposed). It has no row |
| between 5 and 6 | whole files with no row | the next scan finds them as new. The application that sent them gives them [the tracks they were copied from](tracks.md#the-same-file-met-in-a-second-place). In recovery they get tracks of their own, until that application has the drive again |
| after 6 | the files and their rows | they are unchanged at the next scan |

So no row is ever without its file. Until step 6 is done the application keeps, in [its own library](tables.md#to-settle-before-the-tables-are-fixed), which files it is putting on which drive. When the drive is back it writes the
rows of those that arrived whole, known by their paths, lengths and audio, before it scans.

**Taking a file off a drive** leaves a note first too, one that says it is a removal. The drive's log is folded in, then the rows go, then the file, then the note.
Whoever next holds the library to write it, which a running player never does, finds the note and does what is left, in the same order. The player leaves the note and the file alone. So no file that was taken off comes back as new.

| Where the drive already has that audio | |
|---|---|
| in the form that is to be sent | nothing is copied. The tracks sent refer to that file. Its own track goes as it would for [one that comes back](#a-file-that-is-gone) |
| as it is, and a converted copy is sent | the tracks refer to the converted one from then on. The file they leave gets a track of its own, under the same song, as any copy has |

A converted copy has its own length and its source's time.

### Files copied by another program

Finder, or anything else. They have no rows. Until the next scan the player shows them [in their folders](tracks.md#a-drive-with-no-library) and plays
them, and they are in none of the library's lists. A file copied over another of the same name is seen by its length or its time.
Many such programs leave a file beginning `._` beside each, which is passed over.

## A library made on a drive

Decided: on the player this is done in recovery. It is a row of the maintenance menu, and follows a format by itself. In the
application it is done with the drive in the Mac. The drive's files are kept. The menu, its question and the format are
`zlktr-xz`'s and `zlktr-tools`'.

| | |
|---|---|
| **Mark**, seconds | `.zlktr/` is made, and [`drive.conf`](drive.md#what-a-drive-holds) written whole: the drive's uid, the layout's version and what made it. One that is there and can be read stays as it is. One of a newer layout is refused |
| **Fill** | the scan above, into an empty library. At its end the [track store](store.md) is written and named and the drive's [log](drive.md#the-drives-log-proposed) made, and only then does the drive have a library to show. So plays are kept on a drive that no computer has seen |
| Stopped, pulled, or the power lost | the rows that were committed stand. The player browses the drive by folder, and says that its library is not finished. The same row, or the application, goes on from there |
| On a drive whose library is whole | brings it up to date: the log folded in, the scan, as ever, and a new store |
| On an empty drive | takes seconds |

What a program that does it is held to, by recovery:

| | |
|---|---|
| Given | the socket, and `--expect` with the identity of the drive that the person said yes to, as `zlktr-xz`'s maintenance spec has it. Another drive, or the same one put in again since, is refused. Mark and fill are given one identity, and after a format the one that its last line names, so mark changes nothing that the identity is made of |
| A full check | is asked for by `--full` |
| For | a drive that is exFAT. Any other is offered a format instead |
| Refuses, with nothing changed | a system that is not recovery, by `recovery` on the kernel's command line; the unit's lock held by another; a drive that is mounted already; one that takes no writes |
| Holds | the unit's lock while it runs |
| Mounts | the drive itself, from the socket, under `/run/stick/`, after it has worked out the identity. It lets go at its end and when it is stopped, and the supervisor of what is left |
| Says | the files found, with no total, while it walks; then files done of files, and how many could not be read. In a file that takes long, how much of it is read. A line at most four times a second and at least every 5 s, made by the work and not by a timer, and the same to `/run/zlktr-tools.progress`. A single read that hangs says nothing, and the menu stops a program whose line has not changed for 5 minutes |
| A read that fails | ends that file: none is asked for twice in a row, as one on a failing stick can take about 3 minutes (worked out) |
| Told to stop | ends after the read it is at, with what is committed whole |
| Ends with | 0 done, 1 refused with nothing changed, 2 stopped or failed on the way. A reason has at most 56 characters |

What SQLite and the store's writer add to recovery's image is not measured. The images are 3.9 MB today (`xz-uboot`, `docs/architecture.md`) in slots of 10 MiB.

## Tests, written first

Over made files, a made tree in memory and a database in memory. None reads a person's collection.

| | |
|---|---|
| Unchanged | "a scan that finds nothing changed opens nothing and writes nothing"; "a file is read when its length, its time by 10 ms, its path or the reader differs"; "a row of 9 ms more is unchanged on a drive and changed on a disk"; "a file changed with both kept is found by a full check alone" |
| A shift | "every file an hour off opens nothing", for each quarter of an hour up to 26 hours and each way; "seven are read"; "a retag among them is read"; "two shifts on one drive" |
| Moved | "a folder renamed opens nothing"; "a file renamed, moved, swapped with another, or taken to another root keeps its tracks"; "two with one name, length and time are read and not guessed"; "three gone and three new of one audio pair by their tags, then names", in every order; "two copies of one song that swap names keep their own cues"; "copied, then the original retagged: the original keeps its cues"; "every frame's gain changed in place keeps the track, and moved as well does not"; "a folder of 300 numbered anew, stopped at each write"; "files stamped 1 January 1980 are read" |
| Changed | "a retag changes each field but those a person set", over every field; "a file's cues are replaced and a person's stay, a cleared one too"; "tags that do not hold together change nothing"; "other audio at a known path leaves the track missing with its cues"; "a track whose texts came from elsewhere keeps them through a touch, a full check and a raised reader"; "a file that became unplayable keeps its track, and gives it back when the song is found elsewhere, stopped between or not"; "each point lies on the same sound after the encoder's frame is written anew, after the track went to another file, on a drive's older copy and on a converted one"; "encoded again at one length is the same track under the same `skip` and a new one under another"; "a clean version put over the explicit one is another file"; "a title that a person set, and a gain tool after it" |
| Copies | "each copy has a track, with the cues of its own tags, under one song"; "a copy found later changes nothing of the first" |
| Gone | "a file is gone only when its folder was read to its end", the scan stopped after each read in turn; "a root away, an empty mount point, a folder that fails: nothing is gone"; "a volume pulled after any listing, and put back before the next: nothing is gone" |
| Let go | "a track with nothing of a person's goes, with each other thing it stays", one test a kind; "a deleted copy's cues go on with the file that is left"; "nothing goes while a root is away, after one file that failed, or past the most a scan holds"; "a folder taken out and its files added under another keeps every cue"; "a file moved off a disk that was away has one track when it is back"; "a log that is not folded in lets nothing go" |
| Stopped | "stopped after any read or write, the next scan ends as one never stopped", over a tree where files moved, were renamed and were swapped |
| Copied | "pulled after any step there is no row without its file"; "a file copied with its rows is unchanged at the next scan, on the Mac's rule and on the player's"; "one pulled before its rows becomes the tracks it came from"; "a source changed while it is copied is not taken"; "a file taken off, pulled after any step, is off" |
| A library made | "stopped after any write and begun again, the library is the same"; "a whole library is only brought up to date"; "a second drive in the socket is refused" |
| All of it | "whatever is done to a tree, every track is where a plain model says": changed at random and scanned, with scans stopped, roots away and folders failing, the seed printed |

On the unit, with the owner's leave for the drive: one drive written by the Mac and read by the player, and the other way, each file's
time the same; the first scan and the second of 4,000 made files, timed.
