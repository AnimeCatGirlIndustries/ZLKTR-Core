# draw: a frame as a list of commands, apart from any display

**Built.** `src/draw.zig` and `src/draw/`.

What an application asks to have drawn, as a list of commands, and what a display is given
to draw it from. An application fills a list; a target's display, with its own graphics,
draws it. Neither knows the other. The deck's screen is drawn this way. Proposed in
[ui.md](ui.md): a desktop's window is painted from the same lists.

| File | Holds |
|---|---|
| `src/draw.zig` | the map: `cmd`, `list`, `display`, `pace`, `reference`, `ring`, `text`, `wave`, and the names `Cmd`, `Face`, `Ink`, `List`, `Op`, `Rect` |
| `draw/cmd.zig` | a command: a fill, a run of glyphs, a whole track's waveform, a scrolling window's, a part of a ring; in an ink (`Ink`, a palette's index) at a cover (0 to 255, `whole`) over a rectangle |
| `draw/list.zig` | `List(spec)`: a frame's commands and placed glyphs in a store of a fixed size; what did not fit is counted (`dropped`), never written past |
| `draw/text.zig` | `Face` (glyphs by code point, U+0000 to U+00FF, each a rectangle of the face's page with its place against the pen and its advance), `Page` (a face's bitmap of coverage), `place` and `measure`: a run of UTF-8 as placed glyphs |
| `draw/wave.zig` | a waveform's arithmetic: a whole track's columns at a strip's height, a scrolling window's rows at a pixel row, a group of them from the track's start, the greatest of each field, and how many of a strip's are shown as not read (`unread`), a row's look at a width; sources (`Whole`, `Window`) borrowed for a frame |
| `draw/ring.zig` | a ring cut into segments: how much of a pixel each part of it covers ([A ring](#a-ring)) |
| `draw/pace.zig` | when a frame is drawn: the next when the last was shown, a period with none shown counted late, `lost` after a run of them |
| `draw/reference.zig` | `Picture`, `Given` and `paint`: what a list looks like, as pixels ([the reference painter](#the-reference-painter)) |
| `draw/display.zig` | what a display is: its `Limits` (commands, glyphs, waveform sources a frame) and `Shown` (a frame's refresh count and time), checked of a display type at compile time (`check`) |

| Caller | For |
|---|---|
| `src/scene/` ([scene.md](scene.md)) | a frame's list built from the screen's model |
| `zlktr-xz`, `src/deck/display/xdj_xz/` | the unit's display: a list painted by its 3D core into its panel's buffers |
| `zlktr-xz`, `src/deck/threads/Draw.zig` | `pace.turn` on each frame shown or period passed |

## Interfaces

Pure: no I/O, no system call, no allocation.

- A `List` is the caller's, sized at compile time (`Spec`: commands, glyphs) and reset each
  frame.
- A list is built and drawn by one build of one program. It is kept in no file and sent to
  no other program, so `Op`'s numbers and a command's bytes are no stored format. The
  byte form [ui.md](ui.md) proposes for a list that crosses a language boundary fixes
  them when it is built.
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

Integers throughout: a place is in pixels (`i16`, `u16`) or in 256ths of a pixel row of a waveform
(`wave.one`); no `f32`. A command names an ink, a palette's index; the palette and its colours
are the caller's.

## The reference painter

Built: `draw/reference.zig`, with its vectors. Its first caller is the
pictures; every other under [Callers](#callers) is proposed, and so is the standing
case that holds a controller's painter to it.

`cmd.zig` and `wave.zig` say what a command draws. The reference painter says
what a pixel then is, as code: **it is the definition of what a list looks
like, and every display is held to it.** Its blend is the one the emulator's
model of the unit's 3D core gives. It is not a display and has none of a
display's calls.

| | |
|---|---|
| `Picture` | the caller's pixels, `w` by `h` of any size, a `u32` a pixel as `0x00RRGGBB` with the top byte written 0, rows from the top with no gap between them: a `units.Colour` a pixel, so sRGB as [units.md](units.md#colour) has it. A `Picture` has no pitch of its own: a program may paint straight into what it shows only where that buffer's rows are `w * 4` bytes with none between and a pixel is a `u32` in the processor's byte order. Any other form of pixel is a conversion of a `Picture` beside the painter, never an option of `paint`. The memory is the caller's and nothing of it is kept after `paint` returns |
| `Given` | exactly what a display is given at its open, by the same names: `face` (a `Face`), `page` (its `text.Page`) and `palette` (a `units.Colour` an ink). A display and the reference cannot be given different things |
| `paint(picture, given, commands, placed, sources) void` | draws `commands` in order over what the picture holds, with the list's placed glyphs and the frame's waveform sources. Pure: no allocation, no I/O, no float |

It lays nothing out. A glyph is where the list's placed glyphs put it, as
`text` made them, and a waveform's rows are `wave.zig`'s, called.

It draws over what the picture holds and clears nothing first. A frame
`scene.screen.build` builds begins with the ground over the whole layout, so a
picture of the layout's size holds nothing of an older frame after it: a test
of the scene holds that for a frame of each kind (`src/scene/screen.zig`), and a
caller with two pictures needs no clear of its own.

What a pixel is, for a command that reaches it:

| Rule | |
|---|---|
| The share `a` of a `fill` | the command's cover |
| The share of `glyphs` | `c * cover / 255`, rounded down, `c` the page's coverage at the glyph's own pixel there: one pixel of the page a pixel of the picture, none between. The command's rectangle is the run's line and clips nothing: a glyph placed outside it is drawn where it is on the picture |
| The share of `wave_whole` and `wave_up` | `look.cover * cover / 255`, rounded down, where `wave.lit` says the row lights the pixel (`wave.wholeRow`, `wave.windowRow`, `wave.look`, called and never restated); a pixel a row does not light is not touched |
| The share of `ring` | `ring.cover * cover / 255`, rounded down, at the pixel's place in the largest square in the middle of the rectangle; nothing outside that square |
| The pixel then | each of red, green and blue is `(s * a + d * (255 - a) + 127) / 255`, `s` the ink's and `d` what was there, its top byte not read. So 255 replaces it. A pixel written has its top byte 0; a share of 0 writes nothing and leaves the whole pixel, its top byte with it |
| Off the picture | a command is drawn where it lies on the picture and nowhere else |
| An ink the palette lacks, a source the frame lacks or one not of the command's kind, a glyph past the list's or the face's, a glyph whose rectangle is not within the page, a page that is not `width * height` long, a ring of no such part | the caller's error. The reference asserts each, and every painter is to: the scene builds a list and its sources together and never makes such a command, and a face is made with its page |

Where zlktr-xz's painter draws otherwise today, read at its `display/xdj_xz/Painter.zig`.
Each is closed with the standing case below, by that painter:

| The controller's painter today | The reference | Closed by |
|---|---|---|
| draws nothing for a source the frame lacks, or one at or past its own `wave_sources` (4), and nothing for one of the other kind | the caller's error, but for a fifth source, which is past that display's limit and not the reference's | an assert on each command there: today the count of a frame's sources is asserted against `display.Limits`, and a command's own source is not |
| asserts nothing of a glyph whose rectangle is not within the page, which it draws from what is beside the page in its atlas; of a page longer than `width * height`; or of an ink the palette lacks on a command that draws nothing | the caller's errors | an assert of each there |
| keeps one picture of a source's rows a frame, so of two commands of one source the first shows the last one's rows where they share it: a whole track's strips of another size, scrolling strips of another width, or scrolling strips whose rows in sight meet modulo 512 | each command its own rows | one command a source, as a limit of a display's that the scene keeps to, and an assert there. The scene draws each source once |
| a strip wider than 256 or taller than 512 is drawn as one of that size, its rows those of the smaller height | a strip of any size, each row its own | a strip's greatest size as a limit in `display.Limits`, and an assert there. The scene's strips are within 256 by 512 at today's layout |

Its work is bounded by the commands' areas on the picture, and for a whole
track's row by the columns the row shows. No real-time turn calls it. What a
frame costs on a controller's processor is measured with the first program
there that paints with it.

### A ring

What a beat pulse is drawn with ([scene.md](scene.md#the-beat-pulse)): a ring cut into 1 to
32 equal segments, the first beginning at twelve o'clock and the rest clockwise. One command
draws one part of it, for the segments whose bits are set, in one ink at one cover.

| In 48ths of the square's side | |
|---|---|
| The ring | 18 from the middle to its outside, 10 to its hole |
| Two segments | 2 apart. A ring of one segment is not cut |

| Part | Is |
|---|---|
| `segments` | the segments whole |
| `rim`, `within` | their outer quarter, from 16 to 18, and what is left of them |
| `ticks` | a tick 2 wide where each segment begins, from 18 to 21 |
| `edge` | the whole ring's shape, and that of those ticks, grown: whole as far as 1 outside it, and gone at 3. A tick grows by its sides and its end, so its corners stay square |

`ring.cover` says how much of a pixel is covered: by how far the pixel's middle is inside the
shape, half on its line and all or nothing half a pixel from it, in integers. So where a
segment is narrower than a pixel, as at the hole of a small ring of 32, it is never whole.
A pixel costs a square root of 64 bits, and up to four products of 64 bits for each segment
whose bit is set. It is the same for the same ring, so a painter that cannot work it for each
pixel keeps what it says of a ring as a page, as it keeps a glyph. A ring is another when
its bits are, and a pulse's are at every segment: for one signature it takes about two pages
for each segment.

### One definition, and how each painter is held to it

There is one painter for each way of reaching pixels, and none is a second
description of the rules:

| Painter | Is | Held equal by |
|---|---|---|
| The reference | the rules above | its own vectors, `draw/reference.zig`'s tests: each rule with every expected pixel written out and worked by hand, none made by a call of the painter, of `text.place` or of another painter; the cases zlktr-xz's picture tests work by formula among them |
| A controller's, on its own graphics (zlktr-xz's `display/xdj_xz`) | the same picture by that machine's means | proposed: a standing case of the emulator's display area (the umbrella's `tools/test machine display`): for every picture case, the panel's whole picture read from the machine equals `paint` in red, green and blue, every pixel. The top byte is not compared: the emulator's model writes its blend's alpha there. The expected picture is `paint` of a list the case builds itself from the model it states (`scene.screen.build`), never of a list read back from the program under test, so a case still holds that what the program was told is what the panel shows |
| The emulator's model of that machine's graphics | what links the two to the hardware: fitted to the unit on probe cases | the emulator's own tests. Where the unit is found to round otherwise, the model, the rules above and the vectors change in one change |
| A controller's program with no graphics core to drive (zlktr-xz's maintenance program) | not a painter: it calls `paint` into its own memory, once a picture, and copies that to the panel | nothing to hold: it is the reference |
| A desktop's window | proposed, on the desktop's conditions under Callers: not a painter; it calls `paint` into pictures of its own. How much of the window that is differs between this document and [ui.md](ui.md#shown), and is [open](#open) | nothing to hold: it is the reference |

A display may do less work than the reference (one draw for a run of
commands, a waveform kept from frame to frame) and may not draw a different
pixel. The reference takes no option a display lacks, so there is nothing one
can do that the other cannot.

The pixels zlktr-xz's picture cases name by hand are removed only once the
reference's vectors here hold each of them, in one series of changes, so no
rule is unheld in between.

### Callers

The first is built. The others are proposed.

| Caller | For |
|---|---|
| The pictures, a build step here | each screen and some of its states as a PNG, for looking at the design ([scene.md](scene.md#pictures)) |
| zlktr-xz's picture tests | the expected picture |
| zlktr-xz's maintenance program | every picture it shows: the recovery kernel has the panel and no graphics core |
| A desktop's deck view | the frame it shows, on the conditions below |

The desktop's conditions, as it gave them. Nothing is measured on a Mac yet:

| | |
|---|---|
| What is painted | the deck view alone. The library, tracks, devices, settings, menus and pairing stay the system's controls. [ui.md](ui.md#shown) and [ui-plan.md](../ui-plan.md), step 8, say otherwise: [open](#open) |
| The pictures | the program's memory, placed before the view opens: at least two, and the one being shown is never painted |
| When | only when [ui.md](ui.md#shown)'s "A frame" says something differs, and at most once a refresh of the display, on a task of its own: never the application's owner, never an audio thread |
| The call | building the list and painting it are one call across the language boundary: it takes the published model, the decks' views and the time, and says whether it painted. Only pixels cross, so the desktop needs no byte form of a list. That call is [ui.md](ui.md#shown)'s to state; its "A frame" stands as written until it does |
| Size | it begins with a picture of 800 by 480, each pixel shown as a whole number of the screen's |
| Input | goes back as a place in the picture's own pixels, and what is under it is found here |
| A screen reader | is told from the model, by the system's means: a picture carries no text |
| Cost | the largest frame is measured in the build that is installed before the view is made. Where it does not fit a refresh the remedy is a faster `paint` here or fewer frames, never a second painter there |

### Open

| Open | Closes it |
|---|---|
| The share's rounding, for a glyph's part cover and a waveform's, is the emulator's model's (`unorm8` of the shaded alpha in its 3D core, then its blend): read from its source, not from the unit. The emulator's own tests hold the blend exactly and no part share's rounding, and its probe cases agree with the unit to within 2 a channel | a probe case on the unit with a page of known coverage and a waveform at a part cover |
| A window at twice a panel's density: each pixel shown as four, or the scene at a layout and a page twice the size | the desktop's first window from the scene |
| What `paint` costs for the largest frame at 800 by 480, on a desktop and on the unit's processor | measured with the first caller on each: the maintenance program's first picture on the unit; a frame drawn only on a change ([ui-plan.md](../ui-plan.md), step 7) bounds how often elsewhere |
| The one call that builds and paints for a desktop, and whether "A frame" still needs a list's byte form | [ui.md](ui.md#shown), by the interface: the desktop needs none |
| What of a desktop's window is painted. [ui.md](ui.md#shown)'s "A desktop's window" and [ui-plan.md](../ui-plan.md), step 8, have the scene's list for everything a controller also shows: the decks, the menu, the browser, the keyboard. The desktop's condition here is its deck view alone, the rest the system's controls. The two are not yet one | the interface, with the desktop, in [ui.md](ui.md#shown); this section then says the same |
| How a desktop's deck view looks | the owner |
| More than one page, a colour a command, a clip, a program for a waveform | each is a change to a command first, and the reference's rule is written with it, before any display's |

## Rules met

- std and core only: `model.waveform.Column` for a waveform's column, a relative import here.
- No machine numbers: a list's sizes, a face's page and a display's limits are the caller's.
- Builds for every target, freestanding ARM among them.

## What stays in zlktr-xz

Every display: `src/deck/display/xdj_xz/` (the 3D core's painter, its atlas and its limits),
and the draw thread.

## How it is checked

`draw`'s own tests:

- commands and their packing;
- a list's store and what it drops;
- text placed against a face (UTF-8, the box, controls, the cut);
- the waveform's arithmetic;
- the ring, against values worked in floats by `tools/ring_vectors.py`, its segments each as large as the next, and its edge under all of it;
- the reference painter's vectors: each rule of a pixel, worked by hand;
- the pace's turns.

Then the deck's 32-bit tests in the ARMv7 container. `zlktr-xz`'s display area on
the emulator: the pictures of the whole program and the display's rate.
