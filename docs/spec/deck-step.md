# The step of a deck's block

Status: Built.
Source: `src/deck/model.zig` (`step`, `after`, `approach`, `bend`, `roundLoop`).

How fast a deck goes through its next block, and from where. The motor goes towards what play, the tempo and the
direction ask. What is heard is the motor, or what the platter makes of it. Nothing of a track is read.

## Implements

| Definition | Here |
|---|---|
| spec:deck/brake-start-lift#motor-times, spec:deck/brake-start-lift#evenly "by the same amount in the same time" | `approach` ([the motor](#the-motor)) |
| spec:deck/brake-start-lift#times-measure "for a change of speed as great as the track's own speed" | the same: a share of `unit` a block |
| spec:deck/brake-start-lift#new-time-at-once | the time is read at each block |
| spec:deck/brake-start-lift#turn, spec:deck/brake-start-lift#turn-back, spec:deck/brake-start-lift#turn-stopped, spec:deck/brake-start-lift#start-turned | `turning`, in `step` |
| spec:deck/brake-start-lift#lift-time, spec:deck/brake-start-lift#stop-returning | the platter's `spin`, in `step` |
| spec:deck/brake-start-lift#no-brake "A deck is stopped with no brake, whatever its time" | `stilled`, and `after` at an end |
| spec:deck/brake-start-lift#no-start, spec:deck/brake-start-lift#instant-each-deck | `sound`, which puts the motor at the tempo's step; `startMs`, with `Deck.instant` |
| spec:deck/brake-start-lift#under-hand, spec:deck/jog#play-under-hand | the motor goes on in every state of the platter |
| spec:deck/jog#lets-go-playing, spec:deck/jog#lets-go-stopped | `spin`; for a stopped deck the platter's `released` |
| spec:deck/jog#nudge-bends | `bend` |
| spec:deck/jog#held-flick "the track it could not reach is given up" | `after`, and `After.given_up` |
| spec:deck/jog#through-moves | `scrub`, in `step` |
| spec:deck/jog#in-loop, spec:deck/loop#either-way | `roundLoop` ([a hold in a loop](#a-hold-in-a-loop)) |
| spec:deck/reverse-rev-slip#turns, spec:deck/reverse-rev-slip#turns-stopped | the event `reverse`, and the motor |
| spec:deck/reverse-rev-slip#its-own | `Deck.reverse` |
| spec:deck/reverse-rev-slip#start-is-the-end | `after` |
| spec:deck/reverse-rev-slip#point-sounds-forward | what the motor wants, while `preview` stands |
| spec:deck/reverse-rev-slip#hand-way | `bend`, and the platter's own speed |
| spec:deck/reverse-rev-slip#off-the-start "rests on that frame and is silent until it goes forward" | `Playing.off_start` |

## Interfaces

| Type | Is |
|---|---|
| `Stepped` | what the block is to be: the deck as it begins; `from` and `asked`, the steps at its two ends; the place of a held platter; a cut made at its start, `taken`; whether a move through the track moved the deck; the correction, a reading past the newest reply, and what the platter noted, to be counted |
| `Outcome` | what the block's walk found: where it left the deck, whether a step was held at the greatest, whether it ran off an end |
| `After` | the deck after it, the step it ended at, whether an end was met, and the frames given up |

An empty deck goes through the same calls: its platter is followed, its step is 0 and `Outcome` is not read.

## Behaviour

### The motor

What the motor wants is the tempo's step, or its clock's ([deck-follow.md](deck-follow.md)), for a deck that plays, its negative in reverse, and 0 for one that is
stopped. A deck that a key sounds from a point goes forward whatever its direction. A block takes the motor
`unit × block_frames × 1000 / (rate × time)` nearer, `time` in ms, and with a time of 0 the whole way.

- Where the motor goes the other way from what is wanted it goes to rest first, in the brake's time, and then up in
  the start's. With no brake's time the start begins in the same block.
- While a search is kept up and the platter is `free` or `nudge`, the motor is at what it wants at once.
- It goes on under every state of the platter.

### The platter over it

| State | The step at the block's end |
|---|---|
| `free` | the motor's |
| `nudge` | the motor's, bent by the platter's share of its speed, the hand's way. A motor at rest is not bent |
| `held` | the platter's speed and the correction that keeps the deck on its place ([jog.md](jog.md#a-held-records-place)). At rest, 0, and the deck is put on its place at the block's start |
| `spin` | from the last block's step towards the motor's, in the lift's time. There the platter is free |
| `scrub` | the motor's. At the block's start the deck is moved by the counts since the last block, a turn `scrub_turn_frames` |

In a rev slip "the motor's" is its negative, and in a search kept up the tempo's step forward. A `spin` on a stopped
deck becomes a hold that was let go, before the block is made, and a hold on a playing deck whose jog is
[all rim](jog.md#all-rim) a `spin`. A step past the greatest is held to it.

### The line across a block

A block slides, its step in a line from where the last one ended, while the platter's state is `nudge`, `held` or
`spin`, or the motor has not reached what it wants or a follower has changed its speed, and for one block after. Every other block has one step, and a
block at the track's own step from a whole frame gives the track's frames as they are. Two blocks never slide: a
hold's first, which is at the hand's speed from its start, and one made at rest.

### A hold in a loop

In a loop a place is a place round it. A hold's place is the one nearest the deck of those a whole number of the
loop's lengths apart, so it goes round with the deck. What a block held at the greatest step gives up is measured
the nearer way round as well, and the hold's anchor is moved by it.

### Off the start

A deck that ran back off its first frame rests on it with `off_start` set. Until it goes forward or is put
elsewhere its blocks begin at `Position.before_start`, where nothing is, since a walk from the first frame would
give that frame again in every block. One that only reached the first frame gives it in its next block. A loop from
the first frame takes the deck round.

## Limits and budgets

One `step` and one `after` a block. A step is a `Step` of 64 bits, held to `sinc`'s greatest either way. A
platter's place is read at `tracker.readAt(wake)`, never at the wake itself ([jog.md](jog.md)).

## How it is checked

| Tests | Hold |
|---|---|
| `src/deck/heard.zig`: "a brake slows to silence in its time", "CUE stops a playing deck at once", "CUE and then PLAY within a block" | the motor's times |
| the same: "in reverse the frames come backward", "a turn of the jog off the record bends", "a hand turns the record at its own speed either way", "the track's last frame is heard once" | the direction, a nudge, a hand, an end |
| `src/deck/model.zig`: "with a brake time PLAY again is no cut", "with a start time PLAY is no cut", "with times a change of direction passes through rest" | the lines |
| the same: from "a steady drag" to "a hand braking a coasting spin at 3" | the platter on a deck: a drag, a hold through the count's wrap, a let-go, a flick past the greatest step, a nudge, a move through the track |
| the same: "a hand turning the record of a looping deck goes round the loop with it" and "what a held block gives up past the greatest step is the nearer way round" | a hold in a loop |
| the same: "a deck that ran back off its track's start gives nothing until it goes forward" and "a deck playing in reverse onto its track's start is stopped" | the start |
| the same: "SHIFT and SLIP turn instant start" and the two after it | instant start |

## Open

| Open | Decides it |
|---|---|
| A hand that turns a deck which the start's move left before its loop. Its place is still taken the nearest way round the loop, so a turn of more than half the loop's length in a block moves the deck by whole lengths. No test holds it | whether a start moved past the deck takes the deck with it ([the loop](../../../docs/specs/deck/loop.md#open)) |
| A nudge in a rev slip, and a move through the track in one away from its start: read in the source, held by no test | a test of each |
