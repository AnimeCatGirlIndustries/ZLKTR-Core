//! A draw command: one thing a display is asked to draw, as plain data of one fixed size
//! with no pointer and no float. A list of them is a frame (list.zig).
//!
//! There are four things to draw: a filled rectangle, a run of placed glyphs, a waveform
//! down a strip, the whole track or scrolling past a place, and a part of a ring. A command takes an ink, which is an index into the
//! palette the display was given, and a cover, which is how much of that ink is laid over
//! what is already there. What a command looks like is said here and where it is made,
//! never left to a display: every display draws the same picture from the same list.
//! docs/spec/draw.md.
const std = @import("std");
const Ring = @import("ring.zig").Ring;

/// An index into the palette a display was given. Which colour an index is, and what it is
/// for, is the application's.
pub const Ink = u8;

/// The whole of a cover: the ink replaces what is there.
pub const whole: u8 = 255;

/// A rectangle of the picture, in pixels from its top left. It may lie partly or wholly off
/// the picture; a display draws the part that is on it.
pub const Rect = extern struct {
    x: i16,
    y: i16,
    w: u16,
    h: u16,
};

/// What a command draws.
pub const Op = enum(u8) {
    /// Every pixel of the rectangle takes the ink over what is there, at the cover.
    fill,
    /// A run of glyphs of the face the display was given, each at its place from the
    /// rectangle's top left (text.zig): a glyph's own coverage at a pixel, from the face's
    /// page, is the ink's cover there, under the command's. The rectangle is the run's
    /// line: as wide as the pen moved, as tall as the face's line.
    glyphs,
    /// A whole track's waveform down the rectangle, its start at the top (wave.zig says
    /// what each pixel row is), in the ink: a pixel a row lights is the ink at the row's
    /// cover, under the command's. `source` says which of the frame's waveforms.
    wave_whole,
    /// A track's detail rows scrolling down the rectangle, a group a pixel row, time running up
    /// the picture: what comes later is above. `arg` is the place at the rectangle's top
    /// edge (wave.zig says what each pixel row is); `source` which of the frame's waveforms.
    wave_up,
    /// A part of a ring cut into segments, in the largest square in the middle of the
    /// rectangle: a pixel takes the ink at what ring.zig says of it is covered, under the
    /// command's cover. `ring` says which part.
    ring,
};

pub const Cmd = extern struct {
    op: Op,
    ink: Ink,
    cover: u8,
    /// `wave_whole`, `wave_up`: which of the frame's waveforms it draws. `ring`: how many
    /// segments it has, less one, in the low five bits, and its part in the rest (`ring`).
    /// 0 for any other command.
    source: u8,
    rect: Rect,
    /// `glyphs`: the run's first glyph in the list's store of placed glyphs in its low half,
    /// and how many in its high (`run`). A scrolling waveform: the place in the track at
    /// the rectangle's top edge, in 256ths of a pixel row, signed (`place`). `ring`: which
    /// of its segments, a bit each. Otherwise 0.
    arg: u32,

    pub const Run = struct { first: u16, count: u16 };

    /// A `glyphs` command's run.
    pub fn run(c: Cmd) Run {
        return .{ .first = @truncate(c.arg), .count = @truncate(c.arg >> 16) };
    }

    pub fn ofRun(r: Run) u32 {
        return @as(u32, r.count) << 16 | r.first;
    }

    /// A `ring` command's ring.
    pub fn ring(c: Cmd) Ring {
        return .{ .count = (c.source & 31) + 1, .part = @fromBackingInt(@intCast(c.source >> 5)), .which = c.arg };
    }

    pub fn ofRing(r: Ring) struct { source: u8, arg: u32 } {
        std.debug.assert(r.count >= 1 and r.count <= Ring.max);
        return .{ .source = @as(u8, @backingInt(r.part)) << 5 | (r.count - 1), .arg = r.which };
    }

    /// A scrolling waveform's place at its top edge.
    pub fn place(c: Cmd) i32 {
        return @bitCast(c.arg);
    }
};

comptime {
    // one size, stated where the type is, and every byte of it a field's
    std.debug.assert(@sizeOf(Cmd) == 16);
    std.debug.assert(@sizeOf(Op) + @sizeOf(Ink) + 2 + @sizeOf(Rect) + 4 == @sizeOf(Cmd));
    std.debug.assert(@sizeOf(Rect) == 8);
}
