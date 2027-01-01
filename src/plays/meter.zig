//! How long a deck's load has been heard in total, and whether that makes it a play.
const std = @import("std");
const constants = @import("../constants.zig");
const MonoNs = @import("../units.zig").MonoNs;

const counted_ns: u64 = constants.play.counted_heard_ms * @as(u64, std.time.ns_per_ms);
const gap_most_ns: u64 = constants.play.gap_most_ms * @as(u64, std.time.ns_per_ms);

/// One deck's. A value; `.{}` has seen nothing.
pub const Meter = struct {
    /// The load metered, by the caller's own number for it.
    load: ?u32 = null,
    last: MonoNs = .from(0),
    heard_ns: u64 = 0,
    taken_: bool = false,

    /// The deck as it is at `now`: the load it holds, whether its track is being played (a hand
    /// turning a track that is not is no play), and whether its channel is on air; null where
    /// no mixer says, and a track being played is then taken as heard. What is so at this tick
    /// is taken to have been so since the last, for `constants.play.gap_most_ms` at most: a
    /// caller that stalled for longer is credited no more than that. Another load begins at
    /// nothing.
    pub fn tick(self: *Meter, load: ?u32, now: MonoNs, playing: bool, on_air: ?bool) void {
        if (!std.meta.eql(load, self.load)) {
            self.* = .{ .load = load, .last = now };
            return;
        }
        if (playing and (on_air orelse true))
            self.heard_ns +|= @min(now.since(self.last), gap_most_ns);
        self.last = now;
    }

    /// The load to report as a play, until `taken`: one the caller has no room for now is
    /// given again at the next tick, for as long as the deck holds it.
    pub fn due(self: *const Meter) ?u32 {
        if (self.taken_ or self.heard_ns < counted_ns) return null;
        return self.load;
    }

    /// The load `due` gave is reported: it is not given again.
    pub fn taken(self: *Meter) void {
        std.debug.assert(self.due() != null);
        self.taken_ = true;
    }
};

const testing = std.testing;
const ms = std.time.ns_per_ms;

/// A deck ticked every 10 ms, as a controls thread does.
const Deck = struct {
    meter: Meter = .{},
    now: u64 = 5 * std.time.ns_per_s,

    fn run(d: *Deck, load: ?u32, for_ms: u32, playing: bool, on_air: ?bool) void {
        for (0..for_ms / 10) |_| {
            d.now += 10 * ms;
            d.meter.tick(load, .from(d.now), playing, on_air);
        }
    }
};

test "a load counts once it is heard 30 s in total, whatever lies between, and once only" {
    var d: Deck = .{};
    d.run(1, 10, true, true); // the tick that finds the load credits nothing
    d.run(1, 12_000, true, true);
    d.run(1, 60_000, true, false); // playing to the headphones
    d.run(1, 60_000, false, true); // the channel up, the deck stopped
    d.run(1, 17_990, true, true);
    try testing.expectEqual(null, d.meter.due());
    d.run(1, 10, true, true);
    try testing.expectEqual(1, d.meter.due());
    // no room to report it: given again, then never
    d.run(1, 10, false, false);
    try testing.expectEqual(1, d.meter.due());
    d.meter.taken();
    d.run(1, 90_000, true, true);
    try testing.expectEqual(null, d.meter.due());
}

test "another load begins at nothing, and one let go before it was reported is not a play" {
    var d: Deck = .{};
    d.run(1, 29_000, true, true);
    d.run(2, 29_000, true, true);
    try testing.expectEqual(null, d.meter.due());
    d.run(2, 2_000, true, true);
    try testing.expectEqual(2, d.meter.due());
    d.run(3, 10, true, true);
    try testing.expectEqual(null, d.meter.due());
    d.run(3, 30_000, true, true);
    try testing.expectEqual(3, d.meter.due());
    d.meter.taken();
    d.run(null, 10, false, true);
    try testing.expectEqual(null, d.meter.due());
    // an empty deck hears nothing, whatever is said of it
    d.run(null, 60_000, true, true);
    try testing.expectEqual(null, d.meter.due());
    // the same track loaded again is another load, and another play after one reported
    d.run(4, 31_000, true, true);
    try testing.expectEqual(4, d.meter.due());
}

test "with no mixer to ask, a track being played is heard" {
    var d: Deck = .{};
    d.run(1, 30_010, true, null);
    try testing.expectEqual(1, d.meter.due());
}

test "a caller that stalls is credited no more than the gap allowed, and a clock that stands still nothing" {
    var d: Deck = .{};
    d.run(1, 10, true, true);
    d.now += 3600 * std.time.ns_per_s;
    d.meter.tick(1, .from(d.now), true, true);
    try testing.expectEqual(gap_most_ns, d.meter.heard_ns);
    d.meter.tick(1, .from(d.now), true, true);
    d.meter.tick(1, .from(d.now - 5), true, true);
    try testing.expectEqual(gap_most_ns, d.meter.heard_ns);
}
