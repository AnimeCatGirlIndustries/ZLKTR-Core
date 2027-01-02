# A pack: what can be made again from a track's sound

[`src/pack.zig`](../../src/pack.zig). The bytes of an entry, its check, and where the next one goes. It opens nothing: whoever
holds the library reads and writes the files. Which entry is whose, and where it lies, is the [store](store.md)'s. Why there are packs, and who tidies them, is
[library.md](library.md#6-what-is-kept-beside-the-database).

A pack is a file `pack-<nnnn>.zpk`, its number in four digits from 0001. It has no head of its own: it is entries, each beginning at a multiple of 4,096 bytes, a **block**, and what lies between or behind
them means nothing.

## An entry

All numbers little-endian.

| At | Bytes | |
|---:|---:|---|
| 0 | 4 | `zlkp` |
| 4 | 2 | the layout of this head: 1 |
| 6 | 2 | the kind, below |
| 8 | 2 | the form of the body: the kind's own number, which its page states |
| 10 | 2 | the method that made it: a newer one makes the entry again, and a reader does not ask |
| 12 | 4 | the rate of the file it was made from, Hz |
| 16 | 8 | the audio key |
| 24 | 8 | the track's frames at that rate |
| 32 | 4 | the samples left out at the file's start (`skip`), under which the frames are counted |
| 36 | 4 | the body's length, 1 to 8,388,608 |
| 40 | 8 | the check of the head: XxHash64, seed 0, of the 40 bytes before it and then of the hashes behind it |
| 48 | 8 for each block of the body | each block's hash |

| | |
|---|---|
| The body | lies behind the hashes where head and body come to one block at the most: then the entry is one block, and one read. Else it begins at the next block, so that its blocks lie on the drive's, and can be read straight to where they are kept |
| A block of the body | 4,096 bytes from its start on, the last one what is left. Its hash is XxHash64, seed 0, of 16 bytes (the audio key, the kind, the form, and the block's number in the body, in 8, 2, 2 and 4 bytes) and then its own |
| The rest of a last block | 0. It is under no hash |
| Its place | is in none of its bytes, so an entry is copied to another pack as it is |
| A head's length | follows from the body's: 48 bytes and 8 a block. The longest is 16,432, five blocks |

| Kind | | Its body | For five minutes |
|---:|---|---|---:|
| 1 | the waveform's rows | [waveform-sizes.md](waveform-sizes.md#what-is-kept): four bytes a row | 240,000, in 60 blocks with its head |
| 2 | the whole track's waveform | the same: two bytes a column, 1,024 of them | 2,048, in one |

A further kind takes the next number when its form is fixed: the [spectrogram](spectrogram.md#how-it-is-packed), the transients and the grid found ([library.md](library.md#what-is-found-in-a-tracks-audio)). A number is never given
twice.

## Reading one

| Step | |
|---|---|
| The head | its first block is read at the place that the store gives. `Head.bytes` says from it how long the head is, and what is missing is read. Then `Head.read` checks it whole |
| Is it the one asked for | the kind, the form and the audio key are compared by the reader with what it wants (`Head.is`), never taken from the entry |
| A block | is read by its number, and checked with its hash before any of it is used (`Head.passes`) |
| What does not pass | is as if it were not there, and is made again. It is never an error that stops a load. The reasons are told apart, to be counted: `NotAnEntry`, `AnotherLayout`, `Malformed` (a length out of its bounds, a rate of 0, a check that does not hold), `CutShort` |

No step reads outside what it was given, whatever the bytes say.

## Writing one

| | |
|---|---|
| The order | `Entry.of` what it is and the body, which hashes the body and gives the entry's three parts; then those, in any order, at the place that `place` gives; then the file is synced; then the row that names it is committed. So a pull leaves bytes that no row names |
| Its place | the end of the last entry that a row names, or is about to, in the pack being filled. Nothing is written over an entry that a row names |
| The pack is grown | by 16 MiB at a time, to hold the entry and no further than 1 GiB. Where it would pass that, the next pack is begun |

## How it is checked

[`src/testdata/pack.txt`](../../src/testdata/pack.txt), made by `tools/pack_vectors.py` from this page, apart from the Zig code and with another program's
XxHash64: entries whose body ends a byte before, on and behind the end of a first block, and of a second. Then, in Zig:

1. each written as its vector has it, to the byte, and read back
2. a bit changed anywhere in the head, or in the body: that head or that block alone does not pass
3. a block of the same body at another number, and one of another audio, kind or form: does not pass
4. a head cut short at every length, and one whose length says anything at all: refused, with no read past what was given
5. an entry copied to another place passes
6. where the next goes: in a pack that is new, one with room, one to be grown by one step and by several, one that it just fills, and one that is full

## Gaps

| Gap |
|---|
| No program writes or reads a pack yet. The files themselves, one writer and the tidying come with the library |
| The room beside the bodies: a head, and half a block on average. For the rows of five minutes that is 2.4%, and for all of 43,669 tracks' about 0.2 GiB, worked out |
| What reading and checking a block costs on the unit is not timed |
