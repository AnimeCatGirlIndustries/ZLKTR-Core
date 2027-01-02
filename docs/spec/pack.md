# A pack: what can be made again from a track's sound

Status: Built.
Source: `src/pack.zig`.

The file that keeps a track's waveforms, its spectrogram and whatever else can be made again from its sound: an entry's bytes, its check, and where the
next one goes. Nothing here opens a file: whoever holds the library reads and writes them, as the [trial library](schema.md#the-trial)'s keeper does, which no program uses yet. Which entry is whose and where it lies is the [store](store.md)'s, and why there are packs and
who tidies them is [library.md](library.md#6-what-is-kept-beside-the-database)'s.

## Implements

None: what is kept with a track has no definition yet.

## Interfaces

A pack is a file `pack-<nnnn>.zpk`, its number in four digits from 0001. The one that is filled is the last that anything names, and the next number follows when it is full. A number comes again only once nothing names its pack. It has no head of its
own. It is entries, each beginning at a multiple of 4,096 bytes, a **block**, and what lies between or behind them means
nothing.

### An entry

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
| The body | lies behind the hashes where head and body come to one block at the most: then the entry is one block, and one read. Else it begins at the next block, so that its blocks lie on the drive's and can be read straight to where they are kept |
| A block of the body | 4,096 bytes from its start on, the last one what is left. Its hash is XxHash64, seed 0, of its bytes. They are numbered from 0, in the order of their hashes, and as the head's check is over those, whose block it is and which cannot be mistaken |
| What lies between | the hashes and a body that begins at the next block, and behind the body to its last block's end, is 0. It is under no hash, and a reader does not look at it |
| A body of no length | says that there is nothing, as of a track with no transients. So it is not looked for again |
| Its place | is in none of its bytes, so an entry is copied to another pack as it is |
| A head's length | follows from the body's: 48 bytes and 8 a block |

| Kind | | Its body | For five minutes |
|---:|---|---|---:|
| 1 | the waveform's rows | form 1: [four bytes a row](waveform-sizes.md#interfaces) | 240,000 bytes, in 60 blocks with its head |
| 2 | the whole track's waveform | form 1: two bytes a column, 1,024 of them | 2,048, in one |

A further kind takes the next number with its form, and a number is never given twice: the [spectrogram](spectrogram.md#how-it-is-packed), the transients and the grid found
([library.md](library.md#what-is-found-in-a-tracks-audio)), an MP3's sample index and [the jog's artwork](drive.md#a-tracks-artwork-for-a-decks-jog). Artwork is no track's: it has its own hash
in place of the key, and a rate, frames and `skip` of 0.

### Calls

| Call | Does |
|---|---|
| `Head.bytes(first)` | how long a head is, from its first block. At most the longest, whatever the bytes say |
| `Head.read(given)` | the head checked whole, or why not |
| `Head.is(key, kind, form)` | whether it is the one that was asked for. A reader compares; it never takes them from the entry |
| `Head.layout`, `blocks`, `blockBytes(number)` | where the body begins, by `Layout.of` its length; how many blocks it has; and how long one is |
| `head_room` | the room that the longest head takes, in whole blocks: what a caller of `of` gives, and enough for any `read` |
| `Head.passes(number, block)` | whether a block is that one of this body, as it was written |
| `Entry.of(what, body, head)` | an entry's three parts to write, with the body hashed |
| `place(…)` | where the next entry goes, and how long the pack is to be |

## Behaviour

### Reading one

- The first block is read at the place that the store gives, and what is missing of a longer head after it. A block is checked before any of it
  is used.
- What does not pass is as if it were not there, and is made again. It is never an error that stops a load. The reasons are told apart, to be
  counted: `NotAnEntry`; `AnotherLayout`, a whole head of another layout or with a bit that is not known; `Malformed`, a length out of its
  bounds, a waveform with a rate of 0, or a check that does not hold; `CutShort`, fewer bytes than the head has.
- In every layout the mark, the layout, the body's length and its bound, the check and the hashes stay where and as they are. So a head is checked
  before its layout is looked at, and a damaged one is made again and never taken for a newer program's.
- No step reads outside what it was given, whatever the bytes say.

### Writing one

The order and the files are for whoever holds the library, which is not built. `place` works out the place and the size.

- The entry's parts are written at its place, in any order; then the file is synced; then the row that names it is committed. So a pull leaves bytes that no
  row names.
- Its place is behind the last entry that the store in use, or a change that waits for the next one, names in the pack that is being filled. So nothing is
  written over an entry that either names.
- A pack is grown by 16 MiB at a time, to hold the entry and no further than 1 GiB. Where it would pass that, the next pack is begun. A file shorter than
  what is named in it, as a drive may leave it, is grown back, and the entries lost there do not pass.

### Which one takes the other's place (proposed)

For whoever holds the library. Nothing does it yet.

- A whole one takes the place of a part, whatever method made either, and a part never takes a whole one's. Else an entry of the greater form, and of
  one form the greater method, takes the place of the lesser.
- One of another layout, or with a bit, that the reader does not know is not replaced by it, nor is a whole one of a greater form or method. What it cannot use
  it does without.

## Limits and budgets

| Limit | Value | Kind |
|---|---|---|
| a block | 4,096 bytes (`pack.block_bytes`) | a format fact |
| a body | 8 MiB (`pack.body_bytes_most`). Of the waveform's rows that is a track of 2 h 54 min 45 s. A longer one is not made, and the whole track's waveform it still has | a format fact |
| the longest head | 16,432 bytes, in five blocks | follows |
| a pack | 1 GiB, grown 16 MiB at a time | a choice |
| the room beside the bodies | a head and half a block on average: 2.4% for the rows of five minutes | worked out |

## How it is checked

- The tests in `src/pack.zig`, against `src/testdata/pack.txt`, which `tools/pack_vectors.py` makes from this page apart from the Zig code: bodies that
  end a byte before, on and behind the end of a block, an empty one, a part, and one of no sound; each written to the byte and read back.
- A bit changed anywhere: that head or that block alone does not pass. A head cut short at every length, and one whose length says anything at all, is refused with no
  read past what was given.
- Where the next goes: a pack that is new, one with room, one grown by one step and by several, one just filled, one full, and lengths that no
  pack has.

## Open

| Open | Decides it |
|---|---|
| The files themselves, their one writer and the tidying | the [library](library.md#9-order-of-work) |
| What reading and checking a block costs on the unit | a measurement |
