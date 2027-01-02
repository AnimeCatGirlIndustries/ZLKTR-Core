# What is read first, and what is let go

Status: Proposed.
Source: none yet.

Of the [tracks in memory](track-cache.md): which part is read next, which is given up, and when a whole track is.

## Implements

None: how a track is kept in memory is not a person's to see.

## Interfaces

None yet. The rule is pure, and gives two answers: which page next, and which to give up.

## Behaviour

### What is read first

The needs, soonest first. Reading goes down this list, and giving up goes up it, within a need as
well as between them.

| | Need | Length |
|---|---|---|
| 1 | Where a deck is heard: the playhead, the way it is going, and with slip the place underneath. Then the start of a track being loaded. A playing deck before a stopped one, then the one with less in memory ahead of it | 2 s each |
| 2 | What a deck can jump to on the track it plays or loads: the cue point, hot cues, the loop it has, set or played, stored loops and [stored cue points](points.md#stored-cue-points), wherever they lie. Each deck's own | 30 s from the cue; 15 s around each of at most 8 hot cues and that loop; 5 s at each of at most 8 stored loops and 8 stored cue points, half a second of it before the start, for a hand that pulls back. To those two only CALL goes, and it stops the deck there, so those 5 s are heard while what follows is read. A pad that played a stored loop at once would need 15 s for it. |
| 3 | The tracks before and after: start, cue point, hot cues, stored loops and stored cue points, in that order | 5 s each, 60 s a track at most |
| 3a | [The samplers](samplers.md#in-memory) of both decks: each file whole | 32 MiB a deck, and as much again while an old one is in use |
| 4 | Of the track a deck plays: a minute behind the playhead, or a quarter of its deck's share where that is less, then ahead, nearest first. In reverse, ahead is backwards | to its end |
| 5 | The next track, past its 5 s: while time mode shows time remaining, and in a playing track's last 2 minutes | all of it |
| 6 | Of the track a deck plays: what is further behind, nearest first. Its [spectrogram](spectrogram.md#in-memory) comes before this, and may take these pages | to its start |
| 7 | A warm track: held by nobody, not yet released | never read, only kept |

- Time mode is whether the screen shows the time played or the time remaining. Its key does nothing
  yet.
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
  entry.
- Needs 1 to 3 always fit, with both decks loading and every point set: 20 min 19 s of the 33 min
  49 s at most, and 22 min 9 s with the rows of every entry held and two spectrograms, 22 min 31 s with those at [50 steps a second](spectrogram.md). That is checked when the program is built. So they are never given up.
- Need 3a is never given up either, while a deck has the sampler. At their most, with old files in use, both decks' take 8 min 27 s, and fit beside needs 1 to 3.
- Needs 1 to 3 are met as soon as they change. The window of need 4 is moved two minutes at a
  time, or by half of it where it is shorter than four, so a file is not opened again for every page.

### When a track is released

| | When | Then |
|---|---|---|
| R1 | TRACK SEARCH back or forward has moved a deck in its list | the track it left becomes its neighbour and stays held. The neighbour that is now two away is let go: warm |
| R2 | Nothing uses a track: no deck, and it is no neighbour | warm, while a deck still follows a list it is kept for. So going back along a list is at once |
| R3 | A deck has left its playlist, album or folder | that list's neighbours, and its warm tracks, are dropped at once, unless the other deck holds them or follows a list they are kept for |
| R4 | A track is let go, and no deck follows any list it is kept for | dropped at once |
| R5 | A page is needed and none is free | pages go in this order: warm tracks, the one let go longest ago first; then needs 6, 5 and 4, each from its far end, and from the deck that is over its half first. A deck within its half gives up nothing to the other deck's needs 4 to 6. Only ever for a page needed more. The rows of a held track, and a [spectrogram](spectrogram.md#in-memory) once it is held, are never given up |
| R6 | All entries are in use | the warm track let go longest ago is dropped |
| R7 | The player itself is short of memory | the pages already free are given back to the system first. Only if it is still short are warm tracks dropped, the one let go longest ago first, and theirs given back. Begins under 64 MiB available, ends over 96: first values, to be measured |
| R8 | The drive or desktop goes | what a deck plays stays. Its neighbours and warm tracks that can be had from nowhere else are dropped |

An entry is kept for the lists it was loaded from or is a neighbour in, which can be two or more.
It keeps each until no deck follows it. A play is reported for the file the deck loaded, whichever
file the entry was filled from.

In R1 and R3 a deck has moved, or left, when its own report names the new load, not when the load
is asked for. Until then it plays from the old list, and it keeps that list if the load is
refused.

A track dropped under R3 to R6 puts its pages on the cache's free list, where the system still
counts them as used. Only R7 gives them back.

### A drive pulled, and put back

1. A deck's track plays on. It is **partial**: its coverage says which parts are here, and the
   deck, the library and the screen read the same coverage.
2. Nothing more is read. Its pages are given up by R5 alone, as any track's.
3. A drive is put back, or any other source of that media in the same form appears. The file is
   [found and its key checked](library.md#2-which-drive-it-is), and the missing parts are read,
   the soonest needed first. Decoding goes on from where it stopped.
4. A file whose key differs fills nothing.

## Limits and budgets

The seconds of each need are [above](#what-is-read-first). That needs 1 to 3 fit beside each other is checked when the program is built.

## How it is checked

By tests, written first. Core, pure, on a cache of a few pages:

- the next page is the soonest need's over every holder, for each pair of needs
- no page is given up for one needed less, and none of needs 1 to 3a is ever given up
- a long track beside a short one: the short one whole to its end, wherever its playhead is, the rest the long one's; a second long one takes its half back
- two playheads in one long track: both windows kept, a page both need held once
- any order of loads, jumps, pulls and returns: pages counted right, each in one entry, every need in the order above
- R1: along a list and back, the neighbours are always the tracks before and after; a refused load, from the list or from another, leaves them held
- R2: a track two away is warm, and going back to it reads no audio
- R3: leaving a list drops its neighbours and warm tracks, and not those the other deck holds or whose list it follows
- R4: a track from a list nobody follows is dropped as it is let go
- R5: the order things go in, each pair of kinds, oldest first
- R6: a track more than there are entries; those held stay
- R7: short of memory, free pages go back first, and no warm track is dropped when they are enough; then warm tracks go and held ones stay; it does not begin and end over and over
- R8: a pull drops its neighbours and warm tracks, but not one another source has
- time mode, and the last two minutes: the next track is read on, only after needs 1 to 4, and for a long track in place of what is far behind

## Open

| Open | Decides it |
|---|---|
| Time mode, for need 5; when a list is left, for R3 | the owner: [the library's questions](library.md#questions-for-the-owner) 1 and 2 |
| When the player is short of memory, for R7: first values | a measurement on the player |
