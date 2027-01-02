# The sizes of a track's waveform

**Built**: the peaks of a whole track in 1,024 columns, and of rows at 100 a second in a window round the playhead ([waveform.md](waveform.md)). Nothing is kept on a drive, and no other part of this page is built.

Decided (relayed, 2027-01-02): a track's pictures are made when it is analysed, and kept. A small one is only ever a waveform, and each of its columns has a spectral value, which is drawn as a hue, every hue looking equally strong.
The [spectrogram](spectrogram.md) can be chosen in the large one's place. The fine rows are 200 a second for now, to be changed if they do not serve. The direction given, and not a fixed rule: of the large one the fine rows alone are kept, and every
size of the lane is drawn from them. The rest is proposed.

## What is kept

| | The rows | The whole track | The small one |
|---|---|---|---|
| Is | the fine waveform, from the track's start to its end | the track in 1,024 columns | the track in 96 columns |
| A row or column | four bytes: the peak, and the low, mid and high bands | two bytes: the peak, and the spectral value | the same two |
| In all | 800 bytes a second, 234 KiB for five minutes | 2 KiB | 192 bytes |
| 43,669 tracks | 11.8 GiB | 171 MiB, a block of 4 KiB each | 8.3 MiB, each with its check |
| Where | an entry of a [pack](library.md#6-what-is-kept-beside-the-database), in blocks of 4 KiB | an entry of a pack | [one file for all](#the-small-ones-together) |
| In the player's memory | the [arena's pages](track-cache.md#the-rows-whole), for as long as the track's entry is held | the entry's tables, and one more for the track chosen in the browser | [below](#the-small-ones-together) |

Each has its form's number, and the rows' rate is one constant. So a later rate is a new form, and the entries of the old one are made again.

| | |
|---|---|
| Row `n` begins | at the frame nearest to `n` × the file's rate / 200, a half going up, and ends where the next begins. At 44,100 Hz a row is 220 or 221 frames. It is always worked out from the track's start and never added up, so an hour does not drift, and a file of any rate has rows |
| Column `c` of 1,024 | is the frames from `c` × the track's / 1,024, rounded down, to the next one's, as [built](waveform.md). Of the small one the same with 96 |
| The peak | the greatest sample, as [built](waveform.md) |
| The bands, and how a frequency's power is weighed for the spectral value | [waveform.md](waveform.md#open)'s, which has neither yet |
| The spectral value | the mean place of the column's weighed power on a log scale of pitch: 1 + 254 × log2(`f` / 40) / log2(400), `f` the pitch in Hz at that place, to the nearest and held to 1 to 255. So 40 Hz is 1 and 16 kHz 255 |
| A value of 0 | there is none: the column has no power, or no frame, and its peak is then 0; or its weighed power comes to none, as of sound too faint or that never swings; or its sound was read by a player alone. One with a peak and no value is drawn in the plain ink, so it is told from sound that is all low |
| Two parts put together | while they are made by two sums, in whole numbers: the weighed power, and that times its place. So the value of the whole does not depend on how it was cut or in what order it was read. The small one is made in the pass from these, and not from the 1,024 |

### Drawn at another size

| | |
|---|---|
| Fewer pixels than columns or rows | pixel `p` of `w` has those from `p` × their count / `w`, rounded down, up to the next pixel's, and one at the least: the greatest peak, the greatest of each band, and the mean of the values, each weighed by the square of its peak, as the power is not kept. Columns with no value have no part in it |
| More pixels than rows | the same rule gives a row to several pixels |
| A lane wider than the rows | 2, 4, 8 or 16 rows a pixel, in groups counted from the track's start. Counted from the playhead, the bars would flicker as the lane moves |
| A pixel with a row that is not known | is not known |

The drawing side does this, and nothing of it is kept.

## Which one each place draws

| Place | Pixels along it | Spans | In sight | Draws |
|---|---|---|---|---|
| A deck's lane | 480 | 38, 19, 9.6, 4.8, 2.4 or 1.2 s: [the dial's](ui.md#the-lanes-zoom-proposed) 80 to 2.5 ms a pixel | 2 | the rows, or the spectrogram |
| The edit screen's view, its two wide sizes | 800 | 40 and 10 ms a pixel | 1 | the rows. Never the spectrogram |
| The same, its closer sizes | 800 | 2.5 ms a pixel, to single samples | 1 | the audio in memory, as points are set by what is seen there. Where that is not there the rows, wider. Never the spectrogram |
| A deck's strip | 408 | the track | 2 | the whole track |
| The edit screen's strip | 784 | the track | 1 | the whole track |
| The browser, the chosen track | 544 | the track | 1 | the whole track, read from its entry when it is chosen |
| A row of the browser, or of a prepare playlist | 96 | the track | 11, and 11 more as it scrolls | the small one |
| A jog's display | 600 | the track | 2 | the whole track's peaks |
| A sample on the edit screen | 800, and its strip 784 | as the edit screen's | 1 | the same, of the sample's own file. No spectrogram [is made of it](samplers.md#in-memory) |
| A desktop's lanes, and its editor | 1,800 to 5,120 | as the lane's and the edit screen's, in ms a pixel | 2 | the same |
| A desktop's strip | 1,800 to 5,120 | the track | 2 | the rows' peaks, each with the value of the whole track's column that its first frame lies in |
| A row of a desktop's list | 192 | the track | about 40 | the small one, each column on two pixels |

The pixels are the design's. Those of a desktop, of the browser's rows and of the chosen track are its first values.

## The small ones, together

A page of the browser shows tracks from anywhere in a library. With each picture in a pack beside the track's others, a page is 11 reads at 11 places.

| 43,669 tracks | From a drive | From a desktop |
|---|---|---|
| 11 rows, each at a place of its own | 220 to 330 ms, at 20 to 30 ms a place, and as much again for the 11 to come | 57 ms: three turns of 19 ms with four reads on their way, if small reads at once take no longer than one alone |
| All of them, in one read | 0.4 s, once after the drive is put in, at 19.5 MiB/s with nothing else reading it | 3.5 s at 2.5 MB/s |
| In memory | 8.0 MiB for all; 4,224 bytes for 22 rows | 4,224 bytes for 22 rows |

Worked out from [the readings](library.md#8-measured) and the link's ([ninep-plan.md](../ninep-plan.md)). None of it was timed with these files.

So a library's lie together in a file of their own, a drive's and a desktop's alike:

| | |
|---|---|
| The file | `.zlktr/waveforms-<n>.small`, `n` its generation. A head with the form's number, the columns and the library's uid, then places of 200 bytes: the 192, and the XxHash64 of them with the audio's key |
| Named by | the row that names [the store](store.md#where-it-lies-and-how-it-is-replaced), beside it. A column of the store has the number of each track's place, or none. Tracks of one audio share one |
| Written | by the application, in its pass over a file. A new one goes into a free place and is synced, and only then does a row name it. The file is grown 1 MiB at a time |
| A free place | one that neither the named store nor a pending row names. So one that was replaced is free only once the store is written anew. None that is named is written over, and a pull leaves the old picture or the new |
| Tidied | a new file of the next generation, without the free places, and a store with the new numbers. Both are written and synced, one commit names both and gives each pending row that stays its track's number in the new file, and then the old two are removed. No small one is written from the start of that to its commit: a pass that ends meanwhile waits with its own, as a row made then would have a number of the old file. A pull leaves the old two or the new, and a file that no row names is removed by the application |
| Made on a player | not at all. A track with a player's entries alone has none, and is still to be analysed: the application makes all of it in its own pass. Until then its row has no picture |
| On a player, a drive's | read whole into memory, after the store's columns, behind the disk's urgent reads and in pieces. A place's check is made as it is read, and the 192 bytes alone are held. 10 MiB for each of the two drives, fixed when the program is built, hold 54,613 places, the free ones too |
| A library with more, or not read yet | the rows in sight and the 11 to come are read, each at its place. A row's text is shown at once, and the picture when it comes |
| A desktop's, on a player | its store and this file are [served](tree.md), each as one file. The rows in sight and the next are read from it at their places. Both are opened together, and each open keeps the file that it began with, so a desktop that tidies meanwhile changes nothing for it. A tidying between the two opens pairs an old store with a new file: a place's check finds that, and pictures are missing until the next opening. Told that the library moved, the player opens both anew. `query` needs no `waveforms` |

## When they are made

All three in [the one pass](library.md#what-is-found-in-a-tracks-audio) that the application makes over a file, beside the spectrogram and the grid. A track that is not analysed has its rows and its whole made on the player as it loads, by the same code. What a player leaves unknown,
of the bands and the spectral value, waits for what they cost there.

A file converted for a player carries the rows and the whole track in [its own chunk](audio-form.md#the-waveform-with-the-file), under a new layout's number. Its head then has the rows' rate in place of a row's frames, as those are not all alike. The small one is not in it.

## What is left of the player's memory

The rows, the lane's spectrograms and the samplers lie in the 512 MiB that the tracks' sound has: 33 min 49 s. What must be held there at the most is

| | |
|---|---|
| The sound that [needs 1 to 3](track-cache.md#what-is-read-first) ask | 20 min 19 s, with a page more for each stretch, as one begins inside a page: both decks loading a second track, each with a track before and after, and every point set |
| The rows | of those eight tracks, each an hour long: 88 s |
| The spectrograms | two, each of an hour: 22 s at 25 steps a second, 44 s at 50 |
| [Samplers](samplers.md#in-memory) | 64 MiB for each deck, a full one and old files still in use: 8 min 27 s |

and leaves of it 3 min 13 s with the spectrogram at 25 steps a second, and 2 min 51 s at 50. Which of the two is open until it is timed on the unit.

| | |
|---|---|
| What gives way | none of the above, ever. What is left is for the rest of the tracks that play, [needs 4 to 6](track-cache.md#what-is-read-first), and that gives way first, the farthest from a playhead before the nearest. In this worst case, at 50 steps, each playhead has 85 s: 21 behind it and 64 ahead, beside the 2 s of need 1, and the rest is read as it is played |
| Checked | as a sum of the constants, when the program is built. A change that takes more than there is does not build. So what is left cannot be used up unseen |
| The browser's small waveforms | are not in it. They have 20 MiB of their own, 10 a drive, as the store's texts have theirs |
| A drive in both sockets | each has its own 10 |
| A desktop beside them | takes the rows in sight and the next, 4,224 bytes |

## Open

| | Closes it |
|---|---|
| Whether the two closest sizes of the lane are sharp enough at 200 rows a second | the owner, at the unit. In drawings the second closest was as the audio itself gives it, and the closest about 7 pixels of 256 off |
| The bands, and the weight in the spectral value | measured on music, in [waveform.md](waveform.md#open) |
| By which control the spectrogram is chosen for the lane, and where the choice is kept | the interface and the design. A [setting](settings.md) is proposed |
| What is free in the player's memory, for the 20 MiB | read on the unit |
| What the bands and the value cost on the player | timed on the unit |

## Tests, written first

1. rows at each rate a deck takes, 22,050 and 44,100 among them: where the first, the last and one an hour in begin; each frame in one row; the rows of a file read in any order of pieces
2. a click at each of a row's ends, and on a column's: in that row and that column alone
3. each wider size from a playhead at every row of a group: the same groups. One row not known
4. values put together: a loud low sound beside a quiet high one comes out low; the same from pieces in any order, to the bit; silence; a column with no frame; one with a peak and no value. The same from kept columns, by their peaks
5. a whole track and its small one from one pass: the small one's peaks are the greatest of the sound they span
6. a track shorter than 1,024 frames, and than 96; a strip with more pixels than the track has rows
7. the small ones' file: a place cut short, changed, of another audio, free, and past the end: no picture. A pull at each step of a writing and of a tidying: every track the old one or the new, and none another's. A pass that ends while a tidying runs: its picture is there after it, and so is that of a track edited while it runs. A place given up by a pending row is not written before the store is
8. a page scrolled by one and by a page with the file whole in memory, half read, and one place more than memory holds; a drive in each socket
9. the worst case of the memory at its most, and a constant raised past it: does not build
