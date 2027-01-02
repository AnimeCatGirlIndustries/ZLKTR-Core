# The screen as data

Status: Built.
Source: `src/scene.zig`, `src/scene/`, `src/pictures.zig`.

A screen's frame as [a list of commands](draw.md), made from plain values and nothing else, so that the same values are the same list every
time. What is on each screen, and why, is the design's [screens](../../../docs/design/README.md); here is how it is made.

## Implements

| Definition | Here |
|---|---|
| spec:conventions#lane-bars | the lane's beats, from the [grid](grid.md)'s anchors and its sections |

## Interfaces

`Scene(layout)` is a namespace of the parts below, each reaching the layout through it. `Layout` is one value that the program gives when it is
compiled: the panel, the sizes of everything, the decks, the covers and the times of a screen. The decks are two, `left` and `right`, the second mirrored. A program that has none gives `Shown.decks` as none, and its frame is the ground and
what lies over it. `rate` is the frames a second that a deck's places are counted in.

| Part | Makes |
|---|---|
| `screen` | the whole frame: the decks' view, the browser or the menu over it, the pairing box or a question's in its place, the decks' panels, or a progress in the place of all of these but the decks' view; and the selection's mark. The ground alone while the panel is dark. `screen.build` takes all of it as one value, `Shown`, and the frame's time |
| `decks` | each deck's band, strip and lane, from a `DeckView` |
| `pulse` | a deck's [beat pulse](#the-beat-pulse), on no screen yet |
| `overlay`, `overlay_times` | each deck's brake, start and lift panel with its flank, and when it is out |
| `menu` | the settings' menu: its tabs, and a tab's rows of text, scrolled |
| `browser` | the browser: its buttons, the path, [a page](browser.md) of rows, and why there is none |
| `pairing` | the pairing code's box |
| `question` | the box that asks before what cannot be undone |
| `progress` | a tool at work, in the place of all but the decks. Nothing is drawn over it |
| `targets` | every touch target's place, by the same boxes the scene draws: the target at a place (`at`), and a target's box (`boxOf`) |
| `cell`, `palette` | a cell's text, its bar and the selection's mark; the inks by what each is for, and their colours |
| `face` | the face, read when the program is compiled |

| What is given | Is |
|---|---|
| `decks.DeckView` | its name, transport, tempo, waveform sources, place and length, cue point, loop and how many beats that is, hot cues, stored loops, a pointer to its grid, what its pads do, quantize, slip, the next track loading or why it was refused, and what is said of [a press that did nothing](ui.md#a-press-that-did-nothing), which has the band's third line in place of all else. One left at its default draws nothing |
| `decks.rows_behind`, `rows_ahead` | the rows a lane shows before and after the playhead's own at the most: what [a window of rows](waveform.md) holds round it |
| `overlay.PanelView` | [the times](control.md#the-times), the lock, the knob's place and which time it sets, and two moments |
| `menu.Shown` | the tabs' names, the one shown, its scroll, and its rows: each a label, a value or none for a heading, dim or not, touched or not |
| `question.Shown`, `progress.Shown` | their words and state, and whether their button takes a press at the frame's time ([question.md](question.md), [progress.md](progress.md)) |
| the selection | the target that its mark is on, as `ui.focused` gives it, or none |

## Behaviour

- What is given holds slices that stay as they are until the build returns. Nothing is kept between two frames.
- A moment is a reading of the monotonic clock, a span is in nanoseconds, and the one blink is counted in the panel's refreshes.
- What a menu's row says, and what a touch on it does, are the program's.
- A lane's pixel row is 2 rows of the waveform (`lane_group`). Beats nearer than 8 pixel rows are not drawn, as lines that close say nothing, and so
  a frame has a known most. A tempo with no anchor draws none.
- The selection's mark is a frame just inside its target's box, as wide as the bar. On a target whose bar is along its foot, that bar is the frame's foot. None is drawn where the
  frame does not show the target. It is drawn with what it is on: a row or a button of a view under a box and the panels, a box's button under the panels, a deck's block or a part of its panel over all.
- A question's words are never cut: `Words.fit` and `progress.Shown.fit` are for a test of whoever asks. A question and the pairing box are never drawn together.
- Each part's tests are inside its instance, and run through `Scene(layout.for_tests)`.

### The beat pulse

`pulse.build` puts a beat pulse into a list: a ring cut into the bar's segments, as many as the signature's upper number, with the present one
lit. Its look and its covers are [the design's](../../../docs/design/screens/decks.md#the-beat-pulse). Only the pictures call it: its place is in a transport that is
not built, and the inks of the ring and of its edge are not in the palette, so the caller gives both.

| It is given | |
|---|---|
| a rectangle | the pulse is in the largest square in its middle. The ring, its ticks and its edge fill that square: one 48 wide has a ring of 36, and its ticks within 42 |
| `bar` | the track's bar at the place that is heard as the picture is lit, from [the grid's](grid.md) `barAt`. Null is a track with no beats: a ring not cut |
| `travel` | how far the sound goes along the track in one refresh, in beats, at the speed it has there. Past half a segment none is lit. It is no distance between two pictures: after a jump, and at a loop's return, the segment of the new place is lit at once |

| It draws, in this order | |
|---|---|
| the edge | round the ring and its ticks |
| the segments not lit | but the first |
| the one lit | its light whole as it begins and falling to its end |
| the first | in an ink of its own, whole where a person or a source said the one. Where it was found or taken, its outer quarter alone, and the rest as any other |
| the ticks | at the bar's start, and at each group's |

It is worked out from the place and never counted, so a loop, a jump and reverse are the track's own bar at the place that is heard.

### The face

Spleen 8x16 by Frederic Cambus, under the 2-clause BSD licence: 191 glyphs, U+0020 to U+007E and U+00A0 to U+00FF. Its file, its licence and how it was
cut are in `src/scene/face/`, under `src/` since a module can embed only files below its root.

### Pictures

`zig build pictures` draws a picture of each screen to `zig-out/pictures`, to look at the design on a computer.

- A case is a row of one table in `src/pictures.zig`: a name, and what `screen.build` is given. Every blink is lit.
- It is painted by [the reference](draw-reference.md), at the layout of the scene's tests.
- Everything in it is made up, the track's grid and waveform by formulas, and no time is read, so a build gives the same pictures each time.
- A part on no screen has a case of its own that draws it in each of its states: the beat pulse, `beat-pulse`.
- A picture of a case that was since renamed stays there until it is deleted by hand.
- None is kept in this repository. The umbrella's manual keeps copies of those it shows, made by its `tools/manual-pictures`, so a case's name is the manual's too.

How colours, sharpness and a finger's reach are on a panel is judged on the unit.

## Limits and budgets

| Limit | Value |
|---|---|
| a frame's commands and glyphs | worked out from the layout when the program is compiled, and held against its display's |
| a beat pulse | 6 commands (`pulse.commands`) |
| a question | 56 bytes a line: what will be done, five lines of what that means, and why it ended. 18 bytes for the act's word |
| a progress | as many bytes a line as the face has characters across its bar, 68 at the tests' layout, of which 64 may be other than a space. Four lines of what is waited for, or of how it ended. Its bar is rounded down, so it is full only when all is done, and there is none with nothing to do |

The scene imports the standard library and this one only, allocates nothing, and has no float. `src/pictures.zig`, which is a program of the build's, allocates.

## How it is checked

- The scene's tests: each part's frame, its largest within its list, the targets and what is under a place, the glyphs, and the times. Every picture is drawn with nothing dropped.
- The same in a player's 32-bit build, as [Core's README](../../README.md#building-and-testing) has it.
- On a player, zlktr-xz's `display` area in the emulator: the pictures of the whole program, and a touch through to one.

## Open

| Open | Decides it |
|---|---|
| The covers, the 8 rows and the inks' colours are first values | a look at the unit |
| A desktop's window drawn from the same scene | [ui-rest.md](ui-rest.md#shown) |
