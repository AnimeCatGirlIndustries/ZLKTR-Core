# Who is master, and who follows

Status: Built.
Source: `src/timing/follow.zig`.

Which deck is the master deck, and which clock each follower follows, worked out in one place. No
program uses it yet. What a person sees of it is in [sync](../../../docs/specs/deck/sync.md).

## Implements

| Definition | Here |
|---|---|
| spec:deck/sync#can-lead, spec:deck/sync#first-leads, spec:deck/sync#master-taken, spec:deck/sync#master-refused, spec:deck/sync#master-passes | [who is master](#who-is-master). A deck that waits to start is the deck's to hold back, and is not built |
| spec:deck/sync#master-follows-none, spec:deck/sync#no-circle, spec:deck/sync#no-clock | [who follows what](#who-follows-what) |
| spec:deck/sync#hand-over, spec:deck/sync#master-moves-nobody | [what a deck owes the rules](#what-a-deck-owes-the-rules), proposed. The count that runs on, `shift`, is built |

## Interfaces

`Follows(shape)` holds the rules. The `shape` says how many decks a program has, how many ports a MIDI
clock can come in on and go out on, and whether it has Link. One thread, the timing thread, calls `turn`
with what everyone asks, each deck's own clock and the moment. It changes `state`, a value to publish,
which nothing else writes, and answers whether it did. What is asked is a standing value and not a
message, so none can be missed.

| A clock's name | Is |
|---|---|
| `global` | the machine's own. It is always there: the timing thread publishes it before its first turn |
| `master` | the clock of the deck that is master. It is none of its own |
| `link`, `midi` and its port | from outside. The timing thread gives `turn` what it hears of them, and `state.outside` says whether each is there, absent, or lost: gone without an end, which is a fault until it is there again |
| `deck` and its number | a deck's own. It is read, and is no clock to choose |

`follows` and `deckFollows` give the clock a follower is to follow now, or none. They are not for what
is shown: a deck's sync is on where it was given a clock, there or not, the master's own too, and the
master deck is `state.master`.

## Behaviour

### Who is master

| | |
|---|---|
| A deck can lead | while it plays a track with beats and has published a clock that holds |
| The first that can | is master. Of two in one turn, the first by number |
| A deck that can lead is made the master | it is. Of two asked for in one turn, the later by number |
| A deck that cannot lead is asked to be the master | refused, counted, and not kept for when it can |
| The master can lead no more, and another can | the other is master. It is not given back unasked |
| The master can lead no more, and none can | it stays the master, and `leads` is false: there is no such clock to follow |
| Its count, when it changes hands | runs on, to the nearest beat. Its beats are the new deck's own, so `shift`, what is added to that deck's count, is a whole number of beats. With both in the beat nothing moves. Its bars are the new deck's. Where the old one has no clock left, `shift` stays |

### Who follows what

| | |
|---|---|
| A follower | a deck, a MIDI port out, the Link session, the mixer. Each asks for a clock or for none, and has the one the state gives it |
| The master | does not follow itself. What it asked for stays, and has its effect when another is master. It may follow any other clock |
| A clock that is not there | is followed by nobody, and stays chosen |
| A circle | refused. There is one that can be: Link follows the master while a deck follows Link. Any deck counts as the master in it, since any can come to be it, so no change of hands closes one |
| A clock the program has not, and `deck` | refused |
| What is refused | is counted once, and the follower keeps what it had. `asked` beside `given` shows it. It is given as soon as it may be, in the same turn where another lets go |
| A deck that is refused | asks from then for what it was given, which turns its sync off where that was nothing: a press is answered when it is made, and not minutes later. Link's choice and a MIDI port's are settings, and stand |
| `followed` | someone follows the master and would be moved with it: a deck that plays, a MIDI port out, or Link. The mixer does not count, as it is told the beat again |

### What a deck owes the rules

Proposed: no deck does it yet. As the one who writes its clock, a deck is to keep it so:

| | |
|---|---|
| On its track | is at the place the deck's distance from a clock is measured from: where its motor is and not what is heard in slip, and in a loop as if it had not looped. So two decks in the beat stay so, whichever of them loops and takes the master |
| While nobody follows it: it is not the master, or `followed` is false | is kept on its track. So a deck that comes to be master has its clock on its track already, and `shift` is worked out from that. In reverse or a scratch the count goes back with the track |
| While it is the master and `followed` | runs on, whatever its track does. Its beat moves only where the deck itself follows another clock, as Link, and that moves. Who follows it is then brought in, as by any clock that moves |
| When it is put on its track | its beat moves to the nearest at which it is right, by half a beat at most, and `bar_from` to the nearest at which its bars are, by less than a bar. So a jump moves neither number by what the deck jumped. `shift` is not worked out again, and need not be |
| When the deck stops | stays as it was with `playing` false, and is put on its track as the deck starts |

## Limits and budgets

A turn is constant work for the decks, ports and followers of a `shape`. Whole numbers only. No clock is
read, and nothing is allocated.

## How it is checked

The tests beside the code:

- the first to be master
- a master that stops or has no beats
- each deck made the master, one that cannot lead, both at once, and the count of presses wrapped
- ten thousand changes of hands with the count unmoved, and changes out of the beat
- the master's own choice
- who counts as following
- the circle from either end, at once, and let go
- clocks that no one may choose
- a clock absent, there, lost and back, each told once
- a master whose clock is gone or is none
- twenty thousand turns of anything, held to the rules above

## Open

| Open | Settled by |
|---|---|
| How a deck follows the clock it is given, and puts its own on its track | step 6 of [the plan](../../../docs/development/timing-plan.md) |
