# scene: the screen as data, from a model of plain fields

The deck's screen as a frame's list of draw commands, built from a screen model of plain
fields or this library's own types, and nothing else, so that the same model is the same list
every time. The deck builds its screen with it. Proposed in [ui.md](ui.md): a desktop's
window is drawn from the same scene.

| File | Holds |
|---|---|
| `src/scene.zig` | the map, and `Scene(comptime layout: Layout) type`, the namespace every part is reached through |
| `scene/layout.zig` | `Layout`: a machine's numbers for its screen, integers and one enum type |
| `scene/screen.zig` | the whole frame: the decks' view, the browser or the menu over it, the pairing box or a question's in its place, the overlays, and the selection's mark drawn with what it is on: a row or a button under a box and the overlays, a box's button under the overlays, a deck's block or a part of its panel over all; the ground alone while the panel is dark; the blink, counted in panel refreshes |
| `scene/decks.zig` | each deck's band (its track's name, PLAY or PAUSE, its tempo, the next track loading or refused, its CUE or LOOP line, a loop that is a power of two of the grid's beats said in beats, `LOOP 4 BEATS`, `LOOP 1/2 BEAT`), its whole-track strip with the playhead's mark, the cue's tick, each hot cue's tick and the loop's span, and its scrolling lane with the cue's and the loop's lines and each hot cue's line, its number (1 to 8) over the line's left end. The hot cues share one ink, `hot`. Each stored loop is a span on the strip at half the deck's own loop's cover and under it, and its in and out lines across the lane, fainter than the deck's own (`stored_cover`). The grid's beats are lines across the lane in the ink `beat`, one that begins a bar whole and the others fainter (`beat_cover`), from the grid's anchors and its [sections](timing.md#a-tracks-bars) alone: a bar that begins between two beats, as every other one in 7/8, has no line of its own, a tempo with no anchor has no beat's place and draws none, and no beat is drawn before the first row or past the last the lane shows. Beats nearer than 8 rows (`beat_rows_least`, so more than `lane_beats` in sight) are not drawn: lines that close say nothing, and the list holds a known most. At the right end of the band's first line, dim, what the pads send (`HOT CUE`, `BEAT LOOP`, `SLIP LOOP`, `BEAT JUMP`), `Q` before it while quantize is on and `S` before that while slip is, a space between, the name giving up that room and a space; at the right end of the third line, beside CUE or LOOP, the deck's tempo in beats a minute to the hundredth (`128.00`): the grid's at the playhead, at the deck's tempo, and nothing with no grid or above `999.99`. The covers, the 8 rows and the two inks' colours are choices, first values for an eye at the panel |
| `scene/pulse.zig` | a deck's [beat pulse](#the-beat-pulse), on no screen yet |
| `scene/overlay.zig`, `scene/overlay_times.zig` | each deck's brake, start and lift panel and its flank block, from `control.vinyl` ([control.md](control.md)); when it is out, from two times |
| `scene/menu.zig` | the settings menu: its tabs, named by the caller, and a tab's rows of text, scrolled |
| `scene/browser.zig` | the file browser: its buttons, the path, a page of rows each a name, what it is and whether OPEN enters it; at the path's right, where the page stands in its folder and how many names are not shown; in the rows' place, why a folder was not read (`files.Fault`, a line for each) or that it has nothing to show |
| `scene/pairing.zig` | the pairing code's box, its figures drawn as fills, from `ninep.pairs`' view |
| `scene/question.zig` | the box that asks before what cannot be undone: what will be done, what that means, CANCEL and the act |
| `scene/progress.zig` | a tool at work, in the menu's place: its lines, a bar of how much is done, and the one button there is |
| `scene/targets.zig` | every touch target's place, by the same boxes the scene draws, the target at a place (`at`), which `ui.step` asks ([ui.md](ui.md)), and a target's box (`boxOf`), which the mark is drawn in |
| `scene/cell.zig`, `scene/palette.zig` | a cell's text, its chosen bar and the selection's mark: a frame as wide as the bar (`cell.bar`, 2 pixels), in the ink `focus`, just inside the target's box. Four fills; on a target whose chosen bar is along its foot (the browser's chosen row, a preset in force, the lock while it holds: `overlay.barred`) that bar is the frame's foot, and the mark is three. None is drawn where the frame does not show the target: a browser row of another page than the choice's, a part of a panel not whole at the frame's time, CANCEL with no code standing, a button of a question that has ended. The inks by what each is for, and their colours |
| `scene/face.zig`, `scene/face/` | the face: Spleen 8x16, read at compile time into a `draw.Face` and its page |
| `scene/testing.zig` | what the parts' tests share: what a run of glyphs says (`saidBy`) and a moment on the clock (`t0`). Test code alone |

| Caller | For |
|---|---|
| `zlktr-xz`, `src/deck/threads/Draw.zig` | a frame each refresh, from the model its `threads/screen_model.zig` makes of what the threads publish, and the browser's page as the navigator publishes it |
| `ui` (`src/ui/model.zig`) | `targets.at` for the target a touch is on, `partBeside` for the part of a panel one cell a way, `overlay_times` for when a deck's panel is whole |
| `zlktr-xz`, `src/deck/control/step.zig` | the scene it hands `ui.step`; `targets.Browser` and `overlay_times.Times`, as it tells the screen the browser's choice and a panel's times |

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
| `overlay_*`, `menu_*` (with `menu_tabs`, `menu_label_chars`), `pairing_*`, `question_button_gap`, `browser_row_end` | the overlay's, the menu's, the pairing box's and the browser's sizes, and the space between a question's two buttons, whose box and lines are the pairing's |
| `progress_*` | how far under the menu's top each line of a progress is, and its bar, and the bar's height. Its surface, its margins and its buttons are the menu's and the pairing box's |
| `loop_strip_cover`, `loop_lane_cover`, `loop_out_looping`, `overlay_dark` | covers and line heights |
| `rate` | the frames a second a deck's places are in (the deck's 44,100) |
| `blink_frames` | the screen's one blink, counted in panel refreshes |
| `overlay_hide_ns`, `overlay_pop_ns`, `pairing_said_ns` | spans, in nanoseconds, never a bare count of milliseconds |

`screen.build` takes them as one value, `screen.Shown`, and a frame's place in time. The decks with
their panels are one part of it, and none for a program that has no decks: its frame is the
ground and what lies over it.

The model's parts, in the scene's own types or this library's:

| Part | Is |
|---|---|
| A deck's view, `decks.DeckView` | its name, transport, tempo, waveform sources, place and length, cue, loop (the deck's own `LoopView`: its state and its ends) and the power of two of beats it is long when it is one (`loop_beats`), the hot cues set (`hot`, by number, in frames), the stored loops kept (`loops`, by number, each a `sinc.Loop`, its two ends in frames), the track's grid (`grid`, a pointer to `model.grid.Grid` in the deck's frames, or none), what the pads send (`pads`: HOT CUE, BEAT LOOP, SLIP LOOP or BEAT JUMP, or none to say nothing of them), whether quantize is on (`quantize`) and whether slip is (`slip`), and the next track loading or its `Refusal`. Each of `loop_beats`, `hot`, `loops`, `grid`, `pads`, `quantize`, `slip` and the next track left at its default draws nothing |
| A lane's sight, `decks.rows_behind` and `decks.rows_ahead` | the detail rows a lane shows before and after the playhead's own, at the most, from the layout and `lane_group`, the rows of one of its pixel rows (2, so 10 ms): what a window of rows must hold round the playhead ([waveform.md](waveform.md)) |
| The overlay's, `overlay.PanelView` | core's `control.vinyl`, and two moments, `units.MonoNs` |
| A menu, `menu.Shown` | the tabs' names, the tab shown, its scroll and its rows, each a label, a value or none for a heading, dim or not, touched or not |
| A browser page | this library's `browser.Page` ([browser.md](browser.md#a-row-and-a-page)) |
| The pairing, `pairing.Pairing` | core's `ninep.pairs` view, and the last desktop's name, a `discovery.Name` |
| The question, `question.Shown` | its words (`Words`: what will be done and at most five lines of what that means, 56 bytes of UTF-8 each, the act's word, 18, and what it says when it ended by itself, 56: none is cut, and `Words.fit` is for its asker's test); whether it has ended by itself; and whether the act takes a press at the frame's time, as `ui.questionTakes` gives it, without which its word is `dim`. In the pairing box's place and at its size, and never drawn with it, so a frame's most takes the larger of the two ([ui.md](ui.md#a-question)) |
| A progress, `progress.Shown` | its lines (what was begun, that the unit stays on, the step, the figures, and at most four of what is waited for or how it ended), each 68 bytes of UTF-8 of which 64 may be other than a space, none cut (`Shown.fit`, for its caller's test); how much is done of how much, 64 bits each, drawn rounded down and not at all of nothing; and its state, which says the button, and whether that takes a press at the frame's time, without which its word is `dim` ([ui.md](ui.md#a-progress)). Nothing is drawn over it |
| The selection, `ui.Target` | the target its mark is on, as `ui.focused` gives it; none while no mark shows |

Of this library the scene takes `control.vinyl`, `Refusal`, `browser` (a page, its rows, a
socket's drive) and `constants.browser`, `files.Fault`, `ninep.pairs`' view, `ids.Uid`,
`discovery.Name`, `model.grid` (a deck's beats and its tempo), `model.points`' counts
of hot cues and stored loops, the detail rows a second of `constants.waveform`, `units`, `ui`'s
`Target`, `Showing` and `Way` (what `targets.at` gives and is asked with, and the way
`partBeside` looks), and the
deck's own words for a loop and a pad mode (`LoopView`, `sinc.Loop`, `PadMode`): nothing of
a program is reached.

## The beat pulse

`pulse.build` puts a beat pulse into a list: a ring cut into the bar's segments, as many as
the signature's upper number, the present one lit. Its look is the umbrella's
`docs/design/screens/decks.md`, "The beat pulse", and its covers are that page's first
values. Nothing calls it but the pictures: its place is in a transport that is not built, and
the ring's ink and the edge's are not in the palette, so the caller gives both.

| It is given | |
|---|---|
| A rectangle | the pulse is in the largest square in its middle. The ring, its ticks and its edge fill that square: one 48 wide has a ring of 36 and its ticks within 42 |
| `bar` | the track's bar at the place heard as the picture is lit, from the grid's `barAt`. Null is a track with no beats: a ring not cut |
| `travel` | how far the sound goes along the track in one refresh, in beats, at the speed it has there. Past half a segment none is lit. It is no distance between two pictures: after a jump, and at a loop's return, the segment of the new place is lit at once |

| It draws, in this order | |
|---|---|
| The edge | round the ring and its ticks |
| The segments not lit | but the first |
| The one lit | its light whole as it begins and falling to its end |
| The first | in an ink of its own, whole where a person or a source said the one; its outer quarter alone where it was found or taken, and the rest as any other |
| The ticks | at the bar's start, and at each group's |

It takes at most `pulse.commands`, 6, of a list. It is worked out from the place and never
counted, so a loop, a jump and reverse are the track's own bar at the place that is heard.

## The face

Spleen 8x16 by Frederic Cambus, BSD 2-Clause. Its BDF, cut to U+0020 to U+007E and U+00A0 to
U+00FF (191 glyphs), and its LICENSE sit under `src/scene/face/`, with the README of the cut
(the release, its hash, the cut's command) and each file's SHA-256, as `third_party/minimp3`'s
README is. They sit under `src/`, not `third_party/`, because the library's module is rooted
at `src/root.zig` and `@embedFile` reaches only under a module's root. `face.zig` reads the
BDF at compile time into the glyphs and a page of 250 by 144. The licence's notice is kept
with the files.

## Rules met

- std, `draw` and this library only; no I/O, no allocation, integers only.
- A machine's numbers are one compile-time value, `Layout`, as `Settings(decks)` and
  `Convert(rate, chunk)` take theirs; a panel's geometry stays the program's and reaches this
  library as that value.
- A moment is a `units.MonoNs` (a frame's `lit_ns`, the overlay's showing and last change); a span is nanoseconds from `Layout`; the blink is counted in refreshes. `units.MonoNs` is a clock reading, never a duration.
- What the menu's rows say and what a touch on a row means stay the program's: the scene
  draws rows of text and gives places.

## Pictures

`zig build pictures` draws a picture of each screen to `zig-out/pictures`, for looking at
the design on a host: `src/pictures.zig`, a program of its own and no part of the library.

| Rule | |
|---|---|
| A case is a name and what `screen.build` is given | in one table, compiled. A screen or a state of one is added as a row. What the selection's mark is on is the case's, and none where it says nothing. One thing given is the same for all: a frame with every blink lit. A picture of it otherwise is a field added to the case. There is no file to read a model from, so nothing parses one |
| Drawn by the definition | the list is painted by [draw.md](draw.md)'s reference painter, with the built-in palette, face and page, at the layout the scene's tests are made at |
| What is made up | all a case says: the rows, the names, the code, and the track, whose grid and waveform are worked out from formulas. Nothing is taken from a drive, a library or a unit, and no time is read, so a build gives the same pictures each time |
| A PNG | red, green and blue a byte each, its rows stored and not packed: 1.2 MB for an 800 by 480 picture |
| The directory | a picture there of a case since renamed or removed stays until it is deleted by hand |
| A part on no screen | has a case of its own that draws it in each of its states: the beat pulse, `beat-pulse` |
| Never in this repository | a picture is an answer to a build. No test compares one with a file. The umbrella's manual keeps packed copies of those it shows, made anew by its `tools/manual-pictures`, so a case's name is the manual's too |

It says what a screen looks like by the rules. How colours, sharpness and a finger's reach
are on the panel is judged on the unit.

## What stays in zlktr-xz

`threads/screen_model.zig` (what the program's state says: a deck's view from its report and
lane, the menu's words), `disk/browser.zig` (the navigator, whose view hands out the
[page](browser.md#a-row-and-a-page) the scene draws), `control/menu.zig` (the menu's
tabs and rows and what a touch acts on), the draw thread, the display, `config.zig`'s values
(given as `Layout`) and the board.

## How it is checked

The scene's own tests (each part's frame, its largest fitting its
list, targets and hit-testing, the face's glyphs and page, the times), at `zlktr-xz`'s layout
given as a test's `Layout`. Every picture is drawn by a test, with no command or glyph
dropped. Then the deck's 32-bit tests in the ARMv7 container.
`zlktr-xz`'s display area runs on the emulator: the pictures of the whole program, the touch
through the controls thread to a picture, and the display's rate.
