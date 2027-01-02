# What a deck's controls mean

Status: Built.
Source: `src/control.zig`, `src/control/`.

What a player's knobs, keys and sliders mean to a deck, with no player's bytes in it: a control that
catches up with the value it sets, a key that counts as kept up for a moment after it is let go, the tempo
that a slider asks, a search's numbers, and a deck's brake, start and lift with their presets and lock. A
target reads its own controls and gives its own numbers. Which control is which is the target's map.

## Implements

| Definition | Here |
|---|---|
| spec:deck/brake-start-lift#catches "reaches the time or passes it" | `catchup.Catch.turned` |
| spec:deck/brake-start-lift#caught-anew "the control is caught only if it asks the time there is" | `Catch.uncatch`, after a preset, an unlock and times put back; `Catch.follow`, when what it sets has changed |
| spec:deck/brake-start-lift#sets-locked "Where the control stands is remembered" | `Vinyl.turned`: the place is read, and nothing is caught or set |
| spec:deck/brake-start-lift#preset "The lift's stays" | `Vinyl.choose`. A `PresetTimes` has no lift |
| spec:deck/brake-start-lift#preset-locked "nothing" | `Vinyl.choose` |
| spec:deck/brake-start-lift#lock "The times stay" and spec:deck/brake-start-lift#unlock "The times stay" | `Vinyl.toggleLock` |
| spec:deck/brake-start-lift#span "A time is from 0 to 5 s" | the rows `vinyl.*` of `src/settings.zig` have the span and the times a deck begins with. `vinyl.most` reads it |
| spec:deck/brake-start-lift#one-control "One control may set all three" | `vinyl.Knob`, given with each reading |
| spec:deck/brake-start-lift#short-lift "more finely near 0" | `Vinyl.curve`: the lift on `.square`, the other two on `.line` |
| spec:deck/brake-start-lift#times-kept "kept with a drive's settings" | `vinyl.Kept`, `Vinyl.kept` and `Vinyl.apply`. When they are put back is the caller's |
| spec:deck/tempo#middle-holds "asks exactly zero" | `tempo.place`, `hold` readings either side of the middle |
| spec:deck/tempo#range-steps "the first after the last" | `tempo.next`, over the options of the row `tempo.range` |
| spec:deck/search#tap-beats "it jumps 4 beats" and spec:deck/search#tap-no-grid "it jumps 2 s" | `search.Numbers`, `tap_beats` and `tap_no_grid_ms` |
| spec:deck/search#tap-step "a 150th of a second" and spec:deck/search#tap-far "it jumps 20 s" | `steps_a_second`, `large_ms` |
| spec:deck/search#kept-time "330 ms" and spec:deck/search#heard-and-skips "133 ms" | `hold_ms`, and `scan_heard_ms` with how far a skip goes either way |

That a tempo's slider is caught is the deck's own ([deck-tempo.md](deck-tempo.md)).

## Interfaces

Every type is a value that the caller keeps and gives back. Nothing allocates, does I/O or reads a clock: a
time is an argument, a `units.MonoNs`. There is no float.

| Type or call | Is |
|---|---|
| `catchup.Line` | a control's numbers: `top`, its highest reading; `band`, the readings that are no change and the width of each stop's zone; `most`, the value at the top stop |
| `catchup.Curve` | `.line`, the value rising with the reading, or `.square`, with its square: fine near the bottom, and every value still reached |
| `catchup.value(line, curve, reading)` | the value a reading asks |
| `catchup.Catch` | a control: its last change's `reading`, its `place` as a value, and whether it is `caught` |
| `Catch.turned(line, curve, held, reading, level)` | takes a reading, and sets `held` when the control has caught it and moved it. Gives `Turned`: `moved`, a hand changed the value; `seen`, a hand turned it, which is what shows a panel |
| `Catch.follow(line, curve, held)` | what the control sets has changed: its place is read again on the new curve |
| `Catch.uncatch(held)` | the value changed under it |
| `hold.Hold` | a key: `.up`, `.down`, or `.cooling` until a time |
| `Hold.next(is_down, now, cool_down_ns)` | the key after a reading |
| `Hold.holding(now)` | whether it counts as kept up |
| `tempo.Calibration` | a slider's readings at its `bottom`, `centre` and `top` |
| `tempo.place(cal, hold, reading)` | where the slider stands, from `-travel` at the top to `+travel` at the bottom. `travel` is 1,000,000 |
| `tempo.over(range_ppm, at)` | the tempo a slider there asks over a range, in parts a million of the track's own speed |
| `tempo.ranges_ppm`, `tempo.range_default`, `tempo.next(range)` | the ranges, the one a deck begins at, and the one after another |
| `search.Numbers` | a search's numbers, each in the source with its unit. A deck takes them as they stand |
| `vinyl.Times` | `brake_ms`, `start_ms`, `lift_ms` |
| `vinyl.Preset`, `vinyl.presets` | `.immediate`, `.turntable`, `.power`, and the two times of each. `Preset.holds(vinyl)` says whether the times there are, are a preset's |
| `vinyl.Vinyl` | a deck's: its `times`, whether they are `locked`, the `knob` as a `Catch`, and what it `sets` |
| `Vinyl.turned(line, reading, level, sets)` | a reading to the time that the knob sets |
| `Vinyl.follow(line, sets)` | what the knob sets is now `sets`, with no reading: another key was pressed |
| `Vinyl.choose(preset)`, `Vinyl.toggleLock()` | a preset, and the lock |
| `vinyl.Kept` | the times and the lock as a table of settings has them, from it (`of`) and into it (`into`). `Vinyl.apply` and `Vinyl.kept` go to and from it |

## Behaviour

### A control that catches up

- It sets nothing until its reading reaches or passes the value that is held, and follows it from then on.
  A control that has never been read is caught only when its first reading is on the value.
- A reading within `band` of the last change's is nothing.
- A level is a reading that nobody made: a link's first reply, or the first after replies were lost. Past
  the band it is taken and is not `seen`. The very first reading is taken whatever it is.
- Each stop has a zone `band` wide. So a knob that rests short of its stop still reaches 0 or `most`, and a
  value held at either end can be caught.
- A reading above `top` is `top`. A `Line` with no room between its zones is all stops.

### A key let go

A key let go after it was down counts as kept up for the cool-down. One that is told up again does not begin
it anew. A cool-down past the clock's end stops there.

### A slider

- Within `hold` readings of its centre it stands at 0. Past that it goes in a line to either stop, and a
  reading past a stop is the stop. On a side with no room past the hold it is at that stop.
- `over` rounds towards 0, and a place past the travel asks the range.

### The times

- The names, spans and first values of the three times and the lock are rows of `src/settings.zig`. A name
  that is not there does not compile.
- A time read from a table past its row's most is the most, and the knob's line ends there too.
- A preset is not stored: what is kept is the times.

## Limits and budgets

Every call is a few whole-number operations, in 64 bits where a product needs them. No reading, time or
calibration a caller can give is a fault.

## How it is checked

The tests beside each file, at numbers that each test gives: both curves rising throughout and the square's
fineness near 0; the catch on a value and over it, from either side, and at either end; the band for a turn
and for a level; `follow` reading the place again; the lock and the presets; a cool-down not begun anew, and
one past the clock's end; a slider's hold, its first step past it, each stop, and a calibration with no
room; times through a table of settings, one deck at a time, and one past its span. They run on the host and
in the deck's 32-bit build.

## Open

| Open | Settled by |
|---|---|
| Whether the next turn after a preset should take the time over, and not wait to reach it. It changes `Vinyl.choose` alone | [the definition's open point](../../../docs/specs/deck/brake-start-lift.md#open) |
| What a key, a knob and a slider do to a deck, in the words of no player: today each target's own step says it | the interface, when a deck's vocabulary moves here |
