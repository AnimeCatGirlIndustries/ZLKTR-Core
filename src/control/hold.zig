//! A key that changes what another control means while it is held (a deck's SHIFT, its JOG
//! MODE), and held for a cool-down after it is let go: a hand leaving the key a moment
//! before the knob does not set what the knob sets unheld. docs/spec/control.md.
//!
//! The cool-down is the caller's, in nanoseconds; every time is a `units.MonoNs` handed in.
//! Pure: no I/O, no clock, no allocation.
const std = @import("std");
const units = @import("../units.zig");

pub const Hold = union(enum) {
    up,
    down,
    /// Let go, and still held until this time: the cool-down.
    cooling: units.MonoNs,

    /// Whether it is held at `now`: down, or let go less than the cool-down ago.
    pub fn holding(self: Hold, now: units.MonoNs) bool {
        return switch (self) {
            .up => false,
            .down => true,
            .cooling => |until| now.value() < until.value(),
        };
    }

    /// The next state, from the key's value at `now`: down is down; let go after being
    /// down, it cools for `cool_down_ns`; up told again, as a level, does not start the
    /// cool-down over.
    pub fn next(self: Hold, is_down: bool, now: units.MonoNs, cool_down_ns: u64) Hold {
        if (is_down) return .down;
        return switch (self) {
            .down => .{ .cooling = now.after(cool_down_ns) },
            .up, .cooling => self,
        };
    }
};

const testing = std.testing;
const ms = std.time.ns_per_ms;

fn at(t_ms: u64) units.MonoNs {
    return .from(t_ms * ms);
}

test "a held button let go is held for the knob for the cool-down and not a millisecond past it" {
    // the XDJ-XZ's SHIFT: half a second
    const cool = 500 * ms;
    var shift: Hold = .up;
    try testing.expect(!shift.holding(at(0)));
    shift = shift.next(true, at(1_000), cool);
    try testing.expect(shift.holding(at(1_000)));
    shift = shift.next(false, at(2_000), cool);
    try testing.expectEqual(Hold{ .cooling = at(2_500) }, shift);
    try testing.expect(shift.holding(at(2_499)));
    try testing.expect(shift.holding(units.MonoNs.from(2_500 * ms - 1)));
    try testing.expect(!shift.holding(at(2_500)));
    // up told again, as a level after a gap, does not start the cool-down over
    shift = shift.next(false, at(2_300), cool);
    try testing.expectEqual(Hold{ .cooling = at(2_500) }, shift);
    try testing.expectEqual(Hold.up, @as(Hold, .up).next(false, at(5), cool));
    // down again while cooling is down
    try testing.expectEqual(Hold.down, shift.next(true, at(2_400), cool));
}

test "a cool-down past the clock's end is held there, never a fault" {
    const late: Hold = .down;
    const cooling = late.next(false, .from(std.math.maxInt(u64) - 1), 500 * ms);
    try testing.expectEqual(Hold{ .cooling = .from(std.math.maxInt(u64)) }, cooling);
}
