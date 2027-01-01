# control: what a deck's controls mean

What a controller's knobs, keys and slider mean to a deck, with no controller's bytes in it:
an absolute control that catches up with the value it sets; a key held, with a cool-down
after it is let go; a tempo slider's reading as where it stands, and the tempo a slider
there asks over a deck's range; a deck's vinyl times
(brake, start, lift), their lock and the presets. The deck program reads the XDJ-XZ's
controls through these; the desktop sets the same times and shows the same presets; another
controller is these with its own numbers. They are `zlktr-xz`'s
`src/deck/control/settings.zig`, `surface.zig` (`Hold`) and `tempo.zig`, moved. Their
behaviour is written in its `docs/components/deck/spec/controls.md` ("The brake, start and
lift settings, and the knob", "SHIFT and JOG MODE", "The TEMPO slider and TEMPO RESET").

| File | Holds |
|---|---|
| `src/control.zig` | the map: `catchup`, `hold`, `search`, `tempo`, `vinyl` |
| `control/catchup.zig` | `Line`, `Curve`, `value`, `reaches`, `Catch`, `Turned`: an absolute control's reading as a value, its dead band and stop zones, its catch-up |
| `control/hold.zig` | `Hold`: up, down, or cooling until a time |
| `control/search.zig` | `Numbers`: SEARCH's hold time and how far a tap takes a deck, one definition for every program ([deck.md](deck.md), "Search") |
| `control/tempo.zig` | `Calibration`, `travel`, `place`, `over`, `ranges_ppm`, `range_default`, `next`: a slider's reading as where it stands in its travel, the tempo a slider there asks over a range, and the ranges a deck goes through |
| `control/vinyl.zig` | `Knob`, `Times`, `Preset`, `PresetTimes`, `presets`, `most`, `names`, `Kept`, `Vinyl`: the brake, start and lift, the lock, the presets, the knob that sets them, and what the settings table keeps of them |

The first file is `catchup`, not `catch`: `catch` is a word of Zig's own and cannot name a
declaration.

| Caller | For |
|---|---|
| `zlktr-xz`, `src/deck/control/step.zig` | each deck's `Vinyl` and its two `Hold`s (SHIFT, JOG MODE) in the controls' state; each knob reading to `Vinyl.turned`; each slider reading to `tempo.place` with that slider's calibration |
| `zlktr-xz`, `src/deck/scene/overlay.zig` | what the overlay draws of a deck: its `Vinyl` (the times, the lock, the knob's place and whether it is caught) |
| `zlktr-xz`, `src/deck/config.zig` | stays there: the XDJ-XZ's numbers, given as parameters (the knob's top and band, the cool-down, each slider's calibration, the hold and the range) |
| the desktop | the same times and presets shown and set, kept through the settings table's `vinyl.*` rows |

## Interfaces

Every type is a value; nothing allocates, does I/O or reads a clock. A time is an argument, a
`units.MonoNs`. No float: a value is an integer, a wide product is taken in `i64` or `u64`.

| Type | Is | Kind |
|---|---|---|
| `catchup.Line` | `top: u16` (its highest reading), `band: u16` (readings that are no change, and each stop zone's width), `most: u32` (the value at the top stop) | value |
| `catchup.Curve` | `.line` or `.square`: between the stop zones the value rises with the reading, or with its square over the same range (fine near the bottom, every value still reached) | enum |
| `catchup.value(line: Line, curve: Curve, reading: u16) u32` | within `band` of 0 it is 0; within `band` of `top`, or above, `most`; between, the curve. A reading above `top` is `top`; a `Line` with no room between its zones is all stops, never a fault | function |
| `catchup.reaches(held: u32, was: ?u32, now: u32) bool` | moved from `was` to `now`, on `held` or over it, either way; not read before (`was` null), only on it | function |
| `catchup.Turned` | `moved: bool` (a value moved: a hand's change), `seen: bool` (a change past the band, not a level: what shows the overlay) | value |
| `catchup.Catch` | `reading: ?u16` (its last change's, clamped to `top`), `place: ?u32` (its place as a value on the curve of what it sets), `caught: bool` | value |
| `Catch.turned(self: *Catch, line: Line, curve: Curve, held: *u32, reading: u16, level: bool) Turned` | a reading taken; `held` set when the control has caught it and moved it | method |
| `Catch.follow(self: *Catch, line: Line, curve: Curve, held: u32) void` | what the control sets has changed: its place read on the new curve, caught only if it stands on `held` | method |
| `Catch.uncatch(self: *Catch, held: u32) void` | the value changed under it (a preset, an unlock, a drive's file): caught only if it stands on it | method |
| `hold.Hold` | `.up`, `.down`, `.cooling: units.MonoNs` (held until then) | union |
| `Hold.next(self: Hold, is_down: bool, now: units.MonoNs, cool_down_ns: u64) Hold` | down is `.down`; let go after down cools for `cool_down_ns` (saturating at the clock's end); up told again does not start it over | method |
| `Hold.holding(self: Hold, now: units.MonoNs) bool` | down, or cooling and not yet past | method |
| `tempo.Calibration` | one slider's readings: `bottom`, `centre`, `top` (`u16`) | value |
| `tempo.travel` | 1,000,000: a slider at a stop, in the parts a place is counted in | value |
| `tempo.place(cal: Calibration, hold: u16, reading: u16) i32` | where the slider stands: 0 within `hold` readings of the centre; past it a line to `-travel` at the top and `+travel` at the bottom; held at each beyond its stop, and on a side with no room past the hold | function |
| `tempo.over(range_ppm: u32, at: i32) i32` | the tempo a slider at `at` asks over a range, in parts a million of the track's own speed: `range_ppm * at / travel` towards 0. A place past the travel asks the range; a range above `maxInt(i32)` is taken as it. The deck calls it with its own range (deck.md, "The tempo's range") | function |
| `tempo.ranges_ppm`, `tempo.range_default`, `tempo.next(range: u8) u8` | the ranges a deck goes through, each the tempo at the slider's stop in parts a million, made from the options of the settings row `tempo.range` (60,000, 100,000, 160,000 and 500,000); the row's default, a range's place; the range TEMPO RANGE takes after one, the first after the last | values, function |
| `vinyl.Knob` | `.brake`, `.start`, `.lift`: what the knob sets | enum |
| `vinyl.Times` | `brake_ms`, `start_ms`, `lift_ms` (`u16`): the time to lose, gain, and regain after a let-go, a speed of one; each defaults to its row's default. A deck holds them as this (`Deck.times`) | value |
| `vinyl.Preset`, `vinyl.PresetTimes`, `vinyl.presets` | `.immediate` (0, 0), `.turntable` (700, 700), `.power` (4,000, 2,000): `PresetTimes{ brake_ms, start_ms }`, never the lift; `presets` a const `std.enums.EnumArray(Preset, PresetTimes)`; `Preset.times()`, `Preset.holds(vinyl) bool` | enum, data |
| `vinyl.most(knob: Knob) u32` | the longest time a knob, a preset or a drive sets as `knob`: its row's `max` | function |
| `vinyl.names`, `vinyl.Kept` | the four rows' names, each found in the table at compile time (a missing one does not compile); `Kept{ times: Times, locked: bool }`, with `Kept.of(Table, values: *const Table.Values, deck) Kept` and `kept.into(Table, values: *Table.Values, deck)` for a table `settings.Settings(decks)` | value |
| `vinyl.Vinyl` | `times: Times`, `locked: bool` (its row's default), `knob: catchup.Catch`, `sets: Knob` (what the knob set when its catch was last worked out) | value |
| `Vinyl.of(self: Vinyl, knob: Knob) u32`, `Vinyl.curve(knob: Knob) catchup.Curve` | the time the knob sets as `knob`; its curve, the lift on `.square`, the brake and start on `.line` | method, function |
| `Vinyl.follow(self: *Vinyl, line: catchup.Line, sets: Knob) void` | what the knob sets is now `sets`: if it changed, `Catch.follow` on the new curve; for a caller that changes it without a reading (SHIFT or JOG MODE pressed) | method |
| `Vinyl.turned(self: *Vinyl, line: catchup.Line, reading: u16, level: bool, sets: Knob) catchup.Turned` | `follow(line, sets)`, then the reading to that time, the line's `most` held to `most(sets)`; locked, the place is read but nothing is caught or set, and `seen` still says a change | method |
| `Vinyl.choose(self: *Vinyl, preset: Preset) void`, `Vinyl.toggleLock(self: *Vinyl) void` | a preset refused while locked; the lock always toggles, and unlocked uncatches; a preset taken uncatches | method |
| `Vinyl.apply(self: *Vinyl, from: Kept) void`, `Vinyl.kept(self: Vinyl) Kept` | from and to the settings table's `vinyl.brake_ms`, `vinyl.start_ms`, `vinyl.lift_ms`, `vinyl.locked`; `Kept.of` holds a time past its row's `max` to the `max`; the knob uncatches. The names, defaults and ranges are that table's ([src/settings.zig](../../src/settings.zig)), never repeated here: the code reads them from its rows, and keeps them in a small `Kept` struct read from and written to the table's `Values` | method |

Lifetimes: none outlives a call but the caller's own values; `Catch`, `Hold` and `Vinyl` are
the caller's, kept in its state and handed back each call.

## Rules

| Rule | How |
|---|---|
| The knob is absolute and catches up | after the start, a preset, an unlock, a drive's file, or what it sets changing, it sets nothing until its reading reaches or passes the held value; never read before, only on it |
| A dead band, for a change and a level alike | a reading within `band` of the last change's is nothing. A level (a link's first reply, or the first after lost replies) past the band is taken and shows nothing; the very first reading is taken whatever it is |
| A held value at either end is reached | each stop zone is `band` wide, so a pot resting short of its stop still reaches 0 or `most` |
| No float | the square in `u64`; the slider's line `travel * along / whole` and the range's share `range_ppm * at / travel` in `i64` |
| A reading out of range is clamped | above `top` is `top`; a slider past a stop is held at that stop; a time past its row's `max`, from a drive or a knob whose `most` is larger, is the `max`. Never a panic or an assert on a caller's number |
| The presets are data | a const table both programs show. A preset is never stored: what is kept is the times and the lock, so no preset has a stored number |
| Machine numbers are parameters | the knob's `Line`, the cool-down, each `Calibration` and the slider's hold come from the caller; the ranges are the settings table's |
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

zlktr-xz's tests moved at its numbers, each given in the test: the knob's band 8, top 1,023,
most 5,000 ms; the lift's default 100 ms; SHIFT's cool-down 500 ms; each slider's calibration
(left 17, 8,130, 16,354; right 15, 7,678, 16,337), the hold 96 and the range 100,000 ppm.
Added here: a reading above the top and a line with no room between its zones; a cool-down
past the clock's end; a calibration with no room past its hold, and the widest range; the
presets' table; the vinyl kept through `settings.Settings(2)`'s rows, one deck at a time; a
time past its row's range held to it.

Then the deck's 32-bit tests in the ARMv7 container, and `zlktr-xz`'s whole emulator check at
the adoption.

## Open

- A time is `u32` here, where `zlktr-xz`'s surface keeps `u16` and narrows under a compile-time check that `vinyl.most` fits (its adoption, 3401fb1). Whether core's times narrow to `u16` is left until a second program wants it.
- Whether a preset chosen uncatches the knob (today) or lets a turn update the time is the
  owner's question in `zlktr-xz`; it changes `Vinyl.choose` alone.
- The step's own rules (what a SHIFT, a slider, a knob mean to a deck) follow once
  `zlktr-xz`'s step takes a controller's vocabulary in place of the XDJ-XZ's map.
- The overlay's own tests in `zlktr-xz`'s `settings.zig` (when it pops out and hides) did not
  move: the overlay's times stay there, and a change seen is `Turned.seen` here.
