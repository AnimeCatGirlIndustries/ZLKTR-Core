# A track's spectrogram

Status: Proposed.
Source: none yet.

What a track's spectrogram holds, how it is packed, where it is in memory, and when it is made and read. Decided: it shows the left and the right channel, each on its side of the lane, and it is
kept on the drive and in memory as part of the track's data. The rest is proposed. How it is drawn is the design's [waveform.md](../../../docs/design/waveform.md). It is for a lane of the decks alone, where
[`display.waveform`](ui.md#what-a-lane-shows-proposed) chooses it. The other pictures of a track are [its waveforms](waveform-sizes.md).

**The form is not fixed** until the making of one transform and the unpacking of a screen's blocks are timed on the unit. How many steps a second it has is open until then: 25 is the first value and 50 the
second candidate. One of them is taken, and the other goes from this page. Where a number below depends on it, both stand, the one for 50 in brackets.

## Implements

None: waveform data has no definition yet.

## Interfaces

### What it holds

| | |
|---|---|
| A step | 40 ms, 25 a second (20 ms, 50), counted from the track's start. A track has its frames × 25 (50) / its rate of them, rounded up |
| A band | 32, for each of two channels. A mono file's two are alike |
| A level | 0 to 15, 4 dB each: 0 is -66 dB or less, 15 is -6 dB or more, against a sine of full scale in that channel, after the slope. The nearest level, a half going up, so at most 2 dB off inside that range |
| The slope | the twelve lowest bands are lowered before that: the lowest by 6 dB, and each above it by half a dB less, so that the thirteenth and up are as they are. A loud kick then keeps its shape: in the track that had 13% of its five lowest bands' cells at the top, almost none are |
| Plain | 32 × 2 × 4 bits a step: 32 bytes, 800 a second (1,600) |

**The bands' edges** are 33, in Hz, the same for a track of any rate. The first five are 2, 3, 4, 5 and 6 × 44,100 / 2,048: 43.07 to 129.2 Hz. Each of the other
28 is the fifth × (16,000 / the fifth) ^ (k / 28), k from 1 to 28: a ratio of 1.1878, up to 16 kHz.

#### How a level is made

A sample of full scale is 1. `N` is the transform's points.

| | |
|---|---|
| `N` | 2,048 up to 48,000 Hz, 4,096 up to 96,000, 8,192 above that up to 192,000. At the usual rates every band then has a bin of its own |
| The window | 0.5 - 0.5 cos(2πn / N), n from 0 to N - 1, with n = N / 2 on the frame the transform is for |
| The transforms | one each 10 ms. A step has four, for the frames 0, 10, 20 and 30 ms from its start (two, for 0 and 10). So either takes the same transforms. Before the track's start and past its end is silence. Left and right can go through one complex transform |
| A band's bins | from its lower edge's bin up to, and without, its upper edge's, and one at the least, and none past N / 2. An edge's bin is edge × N / rate, rounded to the nearest, a half going up. So the lowest bands, of one bin each, cover from half a bin below the edges stated: 32.3 to 53.8 Hz for the first at 44,100 Hz |
| A band's power | the sum of the bins' squared sizes over (N / 4)² × 1.5, the 1.5 being the window's width in bins. Each band's bins are added by themselves, never taken as the difference of a running sum: in 32 bits that puts quiet bands beside loud ones up to two levels off. As dB it is 10 log10 of that, and no power is level 0 |
| A band whose lower edge is at or above half the rate | has level 0 |
| A step's level | from the greatest of its transforms. With one each 20 ms, 4% of the cells at 25 a second are more than one level off, with one each 40 ms 14% |
| Made by | the application, beside the waveform, from the file at its own rate. The player, from its pages, at 44,100 Hz. The two may differ by a level here and there, and by a step at the end, and both stand |
| A rate that is no multiple of 100 | transform `n` is for the frame nearest to `n` / 100 s, as [the spectral value's](waveform-value.md#behaviour). The player's is at its own rate, whatever the file's |
| A track longer than an hour | has none, as no deck takes it |

### How it is packed

A **block** is 64 steps, 2.56 s (1.28), and is read by itself. The track's last may be shorter.

The cells go step by step; in a step the left channel's bands from the lowest, then the right's. Each is written in a prefix code chosen by what
stands before it, its **case**, a number from 0 to 159:

| Channel | Case | |
|---|---|---|
| Left | 5 × `before` + `moved` + 2 | `before`: the band's level a step before. `moved`: the level of the band below in this step less its level a step before, held to -2 to 2; 0 for the lowest band |
| Right | 80 + 5 × `expected` + `off` + 2 | `expected`: the right's level in that band a step before, plus the left's level in it now, less the left's a step before, held to 0 to 15. `off`: the left's level now less `expected`, held to -2 to 2 |

| In a block's first step | |
|---|---|
| Left | `before` is the level of the band below in this step, and 4 for the lowest. `moved` is 0 |
| Right | `expected` is the left's level now, so `off` is 0 |

| | |
|---|---|
| The codes | 160, each for the 16 levels, each level's of 1 to 8 bits. The form holds their lengths: 4 bits each, case 0 first and in it level 0 first, the first of two in a byte's low half: 1,280 bytes |
| From the lengths | the codes are canonical: shorter ones first, among equals the lower level first, the first all zeros, each next one more, with zeros put behind it where the next is longer. Every code is complete |
| Bits | a code is written from its highest bit, into a byte from its highest bit down. What is left of a block's last byte is 0 |
| Plain | a block whose codes come to its plain size or more, 32 bytes a step, is stored plain: the cells in the same order, the first of two in a byte's low half. So a length of 32 × its steps says plain, and none is longer. A whole block's is 2,048 |
| Refused | a block whose codes do not end in its last byte, or leave a bit there that is not 0. It is shown as not known |
| To unpack | 4,096 lookups in a table of 160 × 256 bytes, made once from the lengths, and 4 KiB out, a byte a cell |

#### As it is kept

One entry of a [pack](library.md#6-what-is-kept-beside-the-database), whose head says that it is a spectrogram, its form's number and whose audio it is. The body, its numbers
little-endian:

| At | Bytes | |
|---|---|---|
| 0 | 4 | the steps |
| 4 | 4 for each block | its place, counted from the body's first byte |
| after them | 4 | the end: the body's length |
| after it | | the blocks, one behind the other |

The blocks are the steps over 64, rounded up. **A reader takes the steps from here**, not from its own track, which may come to another count: a converted file's frames are
rounded, and two MP3s of one audio can leave out different lengths at their start, and the picture is then 13 ms off. A step past its track's end is not shown, and one that is not here is not known.

Refused whole, as no spectrogram: no step, or more than an hour's 90,000 (180,000); a body too short for its places; a first place that is not where the places end; a place, or the end, that is not above the one before;
a block longer than its plain size; an end that is not the body's length.

A form number that the reader does not have counts as no spectrogram: it is made again. The application puts the new one in the old
one's place. A player never replaces one of a form newer than its own.

## Behaviour

### In memory

| | |
|---|---|
| Whose | the track's [entry](track-cache.md#the-design), one for both decks. At most two entries have one: a deck that loads another track begins its spectrogram when it is on it |
| Where | in the arena's pages, packed, for the whole track. No block crosses a page's end; what is left of the page stays empty |
| How many pages | 12 blocks a page at the least: 10 for five minutes, 118 for an hour (20 and 235). By the measured size about 5 and 57 (9 and 107) |
| The blocks' places | not in the pages, which twelve plain blocks fill: in two fixed tables of 1,407 (2,813), an hour's, 8 bytes each: the page, the byte in it and the block's length, 0 for one that is not known. 22.5 KB (45) |
| Kept | once held it stays as long as the track is on a deck, and need 6 is not read back into its pages. Two of an hour are 236 pages, 22 s of audio (470, 44 s), counted when the program is built, beside the rows. A neighbour has none until it is loaded |
| Taken from | the free pages, then a warm track's, then what is further behind a playhead ([needs 7 and 6](track-cache.md#what-is-read-first)): of the deck that is over its half first, then of its own track, and never of the other deck's while that one is within its half. It ranks between needs 5 and 6, so no other audio and no row is given up for it |
| Of a track on a deck, its own or the other's | only audio that no step still to be made of that track's own spectrogram reads: a page whose last frame is more than half a transform, 1,024 frames, before the first step not yet made. A track whose drive or desktop has gone gives none, as it could not be read again. One too long to have a spectrogram made, its drive still there, gives any of its need 6 |
| With none to take | the track has no spectrogram, or only the steps made so far. It is gone on with when a page comes free, when its deck has moved on and left some behind it, or when the other deck's track has had its own made, never by a timer |
| Unpacked | the blocks in sight alone, by the drawing side, in a fixed store of its own, for both decks at the widest zoom: at 80 ms a pixel no lane on a screen of 480 shows more than 38.4 s, which is at most 16 blocks (31), so 32 of 4 KiB (62) |

### When it is read, and when it is made

| | |
|---|---|
| The drive has it | it is read after the track's rows, and waits while there is audio to read for any of needs 1 to 5 and a page for it. The places say how long it is, so its pages are taken once |
| The drive has none | the waveform is shown as ever, and the spectrogram's lane says that it is not known, filling as it is made |
| The player makes it | from when the track has been whole in memory, and until it is made, though pages of its audio go for it meanwhile; on the thread that decodes, never the audio's; in pieces that end when a load arrives, or when there is audio to read for any of needs 1 to 5 and a page for it. A need that cannot be met, of a track too long or one whose drive has gone, holds nothing up |
| From where | the block that the playhead is in, to the track's end, and then from its start. **This is asked again at each page:** when its own track's audio is all that is left to take, the making goes on from the first block not yet made. Each block is made in a store of its own, and a page is asked for when it is done. A block that finds none is dropped and made again in its turn. So from the track's start the first page is asked for when 27 pages of audio have been read for the last time (13) |
| A track that is never whole, being too long | gets none from the player |
| A track that a desktop serves | carries none with it today, as [the page form](audio-form.md) has the waveform alone. The player makes it |
| Once whole | the player writes it by the path and the rules of the waveform it makes ([library.md](library.md#6-what-is-kept-beside-the-database)). Until that is built it is made at each load |
| The application | makes it with the waveform when it reads a file, and a drive it writes carries it |

## Limits and budgets

| Limit | Value | Kind |
|---|---|---|
| a track's length | one hour: 90,000 steps (180,000) | the longest a deck takes |
| a second | 800 bytes at the most (1,600) | follows |
| spectrograms in memory | two, 22 s of sound for two of an hour (44 s) | counted when the program is built |

### Sizes, measured

On 60.5 minutes of music, 15 whole tracks under open licences: techno, minimal house, electro, drum and bass, drill and bass,
footwork, industrial, hip-hop, reggae, ambient dub, folk, a song, jazz, strings and an orchestra. Each was packed with codes made
from the other 14.

| Steps a second | | Bytes a second | Five minutes | 43,669 tracks |
|---|---|---|---|---|
| 25 | plain, and the most it can be | 800 | 234 KiB | 11.8 GiB |
| | zstd at 19 over each block, the better of two layouts | 438 | 128 KiB | 6.5 GiB |
| | **packed as above** | **381** | **112 KiB** | **5.6 GiB** |
| 50 | plain | 1,600 | 469 KiB | 23.6 GiB |
| | zstd | 783 | 229 KiB | 11.5 GiB |
| | **packed as above** | **716** | **210 KiB** | **10.6 GiB** |

At 25 the least was 288, ambient dub, and the most 484, drill and bass; at 50, 552 and 852. The last column is worked out for tracks of 363 s, the mean of the 43,669.
These are what real music takes; nothing is sized by them. At 25, blocks of 1.28 to 10.24 s differ by 1%: 383 to 380.

Room on a drive is no reason to keep less than this. Memory on the player, and the time to make, read and unpack, are.

At 25, 66% of the cells are alike in both channels and 91% within one level, which is why the right is told from the left.

## How it is checked

By tests, written first, with vectors from a second implementation in `tools/`, over made sound and made levels:

1. a sine on the middle bin of each band, in one channel, 12 dB under full scale: before the slope that band alone is the loudest, and the other channel is 0; at 44,100, 48,000, 88,200, 96,000, 176,400 and 192,000 Hz
   Each edge's bin at those rates. A file of 24,000 Hz: the bands above half of it are 0
2. a click at each of a step's transforms, four of them (two), is in that step
3. levels at each boundary, silence and full scale; each of the twelve lowered bands by its own amount
4. any levels, packed and unpacked, are the same: music's, noise, silence, all 15, the last block of each length
5. noise is stored plain, and no block is longer than that, the last of any length too; one whose codes come to just its plain size is plain
6. a body with each of the faults it is refused for; a block cut short, with a bit changed, or with bytes behind it: refused, or levels of 0 to 15, and never a read or a write outside its own
7. each block alone gives what it gives in the whole

In the player: an arena full of warm tracks still gives one; where its own track's need 6 is all there is to take from, it is made whole, from a playhead in the middle and one near the end, and with one page and with three free before that; beside a long track whose need 4 is never met, and one whose drive has gone, it is made; a track that gave pages to the other deck's can still have its own; a deck at its track's start waits; no page of the other deck within its half goes; no page of needs 1 to 5 and no row goes for it; with nothing to take it stops, and goes on when a page comes free; two decks on one track make it once; a load that arrives while one is made is ready no later than the piece
in hand takes.

## Open

| Open | Decides it |
|---|---|
| What a transform costs, 100 for each second of audio, 30,000 for five minutes | timed on the unit, with what a deck plays beside it |
| What a jump costs at the widest zoom, when the blocks in sight on both decks are unpacked at once: at most 32 blocks, 2,048 steps (62 blocks, 3,968 steps) | timed on the unit |
| 25 or 50 steps a second. In drawings of four tracks hits are about half as thick at 50, and close ones stand apart that run together at 25 | a person's look at both on real music, and the two times above |
| A shorter window, 1,024 points, for the bands from 257 Hz up, which the lower ones are too narrow for. Hits are sharper in time; it takes 391 bytes a second, 754 at 50, and by count 45% more work to make | the same |
| How it looks on the unit's display. The slope and the levels were chosen on drawings of four tracks | a look at the unit |
| The codes' lengths | made from more music, at the steps a second that are taken, before the form is fixed. They need nothing of a person's collection |
