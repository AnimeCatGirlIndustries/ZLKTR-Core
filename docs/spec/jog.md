# The jog

Status: Built.
Source: `src/jog.zig`, `src/jog/`.

Two parts. The tracker is a model of the physical platter, kept from every reply of a jog: where the platter
is and how fast it turns, at any time. The platter's state machine says what the platter is doing, and so
what each input does to the deck. A deck runs both on its own thread, the tracker at each reply and the
machine at each reply and once a block. A target reads its jog's bytes into a `Sample`, and gives the jog's
numbers and the machine's thresholds. A recording run again through the two gives what the deck did.

## Implements

| Definition | Here |
|---|---|
| spec:deck/jog#touch-holds "the record is held where the deck is" | `touched`: `held`, by the touch, anchored at the deck's place |
| spec:deck/jog#held-follows "always the same place of the track" | a hold's anchor, set once ([a held record's place](#a-held-records-place)) |
| spec:deck/jog#held-still "A hand's tremble is not heard" | `follow`: the band round the place the platter came to rest at |
| spec:deck/jog#motion-holds "held from where the turn began" | `turned`: `held`, by motion, anchored at the count before the turn and the deck's place then |
| spec:deck/jog#lets-go-stopped "follows the platter until it is still" | `held`, let go: the count followed exactly, until `tick` ends it |
| spec:deck/jog#motion-ends "held until the platter has been still for a moment" | `tick`, after `release_ms` |
| spec:deck/jog#touch-again "held again, from where the deck is" | `touched`, from `spin` |
| spec:deck/jog#brakes-by-hand "slowed by a good part of it or turned round" | `turned`, in `spin` ([a hand before its touch](#a-hand-before-its-touch)) |
| spec:deck/jog#coast-nothing "does nothing until it has been still" | `free`, with `coasting` |
| spec:deck/jog#nudge-bends "by more the faster the turn, to a limit" | `nudgePpm` |
| spec:deck/jog#nudge-becomes-held "held, from where the deck is as that turn begins" | `turned`, in `nudge`, which keeps the way the platter left its rest |
| spec:deck/jog#nudge-paused "the platter does nothing until it has been still" | `tick`: a nudge whose motor has come to rest is `free`, with `coasting` |
| spec:deck/jog#through-first "that ends and the deck is moved through" | `turned`, with SHIFT: `scrub` |
| spec:deck/jog#through-ends "else the platter is the motor's, coasting" | `unshifted` |
| spec:deck/jog#second-way, spec:deck/jog#second-stopped, spec:deck/jog#way-changed | [all rim](#all-rim): `Seen.rim` |
| spec:deck/jog#load-under-hand "puts the new track's first frame under it" | `loaded` |

The speed a let-go comes back at and a deck moved through its track are [the deck's step](deck-step.md)'s, and what slip
does under a hand is [slip](deck-slip.md)'s.

## Interfaces

Every type is a value. Nothing allocates, does I/O or reads a clock: a time is an argument, a `units.MonoNs`
on the clock that the jog's replies are stamped by. There is no float.

| Quantity | Type |
|---|---|
| A count, carried on past its 16 bits | `i64` |
| A place between counts | `i64`, in `one` (2^16) a count |
| A speed or a step | the resampler's `Step`: `unit` is the record's own speed |
| A deck's place | `i64`, in 2^-32 of a frame |

### The tracker

| Type or call | Is |
|---|---|
| `Jog` | the jog's numbers, given at compile time: its counts a turn, a turn's time at the record's speed, its timer's tick and the counts a period spans, and the times and the speed below. Each is in the source with its unit |
| `Sample` | a reply: the absolute `count`, wrapping at 16 bits; the `period`, in ticks, that the last counts took, or none; whether the last count went `down`; the `touch` |
| `Tracker(jog)` | the model. It keeps the last `jog.recent` replies |
| `feed(sample, time, seq)` | takes a reply, with its time and number. Gives `Edges`: the touch gone on or off, a gap in the numbers, and the counts moved, signed |
| `lost(time)` | the link does not answer |
| `at(time)` | where the platter is and how fast it turns, as `At` |
| `readAt(wake)` | the time at which a block made at `wake` reads the platter |
| `rested(time)`, `pastNewest(time)` | whether the platter is at rest; whether a time is past the newest reply |
| `speedOf(period)`, `still` | a period's speed; the speed under which the platter is still |

### The platter

`platter.Of(jog, rate)` has the transitions, for a jog and the rate of the deck's frames. Each
transition takes the tracker to read, and keeps nothing of it.

| Type or call | Is |
|---|---|
| `State` | what the platter is doing, each state with only what it keeps ([the states](#the-states)) |
| `Limits` | the thresholds, given at run time, so that a recording is run again with others without a build |
| `Seen` | what an event needs of the deck: its place, its last step, its motor's step, whether it is set to play, the wake, SHIFT, whether the jog is all rim, the first and the last frame that it can be put on, and the `Limits` |
| `Moved` | the state after, and what is to be counted of it: a hold by motion, one that no touch confirmed, a let-go taken back |
| `touched(state, tracker, seen, on)` | the touch went on or off |
| `turned(state, tracker, seen, moved, time)` | a reply moved the count |
| `unshifted(state, tracker, seen)` | SHIFT was let go |
| `tick(state, tracker, seen, t)` | what the clock alone moves, once a block |
| `loaded(state, tracker, seen)` | a load or an unload |
| `cued(state, tracker, frame)` | a press put the deck on a frame |
| `released(tracker, seen)` | the hold of a deck that stops while its record comes back |
| `resumed(tracker, seen)` | the platter has the jog again, after a loop's end was moved with it |
| `follow(limits, held, p, still)` | a held platter's follow point |
| `correction(limits, e, speed)` | the step that keeps a held deck on its place |
| `nudgePpm(limits, speed)` | how far a nudge bends the motor |
| `framesOfPlace(counts)`, `count_frames`, `settled` | a place in frames; a count's frames; the frame within which a deck is on its place |

## Behaviour

### What the tracker keeps

- The platter's place is the first reply's count and every movement since, each the nearer way round 16
  bits. After a gap in the numbers that is exact unless the platter moved more than 32,767 counts unseen.
- The speed is from the jog's own period, by its timer, and never counts over a reply's time: a reply's time
  is known to about 1 ms, which is 3.6 counts at the record's speed.
- A period is believed only when the last two counts went the same way, and the reply's direction is the way
  the count moved. Until then the speed is 0.
- The first reply after an open, and the first after the link did not answer, has no movement and no speed.
  A touch found down then is given as the touch going on: a hand is on the record. After a loss the count
  goes on from the last one, so that what a hold or a scrub keeps stays in the same count.
- When the link does not answer, the speed is 0 at once, the replies kept are dropped, and the touch is taken
  as off.
- No reply at all is no loss. A hold whose touch is down stays until a reply or a failed link ends it, and no
  time does.

### Where the platter is, at a time

| The time is | Place | Speed |
|---|---|---|
| between two replies | on the line between their counts | on the line between their speeds. Where the older had fallen still before the newer came, the older's fall |
| at or past the newest | the newest count and the speed times the time since, within one count of it | the reply's until its next count is due, and then the fall |
| before the oldest | the oldest's count | the oldest's |

- The next count is due as long after the reply that last moved the count as that reply came after the one
  before it, and at most `cadence_most_ms`.
- The fall is the speed of a period as long as the count is overdue, where that is longer than the reply's
  own. Replies that are few but steady are never overdue, and a platter stopped dead is overdue one such
  interval after its last count.
- A speed under `still` is 0, and a still platter past the newest reply is on its count.
- The platter is at rest when it is still, and a reply has shown it stopped or the count has stood for
  `rest_after_ms`. A slow, meant move whose count still goes on is not at rest.

A block reads the platter `look_back_ms` before its wake, so that the time nearly always falls between two
replies. It never reads before a reply that showed the platter stopped. So the first block that knows of a
stop is made at it, and none slides on at the speed before it.

### The states

The motor runs while the deck is set to play, also as it passes through rest to turn round, and else for
as long as its step is not 0: a deck that brakes has a running motor.

| State | The platter is | What is heard | It keeps |
|---|---|---|---|
| `free` | not acted on | the motor | whether it is coasting: not still since it was let go of, moved the deck through its track, or bent a motor that then came to rest |
| `nudge` | turned at the rim, slowly and one way, while the motor runs | the motor, bent | the way the platter left its rest |
| `held` | the record under a hand, or followed after a let-go on a stopped deck | the platter | its anchor, its follow point and rest, whether the touch or motion began it, when it was let go, and since when it has been still |
| `spin` | let go of on a playing deck | the record on its way back to the motor's speed | until when the let-go is provisional, and a sight of the platter: its speed, time and count, and the deck's place |
| `scrub` | turned with SHIFT | the motor, and the deck's place jumping with the count | the count at the last block |

| From | On | To |
|---|---|---|
| `free`, `nudge` | the touch on | `held`, anchored where the deck is, and at rest if the platter is still |
| `free`, not coasting | an untouched turn, the motor at rest, or faster than the hand's speed | `held` by motion |
| `free`, not coasting | an untouched turn, the motor running, no faster than the hand's speed | `nudge` |
| `free`, coasting | an untouched turn | `free`: nothing |
| `free`, coasting | the platter still | `free`, not coasting |
| `nudge` | faster than the hand's speed, or turned the other way | `held` by motion, anchored at the count before that turn and the deck's place then |
| `nudge` | the platter still | `free` |
| `nudge` | the motor at rest and the deck not set to play | `free`, coasting: a paused deck stands where it was paused |
| `held` | the touch off, the motor running | `spin`, provisional for `release_ms` |
| `held` | the touch off, the motor at rest | `held`, let go |
| `held`, let go or by motion | the touch on | `held` by the touch, its anchor kept |
| `held`, let go or by motion | the platter still and its count standing for `release_ms`, and the deck within a frame of its place | `free` with the motor at rest; `spin` with it running |
| `spin` | the touch on | `held`, anchored where the deck is |
| `spin` | a braking hand | `held` by motion, anchored at the sight |
| `spin` | the record at the motor's speed (the deck's step sees it) | `free`, coasting if the platter still turns |
| `spin` | the deck stopped (the same) | `held`, let go, anchored where the deck is |
| any but `scrub` | a turn with SHIFT | `scrub`, from the count before the turn |
| `scrub` | SHIFT let go | `held` if touched, anchored where the deck is; else `free`, coasting |
| `nudge` | a load, an unload, or a press that puts the deck on a frame | `nudge`: it bends the motor on from there, or ends with it at the next block |
| `held` | the same | `held`, anchored at the new frame, where the platter is |
| `spin` | a load or an unload | `held` if touched, anchored at the first frame; else `free`, coasting |
| `spin` | a press that puts the deck on a frame | `free`, coasting |
| `scrub` | any of them, and a touch | `scrub`. A touch counts when SHIFT is let go |

A let-go on a running motor begins at once. A touch within `release_ms` is a new hold where the deck is then,
and what the deck moved in between is not given back.

### All rim

A jog has a second way, in which its top does not stop the record. The deck has it as its own state, `rim`, turned
over by the command `jog_mode` and kept through a load. The platter's states are the same ones:

| | While the jog is all rim |
|---|---|
| The touch | is not felt: a turn with a hand on the top is an untouched turn, and wherever a state asks whether it is touched it is not |
| A turn, the motor running | is a `nudge`, however fast, and stays one when it turns the other way: of a `free` platter that coasts too. The bend goes by the speed as it is, up to `nudge_most_ppm` |
| A record held as its deck begins to play (PLAY pressed with the wheel turning) | goes to the motor's speed from the one it has, a `spin`, before a block of it is heard |
| A turn, the motor at rest | is a hold by motion, as an untouched one is |
| A platter slowed in a `spin` | is no hand, and the record goes on to the motor's speed |
| A turn with SHIFT | is a `scrub` |

`wayChanged` is the platter's part of the command. To all rim, a record held, by the touch or by motion, is let go as
if the touch went off. Back, a hand on the top holds the record as if the touch came on, and a `nudge` with no hand there
is `free`: the wheel's next turn is judged from where it is then.
While a loop's end has the jog, the platter learns of it when it has the jog again.

### A hand before its touch

A hand that turns the platter is seen in the motion before the touch is.

| State | A hand is |
|---|---|
| `free`, the motor at rest | any untouched turn from rest |
| `free`, the motor running | an untouched turn faster than `hand_speed_ppm` of the record's speed. A slower one is the rim |
| `nudge` | a turn that passes that speed, or goes the other way. A slow drag one way stays a nudge |
| `spin` | a platter that within `grab_window_ms` of a sight has turned round, or lost more than `grab_drop_ppm` of its speed. Only a sight faster than the hand's speed counts: what a lifting hand leaves is slower, and dies by itself |

A spin's sight is taken at the let-go, and again when it is older than the window. A hold by motion is
anchored at that sight in a spin, and else at the count before the turn that is a hand's, and where the deck was then: its place now, less what it has
played since at its last step.

### A held record's place

- A hold takes its anchor once: a count and a frame. The deck's place is the anchor's frame and the follow
  point's movement since the anchor's count. So the same place of the platter is the same sound.
- Under a hand that moves, the follow point is the platter's place exactly.
- When the platter comes to rest under a hand, the follow point is that place while the count stays within
  `hold_band` of it. Only leaving the band ends the rest, and the follow point is then the exact place again,
  with nothing carried. A resting hand that rocks a few counts may read as a speed, and is still a resting
  hand.
- Let go, or held by motion with no touch, there is no band: every count is followed.
- `correction` holds the deck to its place. While the platter moves it is 0 within a count, so that the deck
  does not hunt at a count's edge, and past that the error less a count over `correction_ms`. With the
  platter still it is the whole error over them. It is held to the greater of `correction_floor_ppm` of the
  record's speed and `correction_share_ppm` of the platter's.
- Past the greatest step a block can be made at, the deck's step moves the anchor and counts the frames given
  up.

### What no jog can tell

- A hand put straight down on a still jog makes no motion: a playing record stops when the touch is told.
- A fingertip that never closes the touch is no touch. On a stopped deck it moves the record and does not
  keep it from playing; on a playing one it is the rim, unless it goes faster than the hand's speed.
- A jog's top does not turn with the motor. A hand on it holds the record, and never pushes it.
- A hand that catches a coasting jog takes the jog's speed, which is no longer the record's.

## Limits and budgets

- `at` walks at most `jog.recent` replies, and every other call is straight-line code. Nothing waits and
  nothing is allocated.
- A product that needs it is taken in 128 bits: a few at each reply and each block.

## How it is checked

The tests beside the code, run on the host and in the deck's 32-bit build, each with a jog and `Limits` that
it writes out:

- the tracker: the wrap, a gap, a loss and the reply after it, a period that is not believed, the fall, a
  platter that came to rest between two replies, and the place past the newest;
- the deck's: a hand on the top of a jog that is all rim, on a playing deck and on a stopped one, and the way changed under a hand;
- the platter: the follow point and the band, the correction, a nudge's bend, a load, and a press that puts
  the deck on a frame.

Most transitions are tested through the deck ([deck-step.md](deck-step.md#how-it-is-checked)). On the XDJ-XZ a recording of the jog is
run again through the same code by that player's `tools/jog-replay`, which compares each block and names the
first that differs.

## Open

| Open | Settled by |
|---|---|
| The thresholds are first values | a recording of a hand at the unit |
| A count wraps at 16 bits. A jog with another counter brings its own to 16 in its reader, or `Jog` takes the width | such a jog |
| What the 128-bit products cost | a measure on the unit |
