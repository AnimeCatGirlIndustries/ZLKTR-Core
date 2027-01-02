# A deck away: slip and a rev slip

Status: Built.
Source: `src/deck/model.zig` (`slipSettle`, `slipLoop`, `slipLoopUp`, `Holds.away`, and the place underneath in `step`).

What takes a playing deck from where its motor would have it, and puts it back. The deck plays as the platter, the
loop or the pad has it, and one more place is kept beside it: where the motor has gone on to.

## Implements

| Definition | Here |
|---|---|
| spec:deck/slip#away-hand, spec:deck/slip#away-loop, spec:deck/slip#away-hot-cue | `slipSettle`, which compares the deck before an event or a block with the deck after |
| spec:deck/slip#away-slip-loop, spec:deck/slip#two-slip-loops | `slipLoop` and `slipLoopUp`, with the hold `pad` and its key |
| spec:deck/slip#away-rev-slip | [a rev slip](#a-rev-slip) |
| spec:deck/slip#underneath "moves on as the motor would" | `Playing.slip`, moved on in `step` |
| spec:deck/slip#return | `slipSettle`, by the move's row `slip` |
| spec:deck/slip#read-at-the-start "Slip is read only when something begins" | `Deck.slip`, read where a hold begins; and by `pressHot`, for whether a hot cue ends slip |
| spec:deck/slip#stopped-deck | `slipSettle`, `slipLoop` |
| spec:deck/slip#loop-not-slips | `step`: the place goes round a loop while `Holds`' `loop` is not on |
| spec:deck/slip#no-return, spec:deck/slip#jump-away, spec:deck/slip#hot-cue-without | the move's column for slip ([deck.md](deck.md#the-move)) |
| spec:deck/slip#stopped-away, spec:deck/slip#rev-slip-ends | `pressPlay`, which ends a rev slip's hold and no other; `after` |
| spec:deck/reverse-rev-slip#rev-slips, spec:deck/reverse-rev-slip#rev-slip-refused, spec:deck/reverse-rev-slip#slip-reverses, spec:deck/reverse-rev-slip#slip-reverses-back, spec:deck/reverse-rev-slip#slip-reverses-not | the command `reverse`, by the deck's `shift`, `slip` and `reverse` |
| spec:deck/reverse-rev-slip#returns, spec:deck/reverse-rev-slip#no-limit "for as long as the action is kept up" | the hold `rev_slip`, with no time |
| spec:deck/reverse-rev-slip#direction-stays | `Deck.reverse` is not written |
| spec:deck/reverse-rev-slip#jump-at-once, spec:deck/reverse-rev-slip#jump-in-a-rev-slip | `waitFor` and `standing` ([deck-points.md](deck-points.md#a-jump-that-waits)) |
| spec:deck/reverse-rev-slip#hand-in-a-rev-slip | `step`: what a `spin` goes to is the motor's negative |

## Interfaces

| Part | Is |
|---|---|
| `Playing.slip` | the place underneath, a `Position`; none while nothing keeps the deck away |
| `Holds.away` | whether `hand`, `loop`, `pad` or `rev_slip` stands |
| `View.slip`, `View.slip_loop`, `View.rev_slip` | that place's frame; whether the loop keeps the deck away, so that the place does not go round it; whether a rev slip does |

## Behaviour

### The place underneath

It begins as the deck's place when the first hold begins. Each block it goes on by the mean of the motor's step at the
block's two ends, over the block's frames. Round a loop that is not slip's it goes as the walk takes a deck,
`sinc.position.round`. It is held to the track.

### The return

When the last hold ends the deck is put on it at the block's start, before the platter is read, so that block is made
at the motor's step. A `spin` ends there: the platter turning on is passed over until it has been still. The cut is
said only where the place is another.

### A rev slip

The step a block is heard at is the motor's negative, and the motor and the place underneath go on. So its beginning
and its end take no time, whatever the brake's and the start's are, and an end of the track stops neither.

## Limits and budgets

The place underneath and what keeps the deck away are 16 bytes of the deck's. One hold by a pad at a time: the last pressed.

## How it is checked

| Tests | Hold |
|---|---|
| `src/deck/heard.zig`: "what slip takes away it gives back", "a rev slip in a loop is given back where the deck would have been in the loop", "a deck stopped while slip has it away", "the track's end is the end of slip" | that the deck comes back on the sample it would have been on |
| `src/deck/model.zig`: from "with SLIP on a hand holds a playing deck away" to "slip's place goes round a loop that is not slip's" | each thing that takes a deck away |
| the same: from "SHIFT and REV held is rev slip" to "a hand let go of a deck in rev slip" | a rev slip |

## Open

| Open | Decides it |
|---|---|
| Play that stops what is heard with slip on, and the place underneath going on | [deck-rest.md](deck-rest.md#a-pause-with-slip) |
| Whether a load turns slip off | the owner, at the unit |
