# draw: a frame as a list of commands, apart from any display

**Proposed; documents only.** Plan step 35. Written by `zlktr-xz`'s screen line and
committed here by core's session. `src/draw.zig` and `src/draw/`, moved as it is from
`zlktr-xz`'s `src/draw/`.

What an application asks to have drawn, as a list of commands, and what a display is given
to draw it from. An application fills a list; a target's display, with its own graphics,
draws it. Neither knows the other. The deck's screen is drawn this way, and the desktop is to
draw the same screen while it is developed there (Colin: "everything to be as portable as
possible to allow more development there with final verification in the emulator").

| File | Holds |
|---|---|
| `src/draw.zig` | the map: `cmd`, `list`, `display`, `pace`, `text`, `wave`, and the names `Cmd`, `Face`, `Ink`, `List`, `Op`, `Rect` |
| `draw/cmd.zig` | a command: a fill, a run of glyphs, a whole track's waveform, a scrolling window's; in an ink (`Ink`, a palette's index) at a cover (0 to 255, `whole`) over a rectangle |
| `draw/list.zig` | `List(spec)`: a frame's commands and placed glyphs in a store of a fixed size; what did not fit is counted (`dropped`), never written past |
| `draw/text.zig` | `Face` (glyphs by code point, U+0000 to U+00FF, each a rectangle of the face's page with its place against the pen and its advance), `Page` (a face's bitmap of coverage), `place` and `measure`: a run of UTF-8 as placed glyphs |
| `draw/wave.zig` | a waveform's arithmetic: a whole track's columns at a strip's height, a scrolling window's row at a pixel row, a row's look at a width; sources (`Whole`, `Window`) borrowed for a frame |
| `draw/pace.zig` | when a frame is drawn: the next when the last was shown, a period with none shown counted late, `lost` after a run of them |
| `draw/display.zig` | what a display is: its `Limits` (commands, glyphs, waveform sources a frame) and `Shown` (a frame's refresh count and time), checked of a display type at compile time (`check`) |

| Caller | For |
|---|---|
| `zlktr-xz`, `src/deck/scene/` (then core's `scene`, [scene.md](scene.md)) | a frame's list built from the screen's model |
| `zlktr-xz`, `src/deck/display/xdj_xz/` | the unit's display: a list painted by its 3D core into its panel's buffers |
| `zlktr-xz`, `src/deck/threads/Draw.zig` | `pace.turn` on each frame shown or period passed |
| the desktop | the same lists, painted by its own display, to develop the screen there |

## Interfaces

Pure: no I/O, no system call, no allocation.

- A `List` is the caller's, sized at compile time (`Spec`: commands, glyphs) and reset each
  frame.
- A text command's bytes are read in the call that places them, and placed glyphs are kept
  in the list.
- Nothing borrowed outlives the call but a frame's waveform sources, which the caller keeps
  until the display has drawn the frame.
- Every call's work has a stated bound: a run places at most `text.run_most` (64) glyphs and
  reads at most four bytes a glyph.

| Rule of a run of text | |
|---|---|
| bytes that are not UTF-8 | one missing-glyph box, reading going on at the next byte |
| a code point the face has no glyph for, or past U+00FF | the face's box |
| a control | nothing, and no width |
| a line break | the run's end |
| a run wider than its room | cut at a glyph's edge |

Integers throughout: a place is in pixels (`i16`, `u16`) or in 256ths of a waveform row
(`wave.one`); no `f32`. Colours are core's `units.Colour`, a display's palette given once.

## Rules met

- std and core only: `units.Colour`, and `model.waveform.Column` for a waveform's column,
  both relative imports here.
- No machine numbers: a list's sizes, a face's page and a display's limits are the caller's.
- Builds for every target; in `zlktr-xz` it already builds for freestanding ARM,
  ReleaseSmall.

## What stays in zlktr-xz

Every display: `display/xdj_xz/` (the 3D core's painter, its atlas and its limits), and the
draw thread. The program's faces and palettes, and the screen until [scene.md](scene.md)
moves it.

## How it is checked

`draw`'s own tests, moved whole:

- commands and their packing;
- a list's store and what it drops;
- text placed against a face (UTF-8, the box, controls, the cut);
- the waveform's arithmetic;
- the pace's turns.

Then the deck's 32-bit tests in the ARMv7 container. At adoption, `zlktr-xz`'s display area
on the emulator: the pictures of the whole program and the display's rate.
