//! A time signature: how many units a bar has, how many of them one counted beat is, and
//! how they are grouped. docs/spec/timing.md, A signature.
//!
//! A beat is what a grid and a clock count, and a tempo is beats a minute. A signature
//! groups beats and changes no tempo. Integers only, and a constant amount of work.
const std = @import("std");
const constants = @import("../constants.zig");
const units = @import("../units.zig");

const Beats = units.Beats;

/// The most groups a bar is felt in.
pub const max_groups = constants.signature.max_groups;

/// In the form it is stored in: a byte each, and no padding.
pub const Signature = extern struct {
    /// The upper number: the units in a bar.
    count: u8,
    /// The lower number: the note a unit is.
    unit: u8,
    /// How many units one counted beat is: 1 in 4/4; 3 in 6/8 on a dotted quarter; 2 in
    /// 7/8 on a quarter.
    units_a_beat: u8,
    /// How the units are felt: each group's size in order, then 0. All 0 for no groups.
    groups: [max_groups]u8 = @splat(0),

    /// Four beats to a bar: what a track has when nothing gives it another.
    pub const common: Signature = .{ .count = 4, .unit = 4, .units_a_beat = 1 };

    /// Whether this is a signature: a bar of some units and a whole number of micro-beats,
    /// its lower number a note, and groups, where there are any, that add up to the bar.
    /// The functions below are for one that holds and check nothing.
    pub fn holds(self: Signature) bool {
        if (self.count == 0 or self.count > constants.signature.max_count) return false;
        if (self.unit == 0 or !std.math.isPowerOfTwo(self.unit) or self.unit > constants.signature.max_unit) return false;
        if (self.units_a_beat == 0) return false;
        if (@rem(@as(Beats, self.count) * units.beat, self.units_a_beat) != 0) return false;
        var sum: u32 = 0;
        var ended = false;
        for (self.groups) |g| {
            if (g == 0) ended = true else if (ended) return false;
            sum += g;
        }
        return sum == 0 or sum == self.count;
    }

    /// How long a bar is.
    pub fn bar(self: Signature) Beats {
        return @divExact(@as(Beats, self.count) * units.beat, self.units_a_beat);
    }

    /// A place `in_bar` past a bar's start, from 0 up to, not including, the bar's length.
    pub fn place(self: Signature, in_bar: Beats) Place {
        std.debug.assert(in_bar >= 0 and in_bar < self.bar());
        const scaled: u64 = @as(u64, @intCast(in_bar)) * self.units_a_beat;
        const whole: u64 = @intCast(units.beat);
        const at: u64 = @intCast(in_bar);
        return .{
            .segment = @intCast(scaled / whole),
            .part = partOf(scaled % whole),
            .beat = @intCast(at / whole),
            .beat_part = partOf(at % whole),
        };
    }

    fn partOf(micro: u64) u16 {
        return @intCast((micro << 16) / @as(u64, @intCast(units.beat)));
    }
};

/// A place in a bar, as a beat pulse shows it. A part is in 2^-16 of its segment or beat.
pub const Place = struct {
    /// Which unit of the bar, 0 for the one, and how far into it.
    segment: u8,
    part: u16,
    /// Which counted beat, from the bar's start, and how far into it. In a bar that is no
    /// whole number of beats the last one is cut short.
    beat: u8,
    beat_part: u16,
};

/// Who says where a bar begins, the surest first.
pub const One = enum(u8) {
    /// A person set it.
    set = 0,
    /// The file, a library or a clock's sender states it.
    stated = 1,
    /// An analysis of the audio found it.
    found = 2,
    /// Nothing says it: beat 0 is taken.
    taken = 3,
    /// A stored byte that is none of them: no section that holds has one.
    _,
};

/// Where in the bars a beat is, of a track or of a clock: what a beat pulse is drawn from.
pub const Bar = struct {
    /// 0 for the bar that the first section begins with, or a clock's `bar_from`; below 0
    /// before it.
    number: i64,
    place: Place,
    /// The signature in force there, and who says where its bars begin.
    signature: Signature,
    one: One,
};

const testing = std.testing;

const six: Signature = .{ .count = 6, .unit = 8, .units_a_beat = 3, .groups = .{ 3, 3, 0, 0, 0, 0, 0, 0 } };
const seven: Signature = .{ .count = 7, .unit = 8, .units_a_beat = 2, .groups = .{ 2, 2, 3, 0, 0, 0, 0, 0 } };

test "a bar's length in beats" {
    try testing.expectEqual(4 * units.beat, Signature.common.bar());
    try testing.expectEqual(3 * units.beat, (Signature{ .count = 3, .unit = 4, .units_a_beat = 1 }).bar());
    try testing.expectEqual(2 * units.beat, six.bar());
    try testing.expectEqual(@as(Beats, 3_500_000), seven.bar());
    // 6/8 by a grid that counts eighths
    try testing.expectEqual(6 * units.beat, (Signature{ .count = 6, .unit = 8, .units_a_beat = 1 }).bar());
}

test "what is no signature is refused" {
    for ([_]Signature{ .common, six, seven }) |s| try testing.expect(s.holds());
    const no = [_]Signature{
        .{ .count = 0, .unit = 4, .units_a_beat = 1 },
        .{ .count = 33, .unit = 4, .units_a_beat = 1 },
        .{ .count = 4, .unit = 0, .units_a_beat = 1 },
        .{ .count = 4, .unit = 3, .units_a_beat = 1 },
        .{ .count = 4, .unit = 64, .units_a_beat = 1 },
        .{ .count = 4, .unit = 4, .units_a_beat = 0 },
        // a bar of two beats and a third is no whole number of micro-beats
        .{ .count = 7, .unit = 8, .units_a_beat = 3 },
        // groups short of the bar, past it, and after a gap
        .{ .count = 7, .unit = 8, .units_a_beat = 2, .groups = .{ 2, 2, 2, 0, 0, 0, 0, 0 } },
        .{ .count = 7, .unit = 8, .units_a_beat = 2, .groups = .{ 2, 3, 3, 0, 0, 0, 0, 0 } },
        .{ .count = 7, .unit = 8, .units_a_beat = 2, .groups = .{ 2, 0, 2, 3, 0, 0, 0, 0 } },
    };
    for (no) |s| try testing.expect(!s.holds());
}

test "a place in a bar: the unit and the beat are not the same in 6/8 and 7/8" {
    try testing.expectEqual(Place{ .segment = 0, .part = 0, .beat = 0, .beat_part = 0 }, Signature.common.place(0));
    try testing.expectEqual(Place{ .segment = 2, .part = 0x8000, .beat = 2, .beat_part = 0x8000 }, Signature.common.place(2_500_000));
    // half a dotted quarter is the middle of its second eighth
    try testing.expectEqual(Place{ .segment = 1, .part = 0x8000, .beat = 0, .beat_part = 0x8000 }, six.place(500_000));
    try testing.expectEqual(Place{ .segment = 3, .part = 0, .beat = 1, .beat_part = 0 }, six.place(1_000_000));
    // the last beat of 7/8 is its last eighth alone
    try testing.expectEqual(Place{ .segment = 6, .part = 0, .beat = 3, .beat_part = 0 }, seven.place(3_000_000));
    // the last micro-beat of a bar is in its last unit
    for ([_]Signature{ .common, six, seven }) |s| {
        const last = s.place(s.bar() - 1);
        try testing.expectEqual(s.count - 1, last.segment);
    }
}

test "every unit of a bar is as long as the next, to a micro-beat" {
    for ([_]Signature{ .common, six, seven }) |s| {
        var at: Beats = 0;
        var long: [32]u32 = @splat(0);
        while (at < s.bar()) : (at += 1) long[s.place(at).segment] += 1;
        for (long[0..s.count]) |l| try testing.expectApproxEqAbs(@as(f64, @floatFromInt(units.beat)) / @as(f64, @floatFromInt(s.units_a_beat)), @as(f64, @floatFromInt(l)), 1);
    }
}
