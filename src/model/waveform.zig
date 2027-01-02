//! A waveform's column: the one format every waveform is stored and drawn in.
//! docs/spec/model.md, Waveforms.
const std = @import("std");
const constants = @import("../constants.zig");

/// What a column says of the frames it covers. Four bytes, in this order, in a file and
/// in memory alike.
pub const Column = extern struct {
    /// The largest absolute sample, 0 to 255 of full scale.
    peak: u8,
    /// The same of the sound in each band (docs/spec/waveform.md, The bands); 0 in all three
    /// where they were not made.
    low: u8,
    mid: u8,
    high: u8,
};

/// A column of a picture of the whole track, as it is kept for a strip or for a list's row
/// (docs/spec/waveform-sizes.md). Two bytes, in this order.
pub const Tinted = extern struct {
    /// As `Column.peak`.
    peak: u8,
    /// Where the sound lies, 1 the lowest to 255 the highest (docs/spec/waveform.md, The
    /// spectral value); 0 where that is not known.
    value: u8,
};

/// The whole track, whatever its length.
pub const Overview = [constants.waveform.overview_columns]Column;

/// The frame that row `row` begins at, of a track of `rate_hz` in `per_second` rows a second:
/// the nearest to its time, a half going up, from the track's start each time, so that
/// nothing adds up. A row ends where the next begins.
pub fn rowFrame(row: u32, rate_hz: u32, per_second: u32) u64 {
    return (@as(u64, row) * rate_hz * 2 + per_second) / (@as(u64, per_second) * 2);
}

/// The row that frame `frame` is in: the last that begins at it or before it. So the row of a
/// row's first frame is that row, and of the frame before it the one before. For a rate of a frame
/// a row or more.
pub fn rowAt(frame: u64, rate_hz: u32, per_second: u32) u64 {
    std.debug.assert(rate_hz >= per_second and per_second != 0);
    // a whole second is a whole number of rows, so no product is of more than a second's frames
    const second = frame / rate_hz;
    const within = frame % rate_hz;
    return second * per_second + (@as(u64, per_second) * (within * 2 + 1) - 1) / (@as(u64, rate_hz) * 2);
}

comptime {
    std.debug.assert(@sizeOf(Column) == constants.waveform.column_bytes);
    std.debug.assert(@alignOf(Column) == 1);
    std.debug.assert(@sizeOf(Tinted) == 2 and @alignOf(Tinted) == 1);
}

test "a column is four bytes in its stated order" {
    const c: Column = .{ .peak = 1, .low = 2, .mid = 3, .high = 4 };
    try std.testing.expectEqualSlices(u8, &.{ 1, 2, 3, 4 }, std.mem.asBytes(&c));
}

test "a row begins at the frame nearest its time, whatever the rate, and an hour in as at the start" {
    // 220.5 frames a row: 221, 220, 221 and so on
    for ([_]u64{ 0, 221, 441, 662, 882 }, 0..) |frame, row| try std.testing.expectEqual(frame, rowFrame(@intCast(row), 44_100, 200));
    try std.testing.expectEqual(@as(u64, 3_600 * 44_100), rowFrame(3_600 * 200, 44_100, 200));
    try std.testing.expectEqual(@as(u64, 441 * 7), rowFrame(7, 44_100, 100));
    try std.testing.expectEqual(@as(u64, 240 * 7), rowFrame(7, 48_000, 200));
    try std.testing.expectEqual(@as(u64, 110), rowFrame(1, 22_050, 200));
    _ = rowFrame(std.math.maxInt(u32), 768_000, 200);
}

test "a frame is in the row that begins at it or before it: at each row's first frame and the one before, at any rate, and however far in" {
    for ([_]u32{ 200, 201, 8_000, 22_050, 44_100, 48_000, 192_000 }) |rate| {
        for ([_]u32{ 100, 200 }) |per_second| {
            for ([_]u32{ 1, 2, 3, 99, 199, 200, 201, 719_999, 720_001 }) |row| {
                const first = rowFrame(row, rate, per_second);
                try std.testing.expectEqual(@as(u64, row), rowAt(first, rate, per_second));
                try std.testing.expectEqual(@as(u64, row) - 1, rowAt(first - 1, rate, per_second));
            }
            try std.testing.expectEqual(@as(u64, 0), rowAt(0, rate, per_second));
        }
    }
    _ = rowAt(std.math.maxInt(u64), 44_100, 200);
}
