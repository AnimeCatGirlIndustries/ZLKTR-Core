# One owner of a link's reads and writes

Status: Proposed.
Source: none yet.

How a player's reads and writes of its drives and of the network are put in one order. Which frames are wanted, and how
soon, is [the track cache](track-cache.md#what-is-read-first)'s.

## Implements

None: what a person notices of it is in the definitions of what it reads for, and [the track cache](track-cache.md) names those.

## Interfaces

| Part | Is |
|---|---|
| The shuttle | the one owner of every read and every write on the links that a player's drives and the network share |
| A reader, a decoder | is given a range to make, and says what it made. It does not know which deck has which track |
| A write | one request: a settings file's save, later an entry in a drive's log |

## Behaviour

- Reads are put in order for each link, and not for each drive. Where both sockets are behind one hub, a read for
  one drive slows a read for the other, and an urgent one holds back what is less urgent on either.
- The order is by need, as [the track cache](track-cache.md#what-is-read-first) gives it.
- A write stands after the frames that a playing deck is about to reach and a place just jumped to, and before the cue
  points' ranges, the neighbours' and the rest of a track. It is not left until nothing reads
  the drive: while a track fills and its neighbours are read, that time does not come.
- Once a write has waited its longest, it is next after an urgent read.
- A write is made in parts no longer than a read's, so an urgent read waits for one part at the most. Its syncs are counted
  apart from its parts: a save is one sync, and the sync is the costly step.
- Decoding and the work of the disk and the network are on a core apart from the audio, the controls and the drawing.

## Limits and budgets

| Limit | Value | Kind |
|---|---|---|
| a save's longest wait | 5,000 ms | a choice |
| a write's largest size | a constant with its name, not chosen | open |

Measured on the unit, a 240 s track loaded alone from a stick with the deck program stopped. Reading is under 0.4 s of each, and
the rest is decoding, the change of rate (18.3 s and 31.8 s) and waveforms:

| File | Loaded in |
|---|---|
| WAV, 44,100 Hz | 2,991 ms |
| WAV, 48,000 Hz | 20,625 ms |
| WAV, 96,000 Hz | 35,675 ms |
| FLAC | 6,374 ms |
| MP3 | 7,632 ms |

Measured on the unit, raw reads in order from places not read before, the deck program running with no track playing, one
run. No block was missed in it:

| | |
|---|---|
| one drive | 19.5 MiB/s in a socket, 19.3 behind an external hub |
| two at once | 14.2 MiB/s each |
| one 4 KiB read at a new place | 20 to 30 ms, the least that a jump to frames never read can wait |
| the largest request | 120 KiB, the kernel's |

Measured on one drive: a stall of 1 to 6 s at every 25 to 30 small writes.

## How it is checked

None yet.

## Open

| Open | Decides it |
|---|---|
| A load with the program running and both decks playing; reads through a filesystem; a drive in each socket with no external hub | measurements on the unit |
| How long an urgent read waits behind a sync. A playing deck's frames are in memory before they are needed, so a jump to frames never read is the case a sync can hold up | the same |
