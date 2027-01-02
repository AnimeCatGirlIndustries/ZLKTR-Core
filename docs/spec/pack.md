# A pack: what can be made again from a track's sound

[`src/pack.zig`](../../src/pack.zig). The bytes of an entry, its check, and where the next one goes. It opens nothing: whoever
holds the library reads and writes the files. Which entry is whose, and where it lies, is the [store](store.md)'s. Why there are packs, and who tidies them, is
[library.md](library.md#6-what-is-kept-beside-the-database).

A pack is a file `pack-<nnnn>.zpk`, its number in four digits from 0001, and greater than that of any pack there or named: no number is used twice. It has no head of its own: it is entries, each beginning at a multiple of 4,096 bytes, a **block**, and what lies between or behind
them means nothing.

## An entry

All numbers little-endian.

| At | Bytes | |
|---:|---:|---|
| 0 | 4 | `zlkp` |
| 4 | 1 | the layout of this head: 1. Its audio keys are of [rule](audio-key.md) 1; another rule is another layout |
| 5 | 1 | bit 0: the body is a part of what its form has, as a player makes it: [a waveform's peaks alone](library.md#6-what-is-kept-beside-the-database). It is used until there is a whole one. The other bits are 0 |
| 6 | 2 | the kind, below |
| 8 | 2 | the form of the body: the kind's own number, which its page states |
| 10 | 2 | the method that made it. A reader does not ask |
| 12 | 4 | the rate, Hz, that the entry is counted in: the own one of the file whose audio it is, and never a converted copy's; 44,100 of what a player makes, a part or a whole, from the sound it holds |
| 16 | 8 | whose it is: the audio key |
| 24 | 8 | the track's frames at that rate |
| 32 | 4 | `skip`: the samples left out at the file's start, always the file's own samples at its own rate, whatever the rate above. The frames are counted from behind them |
| 36 | 4 | the body's length, 0 to 8,388,608 |
| 40 | 8 | the check of the head: XxHash64, seed 0, of the 40 bytes before it and then of the hashes behind it |
| 48 | 8 for each block of the body | each block's hash |

| | |
|---|---|
| The body | lies behind the hashes where head and body come to one block at the most: then the entry is one block, and one read. Else it begins at the next block, so that its blocks lie on the drive's, and can be read straight to where they are kept |
| A block of the body | 4,096 bytes from its start on, the last one what is left. Its hash is XxHash64, seed 0, of its bytes. They are numbered from 0, in the order of their hashes, and as the head's check is over those, whose block it is and which cannot be mistaken |
| What lies between | the hashes and a body that begins at the next block, and behind the body to its last block's end, is 0. It is under no hash, and a reader does not look at it |
| A body of no length | says that there is nothing, as of a track with no transients. So it is not looked for again |
| A body that would be longer | is not made. Of the waveform's rows that is a track of 2 h 54 min 45 s; the whole track's waveform it still has |
| Its place | is in none of its bytes, so an entry is copied to another pack as it is |
| A head's length | follows from the body's: 48 bytes and 8 a block. The longest is 16,432, five blocks |

| Kind | | Its body | For five minutes |
|---:|---|---|---:|
| 1 | the waveform's rows | [waveform-sizes.md](waveform-sizes.md#what-is-kept): four bytes a row | 240,000, in 60 blocks with its head |
| 2 | the whole track's waveform | the same: two bytes a column, 1,024 of them | 2,048, in one |

Form 1 of both is fixed when the bands and the spectral value are built ([waveform.md](waveform.md#open)). A further kind takes the next number with its form: the [spectrogram](spectrogram.md#how-it-is-packed), the transients and the grid found ([library.md](library.md#what-is-found-in-a-tracks-audio)), an MP3's
sample index and [the jog's artwork](drive.md#a-tracks-artwork-for-a-decks-jog). Artwork is no track's: it has its own hash in place of the key, and a rate, frames and `skip` of 0. A number is never given twice.

## Reading one

| Step | |
|---|---|
| The head | its first block is read at the place that the store gives. `Head.bytes` says from it how long the head is, and what is missing is read. Then `Head.read` checks it whole |
| Is it the one asked for | the kind, the form and the audio key are compared by the reader with what it wants (`Head.is`), never taken from the entry |
| A block | is read by its number, and checked with its hash before any of it is used (`Head.passes`) |
| What does not pass | is as if it were not there, and is made again. It is never an error that stops a load. The reasons are told apart, to be counted: `NotAnEntry`; `AnotherLayout`, a whole head of another layout, or with a bit that is not known; `Malformed`, a length out of its bounds, a waveform with a rate of 0, a check that does not hold; `CutShort`, fewer bytes than the head has |
| What replaces one | a whole one takes the place of a part, whatever method made either, and a part never takes a whole one's. Else an entry of the greater form, and of one form the greater method, takes the place of the lesser |
| A newer program's | one of another layout, or with a bit, that the reader does not know is not replaced by it, nor is a whole one of a greater form or method. What it cannot use it does without |
| In every layout | the mark, the layout, the body's length and its bound, the check and the hashes stay where they are and as they are. So a head is checked before its layout is looked at, and a damaged one is made again, never taken for a newer program's |

No step reads outside what it was given, whatever the bytes say.

## Writing one

| | |
|---|---|
| The order | `Entry.of` what it is and the body, which hashes the body and gives the entry's three parts; then those, in any order, at the place that `place` gives; then the file is synced; then the row that names it is committed. So a pull leaves bytes that no row names |
| Its place | behind the last entry that the store in use, or a change that waits for the next one, names in the pack being filled. So nothing is written over an entry that either names |
| The pack is grown | by 16 MiB at a time, to hold the entry and no further than 1 GiB. Where it would pass that, the next pack is begun. A file shorter than what is named in it, as a drive may leave it, is grown back: the entries lost there do not pass |

## How it is checked

[`src/testdata/pack.txt`](../../src/testdata/pack.txt), made by `tools/pack_vectors.py` from this page, apart from the Zig code and with another program's
XxHash64: entries whose body ends a byte before, on and behind the end of a block: the one that the head is in, and the body's own first and second; an empty one, a part, and one of no sound. Then, in Zig:

1. each written as its vector has it, to the byte, and read back
2. a bit changed anywhere in the head, or in the body: that head or that block alone does not pass
3. a block read for another number, or of another length: does not pass. One of another audio, kind or form is told by its head
4. a head cut short at every length, and one whose length says anything at all: refused, with no read past what was given
5. a kind that this build does not know is read, as whoever tidies copies it
6. where the next goes: in a pack that is new, one with room, one to be grown by one step and by several, one that it just fills, one that is full, one whose length is no step, and with an end and a length that no pack has

## Gaps

| Gap |
|---|
| No program writes or reads a pack yet. The files themselves, one writer and the tidying come with the library |
| The room beside the bodies: a head, and half a block on average. For the rows of five minutes that is 2.4%, and for all of 43,669 tracks' about 0.2 GiB, worked out |
| What reading and checking a block costs on the unit is not timed |
