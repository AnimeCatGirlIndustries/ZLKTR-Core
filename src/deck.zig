//! A deck's model: its state, what it is sent, an event applied, the step of its next block
//! and what a block leaves of it, generic over what a program's deck is made of.
//! docs/spec/deck.md.
//!
//! This file is the map: one line a file.
//!
//!   model   a deck's state, `next`, `stepOf`, `step` and `after`, in `Of(description)`
//!   follow  a deck that follows a clock: what it keeps of it, and its motor's next block
//!   ownclock  a deck's own clock, as it leaves a block
//!   shared  the points of one track that every deck with it has, and two presses that cross
//!   sent    what a deck is sent: its events, among them those that name a program's track
//!   lights  what a deck's keys and pads show, from its view, what is about it and a clock
//!   heard   a deck as it is heard, for tests alone
pub const model = @import("deck/model.zig");
pub const follow = @import("deck/follow.zig");
pub const ownclock = @import("deck/ownclock.zig");
pub const shared = @import("deck/shared.zig");
pub const sent = @import("deck/sent.zig");
pub const lights = @import("deck/lights.zig");

pub const Of = model.Of;
pub const Description = model.Description;

test {
    _ = model;
    _ = follow;
    _ = ownclock;
    _ = shared;
    _ = sent;
    _ = lights;
    _ = @import("deck/heard.zig");
}
