# What a deck shows

Status: Built.
Source: `src/deck/lights.zig`, `src/deck/model.zig` (`View`, `view`).

A deck as it is shown and reported, and the lights of its keys, its pads, its load key and its jog's ring. Both are
one definition for every program and every reader.

## Implements

| Definition | Here |
|---|---|
| spec:deck/play-pause#shows-playing, spec:deck/cue#shows-on-cue, spec:deck/load#shows-loading | `Lit`, and the blinks of play and the cue point's key |
| spec:deck/cue#shows-marked "when the cue point of the track it holds moves" | `State.marked_ms`, and the blink of the loop's start |
| spec:deck/load#shows-can-load "that the row chosen is a file" | `About.chosen` |
| spec:deck/hot-cue#shows-set, spec:deck/pads#shows-mode | the pads, and the modes' keys |
| spec:deck/pads#shows-pads-loop "any loop of beats of that pad's length, whatever made it" | `loopedPad`, by `Grid.expOf` |
| spec:deck/reverse-rev-slip#shows-reverse, spec:deck/reverse-rev-slip#shows-rev-slip | `State.reverse` |
| spec:deck/slip#shows-slip, spec:deck/slip#shows-away "lit for the first half of each of the track's beats" | `State.slip_on`, `first_half`, `away_ms` |
| spec:deck/brake-start-lift#shows-instant | the pulse of slip's light |
| spec:deck/jog#shows-way | `State.rim` |
| spec:deck/tempo#shows-own-speed "playing or not" | `State.own_speed` |

## Interfaces

### What is shown

`view(deck)` gives a `View`. A reader takes it, and works out nothing of a deck from other fields. A field is added with
its first reader.

| `View` | Is |
|---|---|
| `of`, `frames` | the track's load, none on an empty deck; its length |
| `at`, `transport` | where the next block starts; stopped or playing |
| `on_cue`, `cue` | stopped exactly on the cue point, the frame and no part of one; the cue point |
| `loop` | the loop's state and its two ends |
| `slip`, `slip_loop`, `rev_slip` | the place underneath while the deck is away; that the loop keeps it away; that a rev slip does |
| `tempo`, `range`, `locked`, `caught` | the tempo, and how the slider stands to it |
| `slip_on`, `instant`, `quantize`, `reverse`, `shift`, `pads` | what is on |
| `rim` | the jog is [all rim](jog.md#all-rim) |

An empty deck's view is its levels and its tempo, and nothing of a track.

### The lights

| Type or call | Is |
|---|---|
| `Of(View, rate)` | the lights for a deck of `rate` frames a second |
| `State.seen(view, about, now)` | what the lights show after this view, and since when |
| `State.at(times, now)` | the lights at a time |
| `ending(view)` | whether the track runs out |
| `About` | what the lights go by beside the view: the hot cues that are set, the grid, whether the next track loads, whether what a load would take is a track, and whether the ring is to say that the track runs out |
| `Times` | the blinks' half periods and the pulse's times, in ms. They are a machine's own, written in its configuration, with no default here. None is 0 |
| `Lights` | each key lit or not; each pad and each mode's key a `Colour` |
| `Colour` | red, green and blue, each a share of 255 of its full light; and whether it is dim. A program turns a share into its light's own number |

A program keeps one `State` for each deck and has no rule of its own. It shows the state a view at each look, since
slip's beat goes by the track and is as of the view last seen.

## Behaviour

Each blink begins, lit, when what it shows began.

| The deck | `play` | `cue` | `loop_in` | `loop_out` |
|---|---|---|---|---|
| no track | dark | dark | lit | lit |
| a track loading, whatever it holds | lit | dark | blinks, `loop_in_ms` | lit |
| stopped on its cue point | blinks, `play_at_cue_ms` | lit | lit | lit |
| playing | lit | lit | lit | lit |
| stopped elsewhere | blinks, `play_stopped_ms` | blinks, `cue_stopped_ms` | lit | lit |
| a cue point just marked | as its state | as its state | blinks, `loop_in_ms`, for `marked_for_ms`, but where a loop blinks it | as its state |
| a loop's start marked | as its state | as its state | blinks, `loop_in_ms` | lit |
| a loop that plays | as its state | as its state | blinks, `looping_ms` | with `loop_in` |

| Light | Shows |
|---|---|
| `reloop` | lit while a loop is set; with `loop_in` while it plays; dark with none or with only a start marked, with no track and through a load |
| `reverse` | lit while the direction is reverse and in a rev slip |
| `slip` | lit while slip is on. With instant start on it is turned over for `instant_for_ms` every `instant_every_ms`. While the deck is away neither shows, and it beats with the place underneath. Where no beat is known there, and once that place has stood still for `away_ms`, it blinks, `away_ms` lit and as long dark. Without that a place that stands in a beat would hold it lit or dark by chance |
| `tempo_reset` | lit while the track held is at its own speed |
| `load` | with `loop_in` while the deck loads; else lit while what it would load is a track |
| `ring` | lit. It blinks, `ending_ms`, while the track runs out, where `About.end_warning` has it |
| `top` | lit while the jog's top stops the record, dark while the jog is all rim: the light of the key that chooses, and the jog's own |
| `modes` | white for hot cues, orange for loops, blue for slip loops, red for jumps. The chosen one is lit and the others dim |
| `pads` | for hot cues, white where one is set. In the two modes of loops the pad of the loop that plays blinks with the loop, in its mode's colour. Every other pad is dark, and so are all in those three modes with no track and through a load |

The cue point is taken as marked when the deck comes to stand on it, from playing or from elsewhere, and when the same
track's cue point moves. A load does not mark it.

A track runs out when the deck plays forward and what is left of it, at the deck's tempo, is heard within
`constants.deck.ending_s`, 30 s. A deck that is away is judged by the place it goes back to. Round a loop a track does
not run out, unless the loop is what keeps the deck away.

## Limits and budgets

A `View` is 64 bytes at the XDJ-XZ's numbers, with no pointer, so a program publishes it as it is. `State` is a value.
Times are in ms, on whatever clock a program gives both calls.

## How it is checked

The tests of `src/deck/lights.zig`, each light by its rule, with times no two of which are equal; and "a deck's view" in
`src/deck/model.zig`.

## Open

| Open | Decides it |
|---|---|
| The patterns of `play`, `cue`, `loop_in` and `loop_out`, and the modes' four colours. They are read from recorded frames of the XDJ-XZ's links, each state seen once or twice, and were not compared with the lights themselves. The loop's patterns and every other light are a choice | the lights of the unit, looked at in each state |
| The lights of what is not built: the beat's leader, sync and key lock | each comes with its function |
| A hot cue's own colour | [points.md](points.md) |
| Whether a screen shows the tempo's lock and that the slider is not caught | [the tempo](../../../docs/specs/deck/tempo.md#indications), proposed |
