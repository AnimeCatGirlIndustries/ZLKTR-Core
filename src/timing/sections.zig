//! A track's bars: where its time signatures begin, and where in a bar a beat is.
//! docs/spec/timing.md, A track's bars.
//!
//! A section is counted in beats of its grid, never in frames, so what moves a track's
//! frames leaves its bars at the same sound. Integers only, and a constant amount of work.
const std = @import("std");
const constants = @import("../constants.zig");
const units = @import("../units.zig");
const signature = @import("signature.zig");

const Beats = units.Beats;
const Signature = signature.Signature;
const One = signature.One;
const Bar = signature.Bar;

/// The most sections a grid holds.
pub const max_sections = constants.grid.max_sections;

/// From a beat on, a signature, and who says that a bar begins there. In the form it is
/// stored in: 24 bytes, and no padding but the bytes named.
pub const Section = extern struct {
    /// Where its first bar begins, in micro-beats of the grid.
    from: Beats,
    signature: Signature,
    one: One,
    /// How sure an analysis is of a one it found, of 255; 0 for any other.
    sure: u8 = 0,
    reserved: [3]u8 = @splat(0),

    /// What a grid has where nothing says more: 4/4 from beat 0.
    pub const taken: Section = .{ .from = 0, .signature = .common, .one = .taken };
};

/// A grid's sections, in the order they begin; `count` in use.
pub const Sections = struct {
    count: u8,
    all: [max_sections]Section,

    pub const taken: Sections = .{ .count = 1, .all = @splat(.taken) };

    /// `TooMany` for more than `max_sections`: refused, never cut.
    pub fn of(list: []const Section) error{TooMany}!Sections {
        if (list.len > max_sections) return error.TooMany;
        var s: Sections = .{ .count = @intCast(list.len), .all = @splat(.taken) };
        @memcpy(s.all[0..list.len], list);
        return s;
    }

    /// What sections must be for a reader to check nothing: 1 to `max_sections`, rising, each
    /// with a signature that holds and a one of the four, and sure of it only where it was
    /// found.
    pub fn holds(self: *const Sections) bool {
        if (self.count == 0 or self.count > max_sections) return false;
        for (self.all[0..self.count], 0..) |*s, i| {
            if (i != 0 and s.from <= self.all[i - 1].from) return false;
            if (!s.signature.holds() or (s.sure != 0 and s.one != .found)) return false;
            if (std.enums.tagName(One, s.one) == null) return false;
            if (!std.mem.allEqual(u8, &s.reserved, 0)) return false;
        }
        return true;
    }

    /// How far into a bar a beat is, in micro-beats, and that bar's signature and who says so.
    pub const Within = struct { in: Beats, signature: Signature, one: One };

    pub fn within(self: *const Sections, at: Beats) Within {
        const s = &self.all[self.sectionAt(at)];
        return .{ .in = @intCast(@mod(@as(i128, at) - s.from, s.signature.bar())), .signature = s.signature, .one = s.one };
    }

    fn sectionAt(self: *const Sections, at: Beats) usize {
        var i: usize = 0;
        while (i + 1 < self.count and self.all[i + 1].from <= at) i += 1;
        return i;
    }

    /// Where in the bars a beat is. Before the first section the first is carried back. A
    /// section begins a bar, so one that begins before the last bar is whole cuts it short.
    pub fn barAt(self: *const Sections, at: Beats) Bar {
        var number: i128 = 0;
        const last = self.sectionAt(at);
        for (self.all[0..last], self.all[1..][0..last]) |this, after| {
            const long: i128 = @as(i128, after.from) - this.from;
            number += @divFloor(long + this.signature.bar() - 1, this.signature.bar());
        }
        const s = &self.all[last];
        const on = @as(i128, at) - s.from;
        const bar = s.signature.bar();
        return .{
            .number = std.math.lossyCast(i64, number + @divFloor(on, bar)),
            .place = s.signature.place(@intCast(@mod(on, bar))),
            .signature = s.signature,
            .one = s.one,
        };
    }
};

const testing = std.testing;

const three: Signature = .{ .count = 3, .unit = 4, .units_a_beat = 1 };
const six: Signature = .{ .count = 6, .unit = 8, .units_a_beat = 3, .groups = .{ 3, 3, 0, 0, 0, 0, 0, 0 } };
const seven: Signature = .{ .count = 7, .unit = 8, .units_a_beat = 2, .groups = .{ 2, 2, 3, 0, 0, 0, 0, 0 } };

test "a section is 24 bytes as it is stored, each field where the spec says" {
    try testing.expectEqual(24, @sizeOf(Section));
    const made: Section = .{ .from = -2, .signature = six, .one = .found, .sure = 200 };
    const bytes = std.mem.asBytes(&made);
    try testing.expectEqualSlices(u8, &.{ 0xfe, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 6, 8, 3, 3, 3, 0, 0, 0, 0, 0, 0, 2, 200, 0, 0, 0 }, bytes);
}

test "what sections are" {
    try testing.expect(Sections.taken.holds());
    try testing.expectError(error.TooMany, Sections.of(&@as([max_sections + 1]Section, @splat(.taken))));
    var full: [max_sections]Section = @splat(.taken);
    for (&full, 0..) |*s, i| s.from = @intCast(i);
    try testing.expect((try Sections.of(&full)).holds());
    try testing.expect(!(try Sections.of(&.{})).holds());
    // two at one beat
    try testing.expect(!(try Sections.of(&.{ .taken, .taken })).holds());
    var s: Section = .taken;
    s.signature.count = 0;
    try testing.expect(!(try Sections.of(&.{s})).holds());
    s = .taken;
    s.sure = 1;
    try testing.expect(!(try Sections.of(&.{s})).holds());
    s.one = .found;
    try testing.expect((try Sections.of(&.{s})).holds());
    s.reserved[2] = 1;
    try testing.expect(!(try Sections.of(&.{s})).holds());
    // a byte of a stored one that says none of the four
    s = .taken;
    s.one = @fromBackingInt(4);
    try testing.expect(!(try Sections.of(&.{s})).holds());
    var many: Sections = .taken;
    many.count = max_sections + 1;
    try testing.expect(!many.holds());
}

test "a track's bars in 4/4, 3/4, 6/8 and 7/8, each unit in its turn" {
    for ([_]Signature{ .common, three, six, seven }) |sig| {
        const s: Sections = try .of(&.{.{ .from = 5 * units.beat, .signature = sig, .one = .set }});
        for (0..3 * @as(usize, sig.count)) |n| {
            // the middle of the unit
            const on = @divFloor((2 * @as(Beats, @intCast(n)) + 1) * units.beat, 2 * @as(Beats, sig.units_a_beat));
            const bar = s.barAt(5 * units.beat + on);
            try testing.expectEqual(@as(i64, @intCast(n / sig.count)), bar.number);
            try testing.expectEqual(@as(u8, @intCast(n % sig.count)), bar.place.segment);
            try testing.expectEqual(sig, bar.signature);
            try testing.expectEqual(One.set, bar.one);
        }
    }
}

test "a track that changes signature: each begins a bar, and cuts short one that is not whole" {
    const s: Sections = try .of(&.{
        .{ .from = 0, .signature = .common, .one = .stated },
        // two whole bars and half of a third
        .{ .from = 10 * units.beat, .signature = seven, .one = .set },
        // two bars of three and a half
        .{ .from = 17 * units.beat, .signature = three, .one = .found, .sure = 90 },
    });
    try testing.expect(s.holds());
    const Case = struct { Beats, i64, u8, One, Signature };
    for ([_]Case{
        .{ 9 * units.beat, 2, 1, .stated, .common },
        .{ 10 * units.beat - 1, 2, 1, .stated, .common },
        .{ 10 * units.beat, 3, 0, .set, seven },
        .{ 13_500_000, 4, 0, .set, seven },
        .{ 17 * units.beat - 1, 4, 6, .set, seven },
        .{ 17 * units.beat, 5, 0, .found, three },
        .{ 20 * units.beat, 6, 0, .found, three },
    }) |case| {
        const bar = s.barAt(case[0]);
        try testing.expectEqual(case[1], bar.number);
        try testing.expectEqual(case[2], bar.place.segment);
        try testing.expectEqual(case[3], bar.one);
        try testing.expectEqual(case[4], bar.signature);
    }
}

test "before the first section its bars are carried back" {
    const s: Sections = try .of(&.{
        .{ .from = 32 * units.beat, .signature = three, .one = .set },
        .{ .from = 64 * units.beat, .signature = .common, .one = .set },
    });
    const before = s.barAt(31 * units.beat);
    try testing.expectEqual(@as(i64, -1), before.number);
    try testing.expectEqual(@as(u8, 2), before.place.segment);
    try testing.expectEqual(three, before.signature);
    // beat 2 is 30 beats before the one: a bar's beginning
    try testing.expectEqual(@as(u8, 0), s.barAt(2 * units.beat).place.segment);
    try testing.expectEqual(@as(u8, 1), s.barAt(0).place.segment);
}

test "a beat that no track has is a place all the same" {
    const last = std.math.maxInt(Beats);
    const first = std.math.minInt(Beats);
    const s: Sections = try .of(&.{
        .{ .from = first, .signature = .common, .one = .taken },
        .{ .from = last, .signature = .common, .one = .taken },
    });
    try testing.expectEqual(@as(u8, 0), s.barAt(first).place.segment);
    try testing.expectEqual(@as(u8, 0), s.barAt(last).place.segment);
    _ = Sections.taken.barAt(first);
    _ = Sections.taken.barAt(last);
}
