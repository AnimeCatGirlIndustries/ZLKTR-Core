# control: what a deck's controls mean

**Proposed; documents only.** Plan step 34. Written by `zlktr-xz`'s controls and power line,
committed here by core's session (Colin's choice: that line does not write in core's tree).

What a controller's knobs, keys and slider mean to a deck, with no controller's bytes in it:
an absolute control that catches up with the value it sets; a key held, with a cool-down
after it is let go; a tempo slider's reading as the tempo it asks; a deck's vinyl times
(brake, start, lift), their lock and the presets. The deck program reads the XDJ-XZ's
controls through these; the desktop sets the same times and shows the same presets; another
controller is these with its own numbers. They are `zlktr-xz`'s
`src/deck/control/settings.zig`, `surface.zig` (`Hold`) and `tempo.zig`, moved. Their
behaviour is written in its `docs/components/deck/spec/controls.md` ("The brake, start and
lift settings, and the knob", "SHIFT and JOG MODE", "The TEMPO slider and TEMPO RESET").

| File | Holds |
|---|---|
| `src/control.zig` | the map: `catchup`, `hold`, `tempo`, `vinyl` |
| `control/catchup.zig` | `Line`, `Curve`, `Catch`: an absolute control's reading as a value, its dead band and stop zones, its catch-up |
| `control/hold.zig` | `Hold`: up, down, or cooling until a time |
| `control/tempo.zig` | `Calibration`, `Line`, `ppm`: a slider's reading as parts a million of the track's own speed |
| `control/vinyl.zig` | `Knob`, `Times`, `Preset`, `presets`, `Vinyl`: the brake, start and lift, the lock, the presets, and the knob that sets them |

The first file is `catchup`, not `catch`: `catch` is a word of Zig's own and cannot name a
declaration.

| Caller | For |
|---|---|
| `zlktr-xz`, `src/deck/control/step.zig` | each deck's `Vinyl` and its two `Hold`s (SHIFT, JOG MODE) in the controls' state; each knob reading to `Vinyl.turned`; each slider reading to `tempo.ppm` with that slider's calibration |
| `zlktr-xz`, `src/deck/scene/overlay.zig` | what the overlay draws of a deck: its `Vinyl` (the times, the lock, the knob's place and whether it is caught) |
| `zlktr-xz`, `src/deck/config.zig` | stays there: the XDJ-XZ's numbers, given as parameters (the knob's top and band, the cool-down, each slider's calibration, the hold and the range) |
| the desktop | the same times and presets shown and set, kept through the settings table's `vinyl.*` rows |

## Interfaces

Every type is a value; nothing allocates, does I/O or reads a clock. A time is an argument, a
`units.MonoNs`. No float: a value is an integer, a wide product is taken in `i64` or `u64`.

| Type | Is | Kind |
|---|---|---|
| `catchup.Line` | a control's range: `top` (its highest reading), `band` (readings that are no change, and each stop zone's width), `most` (the value at the top stop) | value |
| `catchup.Curve` | `.line` or `.square`: between the stop zones the value rises with the reading, or with its square over the same range (fine near the bottom, every value still reached) | enum |
| `catchup.value(line, curve, reading) u32` | within `band` of 0 it is 0; within `band` of `top`, or above, `most`; between, the curve. A reading above `top` is `top` | function |
| `catchup.Catch` | an absolute control's state: its last change's reading, its place as a value on the curve of what it sets, whether it has caught the value | value |
| `Catch.turned(line, curve, held: *u32, reading, level: bool) Turned` | a reading taken; `held` set when the control has caught it and moved it. `Turned` says whether a value moved (a hand's change) and whether it was a change seen (shows the overlay) | method |
| `Catch.follow(line, curve, held: u32)` | what the control sets has changed: its place read on the new curve, caught only if it stands on `held` | method |
| `Catch.uncatch(held: u32)` | the value changed under it (a preset, an unlock, a drive's file): caught only if it stands on it | method |
| `hold.Hold` | `.up`, `.down`, `.cooling: units.MonoNs` (held until then) | union |
| `Hold.next(is_down, now, cool_down_ns: u64) Hold` | down is `.down`; let go after down cools for `cool_down_ns`; up told again does not start it over | method |
| `Hold.holding(now) bool` | down, or cooling and not yet past | method |
| `tempo.Calibration` | one slider's readings: `bottom`, `centre`, `top` (`u16`) | value |
| `tempo.Line` | `hold` (readings either side of the centre that are the track's own speed), `range_ppm` (the tempo at each stop) | value |
| `tempo.ppm(cal, line, reading) i32` | 0 within `hold` of the centre; past it a line to `-range_ppm` at the top and `+range_ppm` at the bottom; held at each beyond its stop | function |
| `vinyl.Knob` | `.brake`, `.start`, `.lift`: what the knob sets | enum |
| `vinyl.Times` | `brake_ms`, `start_ms`, `lift_ms` (`u32`): the time to lose, gain, and regain after a let-go, a speed of one | value |
| `vinyl.Preset`, `vinyl.presets` | `.immediate` (0, 0), `.turntable` (700, 700), `.power` (4,000, 2,000): brake and start together, never the lift; a const table | enum, data |
| `vinyl.Vinyl` | a deck's `Times`, its lock, its knob's `Catch` and what it sets | value |
| `Vinyl.turned(line, reading, level, sets: Knob) Turned` | the knob's reading to what it sets now (the lift on `.square`, the brake and start on `.line`); nothing moves while locked | method |
| `Vinyl.choose(preset)`, `Vinyl.toggleLock()` | refused while locked (but the lock itself); each uncatches the knob | method |
| `Vinyl.apply(kept)`, `Vinyl.kept()` | from and to the settings table's `vinyl.brake_ms`, `vinyl.start_ms`, `vinyl.lift_ms`, `vinyl.locked`: the names and ranges are that table's ([src/settings.zig](../../src/settings.zig)), never repeated here | method |

Lifetimes: none outlives a call but the caller's own values; `Catch`, `Hold` and `Vinyl` are
the caller's, kept in its state and handed back each call.

## Rules

| Rule | How |
|---|---|
| The knob is absolute and catches up | after the start, a preset, an unlock, a drive's file, or what it sets changing, it sets nothing until its reading reaches or passes the held value; never read before, only on it |
| A dead band, for a change and a level alike | a reading within `band` of the last change's is nothing. A level (a link's first reply, or the first after lost replies) past the band is taken and shows nothing; the very first reading is taken whatever it is |
| A held value at either end is reached | each stop zone is `band` wide, so a pot resting short of its stop still reaches 0 or `most` |
| No float | the square in `u64`; the tempo line `range_ppm * along / whole` in `i64` |
| A reading out of range is clamped | above `top` is `top`; a slider past a stop is held at that stop's tempo |
| The presets are data | a const table both programs show. A preset is never stored: what is kept is the times and the lock, so no preset has a stored number |
| Machine numbers are parameters | the knob's `Line`, the cool-down, each `Calibration` and the tempo `Line` come from the caller |
| Times | every time is `units.MonoNs`; `Hold`'s cool-down a parameter in ns |

## What stays in zlktr-xz

The control map (which byte is which control), the touch screen's routing (the panel's
geometry), the overlay's times (when it showed and was last adjusted: the screen's), the
controls thread, the step until it takes a controller's vocabulary, and every XDJ-XZ number.
`zlktr-xz`'s `control/settings.zig`, `surface.zig`'s `Hold` and `tempo.zig` are deleted in the
change that adopts these, and its overlay imports `vinyl` from here.

## How it is checked

Pure tests beside each file, moved with their code from `zlktr-xz`, each at the parameters it
names:

- the line's stops and zones, and its monotony for both curves;
- the square's step at a lift of 100 ms (about 13 ms past the band, against about 45 on the
  line);
- catch-up on and over the value, either way;
- the band for a change and for a level;
- a held value at either end caught at its stop;
- `follow` rereading the place;
- the lock and the presets;
- `Hold`'s cool-down, and a level not restarting it;
- the slider's hold, its first step past it, and each stop.

Then the deck's 32-bit tests in the ARMv7 container, and `zlktr-xz`'s whole emulator check at
the adoption.

## Open

- Whether a preset chosen uncatches the knob (today) or lets a turn update the time is the
  owner's question in `zlktr-xz`; it changes `Vinyl.choose` alone.
- The step's own rules (what a SHIFT, a slider, a knob mean to a deck) follow once
  `zlktr-xz`'s step takes a controller's vocabulary in place of the XDJ-XZ's map.
