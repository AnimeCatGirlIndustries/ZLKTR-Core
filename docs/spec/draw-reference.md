# What a pixel is

Status: Built.
Source: `src/draw/reference.zig`.

The reference painter: [a list](draw.md) drawn into memory. It is the definition of what a list looks like, and every display is held
to it. It is not a display, and has none of a display's calls.

## Implements

None: what is on a screen is [the design](../../../docs/design/README.md)'s.

## Interfaces

| | |
|---|---|
| `Picture` | the caller's pixels, `w` by `h` of any size, a `u32` a pixel as `0x00RRGGBB`, rows from the top with no gap between them: a [colour](units.md) a pixel. Any other form of pixel is a conversion beside the painter |
| `Given` | what a display is given at its open, by the same names: the face, its page and the palette. So a display and the reference cannot be given different things |
| `paint(picture, given, commands, placed, sources)` | draws the commands in order over what the picture holds |

## Behaviour

It lays nothing out: a glyph is where the list put it, and a waveform's rows are `wave`'s. It clears nothing first, as [a scene's](scene.md) frame
begins with the ground over the whole layout.

| Rule | |
|---|---|
| The share `a` of a `fill` | the command's cover |
| The share of `glyphs` | `c * cover / 255`, rounded down, `c` the page's coverage at the glyph's own pixel there: one pixel of the page a pixel of the picture. The command's rectangle is the run's line and clips nothing |
| The share of `wave_whole` and `wave_up` | `look.cover * cover / 255`, rounded down, where `wave.lit` says that the row lights the pixel. A pixel that no row lights is not touched |
| The share of `ring` | `ring.cover * cover / 255`, rounded down, at the pixel's place in the largest square in the middle of the rectangle. Nothing outside that square |
| The pixel then | each of red, green and blue is `(s * a + d * (255 - a) + 127) / 255`, `s` the ink's and `d` what was there. So 255 replaces it. A pixel that is written has its top byte 0; a share of 0 writes nothing |
| Off the picture | a command is drawn where it lies on the picture and nowhere else |
| An ink the palette lacks; a source the frame lacks, or not of the command's kind; a glyph past the list's or the face's, or not within the page; a page that is not its size long; a picture that is not its width by its height long; [a ring](draw.md#a-ring) of no such part | the caller's error, which the reference asserts and every painter is to |

A display may do less work than the reference, such as one draw for a run of commands or a waveform kept from frame to frame, and may not draw a
different pixel. The reference takes no option that a display lacks. There is one painter for each way of reaching pixels, and none is a second description of the rules:

| Painter | Held equal by |
|---|---|
| the reference | its own vectors |
| a player's, on its own graphics | a case in the emulator, proposed: [Open](#open) |
| the emulator's model of those graphics, whose blend is this one | the emulator's tests, and probe cases on the unit. Where the unit is found to round otherwise, the model, these rules and the vectors change together |
| a program with no graphics to drive, as the maintenance program | it calls `paint` into its own memory and copies that to the panel: proposed |

Its first caller is [the pictures](scene.md#pictures).

## Limits and budgets

The work is bounded by the commands' areas on the picture, and for a whole track's row by the columns it shows. No real-time turn calls
it.

## How it is checked

- The tests in `src/draw/reference.zig`: each rule, with every expected pixel written out and worked by hand, none made by a call of the painter,
  of `text.place` or of another painter. But for a ring: eight of its pixels are, its cover is held by [its own vectors](draw.md#how-it-is-checked), and that it
  is in the middle of a wide or a tall rectangle and is cut at the picture's edge is judged against the painter's picture of the whole square alone.

## Open

| Open | Decides it |
|---|---|
| A standing case that holds a player's painter to this: for every picture case, the panel's picture read from the emulator equals `paint` in red, green and blue. The expected picture is `paint` of a list the case builds from the model it states, never of one read back from the program | zlktr-xz's `display` area. Its painter differs in the points below |
| The rounding of a glyph's part cover and a waveform's is from the emulator's model, and not from the unit. Its probe cases agree with the unit to within 2 a channel | a probe case on the unit with a page of known coverage |
| What `paint` costs for the largest frame at 800 by 480, on a desktop and on a player's processor | the first caller on each |
| A desktop's deck view painted by it, in the same call that builds the list. The desktop's conditions: the deck view alone; two pictures at the least, the one that is shown never painted; only when something differs and at most once a refresh, on a task of its own, never the owner's or an audio thread; input given back as a place in the picture's own pixels; a screen reader told from the model; and where the largest frame does not fit a refresh, a faster `paint` or fewer frames, never a second painter. [ui-rest.md](ui-rest.md#shown) has the scene draw all that a player also shows, and a list with a byte form, where the desktop asks for its deck view alone, and pixels | the interface, with the desktop |
| A window at twice a panel's density: each pixel shown as four, or the scene at a layout and a page twice the size | the desktop's first window from the scene |

Where zlktr-xz's painter (`display/xdj_xz/Painter.zig`) draws otherwise:

| It | The reference | Closed by |
|---|---|---|
| draws nothing for a source the frame lacks, one past its own 4, or one of the other kind | the caller's error, but for a fifth source, which is past that display's limit | an assert on each command there |
| does not assert a glyph not within the page, a page longer than its size, or an ink the palette lacks on a command that draws nothing | the caller's errors | an assert of each there |
| keeps one picture of a source's rows a frame, so of two commands of one source the first shows the last one's rows where they share it | each command its own rows | one command a source, as a limit of a display's that the scene keeps to. It draws each source once |
| draws a strip wider than 256 or taller than 512 as one of that size | a strip of any size | a strip's greatest size in `display.Limits`. The scene's are within 256 by 512 today |
| has no `ring` | [a part of a ring](draw.md#a-ring) | a case for it there, which its first program built with this command needs |
