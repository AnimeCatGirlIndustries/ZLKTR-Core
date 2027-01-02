# The track cache (proposed)

Nothing here is built. As it lands it replaces [deck-transport.md](deck-transport.md)'s "The
residents" and the order of reads in its "The shuttle", and zlktr-xz's lanes and shares (its
arena.md and files.md). The shuttle's writes, its measurements and its one owner for both jacks
stay as they are there. When two files hold one audio, which drive a file is on and how much of it is here are in
[library.md](library.md), and what a track is in [tracks.md](tracks.md). Two tracks may be on one audio, so what is
kept here by the audio is only what follows from the audio.

Settled by the owner on 2027-01-01: one cache for tracks of every length, keyed by the track's audio;
release by rules, not only when room is needed; a pulled stick's track plays on and is filled when
the stick comes back; a long track is a window, with its cue points and loops outside it.

An hour stays the longest track a deck takes, as today.

Still the owner's to answer, and written here as proposed ([questions 1 to 4 and
6](library.md#questions-for-the-owner)): time mode (need 5), when a list is left (R3), one track
from two sticks (the key), silence in a part not here, and a stick copied whole.

## Why

Today the deck's audio memory is divided by deck. A page belongs to a deck's lane, and nothing
says which track it is of. So one track on both decks is read, converted and stored twice; a
track loaded again is read again; and a long track has a way of its own.

## The design

1. **One entry a track.** An entry is one media's audio in memory, read from one form of its file
   ([below](#the-key)), with what is made once from it: its overview, its [detail rows](#the-rows-whole),
   its [spectrogram](spectrogram.md), its analysed grid, where its decoding can resume, and its [coverage](library.md#3-how-much-of-it-is-here).
   It names no deck and no track: stored points, a grid that a person set and the picture are
   the track's, and a deck takes them from the track it loads.
2. **Holders.** A deck holds the track it plays and, while it loads another, that one too. It
   lets the old one go only when its own report names the new load, so the old track is never
   taken from under it. It also holds the tracks before and after in the list it follows. Any
   number of holders share one entry. A deck's [sampler](samplers.md#in-memory) is a holder too.
3. **Needs.** Each holder says which parts it needs, and how soon. The cache reads what is
   needed soonest, and gives up what is needed least. A short track and a long one go by the
   same rule: the whole of a short one fits.
4. **One writer.** The disk thread alone opens, fills and drops. A deck only reads, and never
   waits.

## The key

An entry's key is its [media](library.md#1-when-two-files-hold-the-same-audio), an MP3's frames and the samples left out at its start (`skip`), and the file's
**form**: as it is, or converted by a desktop, and then by which version of the converter, since
another version makes other bytes. The same file on two sticks is one entry, and so is one a
desktop serves as it is. A file and its converted copy are one media and two entries: an entry
filled from both would click where they join if they were one frame apart. They become one when a
test shows, for every kind of file, the same frames at the same places from either: the same delay
skipped at the start, the same rate conversion, the same length.

An entry also keeps the files it is known to be in, up to 4: drive or desktop, path, length and
time. That holds while the drive or desktop stays. After it has been away, a file's key is checked
once more before the file is used. Of a converted file its mark is checked, for the source's key,
rate, `skip` and frames and the converter's version; the rest of the mark may differ, as it does when only
the tags were written, and the file is read by the places its own mark gives.

What is asked at a load, the first that answers:

| | Asks | Reads |
|---|---|---|
| 1 | is this file, unchanged, one an entry is known to be in, its drive or desktop not away since? | no audio: a `stat`, a new file operation. On a desktop an open can convert the whole file; a `stat` does not |
| 2 | does the library's row for this file, unchanged, name the key? | no audio |
| 3 | does a converted file's mark name its source's key? | its first 92 bytes ([the mark](library.md#what-changes-elsewhere)) |
| 4 | has any entry audio of this length in bytes, at this rate? If not, it is a new track: the load begins at once | its header, and for an MP3 or a FLAC up to three short reads at its end |
| 5 | one has: the key is made now and compared, and that entry's too if it is not made yet; one with no key whose source has gone is taken for another track | three pieces of 64 KiB, about 70 to 100 ms on a stick, worked out |

A new track's key is made as soon as the first 2 s from its start are in memory, before the rest
is read. A track whose source goes before that has no key, and is not filled: there is nothing to
check another file against.

## What belongs to whom

| The entry's | Each deck's own |
|---|---|
| pages, coverage, overview, detail rows, spectrogram, the analysed grid | the track it loaded, with that track's grid and picture; position, tempo, cue point, loop, play count, the place in the rows |

The track's points are one set for both decks, which the player's program has ([points.md](points.md#on-the-decks)). Today each deck has its own, and a point set on one does not show on the other. A load clears what the deck changed, as
today. Later (step 5 below) a deck's changes stay with its track while the track is in memory:
loaded again, its position starts over and the changes stay. They are lost when the track
leaves memory, until the library writes them.

A deck is given two numbers: a handle, to read pages by, and its own load number, one more at
every load. The second is what says "a new track": the same track loaded again on the deck that
holds it starts over, though the handle is the same.

## The rows, whole

A track's detail rows stay with its entry for the whole track, so that a jump, a loop or a second deck makes none of them unknown again.

| | |
|---|---|
| A row | four bytes, [200 a second](waveform-sizes.md#what-is-kept), both channels together ([model.md](model.md#waveforms)). The rows alone are kept in the pages, under a form number |
| Where | in the arena's own pages of 24,576 bytes, each 30.72 s of rows: 10 for five minutes, 118 for an hour |
| How long | as long as the entry is held. They are never given up for audio. A warm track, which nobody holds, loses them as it does its audio. With eight entries of an hour held they are 944 pages, 88 s of audio, counted when the program is built beside needs 1 to 3 |
| Which are known | a bit for each 16 rows, and a count that moves with each change. A reader of a page that went finds it by the page's generation, [as for audio](#reading-without-waiting) |
| From a drive | read before the audio past a deck's first 2 s, first round the playhead: a block of 4 KiB is 5.12 s. A neighbour's are read only for the parts that its need 3 reads |
| The lane's sizes | all [from the rows, as they are drawn](waveform-sizes.md#which-one-each-place-draws). Nothing more is kept |

## What is read first

The needs, soonest first. Reading goes down this list, and giving up goes up it, within a need as
well as between them.

| | Need | Length |
|---|---|---|
| 1 | Where a deck is heard: the playhead, the way it is going, and with slip the place underneath. Then the start of a track being loaded. A playing deck before a stopped one, then the one with less in memory ahead of it | 2 s each |
| 2 | What a deck can jump to on the track it plays or loads: the cue point, hot cues, the loop it has, set or played, stored loops and [stored cue points](points.md#stored-cue-points), wherever they lie. Each deck's own | 30 s from the cue; 15 s around each of at most 8 hot cues and that loop; 5 s at each of at most 8 stored loops and 8 stored cue points, half a second of it before the start, for a hand that pulls back. To those two only CALL goes, and it stops the deck there, so those 5 s are heard while what follows is read. A pad that played a stored loop at once would need 15 s for it. Today a stored loop has 15 s |
| 3 | The tracks before and after: start, cue point, hot cues, stored loops and stored cue points, in that order | 5 s each, 60 s a track at most |
| 3a | [The samplers](samplers.md#in-memory) of both decks: each file whole | 32 MiB a deck, and as much again while an old one is in use |
| 4 | Of the track a deck plays: a minute behind the playhead, or a quarter of its deck's share where that is less, then ahead, nearest first. In reverse, ahead is backwards | to its end |
| 5 | The next track, past its 5 s: while time mode shows time remaining, and in a playing track's last 2 minutes | all of it |
| 6 | Of the track a deck plays: what is further behind, nearest first. Its [spectrogram](spectrogram.md#in-memory) comes before this, and may take these pages | to its start |
| 7 | A warm track: held by nobody, not yet released | never read, only kept |

- Time mode is whether the screen shows the time played or the time remaining. Its key does nothing
  today.
- A long track's need 5 begins when all that is ahead of the playhead fits. What is further behind
  then makes room for it.
- Each deck has half of the memory that needs 1 to 3a leave. What it does not use, the other deck may,
  and gives back when asked. Two decks on one track have both halves for it.
- A FLAC or an MP3 is decoded once from its start before a part far into it can be read alone.
  That first pass makes the overview, and keeps of its pages what the needs ask. Each page made
  notes the point its decoding resumes from.
- The first pass can stop part way, at a pull, and go on later. The page after the last one made has
  no point yet, so decoding begins again from the last point there is and makes that page again.
  The overview and the waveform's rows are built in order, so their half-made state stays with the
  entry. This is new: today a page is read again only once the pass is complete.
- Needs 1 to 3 always fit, with both decks loading and every point set: 20 min 19 s of the 33 min
  49 s at most, and 22 min 9 s with the rows of every entry held and two spectrograms, 22 min 31 s with those at [50 steps a second](spectrogram.md). That is checked when the program is built. So they are never given up.
- Need 3a is never given up either, while a deck has the sampler. At their most, with old files in use, both decks' take 8 min 27 s, and fit beside needs 1 to 3.
- Needs 1 to 3 are met as soon as they change. The window of need 4 is moved two minutes at a
  time, as now, or by half of it where it is shorter than four, so a file is not opened again for every page.

## When a track is released

| | When | Then |
|---|---|---|
| R1 | TRACK SEARCH back or forward has moved a deck in its list | the track it left becomes its neighbour and stays held. The neighbour that is now two away is let go: warm |
| R2 | Nothing uses a track: no deck, and it is no neighbour | warm, while a deck still follows a list it is kept for. So going back along a list is at once |
| R3 | A deck has left its playlist, album or folder | that list's neighbours, and its warm tracks, are dropped at once, unless the other deck holds them or follows a list they are kept for |
| R4 | A track is let go, and no deck follows any list it is kept for | dropped at once |
| R5 | A page is needed and none is free | pages go in this order: warm tracks, the one let go longest ago first; then needs 6, 5 and 4, each from its far end, and from the deck that is over its half first. A deck within its half gives up nothing to the other deck's needs 4 to 6. Only ever for a page needed more. The rows of a held track, and a [spectrogram](spectrogram.md#in-memory) once it is held, are never given up |
| R6 | All entries are in use | the warm track let go longest ago is dropped |
| R7 | The unit itself is short of memory | the pages already free are given back to the system first. Only if it is still short are warm tracks dropped, the one let go longest ago first, and theirs given back. Begins under 64 MiB available, ends over 96: first values, to be measured |
| R8 | The stick or desktop goes | what a deck plays stays. Its neighbours and warm tracks that can be had from nowhere else are dropped |

An entry is kept for the lists it was loaded from or is a neighbour in, which can be two or more.
It keeps each until no deck follows it. A play is reported for the file the deck loaded, whichever
file the entry was filled from.

In R1 and R3 a deck has moved, or left, when its own report names the new load, not when the load
is asked for. Until then it plays from the old list, and it keeps that list if the load is
refused.

A track dropped under R3 to R6 puts its pages on the cache's free list, where the system still
counts them as used. Only R7 gives them back.

## A stick pulled, and put back

1. A deck's track plays on. It is **partial**: its coverage says which parts are here, and the
   deck, the library and the screen read the same coverage.
2. Nothing more is read. Its pages are given up by R5 alone, as any track's.
3. A stick is put back, or any other source of that media in the same form appears. The file is
   [found and its key checked](library.md#2-which-drive-it-is), and the missing parts are read,
   the soonest needed first. Decoding goes on from where it stopped.
4. A file whose key differs fills nothing.

## Memory

The arena stays 512 MiB: 21,845 pages of 93 ms, 33 min 49 s of audio.

| In memory | Whole, or the window round each playhead |
|---|---|
| One track alone | whole to 33 min 49 s |
| Two different tracks | whole to 16 min 54 s each |
| Two different tracks, each with a track before and after | whole to 14 min 54 s each, and less while one is loading |
| Two one-hour tracks, each with a track before and after, every point set | 10 min 43 s each, and every cue, point and loop |
| One one-hour track on both decks, the same, with one set of points and each deck its own cue point and loop | 24 min 50 s shared between the two playheads, and every cue, point and loop of both |

These are the times of audio alone. The rows and the spectrograms lie in the same pages: at their most they take about 12 s from one track, 6 s from each of two, and
22 s from each of two one-hour tracks, and the neighbours' rows besides. With the spectrograms at 50 steps a second that is 19, 9 and 33 s.

An hour takes 908 MiB and the controller has 1 GB in all, so deck-transport.md's "a track of an
hour and more is whole in memory" goes.

There are 34 entries, a first value: tracks hold 8 at most and [samplers](samplers.md#in-memory) 22, so 4 or more can be warm. An entry's
tables are about half a MiB, 17 MiB in all.

## When things go wrong

| When | Then |
|---|---|
| A deck plays into a part not here | silence for that part, counted, and the track runs on. With a source there it becomes need 1 and is read next |
| A file cannot be read or decoded on | what is here plays on, for every deck that holds it, and that file is not tried again until it is loaded by hand, or its drive or desktop has been away and is back: reads can fail before a pull is known. If no deck could play it yet, the load is refused on each, with why |
| The file has changed when it is opened again | none of its new audio is mixed in: its key is checked |
| The disk cannot keep up | the order above decides. Need 6 waits, then 5, then 4, then 3a, then 3 |
| A load is refused | the deck keeps the track it had |

## Reading without waiting

As now. A page carries a generation that moves when it is given up, and a deck checks it before
and after it copies. A page given up under a deck's read is a miss, heard as silence and
counted, never another track's audio. It cannot happen where a deck plays: needs 1 to 3 are not
given up, and a deck's old track is held until the deck has said it is on the new one. It can
happen only to a deck that jumps to a part as that part goes.

## Where it lives

| Where | What |
|---|---|
| Core, new, no I/O | `Media`, the drive's identity and `Coverage` (library.md). `src/residents.zig`: who holds what, the needs, the release rules, and the two answers: which page next, and which to give up. Desktop's player will use the same, with its own memory size |
| Core | the `stat` operation's type; the converted file's mark with its source's audio key |
| zlktr-xz, disk thread | files, decoding, the pages' memory, publishing. `Loader.zig` loses its lanes, shares and the separate way for long tracks |
| zlktr-xz, arena | pages by entry, not by lane. The reader's check is unchanged |
| zlktr-xz, deck, draw and controls threads | match by the deck's load number; the screen shows what is missing |
| Desktop | writes the new mark when it converts. The tracks it converts for a deck are held by a cache of its own, which stays |

## Tests, written first

Media, drives and coverage have theirs in [library.md](library.md#tests-written-first).

Core, pure, on a cache of a few pages:

1. one media asked by two decks, from one file or two, is one entry, read once
2. each of the five questions at a load: what answers it, and what is read; the first answers nothing for a drive that was away
3. the next page is the soonest need's over every holder, for each pair of needs
4. no page is given up for one needed less, and none of needs 1 to 3a is ever given up
5. a long track beside a short one: the short one whole to its end, wherever its playhead is, the rest the long one's; a second long one takes its half back
6. two playheads in one long track: both windows kept, a page both need held once
7. any order of loads, jumps, pulls and returns: pages counted right, each in one entry, every need in the order above
8. R1: along a list and back, the neighbours are always the tracks before and after; a refused load, from the list or from another, leaves them held
9. R2: a track two away is warm, and going back to it reads no audio
10. R3: leaving a list drops its neighbours and warm tracks, and not those the other deck holds or whose list it follows
11. R4: a track from a list nobody follows is dropped as it is let go
12. R5: the order things go in, each pair of kinds, oldest first
13. R6: a track more than there are entries; those held stay
14. R7: short of memory, free pages go back first, and no warm track is dropped when they are enough; then warm tracks go and held ones stay; it does not begin and end over and over
15. R8: a pull drops its neighbours and warm tracks, but not one another source has
16. time mode, and the last two minutes: the next track is read on, only after needs 1 to 4, and for a long track in place of what is far behind
17. a file, its converted copy, and its copy by another version of the converter are three entries, and none fills another

zlktr-xz:

18. a track on both decks: the bytes read are one file's, the second deck ready with no read of audio, each deck heard right at its own place (`drive`)
19. the second deck loads while the first is still loading: ready together, and the one nearest the edge is read for first (`drive`)
20. the same track loaded again on its own deck starts over (`deck`)
21. one deck's cue point, the loop it has and its plays are not the other's; its hot cues, stored loops and stored cue points are (`deck`)
22. a stick pulled half way through a load, with the track on both decks: both play on, partial; put back, it is filled if its key was made and left partial if not, every frame is right and the overview is the one an unbroken load makes, for each kind of file (`drive`)
23. the long track's tests of today, on one deck and on two (`stream`, `stream_desktop`)
24. a page given up under a read is silence and never another track's audio (arena, pure)
25. a deck switches tracks with the cache full: the old one is heard unbroken until the switch (`drive`)
26. a long track, slip held for longer than the minute behind: the return is not silent (`stream`)
27. a long track in a loop of over a minute that is not stored: its wrap is not silent (`stream`)
28. a long track reversed from its middle: nothing is missed inside the window (`stream`)
29. after any jump in what the first pass has read, no row in sight is unknown; two decks on one track make its rows once; a track from a prepared drive shows its rows before its audio is whole (`display`)

Then on the unit, which needs the owner's word: the time to ready of a second deck, what making
the key adds to a load, missed blocks with two long tracks playing, memory available with the
arena full, and the cost of a turn of the disk thread.

## Order of work

1. Core: `Media` with an MP3's audio, the drive's identity, `Coverage`.
2. Core: the cache's rule and its tests.
3. zlktr-xz's arena, loader and load number together, and the old way removed in the same change.
   Desktop's new mark with it.
4. R1 to R4 are in the rule and its tests from step 2. Until TRACK SEARCH walks a list (library.md,
   section 4) the only list is the folder a track was loaded from: R2 to R4 work by it, and there
   are no neighbours.
5. A deck's changes kept with its track: step 6 of deck-transport.md, in Core's deck model.

## For the owner

What is still open is in [library.md](library.md#questions-for-the-owner), questions 1 to 4 and 6.
