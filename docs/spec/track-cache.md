# The tracks in memory

Status: Proposed.
Source: none yet.

One cache for tracks of every length, keyed by the track's audio, in place of memory divided by deck. So one track on both decks is read, converted and stored once, a track loaded again is not read again, and a long track goes by the same rule as a short one.
Which part is read next, and which is given up, is [track-needs.md](track-needs.md). Who reads and writes a link, and in what order a write stands, is [the shuttle](shuttle.md). When two files hold one audio, which drive a file is on and how much of it is here are in
[library.md](library.md), and what a track is in [tracks.md](tracks.md). Two tracks may be on one audio, so what is
kept here by the audio is only what follows from the audio.

Decided: one cache for tracks of every length, keyed by the track's audio; release by rules, not only when room is needed; a pulled drive's track plays on and is filled when
the drive comes back; a long track is a window, with its cue points and loops outside it. The rest here is a proposal. The longest track a deck takes is an hour.

## Implements

None: how a track is kept in memory is not a person's to see.

## Interfaces

A deck is given two numbers: a handle, to read pages by, and its own load number, one more at
every load. The second is what says "a new track": the same track loaded again on the deck that
holds it starts over, though the handle is the same.

### What belongs to whom

| The entry's | Each deck's own |
|---|---|
| pages, coverage, overview, detail rows, spectrogram, the analysed grid | the track it loaded, with that track's grid and picture; position, tempo, cue point, loop, play count, the place in the rows |

The track's points are one set for both decks, which the player's program has ([points.md](points.md#on-the-decks)). A deck's changes stay with its track while the track is in memory:
loaded again, its position starts over and the changes stay. Until the deck's model [has its part of that](../plan.md#the-tracks-in-memory), a load clears what the deck changed. They are lost when the track
leaves memory, until the library writes them.

## Behaviour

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

### The key

An entry's key is its [media](library.md#1-when-two-files-hold-the-same-audio), an MP3's frames and the samples left out at its start (`skip`), and the file's
**form**: as it is, or converted by a desktop, and then by which version of the converter, since
another version makes other bytes. The same file on two drives is one entry, and so is one a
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
| 5 | one has: the key is made now and compared, and that entry's too if it is not made yet; one with no key whose source has gone is taken for another track | three pieces of 64 KiB, about 70 to 100 ms on a flash drive, worked out |

A new track's key is made as soon as the first 2 s from its start are in memory, before the rest
is read. A track whose source goes before that has no key, and is not filled: there is nothing to
check another file against.

### The rows, whole

A track's detail rows stay with its entry for the whole track, so that a jump, a loop or a second deck makes none of them unknown again.

| | |
|---|---|
| A row | four bytes, [200 a second](waveform-sizes.md#interfaces), both channels together ([waveform.md](waveform.md)). The rows alone are kept in the pages, under a form number |
| Where | in the arena's own pages of 24,576 bytes, each 30.72 s of rows: 10 for five minutes, 118 for an hour |
| How long | as long as the entry is held. They are never given up for audio. A warm track, which nobody holds, loses them as it does its audio. With eight entries of an hour held they are 944 pages, 88 s of audio, counted when the program is built beside [needs 1 to 3](track-needs.md#what-is-read-first) |
| Which are known | a bit for each 16 rows, and a count that moves with each change. A reader of a page that went finds it by the page's generation, [as for audio](#reading-without-waiting) |
| From a drive | read before the audio past a deck's first 2 s, first round the playhead: a block of 4 KiB is 5.12 s. A neighbour's are read only for the parts that its need 3 reads |
| The lane's sizes | all [from the rows, as they are drawn](waveform-sizes.md#which-one-each-place-draws). Nothing more is kept |

### Reading without waiting

A page carries a generation that moves when it is given up, and a deck checks it before
and after it copies. A page given up under a deck's read is a miss, heard as silence and
counted, never another track's audio. It cannot happen where a deck plays: needs 1 to 3 are not
given up, and a deck's old track is held until the deck has said it is on the new one. It can
happen only to a deck that jumps to a part as that part goes.

### When things go wrong

| When | Then |
|---|---|
| A deck plays into a part not here | silence for that part, counted, and the track runs on. With a source there it becomes need 1 and is read next |
| A file cannot be read or decoded on | what is here plays on, for every deck that holds it, and that file is not tried again until it is loaded by hand, or its drive or desktop has been away and is back: reads can fail before a pull is known. If no deck could play it yet, the load is refused on each, with why |
| The file has changed when it is opened again | none of its new audio is mixed in: its key is checked |
| The disk cannot keep up | [the order of the needs](track-needs.md#what-is-read-first) decides. Need 6 waits, then 5, then 4, then 3a, then 3 |
| A load is refused | the deck keeps the track it had |

## Limits and budgets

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

An hour takes 908 MiB and the player has 1 GB in all, so a track of an hour is never whole in memory.

There are 34 entries, a first value: tracks hold 8 at most and [samplers](samplers.md#in-memory) 22, so 4 or more can be warm. An entry's
tables are about half a MiB, 17 MiB in all.

## How it is checked

By tests, written first. Media, drives and coverage have theirs in [library.md](library.md#tests-written-first), and what is read and given up in [track-needs.md](track-needs.md#how-it-is-checked).

Core, pure, on a cache of a few pages:

- one media asked by two decks, from one file or two, is one entry, read once
- each of the five questions at a load: what answers it, and what is read; the first answers nothing for a drive that was away
- a file, its converted copy, and its copy by another version of the converter are three entries, and none fills another

The player's program, each in its emulator case or unit test named behind it:

- a track on both decks: the bytes read are one file's, the second deck ready with no read of audio, each deck heard right at its own place (`drive`)
- the second deck loads while the first is still loading: ready together, and the one nearest the edge is read for first (`drive`)
- the same track loaded again on its own deck starts over (`deck`)
- one deck's cue point, the loop it has and its plays are not the other's; its hot cues, stored loops and stored cue points are (`deck`)
- a drive pulled half way through a load, with the track on both decks: both play on, partial; put back, it is filled if its key was made and left partial if not, every frame is right and the overview is the one an unbroken load makes, for each kind of file (`drive`)
- the long track's tests that there are, on one deck and on two (`stream`, `stream_desktop`)
- a page given up under a read is silence and never another track's audio (arena, pure)
- a deck switches tracks with the cache full: the old one is heard unbroken until the switch (`drive`)
- a long track, slip held for longer than the minute behind: the return is not silent (`stream`)
- a long track in a loop of over a minute that is not stored: its wrap is not silent (`stream`)
- a long track reversed from its middle: nothing is missed inside the window (`stream`)
- after any jump in what the first pass has read, no row in sight is unknown; two decks on one track make its rows once; a track from a prepared drive shows its rows before its audio is whole (`display`)

Then on a player: the time to ready of a second deck, what making
the key adds to a load, missed blocks with two long tracks playing, memory available with the
arena full, and the cost of a turn of the disk thread.

## Open

| Open | Decides it |
|---|---|
| One track from two drives; silence in a part that is not here; a drive copied whole | the owner: [the library's questions](library.md#questions-for-the-owner) 3, 4 and 6 |
| How many entries there are to be, 34 as a first value | a measurement on the player |
