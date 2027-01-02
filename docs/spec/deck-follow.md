# A deck that follows a clock

Status: Built. No program gives a deck a clock yet.
Source: `src/deck/follow.zig`, `src/deck/model.zig` (`step`, `after`, `follows`, `unfollowed`, `tempoOf`).

A deck with sync on is given a clock with each block. Its motor then goes at the speed that keeps its track's beats on
the clock's. That speed, and how the deck is brought into the beat, are `join`'s ([timing.md](timing.md#a-deck-kept-to-a-clock)).
Here is when a deck follows, which of its places does, and what a hand, a loop and slip are to that.

## Implements

| Definition | Here |
|---|---|
| spec:deck/sync#each-deck, spec:deck/sync#sync-stays | `Deck.sync`, turned over by the event `sync`. A load and an unload leave it |
| spec:deck/sync#no-beats, spec:deck/sync#beats-to-come, spec:deck/sync#no-clock | `Follower.speed`, which gives none and keeps nothing |
| spec:deck/sync#follows-while | `drives`, in `step` |
| spec:deck/sync#half-and-double | `Follower.fresh`: by the track's own speed while it stands, and by the deck's after |
| spec:deck/sync#slider-rests | `follows`, asked by `slid`, `ranged` and the event `tempo_reset` |
| spec:deck/sync#off-keeps-speed | `unfollowed` |
| spec:deck/sync#nudge-stays | `Kept.nudged`, told each block of a nudge and the one after; `Follower.jumped`, by `move` and by a jump of time |
| spec:deck/sync#underneath | the place that follows is `Playing.slip` while the deck is away |
| spec:deck/sync#loop-as-set | `Follower.went` and `Follower.seamed`, which tell of each return |
| spec:deck/sync#lost-track | a deck with `Playing.remains` has the clock's tempo and is not brought in |
| spec:deck/sync#when-brought-in | `Kept.how`, begun anew by `Follower.rests` and where `join` finds the deck or its clock moved |
| spec:deck/sync#sounds-at-tempo | the tempo's step, which is the clock's |

## Interfaces

| | Is |
|---|---|
| `Given` | what the deck's thread gives `step` with each block: the clock, whose it is, the moment the block's first frame sounds, the track's grid, and how a deck is brought in. Null where there is no clock to follow, as for the master deck |
| `Follower` | what a deck with a track keeps: `join`'s `Kept`, whose clock that was of, whether the share of its tempo is still to be chosen by the track, whether the motor is the follower's, and a loop's seam not yet told |
| `View.sync` | sync is on |
| `View.follows` | there is a clock, and the deck's tempo is that clock's |

The grid is read at a given time, so a `Given` holds for one `step` and the `after` that goes with it.

## Behaviour

### The motor

With sync on and a clock that the track can be played to, the tempo's step is the clock's, in place of the one of
`Tempo.ppm`. A start goes up to it and a brake down from it, in their times. Once the motor is there, or is at the
deck's own tempo as sync comes on, it is the follower's: each block's speed is `join`'s, with no start's time in it.
It stays so until one of these:

- the deck is stopped, turned round or sounded from a point
- a search is kept up
- a hand has the record, or a spin or a move through the track does, and slip does not keep the deck away
- no more of the track can be read

Under a hand, in a search and in an emergency loop the motor goes towards the clock's tempo as towards any other, and
the deck is brought in from where it then is. Turned round, or with its clock gone, it follows nothing and keeps its
speed.

`Tempo.ppm` is the clock's tempo to the nearest part in a million, and while the deck is being brought in the
motor's. So whatever reads the tempo needs to know nothing of sync, and the deck that follows no more goes on at
that number. The slider has then to meet it.

### The place

What is kept in the beat is the place of the motor: the deck's own, or the place underneath while slip keeps the
deck away. A place that `join` gives is taken round the loop that plays, and back by a beat of the follower's from
past the track's end. On the deck it is `move`'s `sync`, a cut. Underneath, nothing is heard of it.

A block that the follower moves the speed in slides from the last one's step, as any does ([deck-step.md](deck-step.md#the-line-across-a-block)).
What the line leaves of a change, a few frames at the end of a slide, is closed as a small distance is.

### A loop

Each time round is told the follower as it is made: by `after` for the deck, and as the place underneath is moved
for that. A seam that an event makes, as where a loop is halved behind the deck, is kept in `Follower.seam` for the
next block, since an event has no clock. Two seams between two blocks are one, from the first's start to the
second's end. A loop that is left is told by there being none.

## Limits and budgets

One call of `Follower.speed` and one of `Follower.block` a block, each a constant amount of work but for the grid's
search. A `Follower` is 128 bytes of the deck's. There is no clock to read and nothing is published: the program
does both.

## How it is checked

| Tests in `src/deck/heard.zig` | Hold |
|---|---|
| "SYNC slides a playing deck", "brought in by a jump", "brought in on the beat" | the three ways in: the speed's steps, the cuts, and that the deck then stays within a frame of the beat |
| "goes with each change of its clock's tempo", "a stopped deck started with a clock to follow" | the tempo |
| "a nudge of a deck that follows stays" | a nudge, a jump of beats, a jump of time, and sync off and on |
| "a loop of any length on a deck that follows", "slip gives a deck that follows back in the beat", "a hand on a deck that follows has it" | what moves the deck meanwhile |
| "with SYNC turned off, its clock gone or in reverse" | the speed kept, and the slider, the range and the reset |
| "a clock that is there and not followed changes no bit" | a deck with sync off, whatever it is sent |
| "whatever a deck with a clock was sent, once it plays on by itself" | events of every kind and other clocks, from a seed, and then the beat |

## Open

| Open | Decides it |
|---|---|
| A deck that waits to start, and a hot cue or a loop entered again in the beat: `start-in-beat` and `jump-in-beat` | the plan's step 6, third part |
| A track with a tempo and no beat's place, `tempo-alone`. It does not follow | the same, a part of its own |
| What the deck's own clock is as it leaves a block, which another deck follows | the same, second part |
| The work a block takes with a clock, on the XDJ-XZ | its program's `src/measure/turn.zig`, once a deck is given one |
