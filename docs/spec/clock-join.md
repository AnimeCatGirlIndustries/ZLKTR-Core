# A deck kept to a clock

Status: Built.
Source: `src/timing/join.zig`.

At what speed a deck that follows a [clock](clock.md) goes in its next block, and, where it is put
elsewhere, from which place. No program uses it yet.

## Implements

| Definition | Here |
|---|---|
| spec:deck/sync#same-tempo "exactly and not to a shown number" | the speed of a deck in the beat |
| spec:deck/sync#half-and-double "the one that changes the track's own speed least" | `Factor.of` |
| spec:deck/sync#beats-not-bars | `distance` looks at the beat alone |
| spec:deck/sync#past-the-range "more than twice the track's own speed is not followed" | `next` answers null |
| spec:deck/sync#nudge-stays "A nudge moves the deck against the clock and it stays there" | `offset`, which `nudged` sets |
| spec:deck/sync#loop-as-set "no return is put right" | `looped`, which `returned` adds to and `left` drops |
| spec:deck/sync#join-slide "The speed never steps", spec:deck/sync#join-jump, spec:deck/sync#join-beat | `By`, and [how a deck is brought in](#the-next-block) |
| spec:deck/sync#slide-length "4, 8, 16 or 32 beats of the clock" | `constants.sync.slide_beats` |
| spec:deck/sync#near-enough "by a change of speed of 2 parts in a hundred at most" | `constants.sync.near` and `near_speed` |

When a deck follows, and when its nudge ends, is the deck's to say.

## Interfaces

`Kept` is what a deck holds as it follows, in at most 80 bytes. The deck makes it as it begins to
follow, and again as its clock becomes another or its factor is chosen again.

| In `Kept` | Is |
|---|---|
| `factor` | the deck's tempo as a share of the clock's: half, the same or double |
| `offset` | how far from the beat it is kept, in its own beats |
| `looped` | how far the returns of its loop have taken it back, in 2^-16 of its own micro-beats |
| `how` | in the beat, sliding, or waiting for a beat of the clock. It begins as not looked at, and is so again where the deck is found more than 1/32 of a beat off |

| Call | Gives |
|---|---|
| `next(clock, block, track, at, speed, how)` | the block's speed, and the place to begin it at where the deck is put elsewhere. `speed` is that of the block before. `how` is the way chosen, `By`, and a slide's beats. Null where the deck cannot follow: it is brought in when it can again |
| `Factor.of(track, clock, speed)` | the factor whose speed is nearest the one given, the track's own or the deck's, as a ratio, of those of at most twice the track's own; null where there is none |
| `distance(…)` | how far a place is past where the deck is to be, the nearer way. What a nudge and a loop's returns made of it is left out |
| `nudged(…)` | the deck is kept where it now is, as a hand left it |
| `returned(track, in, out, times)`, `left()` | the deck went round its loop so many times, either way; the loop is left |

It is asked about a deck that goes forward with no hand on it and whose track has beats, and about no
other. It knows neither the track's end nor a loop, so a place it gives that is past one is the deck's
to deal with.

## Behaviour

Both answers are worked out anew for each block, from the clock, the block's first moment, the track's
grid and the deck's place, so nothing adds up.

### The next block

| The deck is | Its next block |
|---|---|
| in the beat | at the speed at which its beats are as long as the clock's, half as long or twice, to 2^-32 of a frame a frame. That is one number while neither tempo changes. Within half a frame of its place nothing is added |
| up to 1/32 of a beat off, and within 1 part in 1,000 of the clock's tempo | the same and a small change of speed: what would close the distance in 4,096 frames, 2 in a hundred at the most, which comes and goes over 2,048 |
| up to 1/32 of a beat off, at another tempo | brought in as from further off, but for that no jump moves it: it takes the tempo and then closes the distance as above |
| further off, and slides | over `slide_beats` beats of the clock, x from 0 to 1. Its speed past the clock's goes as `faster * (1 - x)`, where `faster` is how much faster than the clock the deck went as the slide began, and with it a bend of `6x(1 - x)` of what that line leaves, to the nearest beat. So the most it bends is one and a half times what is left, shared over the beats |
| further off, and jumps | put at the nearest place in the beat, or the next one on where that is before the track's start, at the clock's tempo |
| further off, and waits for the beat | as it was, until the block that reaches the clock's next beat. That block begins as a jump does, so the deck's own beat is on the clock's to the frame |

### A tempo that changes

A clock that changes its tempo inside a block has each of its tempos for its part of it, and a track
that does is counted in beats across it. So a deck stays within a frame of its place through both at the
tempos music has, and within three where one of them changes in nearly every block.

A slide goes by the clock's beat and not by time. So each change of the clock's tempo on the way moves
its end by a few frames at most, and they are closed as any small distance.

### A deck or a clock that is moved

A slide knows how far from the beat it is to be at each of its beats, and where its clock is to be as a
block begins. More than 1/32 of a beat from either, the deck or its clock has been moved, as by a nudge,
a loop that was left or a clock put elsewhere. A slide as long as any then begins from where the deck
is, at the speed it has.

A deck that waits for a beat of a clock that is put elsewhere waits for the next one, unless it is put
no more than 1/32 past that beat.

## Limits and budgets

Whole numbers only, in a constant amount of work for a block: no clock is read, and nothing waits or is
allocated. The numbers are `constants.sync`, all first values.

## How it is checked

The tests beside the code make a deck block by block against a clock, as a deck's thread would: each of
the three ways, half and double, a tempo that changes on either side, loops, nudges, a deck or a clock
that is moved on the way, an hour in the beat, and any numbers with no overflow.

## Open

| Open | Settled by |
|---|---|
| The program that calls it: when a deck follows, and the start and the jumps that wait. Its own clock is [master.md](master.md#open)'s | step 6 of the [timing plan](../../../docs/development/timing-plan.md) |
