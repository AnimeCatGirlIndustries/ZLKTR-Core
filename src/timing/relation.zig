//! The machine's audio clock against its processor's. They are two oscillators, so the
//! line between them is measured, all the time, from what each stream of a device says: the
//! frames it had played at its last period's end, and when that was. docs/spec/timing.md,
//! Two clocks.
//!
//! Streams of one machine run on one audio clock, so they have one rate; each began when
//! its deck began it, so each has a place of its own: the clock frame its first frame is.
//! Integers only, and no clock or device is read here. A period's end is a constant amount
//! of work, whatever the window; one in `lock` sorts as many ends of two streams.
const std = @import("std");
const units = @import("../units.zig");
const clock = @import("clock.zig");

const ClockFrames = clock.ClockFrames;
const Moment = clock.Moment;
const MonoNs = units.MonoNs;

/// A period's end: the frames the stream had played, and when.
pub const Edge = struct { frames: u64, ns: MonoNs };

/// A moment of the audio clock and the processor's time at it, and how long a frame is in
/// 2^-32 of a nanosecond: what takes either clock to the other, as a value to publish.
pub const Line = struct {
    at: ClockFrames,
    ns: MonoNs,
    frame_ns: u64,

    /// The moment of the audio clock at a time; its first for a time before it began.
    pub fn momentAt(self: Line, ns: MonoNs) Moment {
        // in two steps: a far time by 2^64 is more than 128 bits hold
        const since = (@as(i128, ns.value()) - self.ns.value()) << 32;
        const parts = (@divFloor(since, self.frame_ns) << 32) + @divFloor(@mod(since, self.frame_ns) << 32, self.frame_ns);
        return Moment.of(Moment.at(self.at.value()).fixed() + parts) orelse .at(0);
    }

    /// The time at a moment of the audio clock, to the nearest nanosecond; 0 for one before
    /// the processor's clock began.
    pub fn timeAt(self: Line, moment: Moment) MonoNs {
        const since = moment.fixed() - Moment.at(self.at.value()).fixed();
        // the whole frames and the part apart, for the same reason
        const parts = (since >> 32) * self.frame_ns + (((since & std.math.maxInt(u32)) * self.frame_ns) >> 32);
        const ns = self.ns.value() + ((parts + (1 << 31)) >> 32);
        return .from(std.math.lossyCast(u64, ns));
    }
};

/// Where a stream is on the audio clock, as last measured.
pub const StreamPlace = struct {
    /// The clock frame its first frame is. Its frame `n` is this and `n`.
    first: ClockFrames,
    /// How far the measured place was from that whole number, in 2^-32 of a frame: near a
    /// half, the whole number is in doubt.
    off: i32,
};

/// The audio clock as a value to publish: the line, and where each stream is.
pub fn Audio(comptime streams: usize) type {
    return struct {
        line: Line,
        streams: [streams]struct { number: u32, place: ?StreamPlace },

        /// Where the stream `number` is, null until it is known.
        pub fn place(self: *const @This(), which: usize, number: u32) ?StreamPlace {
            const s = &self.streams[which];
            return if (s.number == number) s.place else null;
        }
    };
}

pub const Shape = struct {
    /// Streams: one a deck.
    streams: usize,
    /// Period ends of each stream the line is fitted over.
    window: usize,
    /// Period ends that place a stream, and after which its place is measured again.
    lock: usize,
    /// A period's end further than this from its stream's line is left out.
    reject_ns: u64,
};

/// What became of a period's end.
pub const Outcome = enum {
    /// No period has ended yet: the stream had played nothing.
    none,
    /// The last one again.
    same,
    /// Taken into the fit.
    added,
    /// Too far from the line: left out.
    rejected,
    /// The stream began again: its place is forgotten, and this is the first of the new one.
    restarted,
    /// Taken into the fit, and with it the stream's place was found to be another.
    moved,
};

pub fn Relation(comptime shape: Shape) type {
    comptime std.debug.assert(shape.streams >= 1 and shape.lock >= 2 and shape.window >= shape.lock);
    return struct {
        const Self = @This();

        streams: [shape.streams]Stream = @splat(.{}),
        /// The stream the line is taken from, one that is placed.
        leads: ?usize = null,
        line: Line,
        /// A frame's length by the rate the device says it has.
        said_frame_ns: u64,

        /// A frame's length further than one part in this from what the device says is no
        /// device's: it is not taken, and the last one stays.
        const rate_parts = 1000;

        /// The audio clock's first frame is at `now`, before any stream's. Until a stream is
        /// placed, and after the last one ends, it goes on by the processor's clock at the
        /// last rate there was.
        pub fn begin(now: MonoNs, rate_hz: u32) Self {
            const frame_ns = (@as(u64, std.time.ns_per_s) << 32) / rate_hz;
            return .{ .line = .{ .at = .from(0), .ns = now, .frame_ns = frame_ns }, .said_frame_ns = frame_ns };
        }

        /// One stream's last period's end. `number` is the stream's own, another for each
        /// time its device is begun.
        pub fn update(self: *Self, which: usize, number: u32, edge: Edge) Outcome {
            const s = &self.streams[which];
            if (edge.frames == 0) return .none;
            if (s.count == 0 or number != s.number or edge.frames < s.seen) {
                self.restart(which, number, edge);
                return .restarted;
            }
            if (edge.frames == s.seen) return .same;
            s.seen = edge.frames;
            if (s.place != null) {
                if (@abs(edge.ns.value() - s.timeOf(edge.frames, self.rate())) > shape.reject_ns) {
                    s.rejected += 1;
                    if (s.rejected < shape.lock) return .rejected;
                    // a line that every new end is off is no longer the stream's
                    self.restart(which, number, edge);
                    return .restarted;
                }
                s.rejected = 0;
            }
            s.push(edge);
            s.fresh += 1;
            var outcome: Outcome = .added;
            if (s.fresh == shape.lock) {
                s.fresh = 0;
                if (s.place == null) {
                    if (!self.settle(which)) {
                        self.restart(which, number, edge);
                        return .restarted;
                    }
                } else if (self.leads != which and self.another(which)) outcome = .moved;
            }
            if (self.leads == which) {
                const frame_ns = self.rate();
                self.line = .{
                    .at = .from(s.place.?.first.value() + edge.frames),
                    .ns = .from(std.math.lossyCast(u64, s.timeOf(edge.frames, frame_ns))),
                    .frame_ns = frame_ns,
                };
            }
            return outcome;
        }

        /// A stream that has ended. The next end of its device's is the first of another.
        pub fn end(self: *Self, which: usize) void {
            self.streams[which] = .{};
            self.follow(which);
        }

        /// Where the stream `number` is, null until it is known.
        pub fn place(self: *const Self, which: usize, number: u32) ?StreamPlace {
            return self.audio().place(which, number);
        }

        /// All of it as it is now, for another thread.
        pub fn audio(self: *const Self) Audio(shape.streams) {
            var out: Audio(shape.streams) = .{ .line = self.line, .streams = undefined };
            for (&out.streams, &self.streams) |*to, *s| to.* = .{ .number = s.number, .place = s.place };
            return out;
        }

        fn restart(self: *Self, which: usize, number: u32, edge: Edge) void {
            self.streams[which].begin(number, edge);
            self.follow(which);
        }

        /// The line is taken from another stream when the one it was taken from is no more.
        fn follow(self: *Self, gone: usize) void {
            if (self.leads != gone) return;
            self.leads = for (&self.streams, 0..) |*s, i| {
                if (s.place != null) break i;
            } else null;
        }

        /// A stream placed by its first `lock` ends, without those far from their middle. False
        /// where it is to begin again: fewer than half are near one line, or its first frame is
        /// before the audio clock's.
        fn settle(self: *Self, which: usize) bool {
            const s = &self.streams[which];
            s.keepNear(s.middle(.from(0), self.line.frame_ns) orelse return false, self.line.frame_ns);
            const own = s.middle(.from(0), self.line.frame_ns) orelse return false;
            // with no other stream to go by, by the line as it was
            const first = self.against(own, s.ends[0].ns) orelse
                self.firstOf(own, self.line.at.value(), @as(i128, self.line.ns.value()) << 32);
            s.place = placeOf(first) orelse return false;
            if (self.leads == null) self.leads = which;
            return true;
        }

        /// Whether a placed stream, measured again by its last `lock` ends, is at another place:
        /// two measures one after the other are more than 5/8 of a frame from its own, which a
        /// steady lateness that it was placed with is not. It then has the one measured, and of
        /// its ends only those.
        fn another(self: *Self, which: usize) bool {
            const s = &self.streams[which];
            const doubted = s.doubted;
            s.doubted = false;
            const own = s.middle(.from(0), self.line.frame_ns) orelse return false;
            const first = self.against(own, s.back(shape.lock - 1).ns) orelse return false;
            if (@abs(first - (@as(i128, s.place.?.first.value()) << 32)) <= 5 << 29) return false;
            if (!doubted) {
                s.doubted = true;
                return false;
            }
            s.place = placeOf(first) orelse return false;
            s.keepLast();
            return true;
        }

        /// The clock frame a stream's first frame is, in 2^-32 of a frame, against the ends of
        /// the leading stream stamped from `from` on. They are of the same stretch of time, so
        /// what makes both late together is in neither. Null with too few of them.
        fn against(self: *const Self, own: Middle, from: MonoNs) ?i128 {
            const leading = &self.streams[self.leads orelse return null];
            const other = leading.middle(from, self.line.frame_ns) orelse return null;
            return self.firstOf(own, @as(i128, leading.place.?.first.value()) + other.frames, other.ns);
        }

        /// The same, where the clock frame `at` is at the time `ns`.
        fn firstOf(self: *const Self, own: Middle, at: i128, ns: i128) i128 {
            return ((at - own.frames) << 32) + @divFloor((own.ns - ns) << 32, self.line.frame_ns);
        }

        fn placeOf(first: i128) ?StreamPlace {
            const whole = (first + (1 << 31)) >> 32;
            if (whole < 0) return null;
            return .{ .first = .from(@intCast(whole)), .off = std.math.lossyCast(i32, first - (whole << 32)) };
        }

        /// How long a frame is, in 2^-32 of a nanosecond: the slope of the line through the
        /// ends of every stream that is placed, each about its own middle.
        fn rate(self: *const Self) u64 {
            var over: i128 = 0;
            var under: i128 = 0;
            for (&self.streams) |*s| {
                if (s.place == null) continue;
                const n: i128 = s.count;
                over += @divFloor(n * s.xy - s.x * s.y, n);
                under += @divFloor(n * s.xx - s.x * s.x, n);
            }
            if (under <= 0) return self.line.frame_ns;
            const frame_ns = units.divNearest(over << 32, under);
            if (@abs(frame_ns - self.said_frame_ns) * rate_parts > self.said_frame_ns) return self.line.frame_ns;
            return @intCast(frame_ns);
        }

        /// A count of a stream's frames and the time it had played them, in 2^-32 of a
        /// nanosecond.
        const Middle = struct { frames: u64, ns: i128 };

        const Stream = struct {
            number: u32 = 0,
            place: ?StreamPlace = null,
            /// A ring once it is full; from its start until then, and so until it is placed.
            ends: [shape.window]Edge = undefined,
            oldest: usize = 0,
            count: usize = 0,
            /// The last end's frames, taken or not.
            seen: u64 = 0,
            /// The stream's first end: the sums are of differences from it.
            base: Edge = .{ .frames = 0, .ns = .from(0) },
            x: i128 = 0,
            y: i128 = 0,
            xx: i128 = 0,
            xy: i128 = 0,
            /// Ends left out one after another.
            rejected: usize = 0,
            /// Ends taken since its place was last measured, and whether that measure was of another.
            fresh: usize = 0,
            doubted: bool = false,

            fn begin(self: *Stream, number: u32, edge: Edge) void {
                self.* = .{ .number = number, .seen = edge.frames, .fresh = 1, .base = edge };
                self.push(edge);
            }

            fn push(self: *Stream, edge: Edge) void {
                if (self.count == shape.window) {
                    self.sum(self.ends[self.oldest], -1);
                    self.oldest = (self.oldest + 1) % shape.window;
                    self.count -= 1;
                }
                self.ends[(self.oldest + self.count) % shape.window] = edge;
                self.count += 1;
                self.sum(edge, 1);
            }

            /// Of the ends of a stream not yet placed, only those near the line through `about`.
            fn keepNear(self: *Stream, about: Middle, frame_ns: u64) void {
                const had = self.count;
                self.empty();
                for (0..had) |i| {
                    const edge = self.ends[i];
                    if (@abs(lateBy(edge, about, frame_ns)) <= @as(u128, shape.reject_ns) << 32) self.push(edge);
                }
            }

            /// Of the ends of a stream that was moved, only the last `lock`.
            fn keepLast(self: *Stream) void {
                var last: [shape.lock]Edge = undefined;
                for (&last, 0..) |*edge, i| edge.* = self.back(shape.lock - 1 - i);
                self.empty();
                for (last) |edge| self.push(edge);
            }

            fn empty(self: *Stream) void {
                self.count = 0;
                self.x = 0;
                self.y = 0;
                self.xx = 0;
                self.xy = 0;
            }

            /// The middle of the stream's last `lock` ends stamped from `from` on: the mean of
            /// how late they are, without the earliest eighth and the latest. Null with fewer
            /// than half of `lock`.
            fn middle(self: *const Stream, from: MonoNs, frame_ns: u64) ?Middle {
                var n: usize = 0;
                while (n < @min(self.count, shape.lock) and self.back(n).ns.value() >= from.value()) n += 1;
                if (n < shape.lock / 2) return null;
                const mid = self.back(n / 2);
                const about: Middle = .{ .frames = mid.frames, .ns = @as(i128, mid.ns.value()) << 32 };
                var lates: [shape.lock]i128 = undefined;
                for (lates[0..n], 0..) |*l, i| l.* = lateBy(self.back(i), about, frame_ns);
                std.mem.sortUnstable(i128, lates[0..n], {}, std.sort.asc(i128));
                var sum_late: i128 = 0;
                const held = lates[n / 8 .. n - n / 8];
                for (held) |l| sum_late += l;
                return .{ .frames = about.frames, .ns = about.ns + @divFloor(sum_late, held.len) };
            }

            /// The end `n` before the last.
            fn back(self: *const Stream, n: usize) Edge {
                return self.ends[(self.oldest + self.count - 1 - n) % shape.window];
            }

            /// How much later an end is than the line through `about` has it, in 2^-32 of a
            /// nanosecond.
            fn lateBy(edge: Edge, about: Middle, frame_ns: u64) i128 {
                const ns = (@as(i128, edge.ns.value()) << 32) - about.ns;
                return ns - (@as(i128, edge.frames) - about.frames) * frame_ns;
            }

            fn sum(self: *Stream, edge: Edge, sign: i128) void {
                const x = @as(i128, edge.frames) - self.base.frames;
                const y = @as(i128, edge.ns.value()) - self.base.ns.value();
                self.x += sign * x;
                self.y += sign * y;
                self.xx += sign * x * x;
                self.xy += sign * x * y;
            }

            /// The time at which the stream had played `frames`, by the line through its own
            /// ends at the rate `frame_ns`.
            fn timeOf(self: *const Stream, frames: u64, frame_ns: u64) i128 {
                const n: i128 = self.count;
                const x = n * (@as(i128, frames) - self.base.frames) - self.x;
                return self.base.ns.value() + @divFloor((self.y << 32) + x * frame_ns, n << 32);
            }
        };
    };
}

const testing = std.testing;

const Two = Relation(.{ .streams = 2, .window = 2048, .lock = 64, .reject_ns = 500_000 });

/// A device like the unit's: 44,100.4 frames a second by the processor's clock, a period of
/// 128 frames, each end stamped 0 to 15 us late. That is the scatter measured there with
/// nothing rendered, but for one end 30 us off.
const Device = struct {
    /// When its frame 0 was played, in 2^-32 of a nanosecond, and a frame's length.
    began: u128,
    seed: u64,
    frames: u64 = 0,
    /// Late by this much more, always.
    late_ns: u64 = 0,
    const frame_ns: u128 = (@as(u128, std.time.ns_per_s) << 32) * 10 / 441_004;

    /// A stream whose first frame is the clock frame `first` of a clock begun at `origin`.
    fn on(origin: u64, first: u64, seed: u64) Device {
        return .{ .began = (@as(u128, origin) << 32) + first * frame_ns, .seed = seed };
    }

    fn next(self: *Device) Edge {
        self.frames += 128;
        self.seed = self.seed *% 6364136223846793005 +% 1442695040888963407;
        const exact: u64 = @intCast((self.began + self.frames * frame_ns) >> 32);
        return .{ .frames = self.frames, .ns = .from(exact + self.late_ns + (self.seed >> 33) % 15_000) };
    }
};

/// An end stamped later by `by`.
fn late(edge: Edge, by: u64) Edge {
    return .{ .frames = edge.frames, .ns = edge.ns.after(by) };
}

fn new(origin: u64) !*Two {
    const r = try testing.allocator.create(Two);
    r.* = .begin(.from(origin), 44_100);
    return r;
}

test "the second stream is placed to the frame from the first, whatever lies between their starts" {
    const origin = 35_701_019_704_589;
    for ([_]u64{ 1, 2, 63, 64, 127, 128, 129, 5_000, 44_101, 2_646_003 }, 1..) |apart, seed| {
        const r = try new(origin);
        defer testing.allocator.destroy(r);
        var a: Device = .on(origin, 1_000, seed);
        var b: Device = .on(origin, 1_000 + apart, seed + 100);
        // the first has run until the second starts
        for (0..@intCast(apart / 128 + 1)) |_| _ = r.update(0, 1, a.next());
        for (0..200) |_| {
            _ = r.update(0, 1, a.next());
            _ = r.update(1, 1, b.next());
        }
        const first = r.place(0, 1).?;
        const second = r.place(1, 1).?;
        try testing.expectEqual(apart, second.first.value() - first.first.value());
        // well away from the next whole number: under a fifth of a frame
        try testing.expect(@abs(second.off) < (1 << 32) / 5);
    }
}

test "one late end among a stream's first puts neither its place nor the rate out" {
    const origin = 4_000_000_000;
    for ([_]usize{ 0, 1, 20, 40, 62, 63 }) |which| for ([_]u64{ 300_000, 725_000, 800_000, 2_900_000 }) |by| {
        const r = try new(origin);
        defer testing.allocator.destroy(r);
        var a: Device = .on(origin, 1_000, which + 1);
        var b: Device = .on(origin, 13_345, by);
        for (0..3_000) |i| {
            _ = r.update(0, 1, late(a.next(), if (i == which) by else 0));
            // 250 parts in a million, from the first end that it is placed by
            if (r.place(0, 1) != null)
                try testing.expect(@abs(@as(i128, r.line.frame_ns) - Device.frame_ns) * 4_000 < Device.frame_ns);
            if (i >= 96) _ = r.update(1, 1, late(b.next(), if (i == 96 + which) by else 0));
        }
        try testing.expectEqual(@as(u64, 12_345), r.place(1, 1).?.first.value() - r.place(0, 1).?.first.value());
    };
}

test "four late ends among a stream's first do not put its place out" {
    const r = try new(0);
    defer testing.allocator.destroy(r);
    var a: Device = .on(0, 1_000, 1);
    var b: Device = .on(0, 13_345, 2);
    for (0..1_000) |_| _ = r.update(0, 1, a.next());
    for (0..64) |i| {
        _ = r.update(0, 1, a.next());
        _ = r.update(1, 1, late(b.next(), if (i % 16 == 5) 400_000 else 0));
    }
    try testing.expectEqual(@as(u64, 12_345), r.place(1, 1).?.first.value() - r.place(0, 1).?.first.value());
}

test "a stream that is not placed moves nothing of the line" {
    const r = try new(0);
    defer testing.allocator.destroy(r);
    const alone = try new(0);
    defer testing.allocator.destroy(alone);
    var a: Device = .on(0, 1_000, 1);
    var b: Device = .on(0, 9_000, 2);
    for (0..64) |_| {
        const edge = a.next();
        _ = r.update(0, 1, edge);
        _ = alone.update(0, 1, edge);
    }
    for (0..63) |i| {
        _ = r.update(1, 1, late(b.next(), if (i == 30) 400_000 else 0));
        const edge = a.next();
        _ = r.update(0, 1, edge);
        _ = alone.update(0, 1, edge);
        try testing.expectEqual(alone.line, r.line);
    }
}

test "the stream the line is taken from begins again: the other has the line, and places it" {
    const r = try new(0);
    defer testing.allocator.destroy(r);
    var a: Device = .on(0, 1_000, 1);
    var b: Device = .on(0, 2_000, 2);
    for (0..1_000) |_| {
        _ = r.update(0, 1, a.next());
        _ = r.update(1, 1, b.next());
    }
    const second = r.place(1, 1).?;
    a = .on(0, 200_123, 3);
    for (0..64) |_| {
        _ = r.update(0, 2, a.next());
        _ = r.update(1, 1, b.next());
    }
    try testing.expectEqual(second, r.place(1, 1).?);
    try testing.expectEqual(@as(u64, 198_123), r.place(0, 2).?.first.value() - second.first.value());
}

test "what makes both streams late together moves neither against the other" {
    const origin = 4_000_000_000;
    for ([_]u64{ 15_000, 50_000, 300_000 }) |by| for (0..20) |seed| {
        const r = try new(origin);
        defer testing.allocator.destroy(r);
        var a: Device = .on(origin, 1_000, seed);
        var b: Device = .on(origin, 1_000 + 384_077, seed + 100);
        for (0..3_000) |_| _ = r.update(0, 1, a.next());
        // the second begins, and with the work of it every stamp is later
        a.late_ns = by;
        b.late_ns = by;
        for (0..64) |i| {
            // whether every end of the first is read or three of four
            const edge = a.next();
            if (seed % 2 == 0 or i % 4 != 0) _ = r.update(0, 1, edge);
            _ = r.update(1, 1, b.next());
        }
        try testing.expectEqual(@as(u64, 384_077), r.place(1, 1).?.first.value() - r.place(0, 1).?.first.value());
    };
}

test "a burst further off than is taken, common to both as the second begins, puts it nowhere else" {
    for ([_]u64{ 400_000, 600_000, 700_000, 1_000_000 }) |by| for ([_]usize{ 5, 20, 30, 33, 40, 55, 62 }) |ends| {
        const r = try new(0);
        defer testing.allocator.destroy(r);
        var a: Device = .on(0, 1_000, ends);
        var b: Device = .on(0, 385_077, by);
        for (0..3_000) |_| _ = r.update(0, 1, a.next());
        for (0..260) |i| {
            const more: u64 = if (i < ends) by else 0;
            _ = r.update(0, 1, late(a.next(), more));
            _ = r.update(1, 1, late(b.next(), more));
        }
        try testing.expectEqual(@as(u64, 384_077), r.place(1, 1).?.first.value() - r.place(0, 1).?.first.value());
    };
}

test "a stream that stood before its place was known is placed from where it went on" {
    for ([_]struct { usize, u64 }{ .{ 40, 1_000_000 }, .{ 50, 3_000_000 }, .{ 55, 20_000_000 }, .{ 5, 20_000_000 } }) |stood| {
        const r = try new(0);
        defer testing.allocator.destroy(r);
        var a: Device = .on(0, 1_000, 1);
        var b: Device = .on(0, 385_077, 2);
        for (0..3_000) |_| _ = r.update(0, 1, a.next());
        for (0..260) |i| {
            if (i == stood[0]) b.late_ns = stood[1];
            _ = r.update(0, 1, a.next());
            _ = r.update(1, 1, b.next());
        }
        // later by what it stood, in frames
        const moved = (@as(u128, stood[1]) << 32) / Device.frame_ns;
        const apart = r.place(1, 1).?.first.value() - r.place(0, 1).?.first.value();
        try testing.expect(apart == 384_077 + moved or apart == 384_078 + moved);
    }
}

test "a place that was wrong is found again, by one frame or by many; a steady lateness never moves one" {
    const r = try new(0);
    defer testing.allocator.destroy(r);
    var a: Device = .on(0, 1_000, 1);
    for (0..3_000) |_| _ = r.update(0, 1, a.next());
    for ([_]u64{ 20_000, 300_000 }, 1..) |by, number| {
        // the second alone is late for its first ends, by less than is left out, and then is not
        var b: Device = .on(0, 1_077 + a.frames, number);
        const apart = a.frames + 77;
        var moved: u32 = 0;
        for (0..256) |i| {
            _ = r.update(0, 1, a.next());
            const outcome = r.update(1, @intCast(number), late(b.next(), if (i < 64) by else 0));
            if (outcome == .moved) moved += 1;
            // its second measure is the first to differ, and one is not enough
            if (i < 63) continue;
            const right = r.place(1, @intCast(number)).?.first.value() - r.place(0, 1).?.first.value() == apart;
            try testing.expectEqual(i >= 191, right);
        }
        try testing.expectEqual(@as(u32, 1), moved);
    }
    // as near half a frame late as it can be, and half an hour of it
    var c: Device = .on(0, 0, 3);
    c.began = a.began + a.frames * Device.frame_ns;
    c.late_ns = 11_338;
    var outcomes: u32 = 0;
    for (0..600_000) |_| {
        _ = r.update(0, 1, a.next());
        if (r.update(1, 2, c.next()) == .moved) outcomes += 1;
    }
    try testing.expectEqual(@as(u32, 0), outcomes);
}

test "two measures with none between them move a place, and not one before and one after a time unmeasured" {
    const r = try new(0);
    defer testing.allocator.destroy(r);
    var a: Device = .on(0, 1_000, 1);
    var b: Device = .on(0, 1_500, 2);
    // measures in turn: well, late, with the first not read, and late again
    for ([_]enum { well, late, unread }{ .well, .well, .late, .unread, .unread, .late, .well, .late, .well }) |how| {
        for (0..64) |_| {
            const edge = a.next();
            if (how != .unread) _ = r.update(0, 1, edge);
            try testing.expect(r.update(1, 1, late(b.next(), if (how == .late) 100_000 else 0)) != .moved);
        }
    }
    // late for three together: moved by the second, and the third agrees with it
    var moved: u32 = 0;
    for ([_]u64{ 100_000, 100_000, 100_000, 0, 100_000 }) |by| for (0..64) |_| {
        _ = r.update(0, 1, a.next());
        if (r.update(1, 1, late(b.next(), by)) == .moved) moved += 1;
    };
    try testing.expectEqual(@as(u32, 1), moved);
}

test "a place a frame out is put right where the stream is later than the other as well" {
    for (1..30) |seed| {
        const r = try new(0);
        defer testing.allocator.destroy(r);
        var a: Device = .on(0, 1_000, seed);
        var b: Device = .on(0, 1_500, seed + 100);
        b.late_ns = 6_500;
        for (0..600) |i| {
            _ = r.update(0, 1, a.next());
            _ = r.update(1, 1, late(b.next(), if (i < 16) 100_000 else 0));
        }
        try testing.expectEqual(@as(u64, 500), r.place(1, 1).?.first.value() - r.place(0, 1).?.first.value());
    }
}

test "a stream that was moved gives the line by its ends since" {
    const r = try new(0);
    defer testing.allocator.destroy(r);
    var a: Device = .on(0, 1_000, 1);
    var b: Device = .on(0, 1_500, 2);
    for (0..3_000) |i| {
        if (i == 2_700) b.late_ns = 385_500;
        _ = r.update(0, 1, a.next());
        _ = r.update(1, 1, b.next());
    }
    const soon: MonoNs = .from(a.next().ns.value() + 1_000_000);
    const before = r.line.momentAt(soon).fixed();
    r.end(0);
    _ = r.update(1, 1, b.next());
    // the lead has passed: the same frame, to less than half of one
    try testing.expect(@abs(r.line.momentAt(soon).fixed() - before) < 1 << 31);
}

test "a stop too short to be left out moves the stream against the other, whichever of them stood" {
    for (0..2) |which| {
        const r = try new(0);
        defer testing.allocator.destroy(r);
        var two = [_]Device{ .on(0, 1_000, 1), .on(0, 1_500, 2) };
        for (0..3_000) |i| {
            // 17 frames and a half, less a little
            if (i == 1_000) two[which].late_ns = 390_000;
            for (&two, 0..) |*d, n| _ = r.update(n, 1, d.next());
        }
        const apart = r.place(1, 1).?.first.value() - r.place(0, 1).?.first.value();
        try testing.expectEqual(@as(u64, if (which == 0) 500 - 17 else 500 + 17), apart);
    }
}

test "a first end stamped far after the ones that follow it is left out" {
    const r = try new(0);
    defer testing.allocator.destroy(r);
    var a: Device = .on(0, 1_000, 1);
    var b: Device = .on(0, 385_077, 2);
    for (0..3_000) |_| _ = r.update(0, 1, a.next());
    for (0..70) |i| {
        _ = r.update(0, 1, a.next());
        _ = r.update(1, 1, late(b.next(), if (i == 0) 120_000_000 else 0));
    }
    try testing.expectEqual(@as(u64, 384_077), r.place(1, 1).?.first.value() - r.place(0, 1).?.first.value());
}

test "a stream is not placed against a few ends of the other, but by the line" {
    const r = try new(0);
    defer testing.allocator.destroy(r);
    var a: Device = .on(0, 1_000, 1);
    var b: Device = .on(0, 385_077, 2);
    for (0..3_000) |_| _ = r.update(0, 1, a.next());
    _ = r.update(1, 1, b.next());
    // one end of the first is read while the second is measured, and it is a late one
    for (0..8) |_| _ = a.next();
    try testing.expectEqual(Outcome.added, r.update(0, 1, late(a.next(), 400_000)));
    for (0..70) |_| _ = r.update(1, 1, b.next());
    try testing.expectEqual(@as(u64, 384_077), r.place(1, 1).?.first.value() - r.place(0, 1).?.first.value());
}

test "a stream stamped later than the other says how near it is to being a frame out" {
    const r = try new(0);
    defer testing.allocator.destroy(r);
    var a: Device = .on(0, 1_000, 1);
    var b: Device = .on(0, 1_000, 2);
    b.late_ns = 8_000;
    for (0..64) |_| {
        _ = r.update(0, 1, a.next());
        _ = r.update(1, 1, b.next());
    }
    const second = r.place(1, 1).?;
    try testing.expectEqual(r.place(0, 1).?.first, second.first);
    // 8 us is 0.35 of a frame
    try testing.expect(second.off > (1 << 32) / 4 and second.off < (1 << 32) / 20 * 9);
}

test "the line stays with the stream it is taken from when another is placed" {
    const r = try new(0);
    defer testing.allocator.destroy(r);
    var a: Device = .on(0, 1_000, 1);
    var b: Device = .on(0, 2_000, 2);
    for (0..100) |_| _ = r.update(0, 1, a.next());
    const held = r.line;
    for (0..100) |_| _ = r.update(1, 1, b.next());
    try testing.expect(r.place(1, 1) != null);
    try testing.expectEqual(held, r.line);
}

test "a stream that has played nothing, or began before the clock, has no place" {
    const r = try new(1_000_000_000);
    defer testing.allocator.destroy(r);
    var a: Device = .on(1_000_000_000, 5_000, 1);
    for (0..3_000) |_| _ = r.update(0, 1, a.next());
    const held = r.line;
    // a device begun and not yet a period in says 0 frames at the time 0
    try testing.expectEqual(Outcome.none, r.update(1, 1, .{ .frames = 0, .ns = .from(0) }));
    var b: Device = .on(1_000_000_000, 400_000, 2);
    for (0..64) |_| {
        try testing.expect(r.update(0, 1, a.next()) == .added);
        _ = r.update(1, 1, b.next());
    }
    try testing.expectEqual(@as(u64, 395_000), r.place(1, 1).?.first.value() - r.place(0, 1).?.first.value());
    try testing.expect(@abs(@as(i128, held.frame_ns) - r.line.frame_ns) * 1_000_000 < held.frame_ns);
    // the clock began a second after this one did
    const late_clock = try new(2_000_000_000);
    defer testing.allocator.destroy(late_clock);
    var c: Device = .on(1_000_000_000, 0, 3);
    c.frames = 44_160;
    for (0..1_000) |_| {
        _ = late_clock.update(0, 1, c.next());
        try testing.expectEqual(@as(?StreamPlace, null), late_clock.place(0, 1));
    }
}

test "a rate that is no device's is not taken" {
    const r = try new(0);
    defer testing.allocator.destroy(r);
    const said = r.line.frame_ns;
    // frames half as long as the device says: near enough a line to be placed by, for so few
    for (1..65) |i| _ = r.update(0, 1, .{ .frames = i, .ns = .from(1_000_000_000 + i * 11_338) });
    try testing.expect(r.place(0, 1) != null);
    try testing.expectEqual(said, r.line.frame_ns);
    // and a two-hundredth from it, by periods as long as the unit's
    for (1..65) |i| _ = r.update(0, 2, .{ .frames = i * 128, .ns = .from(1_000_000_000 + i * 2_917_007) });
    try testing.expect(r.place(0, 2) != null);
    try testing.expectEqual(said, r.line.frame_ns);
    // and the least that places a stream, a frame apart
    const Least = Relation(.{ .streams = 1, .window = 2, .lock = 2, .reject_ns = 500_000 });
    var least: Least = .begin(.from(0), 44_100);
    _ = least.update(0, 1, .{ .frames = 1, .ns = .from(1_000_000) });
    _ = least.update(0, 1, .{ .frames = 2, .ns = .from(1_000_001) });
    try testing.expect(least.place(0, 1) != null);
    try testing.expectEqual(said, least.line.frame_ns);
}

test "the rate is the device's, and a time goes to its frame and back" {
    const r = try new(5_000_000_000);
    defer testing.allocator.destroy(r);
    var a: Device = .on(5_000_000_000, 0, 7);
    for (0..4_000) |_| _ = r.update(0, 1, a.next());
    // 44,100.4 frames a second to a part in ten million
    try testing.expect(@abs(@as(i128, r.line.frame_ns) - Device.frame_ns) * 10_000_000 < Device.frame_ns);
    // a period on, the line says the time the device will play it at, with the stamps' middle
    const on = a.frames + 128;
    const exact: i128 = @intCast((a.began + on * Device.frame_ns) >> 32);
    const said = r.line.timeAt(.at(r.place(0, 1).?.first.value() + on));
    try testing.expect(@abs(@as(i128, said.value()) - (exact + 7_500)) < 2_000);
    // before the clock's first frame is its first; the last time there is is a far one
    try testing.expectEqual(Moment.at(0), r.line.momentAt(.from(4_000_000_000)));
    const far: MonoNs = .from(std.math.maxInt(u64));
    try testing.expect(r.line.momentAt(far).frame.value() > 800_000_000_000_000);
    try testing.expect(far.since(r.line.timeAt(r.line.momentAt(far))) <= 1);
    for ([_]u64{ 0, 1, 44_100, 400_000, 9_000_000 }) |f| {
        const back = r.line.momentAt(r.line.timeAt(.at(f)));
        // half a nanosecond is a 45,000th of a frame
        try testing.expect(@abs(back.fixed() - Moment.at(f).fixed()) <= (1 << 32) / 45_000);
    }
}

test "the clock goes on with no stream, and from one stream to the other" {
    const r = try new(1_000_000_000);
    defer testing.allocator.destroy(r);
    // before any: by the rate it was begun with
    // (a frame's length is kept to 2^-32 of a nanosecond, a part of a frame out in a second)
    try testing.expect(@abs(r.line.momentAt(.from(2_000_000_000)).fixed() - Moment.at(44_100).fixed()) <= 1);
    var a: Device = .on(1_000_000_000, 50_000, 3);
    var b: Device = .on(1_000_000_000, 50_777, 4);
    for (0..1_000) |_| {
        _ = r.update(0, 1, a.next());
        _ = r.update(1, 1, b.next());
    }
    const soon: MonoNs = .from(b.next().ns.value() + 1_000_000);
    const before = r.line.momentAt(soon).fixed();
    r.end(0);
    try testing.expectEqual(@as(?StreamPlace, null), r.place(0, 1));
    _ = r.update(1, 1, b.next());
    try testing.expectEqual(r.place(1, 1).?.first.value() + b.frames, r.line.at.value());
    // the line is now the other stream's: the same frame, to less than half of one
    try testing.expect(@abs(r.line.momentAt(soon).fixed() - before) < 1 << 31);
    r.end(1);
    const held = r.line;
    // a third stream is placed by the line that was left
    var c: Device = .on(1_000_000_000, 400_000, 5);
    for (0..100) |_| _ = r.update(0, 2, c.next());
    const at = held.momentAt(.from(@intCast(c.began >> 32))).fixed() >> 32;
    try testing.expect(@abs(at - r.place(0, 2).?.first.value()) <= 1);
}

test "the last end again is nothing; a stream begun again has no place until it is measured" {
    const r = try new(0);
    defer testing.allocator.destroy(r);
    var a: Device = .on(0, 10, 3);
    var edge = a.next();
    try testing.expectEqual(Outcome.restarted, r.update(0, 1, edge));
    try testing.expectEqual(Outcome.same, r.update(0, 1, edge));
    for (0..62) |_| {
        edge = a.next();
        try testing.expectEqual(Outcome.added, r.update(0, 1, edge));
        try testing.expectEqual(@as(?StreamPlace, null), r.place(0, 1));
    }
    _ = r.update(0, 1, a.next());
    try testing.expect(r.place(0, 1) != null);
    // the place of the stream before is never given for the next
    try testing.expectEqual(@as(?StreamPlace, null), r.place(0, 2));
    var again: Device = .on(0, 90_000, 4);
    try testing.expectEqual(Outcome.restarted, r.update(0, 2, again.next()));
    try testing.expectEqual(@as(?StreamPlace, null), r.place(0, 2));
    // and it is another stream where its count is already the higher
    for (0..100) |_| _ = r.update(0, 2, again.next());
    var ahead: Device = .on(0, 90_000, 6);
    ahead.frames = again.frames;
    try testing.expectEqual(Outcome.restarted, r.update(0, 3, ahead.next()));
    try testing.expectEqual(Outcome.restarted, r.update(0, 2, again.next()));
    // a count that went back with no word of it is another stream too
    for (0..10) |_| _ = r.update(0, 2, again.next());
    var back: Device = .on(0, 200_000, 5);
    try testing.expectEqual(Outcome.restarted, r.update(0, 2, back.next()));
}

test "an end stamped a period late is left out; a line every end is off is begun again" {
    const r = try new(1_000);
    defer testing.allocator.destroy(r);
    var a: Device = .on(1_000, 0, 6);
    for (0..200) |_| _ = r.update(0, 1, a.next());
    const before = r.line;
    const late_end = late(a.next(), 2_900_000);
    try testing.expectEqual(Outcome.rejected, r.update(0, 1, late_end));
    // read again and again it is one end
    for (0..200) |_| try testing.expectEqual(Outcome.same, r.update(0, 1, late_end));
    try testing.expectEqual(before, r.line);
    try testing.expectEqual(Outcome.added, r.update(0, 1, a.next()));
    // the stream stood for 50 ms: every end after it is off the old line
    a.late_ns = 50_000_000;
    var left_out: u32 = 0;
    while (r.update(0, 1, a.next()) != .restarted) left_out += 1;
    try testing.expectEqual(@as(u32, 63), left_out);
    try testing.expectEqual(@as(?StreamPlace, null), r.place(0, 1));
}

test "a stream a week old is measured as well as a new one" {
    const r = try new(0);
    defer testing.allocator.destroy(r);
    // begun well after the clock, which goes by the said rate until the stream is placed
    var a: Device = .on(0, 1_000_000, 8);
    _ = r.update(0, 1, a.next());
    a.frames = 128 * (7 * 86_400 * 44_100 / 128);
    for (0..2_100) |_| _ = r.update(0, 1, a.next());
    try testing.expect(@abs(@as(i128, r.line.frame_ns) - Device.frame_ns) * 1_000_000 < Device.frame_ns);
}
