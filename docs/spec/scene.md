# scene: the screen as data, from a model of plain fields

The deck's screen as a frame's list of draw commands, built from a screen model of plain
fields or this library's own types, and nothing else, so that the same model is the same list
every time. The deck builds its screen with it; the desktop is to build the same screen from
a model it makes, to develop the screen there and verify it last on the emulator and the unit.

| File | Holds |
|---|---|
| `src/scene.zig` | the map, and `Scene(comptime layout: Layout) type`, the namespace every part is reached through |
| `scene/layout.zig` | `Layout`: a machine's numbers for its screen, integers and one enum type |
| `scene/screen.zig` | the whole frame: the decks' view, the browser or the menu over it, the pairing box, the overlays; the ground alone in standby; the blink, counted in panel refreshes |
| `scene/decks.zig` | each deck's band (its track's name, PLAY or PAUSE, its tempo, the next track loading or refused, its CUE or LOOP line, a loop that is a power of two of the grid's beats said in beats, `LOOP 4 BEATS`, `LOOP 1/2 BEAT`), its whole-track strip with the playhead's mark, the cue's tick, each hot cue's tick and the loop's span, and its scrolling lane with the cue's and the loop's lines and each hot cue's line, its number (1 to 8) over the line's left end. The hot cues share one ink, `hot`. Each stored loop is a span on the strip at half the deck's own loop's cover and under it, and its in and out lines across the lane, fainter than the deck's own (`stored_cover`). The grid's beats are lines across the lane in the ink `beat`, a bar's first whole and the others fainter (`beat_cover`), from the grid's anchors alone: a tempo with no anchor has no beat's place and draws none, and no beat is drawn before the first row or past the last the lane shows. Beats nearer than 8 rows (`beat_rows_least`, so more than `lane_beats` in sight) are not drawn: lines that close say nothing, and the list holds a known most. At the right end of the band's first line, dim, what the pads send (`HOT CUE`, `BEAT LOOP`, `SLIP LOOP`, `BEAT JUMP`), `Q` before it while quantize is on and `S` before that while slip is, a space between, the name giving up that room and a space; at the right end of the third line, beside CUE or LOOP, the deck's tempo in beats a minute to the hundredth (`128.00`): the grid's at the playhead, at the deck's tempo, and nothing with no grid or above `999.99`. The covers, the 8 rows and the two inks' colours are choices, first values for an eye at the panel |
| `scene/overlay.zig`, `scene/overlay_times.zig` | each deck's brake, start and lift panel and its flank block, from `control.vinyl` ([control.md](control.md)); when it is out, from two times |
| `scene/menu.zig` | the settings menu: its tabs, named by the caller, and a tab's rows of text, scrolled |
| `scene/browser.zig` | the file browser: its buttons, the path, a page of rows each a name, what it is and whether OPEN enters it; at the path's right, where the page stands in its folder and how many names are not shown; in the rows' place, why a folder was not read (`files.Fault`, a line for each) or that it has nothing to show |
| `scene/pairing.zig` | the pairing code's box, its figures drawn as fills, from `ninep.pairs`' view |
| `scene/targets.zig` | every touch target's place: the same boxes the scene draws, which the caller hit-tests |
| `scene/cell.zig`, `scene/palette.zig` | a cell's text and mark; the inks by what each is for, and their colours |
| `scene/face.zig`, `scene/face/` | the face: Spleen 8x16, read at compile time into a `draw.Face` and its page |

| Caller | For |
|---|---|
| `zlktr-xz`, `src/deck/threads/Draw.zig` | a frame each refresh, from the model its `threads/screen_model.zig` makes of what the threads publish, and the browser's page as the navigator publishes it |
| `zlktr-xz`, `src/deck/control/` | `targets` to hit-test a touch, `overlay_times` for the overlay's state |
| the desktop | the same frames from a model it makes, drawn by its own display |

## Interfaces

`Scene(comptime layout: Layout)` returns a namespace of the parts above, each reaching the
layout through it, none keeping its own copy. `Layout` is a plain struct of `comptime_int`
fields and `Deck: type`, an enum with `left` and `right`. Each part that depends on the
layout is `pub fn Of(comptime N: type) type`, reaching the layout and its siblings through
`N`. A part's tests are inside its instance, since Zig lets no generic struct share a name
with its file's level; `scene.zig`'s test block runs them through `std.testing.refAllDecls` of
`Scene(layout.for_tests)`, the XDJ-XZ's numbers kept as test data. Pure: no I/O, no allocation, integers only. A
frame is built into the caller's `draw.List`, reset first. What each part is given (a deck's
view, the menu's rows, a browser page, the pairing) holds slices that must stay as they are
until the build returns, and nothing is kept between frames.

`Layout` is a plain struct, given once by the program, each value with its source in the
program:

| Field | Is |
|---|---|
| `panel_width`, `panel_height` | the panel, in pixels |
| `Deck` | the program's deck enum type, two members: the first drawn on the left, the second mirrored on the right |
| `flank_width`, `header_height`, `overview_width`, `marker_height`, `cue_tick_height`, `lane_margin`, `playhead_row` | the side columns, the bands, the strip, its marks, the lane and the playhead's row |
| `overlay_*`, `menu_*` (with `menu_tabs`, `menu_label_chars`), `pairing_*`, `browser_row_end` | the overlay's, the menu's, the pairing box's and the browser's sizes |
| `loop_strip_cover`, `loop_lane_cover`, `loop_out_looping`, `overlay_dark` | covers and line heights |
| `rate` | the frames a second a deck's places are in (the deck's 44,100) |
| `blink_frames` | the screen's one blink, counted in panel refreshes |
| `overlay_hide_ns`, `overlay_pop_ns`, `pairing_said_ns` | spans, in nanoseconds, never a bare count of milliseconds |

The model's parts, in the scene's own types or this library's:

| Part | Is |
|---|---|
| A deck's view, `decks.DeckView` | its name, transport, tempo, waveform sources, place and length, cue, loop (the deck's own `LoopView`: its state and its ends) and the power of two of beats it is long when it is one (`loop_beats`), the hot cues set (`hot`, by number, in frames), the stored loops kept (`loops`, by number, each a `sinc.Loop`, its two ends in frames), the track's grid (`grid`, a pointer to `model.grid.Grid` in the deck's frames, or none), what the pads send (`pads`: HOT CUE, BEAT LOOP, SLIP LOOP or BEAT JUMP, or none to say nothing of them), whether quantize is on (`quantize`) and whether slip is (`slip`), and the next track loading or its `Refusal`. A field left at its default draws nothing: a program that fills none of the last five draws what it drew before them |
| The overlay's, `overlay.PanelView` | core's `control.vinyl`, and two moments, `units.MonoNs` |
| A menu, `menu.Shown` | the tabs' names, the tab shown, its scroll and its rows, each a label, a value or none for a heading, dim or not, touched or not |
| A browser page | this library's `browser.Page` ([browser.md](browser.md#a-row-and-a-page)) |
| The pairing, `pairing.Pairing` | core's `ninep.pairs` view, and the last desktop's name, at most `discovery.name_most` |

Of this library the scene takes `control.vinyl`, `Refusal`, `browser` (a page, its rows, a
socket's drive), `files.Fault`, `ninep.pairs`' view, `discovery.name_most`, `model.grid` (a
deck's beats and its tempo), `model.points`' count of stored loops, and the deck's own words
for a loop and a pad mode (`LoopView`, `sinc.Loop`, `PadMode`), and those suffice: nothing of a program is reached (checked by the screen line).

## The face

Spleen 8x16 by Frederic Cambus, BSD 2-Clause. Its BDF, cut to U+0020 to U+007E and U+00A0 to
U+00FF (191 glyphs), and its LICENSE sit under `src/scene/face/`, with the README of the cut
(the release, its hash, the cut's command) and each file's SHA-256, as `third_party/minimp3`'s
README is. They sit under `src/`, not `third_party/`, because this library has no build-time
imports (`zlktr-xz` builds it from `src/root.zig` by path), and `@embedFile` reaches only
under `src/`. `face.zig` reads the BDF at compile time into the glyphs and a page of 250 by
144. The licence's notice is kept with the files.

## Rules met

- std, `draw` and this library only; no I/O, no allocation, integers only.
- A machine's numbers are one compile-time value, `Layout`, as `Settings(decks)` and
  `Convert(rate, chunk)` take theirs; a panel's geometry stays the program's and reaches this
  library as that value.
- A moment is a `units.MonoNs` (a frame's `lit_ns`, the overlay's showing and last change); a span is nanoseconds from `Layout`; the blink is counted in refreshes. `units.MonoNs` is a clock reading, never a duration.
- What the menu's rows say and what a touch on a row means stay the program's: the scene
  draws rows of text and gives places.

## What stays in zlktr-xz

`threads/screen_model.zig` (what the program's state says: a deck's view from its report and
lane, the menu's words), `disk/browser.zig` (the navigator, whose view hands out the
[page](browser.md#a-row-and-a-page) the scene draws), `control/menu.zig` (the menu's
tabs and rows and what a touch acts on), the draw thread, the display, `config.zig`'s values
(given as `Layout`) and the board.

## Before it moves, in zlktr-xz

1. The menu's meaning out of the scene: done (`zlktr-xz`'s branch `scene-menu-meaning`).
2. The scene's numbers through one `Layout` inside `zlktr-xz`, so that every part reads
   `layout`, and its times as moments, spans and refreshes as above: built on `zlktr-xz`'s
   branch `scene-layout`. Then the move is a copy.

## How it is checked

The scene's own tests, moved whole (about 90: each part's frame, its largest fitting its
list, targets and hit-testing, the face's glyphs and page, the times), at `zlktr-xz`'s layout
given as a test's `Layout`. Then the deck's 32-bit tests in the ARMv7 container. At adoption,
`zlktr-xz`'s display area on the emulator: the pictures of the whole program, the touch
through the controls thread to a picture, and the display's rate.
