//! Drawing, apart from any display: what an application asks to have drawn, as a list of
//! commands, and what a display is given to draw it from. An application fills a list; a
//! target's display, with its own 3D pipeline, draws it. Neither knows the other.
//!
//! This file is the map: one line a part, nothing else. The library imports nothing of any
//! program, makes no system call, takes no memory after its values exist, and every call's
//! work has a bound that is stated where the call is. docs/spec/draw.md.
//!
//!   cmd        a draw command: a fill, a run of glyphs, a waveform or a part of a ring, in an ink at a cover
//!   text       a run of text as placed glyphs, and the face they are of
//!   ring       a ring cut into segments: what of a pixel each part of it covers
//!   wave       a waveform's arithmetic: the columns a row shows, a row's look at a width
//!   list       a frame's commands, in a store of a fixed size
//!   display    what a target's display is: its limits, and what it says of a frame
//!   pace       when a frame is drawn: the next when the last was shown
//!   reference  what a list looks like, as pixels: the painter every display is held to
pub const cmd = @import("draw/cmd.zig");
pub const list = @import("draw/list.zig");
pub const display = @import("draw/display.zig");
pub const pace = @import("draw/pace.zig");
pub const reference = @import("draw/reference.zig");
pub const ring = @import("draw/ring.zig");
pub const text = @import("draw/text.zig");
pub const wave = @import("draw/wave.zig");

pub const Cmd = cmd.Cmd;
pub const Face = text.Face;
pub const Ink = cmd.Ink;
pub const List = list.List;
pub const Op = cmd.Op;
pub const Rect = cmd.Rect;

test {
    _ = cmd;
    _ = list;
    _ = display;
    _ = pace;
    _ = reference;
    _ = ring;
    _ = text;
    _ = wave;
}
