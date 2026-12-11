//! A tempo slider's reading as the tempo it asks: parts a million of the track's own speed,
//! 0 as recorded. docs/spec/control.md.
//!
//! Within the hold of the slider's centre the tempo is exactly 0, so a deck's step is
//! exactly the track's. Either side it runs in a straight line from the hold's edge to the
//! range at the slider's stop, and is held there past it. Towards the top is slower.
//!
//! Each slider's readings and the line are the caller's: a machine's numbers, measured on a
//! unit. Pure, and in whole numbers: no I/O, no allocation, no float, and the same tempo for
//! the same reading on any machine.
const std = @import("std");

/// One slider's readings: at its bottom stop, at rest in its centre, at its top stop. A
/// reading is larger towards the top.
pub const Calibration = struct { bottom: u16, centre: u16, top: u16 };

/// The line from the hold to each stop.
pub const Line = struct {
    /// Readings either side of the centre that are all the track's own speed.
    hold: u16,
    /// The tempo at each stop, in parts a million: slower at the top, faster at the bottom.
    range_ppm: u32,
};

/// The tempo the slider calibrated as `cal` asks at `reading`, in parts a million. A slider
/// past a stop, or a calibration with no room past the hold on a side, is held at that
/// side's range.
pub fn ppm(cal: Calibration, line: Line, reading: u16) i32 {
    const range: i64 = @min(line.range_ppm, std.math.maxInt(i32));
    const at: i64 = reading;
    const above = @as(i64, cal.centre) + line.hold;
    const below = @as(i64, cal.centre) - line.hold;
    if (at > above) return @intCast(-part(range, at - above, @as(i64, cal.top) - above));
    if (at < below) return @intCast(part(range, below - at, below - @as(i64, cal.bottom)));
    return 0;
}

/// `along` of `whole` of `range`, held to the whole of it.
fn part(range: i64, along: i64, whole: i64) i64 {
    if (along >= whole) return range;
    return @divTrunc(range * along, whole);
}

const testing = std.testing;

/// The XDJ-XZ's sliders as zlktr-xz measured them on one unit, the left then the right, and
/// its line: a hold of 96 readings, a tenth either way.
const left: Calibration = .{ .bottom = 17, .centre = 8130, .top = 16354 };
const right: Calibration = .{ .bottom = 15, .centre = 7678, .top = 16337 };
const xz: Line = .{ .hold = 96, .range_ppm = 100_000 };

test "within the hold of a slider's centre the tempo is exactly 0: the track's own speed" {
    // the left slider rests at 8,130; the hold is 96 readings either side
    for ([_]u16{ 8130, 8131, 8129, 8130 + 96, 8130 - 96, 8062, 8199 }) |reading| try testing.expectEqual(@as(i32, 0), ppm(left, xz, reading));
    // the right slider's centre is its own: 7,678
    for ([_]u16{ 7678, 7678 + 96, 7678 - 96, 7644, 7711 }) |reading| try testing.expectEqual(@as(i32, 0), ppm(right, xz, reading));
}

test "one reading past the hold is the first step of the line, not a jump" {
    // the left slider: 8,128 readings from the hold's edge to its top stop, 8,017 to its
    // bottom: one reading is a tenth over that many, about 12 parts a million
    try testing.expectEqual(@as(i32, -12), ppm(left, xz, 8130 + 97));
    try testing.expectEqual(@as(i32, 12), ppm(left, xz, 8130 - 97));
}

test "towards the top a slider slows its deck and towards the bottom it speeds it, a tenth at either stop" {
    try testing.expectEqual(@as(i32, -100_000), ppm(left, xz, 16354));
    try testing.expectEqual(@as(i32, 100_000), ppm(left, xz, 17));
    try testing.expectEqual(@as(i32, -100_000), ppm(right, xz, 16337));
    try testing.expectEqual(@as(i32, 100_000), ppm(right, xz, 15));
    // halfway from the hold's edge to the left slider's top stop: half the range
    try testing.expectEqual(@as(i32, -50_000), ppm(left, xz, 8226 + 4064));
}

test "past a stop the tempo is held at the range: no reading a link can give asks for more" {
    try testing.expectEqual(@as(i32, -100_000), ppm(left, xz, 16383));
    try testing.expectEqual(@as(i32, -100_000), ppm(left, xz, std.math.maxInt(u16)));
    try testing.expectEqual(@as(i32, 100_000), ppm(left, xz, 0));
    try testing.expectEqual(@as(i32, 100_000), ppm(right, xz, 0));
    for ([_]Calibration{ left, right }) |cal| {
        var reading: u32 = 0;
        while (reading <= std.math.maxInt(u16)) : (reading += 1) {
            const tempo = ppm(cal, xz, @intCast(reading));
            try testing.expect(tempo >= -100_000 and tempo <= 100_000);
        }
    }
}

test "a slider moved up never speeds its deck: the tempo falls, or stays, with every reading" {
    for ([_]Calibration{ left, right }) |cal| {
        var before = ppm(cal, xz, 0);
        var reading: u32 = 1;
        while (reading <= std.math.maxInt(u16)) : (reading += 1) {
            const tempo = ppm(cal, xz, @intCast(reading));
            try testing.expect(tempo <= before);
            before = tempo;
        }
    }
}

test "each slider is read by its own centre: one reading is not one tempo on both decks" {
    // 8,130 is the left slider at rest; the right's rest is 7,678, so there it is 356
    // readings past the hold's edge of the 8,563 to its top stop
    try testing.expectEqual(@as(i32, 0), ppm(left, xz, 8130));
    try testing.expectEqual(@as(i32, -4157), ppm(right, xz, 8130));
}

test "a calibration with no room past its hold, or the widest range, is held at the range, never a fault" {
    // a centre at the bottom stop, a top inside the hold
    const crushed: Calibration = .{ .bottom = 100, .centre = 100, .top = 150 };
    try testing.expectEqual(@as(i32, -100_000), ppm(crushed, xz, 300));
    try testing.expectEqual(@as(i32, 100_000), ppm(crushed, xz, 0));
    try testing.expectEqual(@as(i32, 0), ppm(crushed, xz, 150));
    const none: Calibration = .{ .bottom = 0, .centre = 0, .top = 0 };
    try testing.expectEqual(@as(i32, -100_000), ppm(none, xz, std.math.maxInt(u16)));
    const widest: Line = .{ .hold = 0, .range_ppm = std.math.maxInt(u32) };
    try testing.expectEqual(@as(i32, std.math.maxInt(i32)), ppm(left, widest, 0));
    try testing.expectEqual(@as(i32, -std.math.maxInt(i32)), ppm(left, widest, std.math.maxInt(u16)));
}
