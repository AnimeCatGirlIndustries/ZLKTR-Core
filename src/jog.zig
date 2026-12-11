//! A turntable's platter read from a jog, and the platter's state machine. docs/spec/jog.md.
//!
//! This file is the map: one line a file.
//!
//!   tracker   the platter's model from every reply of a jog: where it is and how fast it turns, at any time
//!   platter   what the platter is doing, which gates every input of a deck
pub const tracker = @import("jog/tracker.zig");
pub const platter = @import("jog/platter.zig");

test {
    _ = tracker;
    _ = platter;
}
