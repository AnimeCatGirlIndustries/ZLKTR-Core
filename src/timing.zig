//! Musical time: a time signature, and a clock as a value anyone can work a beat out of.
//! docs/spec/timing.md.
//!
//! This file is the map: one line a file.
//!
//!   signature  a bar: its units, how many a beat is, its groups, and a place in it
//!   sections   where a track's signatures begin, and where in a bar a beat is
//!   relation   the audio clock against the processor's, and where each stream is on it
//!   clock      a tempo and a beat at a moment of the audio clock, and its bars
pub const signature = @import("timing/signature.zig");
pub const sections = @import("timing/sections.zig");
pub const clock = @import("timing/clock.zig");
pub const relation = @import("timing/relation.zig");

pub const Signature = signature.Signature;
pub const One = signature.One;
pub const Bar = signature.Bar;
pub const Section = sections.Section;
pub const Sections = sections.Sections;
pub const Clock = clock.Clock;
pub const Moment = clock.Moment;
pub const ClockFrames = clock.ClockFrames;
pub const Relation = relation.Relation;

test {
    _ = signature;
    _ = sections;
    _ = clock;
    _ = relation;
}
