# A frame as a list of commands

Status: Built.
Source: `src/draw.zig`, `src/draw/cmd.zig`, `src/draw/list.zig`, `src/draw/text.zig`, `src/draw/wave.zig`, `src/draw/ring.zig`, `src/draw/pace.zig`, `src/draw/display.zig`.

What a program asks to have drawn, as a list of commands, and what a display is given to draw it from. A program fills a
list, and a target's display draws it with that machine's own graphics. Neither knows the other. What a command comes to, pixel
by pixel, is [draw-reference.md](draw-reference.md)'s.

## Implements

None: what is on a screen is [the design](../../../docs/design/README.md)'s, and [the scene](scene.md) makes it.

## Interfaces

| A command | Draws |
|---|---|
| `fill` | a rectangle in an ink |
| `glyphs` | a run of text, each glyph already placed |
| `wave_whole` | a whole track's waveform down a rectangle, its start at the top |
| `wave_up` | a window of a track's rows, scrolling, what comes later above |
| `ring` | a part of [a ring](#a-ring), in the largest square in the middle of a rectangle |

Each has a rectangle, an ink, which is an index of a palette that the program gives, and a cover from 0 to 255.

| Part | Is |
|---|---|
| `List(spec)` | a frame's commands and placed glyphs, in memory of a size fixed when the program is compiled. It is the caller's, and reset for each frame. What does not fit is counted (`dropped`) and never written past |
| `text.Face`, `text.Page` | a face's glyphs by code point, U+0000 to U+00FF, each a rectangle of the page with its place against the pen and its advance; and the page, a bitmap of coverage |
| `text.place`, `text.measure` | a run of UTF-8 as placed glyphs, and how wide it is |
| `wave` | a waveform's arithmetic: which columns or rows a pixel row shows, the greatest of each of their fields, how a row looks at a width, and how many rows of a strip are shown as not read. Its sources (`Whole`, `Window`) are borrowed for a frame |
| `ring` | how much of a pixel each part of a ring covers ([A ring](#a-ring)) |
| `pace.turn` | when a frame is drawn |
| `display.check` | whether a type is a display: it says its `Limits`, the most commands, glyphs and waveforms a frame may have, and has `open`, `close`, `show`, `draw` and `shown`. Asked when the program is built |

## Behaviour

- Nothing that is borrowed outlives the call, but for a frame's waveform sources, which the caller keeps until the display has drawn the frame. A text's bytes are
  read in the call that places them.
- A list is built and drawn by one build of one program. It is kept in no file and sent to no other program, so a command's
  bytes are no stored format.
- Places are in pixels, or in 256ths of a pixel row of a waveform (`wave.one`). There is no float.

| In a run of text | |
|---|---|
| bytes that are not UTF-8 | one missing glyph's box, and reading goes on at the next byte |
| a code point that the face has no glyph for, or past U+00FF | the face's box |
| a control | nothing, and no width |
| a line break | the run's end |
| a run wider than its room | cut at a glyph's edge |

A frame is drawn when the one before it has been shown, and at no other time. So none waits behind another, and the panel's refresh
is the clock. A period in which nothing is shown is counted late, and enough of them in a row is a display that is `lost`.

### A ring

What [a beat pulse](scene.md#the-beat-pulse) is drawn with: a ring cut into 1 to 32 equal segments, the first beginning at twelve o'clock and the
rest clockwise. One command draws one part of it, for the segments whose bits are set, in one ink at one cover.

| In 48ths of the square's side | |
|---|---|
| the ring | 18 from the middle to its outside, 10 to its hole |
| two segments | 2 apart. A ring of one segment is not cut |

| Part | Is |
|---|---|
| `segments` | the segments whole |
| `rim`, `within` | their outer quarter, from 16 to 18, and what is left of them |
| `ticks` | a tick 2 wide where each segment begins, from 18 to 21 |
| `edge` | the whole ring's shape, and that of those ticks, grown: whole as far as 1 outside it, and gone at 3. A tick grows by its sides and its end, so its corners stay square |

`ring.cover` says how much of a pixel is covered, in integers: by how far the pixel's middle is inside the shape, half on its line, and all or
nothing half a pixel from it. So a segment that is narrower than a pixel, as at the hole of a small ring of 32, is never whole there.

A pixel costs a square root of 64 bits, and up to four products of 64 bits for each segment whose bit is set. The same ring has the same
cover, so a painter that cannot work it for each pixel keeps it as a page, as it keeps a glyph. A ring is another when its bits
are, and a pulse's are at every segment: one signature takes about two pages for each segment.

## Limits and budgets

| Limit | Value |
|---|---|
| a run of text | 64 glyphs (`text.run_most`), and four bytes read for each |
| a list's commands and glyphs, a face's page, a display's limits | the program's |

Nothing here allocates, waits or makes a system call, and each call's work has a stated bound.

## How it is checked

- The tests in `src/draw/`: commands and their packing; a list's store and what it drops; text placed against a face, with the box, the controls and the
  cut; the waveform's arithmetic; and the pace's turns.
- The ring's: its cover against values worked in floats by `tools/ring_vectors.py`, its segments each as large as the next, and its edge under all of it.
- On a player, zlktr-xz's `display` area in the emulator: the whole program's pictures, and the display's rate.

## Open

| Open | Decides it |
|---|---|
| More than one page, a colour for each command, a clip, a program for a waveform | each is a change to a command first, with [the reference's](draw-reference.md) rule for it |
