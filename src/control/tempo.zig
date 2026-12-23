//! A tempo slider's reading as where the slider stands, and the tempo a slider standing
//! there asks over a range. docs/spec/control.md.
//!
//! A place is parts a million of the slider's travel from its centre to a stop: 0 at rest,
//! a million at the bottom stop, where a deck is fastest, and its negative at the top. Within
//! the hold of the slider's centre the place is exactly 0, so a deck's step is exactly the
//! track's. Either side it runs in a straight line from the hold's edge to the stop, and is
//! held there past it. Over a range a place asks that share of the range's tempo.
//!
//! Each slider's readings and the hold are the caller's: a machine's numbers, measured on a
//! unit. The range is the deck's. Pure, and in whole numbers: no I/O, no allocation, no
//! float, and the same place for the same reading on any machine.
const std = @import("std");
const settings = @import("../settings.zig");

/// The settings row a deck's tempo range is kept in.
pub const range_name = "tempo.range";
const range_row = for (settings.rows) |row| {
    if (std.mem.eql(u8, row.name, range_name)) break row;
} else unreachable;

/// The tempo ranges a deck goes through, in the row's options' order: each the tempo the
/// slider asks at a stop, in parts a million of the track's own speed. A range is named by
/// its place here, the row's value.
pub const ranges_ppm: [range_row.kind.choice.len]u32 = blk: {
    var out: [range_row.kind.choice.len]u32 = undefined;
    for (&out, range_row.kind.choice) |*ppm, option| ppm.* = @as(u32, @intCast(option.value.?)) * 10_000;
    break :blk out;
};
/// The range a deck begins at: the row's default.
pub const range_default: u8 = range_row.default;

/// The range after `range` as TEMPO RANGE takes it: the next, the first after the last.
pub fn next(range: u8) u8 {
    return @intCast((@as(usize, range) + 1) % ranges_ppm.len);
}

/// One slider's readings: at its bottom stop, at rest in its centre, at its top stop. A
/// reading is larger towards the top.
pub const Calibration = struct { bottom: u16, centre: u16, top: u16 };

/// A slider at a stop: the whole of its travel, in the parts a place is counted in.
pub const travel = 1_000_000;

/// Where the slider calibrated as `cal` stands at `reading`, in parts a million of its
/// travel: 0 within `hold` readings of its centre, slower (below 0) towards the top. A
/// slider past a stop, or a calibration with no room past the hold on a side, is at that
/// side's stop.
pub fn place(cal: Calibration, hold: u16, reading: u16) i32 {
    const at: i64 = reading;
    const above = @as(i64, cal.centre) + hold;
    const below = @as(i64, cal.centre) - hold;
    if (at > above) return @intCast(-part(at - above, @as(i64, cal.top) - above));
    if (at < below) return @intCast(part(below - at, below - @as(i64, cal.bottom)));
    return 0;
}

/// `along` of `whole` of the travel, held to the whole of it.
fn part(along: i64, whole: i64) i64 {
    if (along >= whole) return travel;
    return @divTrunc(travel * along, whole);
}

/// The tempo a slider at `at` asks over a range of `range_ppm` at its stop, in parts a
/// million of the track's own speed, towards 0. A place past a stop asks the range; a range
/// above `maxInt(i32)` is taken as it.
pub fn over(range_ppm: u32, at: i32) i32 {
    const range: i64 = @min(range_ppm, std.math.maxInt(i32));
    const held: i64 = std.math.clamp(at, -travel, travel);
    return @intCast(@divTrunc(range * held, travel));
}

const testing = std.testing;

/// The XDJ-XZ's sliders as zlktr-xz measured them on one unit, the left then the right, and
/// its hold of 96 readings.
const left: Calibration = .{ .bottom = 17, .centre = 8130, .top = 16354 };
const right: Calibration = .{ .bottom = 15, .centre = 7678, .top = 16337 };
const xz_hold = 96;

test "within the hold of a slider's centre the place is exactly 0: the track's own speed over any range" {
    // the left slider rests at 8,130; the hold is 96 readings either side
    for ([_]u16{ 8130, 8131, 8129, 8130 + 96, 8130 - 96, 8062, 8199 }) |reading| try testing.expectEqual(@as(i32, 0), place(left, xz_hold, reading));
    // the right slider's centre is its own: 7,678
    for ([_]u16{ 7678, 7678 + 96, 7678 - 96, 7644, 7711 }) |reading| try testing.expectEqual(@as(i32, 0), place(right, xz_hold, reading));
    for ([_]u32{ 80_000, 100_000, 500_000 }) |range| try testing.expectEqual(@as(i32, 0), over(range, 0));
}

test "one reading past the hold is the first step of the line, not a jump" {
    // the left slider: 8,128 readings from the hold's edge to its top stop, 8,017 to its
    // bottom: one reading is a million over that many
    try testing.expectEqual(@as(i32, -123), place(left, xz_hold, 8130 + 97));
    try testing.expectEqual(@as(i32, 124), place(left, xz_hold, 8130 - 97));
    // over a tenth, about 12 parts a million of the track's speed
    try testing.expectEqual(@as(i32, -12), over(100_000, -123));
    try testing.expectEqual(@as(i32, 12), over(100_000, 124));
}

test "towards the top a slider is below 0 and towards the bottom above, the whole travel at either stop" {
    try testing.expectEqual(@as(i32, -travel), place(left, xz_hold, 16354));
    try testing.expectEqual(@as(i32, travel), place(left, xz_hold, 17));
    try testing.expectEqual(@as(i32, -travel), place(right, xz_hold, 16337));
    try testing.expectEqual(@as(i32, travel), place(right, xz_hold, 15));
    // halfway from the hold's edge to the left slider's top stop: half the travel
    try testing.expectEqual(@as(i32, -500_000), place(left, xz_hold, 8226 + 4064));
}

test "past a stop the place is the stop's: no reading a link can give is past the travel" {
    try testing.expectEqual(@as(i32, -travel), place(left, xz_hold, 16383));
    try testing.expectEqual(@as(i32, -travel), place(left, xz_hold, std.math.maxInt(u16)));
    try testing.expectEqual(@as(i32, travel), place(left, xz_hold, 0));
    try testing.expectEqual(@as(i32, travel), place(right, xz_hold, 0));
    for ([_]Calibration{ left, right }) |cal| {
        var reading: u32 = 0;
        while (reading <= std.math.maxInt(u16)) : (reading += 1) {
            const at = place(cal, xz_hold, @intCast(reading));
            try testing.expect(at >= -travel and at <= travel);
        }
    }
}

test "a slider moved up never speeds its deck: the place falls, or stays, with every reading" {
    for ([_]Calibration{ left, right }) |cal| {
        var before = place(cal, xz_hold, 0);
        var reading: u32 = 1;
        while (reading <= std.math.maxInt(u16)) : (reading += 1) {
            const at = place(cal, xz_hold, @intCast(reading));
            try testing.expect(at <= before);
            before = at;
        }
    }
}

test "each slider is read by its own centre: one reading is not one place on both decks" {
    // 8,130 is the left slider at rest; the right's rest is 7,678, so there it is 356
    // readings past the hold's edge of the 8,563 to its top stop
    try testing.expectEqual(@as(i32, 0), place(left, xz_hold, 8130));
    try testing.expectEqual(@as(i32, -41_574), place(right, xz_hold, 8130));
}

test "a calibration with no room past its hold is at the stop, never a fault" {
    // a centre at the bottom stop, a top inside the hold
    const crushed: Calibration = .{ .bottom = 100, .centre = 100, .top = 150 };
    try testing.expectEqual(@as(i32, -travel), place(crushed, xz_hold, 300));
    try testing.expectEqual(@as(i32, travel), place(crushed, xz_hold, 0));
    try testing.expectEqual(@as(i32, 0), place(crushed, xz_hold, 150));
    const none: Calibration = .{ .bottom = 0, .centre = 0, .top = 0 };
    try testing.expectEqual(@as(i32, -travel), place(none, 0, std.math.maxInt(u16)));
}

test "over a range a place asks its share of the range: the range at a stop, half of it halfway, and the same place more over a wider range" {
    for ([_]u32{ 80_000, 100_000, 500_000 }) |range| {
        const whole: i32 = @intCast(range);
        try testing.expectEqual(whole, over(range, travel));
        try testing.expectEqual(-whole, over(range, -travel));
        try testing.expectEqual(@divExact(whole, 2), over(range, travel / 2));
        try testing.expectEqual(-@divExact(whole, 4), over(range, -travel / 4));
    }
    // a place past the travel asks the range, and the widest range is held to an i32
    try testing.expectEqual(@as(i32, 80_000), over(80_000, std.math.maxInt(i32)));
    try testing.expectEqual(@as(i32, -80_000), over(80_000, std.math.minInt(i32)));
    try testing.expectEqual(@as(i32, std.math.maxInt(i32)), over(std.math.maxInt(u32), travel));
    try testing.expectEqual(@as(i32, -std.math.maxInt(i32)), over(std.math.maxInt(u32), -travel));
}

test "the ranges are the settings row's options: 8, 10 and 50 parts a hundred, a deck beginning at 10, and TEMPO RANGE going round them" {
    try testing.expectEqualSlices(u32, &.{ 80_000, 100_000, 500_000 }, &ranges_ppm);
    try testing.expectEqual(@as(u32, 100_000), ranges_ppm[range_default]);
    try testing.expectEqual(@as(u8, 2), next(1));
    try testing.expectEqual(@as(u8, 0), next(2));
    try testing.expectEqual(@as(u8, 1), next(0));
}
