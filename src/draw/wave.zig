//! A waveform's arithmetic: which of a track's columns or rows a pixel row of a strip
//! shows, and what a row looks like at a width. It is here so that every display draws the same
//! waveform from the same command.
//!
//! A whole track's waveform is a run of columns from its start (zlktr-core's `Column`: a
//! peak and three bands). A strip shows the whole track down its height, its start at the
//! top, one pixel row a share of the columns; a row is a bar about the strip's middle, as
//! wide as the greatest peak among them. Whole numbers throughout; every function's work is
//! a few sums or, for a row, the columns it shows, at most the columns over the height.
//!
//! A scrolling strip shows a track's detail rows, a group of them a pixel row, with time
//! running up the picture (what comes later is above). Groups are of one size, counted from
//! the track's start: counted from the playhead, the bars would flicker as the strip moves. A
//! place in the track is a count of groups in 256ths, signed: group `g` is from `g * 256` up
//! to `(g + 1) * 256`. A pixel row shows the group its middle lies in, the greatest of each
//! field among its rows.
//! docs/spec/draw.md.
const std = @import("std");
const waveform = @import("../model/waveform.zig");

pub const Column = waveform.Column;

/// A whole track's waveform, as a display is given it for a frame: its columns, and how
/// many of them from the start are made. A view: the columns are the caller's and stay as
/// they are while the frame is drawn.
pub const Whole = struct {
    filled: u16,
    columns: []const Column,
};

/// A window of a track's detail rows, as a display is given it for a frame: the rows from
/// the track's row `first`, and a bit a row that says it is made (in words of `usize`, the
/// first row in the first word's lowest bit), and how many of them a pixel row shows. `key` names the load the rows are of: a made
/// row of one key and one number is the same from frame to frame, and so is a group of one size, so a display may keep
/// what it drew of it. A view: the caller's, unchanged while the frame is drawn.
pub const Window = struct {
    key: u64,
    first: u32,
    /// Rows in a group, one or more.
    group: u32,
    /// Of a track's last rows, silence follows, made, to a whole group: a group with a row that
    /// is not here is one not read.
    columns: []const Column,
    made: []const usize,

    fn isMade(w: Window, i: usize) bool {
        const bits = @bitSizeOf(usize);
        return (w.made[i / bits] >> @intCast(i % bits)) & 1 != 0;
    }
};

/// A frame's waveform, of either kind, as a display is given it by its source's number.
pub const Source = union(enum) {
    whole: Whole,
    window: Window,
};

/// 256ths in a pixel row's group.
pub const one = 256;

/// The place in the track at a strip's top edge, for a strip whose pixel row `at_y` shows
/// the place `playhead`: the strip's top is the picture's row `y`. Time runs up the strip,
/// later rows above, and the playhead is at the foot of row `at_y`, so a playhead on a whole
/// group puts exactly that group on `at_y`.
pub fn top(playhead: i32, y: i16, at_y: i16) i32 {
    const rows: i64 = @as(i64, at_y) - y;
    return std.math.lossyCast(i32, @as(i64, playhead) + (rows + 1) * one);
}

/// The track's group of rows that pixel row `k` of a strip shows, counted from its top, for the place
/// `top_place` at its top edge: the group its middle lies in. May be before the track's start.
pub fn groupAt(top_place: i32, k: u16) i64 {
    const down: i64 = @as(i64, k) * one + one / 2;
    return @divFloor(@as(i64, top_place) - down, one);
}

/// The row a scrolling strip shows at its pixel row `k`: the greatest of each field among the
/// window's rows there when all are made; not read yet when the window lacks one of them, or
/// holds it unmade; no track before the track's start.
pub fn windowRow(top_place: i32, k: u16, w: Window) Row {
    const group = groupAt(top_place, k);
    if (group < 0) return .outside;
    const row = group * w.group;
    if (row < w.first) return .unread;
    const i: u64 = @intCast(row - w.first);
    if (i + w.group > w.columns.len) return .unread;
    for (0..w.group) |r| if (!w.isMade(@intCast(i + r))) return .unread;
    return .{ .read = greatest(w.columns[@intCast(i)..][0..w.group]) };
}

/// How many pixel rows of a scrolling strip `h` rows tall show a row of the track as not read.
pub fn unread(top_place: i32, h: u16, w: Window) u16 {
    var n: u16 = 0;
    for (0..h) |k| n += @intFromBool(windowRow(top_place, @intCast(k), w) == .unread);
    return n;
}

/// A row of a waveform, as it is drawn.
pub const Row = union(enum) {
    /// What its columns say: the greatest of each field among them.
    read: Column,
    /// A row of the track whose audio has not been read yet.
    unread,
    /// No track there.
    outside,
};

/// What a row looks like across a strip: lit from the strip's middle `reach` pixels each
/// way, at `cover` of the command's ink, under the command's own cover. Nothing else of the
/// pixel row is touched.
pub const Look = struct {
    reach: u16,
    cover: u8,
};

/// The cover of a row not read yet: an even faint band the whole width, so a track that is
/// loading shows where it will be.
const unread_cover: u8 = 0x30;
/// A read row's cover with nothing in its high band, and the most the band adds: a bar is
/// brighter where the track has more treble.
const read_cover: u8 = 160;
const high_adds: u8 = 95;

comptime {
    std.debug.assert(@as(u32, read_cover) + high_adds == 255);
}

/// The look of `row` across a strip `w` pixels wide. A read row is a bar about the middle
/// as wide as its peak, rounded up so that any sound at all shows: a peak of full scale
/// reaches both edges. An odd width's last pixel is outside the two halves.
pub fn look(row: Row, w: u16) Look {
    const half: u32 = w / 2;
    return switch (row) {
        .read => |c| .{
            .reach = @intCast((@as(u32, c.peak) * half + 254) / 255),
            .cover = @intCast(read_cover + @as(u32, c.high) * high_adds / 255),
        },
        .unread => .{ .reach = @intCast(half), .cover = unread_cover },
        .outside => .{ .reach = 0, .cover = 0 },
    };
}

/// Whether the pixel `x` of a strip `w` wide is lit by a row that reaches `reach` each way
/// from the middle: the two halves are `w / 2` each, the middle between them.
pub fn lit(x: u16, w: u16, reach: u16) bool {
    const half = w / 2;
    const from_middle = if (x >= half) x - half else half - 1 - x;
    return from_middle < reach;
}

/// The columns of a whole track that pixel row `k` of a strip `h` rows tall shows: `first`
/// and the `count` from it, at least one and at most the columns over the height, rounded up.
const Columns = struct {
    first: u16,
    count: u16,
};

fn columnsOf(k: u16, h: u16, columns: u16) Columns {
    std.debug.assert(k < h and columns != 0);
    const first: u32 = @as(u32, k) * columns / h;
    const end: u32 = @max(first + 1, (@as(u32, k) + 1) * columns / h);
    return .{ .first = @intCast(first), .count = @intCast(end - first) };
}

/// The row a strip `h` rows tall shows at `k` of the whole track `w`: the greatest of each
/// field among its columns while all of them are made; not read yet while any is not.
pub fn wholeRow(k: u16, h: u16, w: Whole) Row {
    if (w.columns.len == 0) return .outside;
    const of = columnsOf(k, h, @intCast(w.columns.len));
    if (of.first + of.count > w.filled) return .unread;
    return .{ .read = greatest(w.columns[of.first..][0..of.count]) };
}

/// The greatest of each field among columns.
fn greatest(columns: []const Column) Column {
    var most: Column = .{ .peak = 0, .low = 0, .mid = 0, .high = 0 };
    for (columns) |c| {
        most = .{ .peak = @max(most.peak, c.peak), .low = @max(most.low, c.low), .mid = @max(most.mid, c.mid), .high = @max(most.high, c.high) };
    }
    return most;
}

const testing = std.testing;

/// A column with this peak and this much in its high band, and nothing in the others.
fn column(peak: u8, high: u8) Column {
    return .{ .peak = peak, .low = 0, .mid = 0, .high = high };
}

test "a read row is a bar as wide as its peak: full scale reaches the edges, silence is nothing, any sound shows" {
    try testing.expectEqual(@as(u16, 16), look(.{ .read = column(255, 0) }, 32).reach);
    try testing.expectEqual(@as(u16, 0), look(.{ .read = column(0, 0) }, 32).reach);
    try testing.expectEqual(@as(u16, 1), look(.{ .read = column(1, 0) }, 32).reach);
    // half of full scale across 20 pixels: 10 a side, 5.02 of them, rounded up
    try testing.expectEqual(@as(u16, 6), look(.{ .read = column(128, 0) }, 20).reach);
    // an odd width's two halves leave its last pixel out
    try testing.expectEqual(@as(u16, 7), look(.{ .read = column(255, 0) }, 15).reach);
}

test "a read row's cover is from its high band" {
    try testing.expectEqual(read_cover, look(.{ .read = column(200, 0) }, 32).cover);
    try testing.expectEqual(@as(u8, 255), look(.{ .read = column(200, 255) }, 32).cover);
    try testing.expectEqual(@as(u8, 160 + 47), look(.{ .read = column(200, 128) }, 32).cover);
}

test "a row not read is a faint band the whole width, and no track is nothing" {
    try testing.expectEqual(Look{ .reach = 16, .cover = unread_cover }, look(.unread, 32));
    try testing.expectEqual(Look{ .reach = 0, .cover = 0 }, look(.outside, 32));
}

test "the pixels a reach lights: from the middle out, the same each side" {
    // 20 wide: the middle is between 9 and 10
    for (0..20) |x| try testing.expectEqual(x == 9 or x == 10, lit(@intCast(x), 20, 1));
    for (0..20) |x| try testing.expectEqual(x >= 7 and x <= 12, lit(@intCast(x), 20, 3));
    for (0..20) |x| try testing.expect(lit(@intCast(x), 20, 10));
    for (0..20) |x| try testing.expect(!lit(@intCast(x), 20, 0));
}

test "a whole track down a strip: every column is shown once, in order, by some pixel row" {
    // 1,024 columns down 424 rows: two or three a row
    var next: u32 = 0;
    for (0..424) |k| {
        const c = columnsOf(@intCast(k), 424, 1_024);
        try testing.expectEqual(next, @as(u32, c.first));
        try testing.expect(c.count == 2 or c.count == 3);
        next += c.count;
    }
    try testing.expectEqual(@as(u32, 1_024), next);
}

test "a whole track down a strip taller than its columns: a column a row, some shown twice" {
    for (0..2_048) |k| {
        const c = columnsOf(@intCast(k), 2_048, 1_024);
        try testing.expectEqual(@as(u16, 1), c.count);
        try testing.expectEqual(@as(u16, @intCast(k / 2)), c.first);
    }
}

test "a row is the greatest of its columns while all are made, not read while any is not, nothing with no track" {
    // four columns down two rows: two a row
    const columns = [4]Column{ column(10, 0), column(200, 3), column(50, 9), column(60, 1) };
    const all: Whole = .{ .filled = 4, .columns = &columns };
    try testing.expectEqual(Row{ .read = column(200, 3) }, wholeRow(0, 2, all));
    try testing.expectEqual(Row{ .read = column(60, 9) }, wholeRow(1, 2, all));
    // three made: the second row's last is not
    const loading: Whole = .{ .filled = 3, .columns = &columns };
    try testing.expectEqual(Row{ .read = column(200, 3) }, wholeRow(0, 2, loading));
    try testing.expectEqual(Row.unread, wholeRow(1, 2, loading));
    // no waveform: a strip of it draws nothing
    try testing.expectEqual(Row.outside, wholeRow(0, 2, .{ .filled = 0, .columns = &.{} }));
}

test "a playhead on a whole row puts that row on its pixel row" {
    // a strip from the picture's row 56 down, its row 360 showing the track's row 1,000
    const t = top(1_000 * one, 56, 360);
    try testing.expectEqual(@as(i64, 1_000), groupAt(t, 360 - 56));
}

test "the rows above the playhead's are later, one a pixel row" {
    const up = top(1_000 * one, 56, 360);
    try testing.expectEqual(@as(i64, 1_001), groupAt(up, 360 - 56 - 1));
    try testing.expectEqual(@as(i64, 999), groupAt(up, 360 - 56 + 1));
    try testing.expectEqual(@as(i64, 1_000 + 304), groupAt(up, 0));
}

test "a pixel row shows the row its middle lies in: a playhead part way into a row moves the strip a row at the half" {
    // a quarter in: each pixel row still shows the row it showed on the whole row
    const quarter = top(1_000 * one + 64, 0, 100);
    try testing.expectEqual(@as(i64, 1_000), groupAt(quarter, 100));
    // three quarters in: the next row has come to it
    const most = top(1_000 * one + 192, 0, 100);
    try testing.expectEqual(@as(i64, 1_001), groupAt(most, 100));
}

test "a place at the ends of what a count of rows can say does not overflow" {
    _ = top(std.math.maxInt(i32), -100, 400);
    _ = top(std.math.minInt(i32), 400, -100);
    _ = groupAt(std.math.minInt(i32), std.math.maxInt(u16));
    _ = groupAt(std.math.maxInt(i32), std.math.maxInt(u16));
}

test "a scrolling row: the window's when made, not read when outside it or unmade, nothing before the track" {
    // a window of four rows from row 10: rows 10, 11 and 13 made, 12 not
    const columns = [4]Column{ column(1, 0), column(2, 0), column(3, 0), column(4, 0) };
    const made = [1]usize{0b1011};
    const w: Window = .{ .key = 1, .first = 10, .group = 1, .columns = &columns, .made = &made };
    // row 14 at the strip's top, time running up: pixel row k shows row 14 - k
    const t = 15 * one;
    try testing.expectEqual(Row.unread, windowRow(t, 0, w));
    try testing.expectEqual(Row{ .read = column(4, 0) }, windowRow(t, 1, w));
    try testing.expectEqual(Row.unread, windowRow(t, 2, w));
    try testing.expectEqual(Row{ .read = column(2, 0) }, windowRow(t, 3, w));
    try testing.expectEqual(Row{ .read = column(1, 0) }, windowRow(t, 4, w));
    try testing.expectEqual(Row.unread, windowRow(t, 5, w));
    // rows 14, 12 and 9 of those six; none of a strip that ends before the track's start
    try testing.expectEqual(@as(u16, 3), unread(t, 6, w));
    try testing.expectEqual(@as(u16, 0), unread(0, 6, w));
    // before the track's start: the strip's top at it, and two rows before it
    try testing.expectEqual(Row.outside, windowRow(0, 0, w));
    try testing.expectEqual(Row.outside, windowRow(-2 * one, 0, w));
}

test "a pixel row of two rows or more is the greatest of each field among them, in groups from the track's start, wherever the playhead and the window are" {
    // rows 9 to 16, row 14 not made
    const columns = [8]Column{ column(9, 1), column(10, 0), column(1, 7), column(12, 0), column(13, 3), column(99, 9), column(15, 0), column(16, 2) };
    const made = [1]usize{0b1101_1111};
    const w: Window = .{ .key = 1, .first = 9, .group = 2, .columns = &columns, .made = &made };
    // group 8, rows 16 and 17, at the top
    const t = 9 * one;
    // the window ends with row 16
    try testing.expectEqual(Row.unread, windowRow(t, 0, w));
    // rows 14 and 15, of which 14 is not made
    try testing.expectEqual(Row.unread, windowRow(t, 1, w));
    try testing.expectEqual(Row{ .read = column(13, 3) }, windowRow(t, 2, w));
    try testing.expectEqual(Row{ .read = column(10, 7) }, windowRow(t, 3, w));
    // rows 8 and 9, of which the window has the second alone
    try testing.expectEqual(Row.unread, windowRow(t, 4, w));
    // a playhead part way into the group shows the same groups
    for (0..5) |k| try testing.expectEqual(windowRow(t, @intCast(k), w), windowRow(t + one / 2 - 1, @intCast(k), w));
    var four = w;
    four.group = 4;
    // rows 12 to 15 and 8 to 11 each want one; rows 16 to 19 are past the window
    for (0..3) |k| try testing.expectEqual(Row.unread, windowRow(5 * one, @intCast(k), four));
    const all = [1]usize{0xff};
    four.made = &all;
    try testing.expectEqual(Row{ .read = column(99, 9) }, windowRow(5 * one, 1, four));
    try testing.expectEqual(Row.outside, windowRow(0, 0, w));
}
