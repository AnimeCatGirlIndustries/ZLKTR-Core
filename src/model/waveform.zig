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

/// Frames of a file's own audio in one row of its detail waveform; null for a rate that
/// is not a whole number of frames a row, which has no detail waveform in this format.
pub fn detailRowFrames(rate_hz: u32) ?u32 {
    const rows = constants.waveform.detail_rows_per_second;
    if (rate_hz == 0 or rate_hz % rows != 0) return null;
    return rate_hz / rows;
}

/// The frame that row `row` begins at, of a track of `rate_hz` in `per_second` rows a second:
/// the nearest to its time, a half going up, from the track's start each time, so that
/// nothing adds up. A row ends where the next begins.
pub fn rowFrame(row: u32, rate_hz: u32, per_second: u32) u64 {
    return (@as(u64, row) * rate_hz * 2 + per_second) / (@as(u64, per_second) * 2);
}

comptime {
    std.debug.assert(@sizeOf(Column) == constants.waveform.column_bytes);
    std.debug.assert(@alignOf(Column) == 1);
    std.debug.assert(@sizeOf(Tinted) == 2 and @alignOf(Tinted) == 1);
}

test "a detail row is a hundredth of a second of the file's own audio" {
    try std.testing.expectEqual(@as(?u32, 441), detailRowFrames(44_100));
    try std.testing.expectEqual(@as(?u32, 480), detailRowFrames(48_000));
    try std.testing.expectEqual(@as(?u32, null), detailRowFrames(22_050 + 25));
    try std.testing.expectEqual(@as(?u32, null), detailRowFrames(0));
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
