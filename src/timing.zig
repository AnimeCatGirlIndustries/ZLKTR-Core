//! Musical time: a time signature, and a clock as a value anyone can work a beat out of.
//!
//! This file is the map: one line a file. The documents are docs/spec/bars.md,
//! docs/spec/clock.md, docs/spec/clock-board.md, docs/spec/audio-clock.md,
//! docs/spec/master.md and docs/spec/clock-join.md.
//!
//!   signature  a bar: its units, how many a beat is, its groups, and a place in it
//!   sections   where a track's signatures begin, and where in a bar a beat is
//!   relation   the audio clock against the processor's, and where each stream is on it
//!   clock      a tempo and a beat at a moment of the audio clock, and its bars
//!   follow     which deck is master, and which clock each follower follows
//!   join       the speed that keeps a deck to a clock, and how it is brought in
//!   board      the clocks side by side, for the threads that write and read them
pub const signature = @import("timing/signature.zig");
pub const sections = @import("timing/sections.zig");
pub const clock = @import("timing/clock.zig");
pub const relation = @import("timing/relation.zig");
pub const follow = @import("timing/follow.zig");
pub const join = @import("timing/join.zig");
pub const board = @import("timing/board.zig");

pub const Signature = signature.Signature;
pub const One = signature.One;
pub const Bar = signature.Bar;
pub const Section = sections.Section;
pub const Sections = sections.Sections;
pub const Clock = clock.Clock;
pub const Moment = clock.Moment;
pub const ClockFrames = clock.ClockFrames;
pub const Relation = relation.Relation;
pub const Follows = follow.Follows;
pub const Board = board.Board;

test {
    _ = signature;
    _ = sections;
    _ = clock;
    _ = relation;
    _ = follow;
    _ = join;
    _ = board;
}
