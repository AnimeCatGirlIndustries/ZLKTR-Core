//! A track's waveforms, made from its frames a chunk at a time, in whatever order the chunks
//! come: the overview, the whole track in a fixed count of columns; and a window of detail
//! rows, `detail_rows_per_second` of them a second, that can follow a playhead. And a whole track's rows,
//! any number a second, made in order with their bands. A chunk is the caller's
//! run of a track's frames, of `chunk_frames` each but for the last, named by its number
//! from the track's start. docs/spec/waveform.md.
//!
//! A column is `model.waveform.Column`. Its peak is made from the frames as they are, and its
//! three bands from the frames split (`bands.zig`), which takes a track in order: `Rows` has
//! them. The overview, and a window of rows, whose chunks come in any order, are peaks alone.
const std = @import("std");
const constants = @import("../constants.zig");
const model = @import("../model.zig");
const units = @import("../units.zig");
const Parts = @import("bands.zig").Parts;

pub const Column = model.waveform.Column;

const silent: Column = .{ .peak = 0, .low = 0, .mid = 0, .high = 0 };

/// The largest absolute sample of either channel among `frames`, as a column's peak: 256 a
/// full scale, held to 255. Not a number is 0.
pub fn level(frames: []const [2]f32) u8 {
    var peak: f32 = 0;
    for (frames) |frame| peak = @max(peak, @max(@abs(frame[0]), @abs(frame[1])));
    const scaled = peak * 256.0;
    if (scaled >= 255.0) return 255;
    if (scaled > 0) return @intFromFloat(scaled);
    return 0;
}

/// A whole track's rows being made, peaks and bands, in order from its start, a run of any
/// length at a time. Where a row begins is `model.waveform.rowFrame`'s.
pub const Rows = struct {
    rate_hz: u32,
    per_second: u32,
    /// The track's next frame, the row it is in, and the frame that row ends before.
    at: units.Frames = 0,
    number: u32 = 0,
    end: units.Frames,
    /// The row being made, as far as it is.
    row: Column = silent,

    /// A track of `rate_hz`, in `per_second` rows a second, no more of them than its rate.
    pub fn begin(rate_hz: u32, per_second: u32) Rows {
        std.debug.assert(per_second != 0 and per_second <= rate_hz);
        return .{ .rate_hz = rate_hz, .per_second = per_second, .end = model.waveform.rowFrame(1, rate_hz, per_second) };
    }

    /// The most rows that a run of `frames` frames finishes: the room `take` is to be given.
    pub fn most(rate_hz: u32, per_second: u32, frames: usize) usize {
        return @intCast(@as(u64, frames) * per_second / rate_hz + 2);
    }

    /// The track's next frames, and the same split, or none for peaks alone: the rows they
    /// finish into `out`, and how many. The track's last run, which may be empty, finishes its last row, whole or not.
    pub fn take(self: *Rows, frames: []const [2]f32, split: ?Parts, last: bool, out: []Column) u32 {
        var finished: u32 = 0;
        var at: usize = 0;
        while (at < frames.len) {
            const to = at + @as(usize, @intCast(@min(self.end - self.at, frames.len - at)));
            self.row.peak = @max(self.row.peak, level(frames[at..to]));
            if (split) |parts| {
                const part = parts.of(at, to);
                self.row.low = @max(self.row.low, level(part.low));
                self.row.mid = @max(self.row.mid, level(part.mid));
                self.row.high = @max(self.row.high, level(part.high));
            }
            self.at += to - at;
            at = to;
            if (self.at == self.end) {
                out[finished] = self.finish();
                finished += 1;
            }
        }
        if (last and self.at > model.waveform.rowFrame(self.number, self.rate_hz, self.per_second)) {
            out[finished] = self.finish();
            finished += 1;
        }
        return finished;
    }

    /// The row in hand, and the next one begun.
    fn finish(self: *Rows) Column {
        defer {
            self.row = silent;
            self.number += 1;
            self.end = model.waveform.rowFrame(self.number + 1, self.rate_hz, self.per_second);
        }
        return self.row;
    }
};

/// The overview being made: `columns` columns over the whole track, from chunks of
/// `chunk_frames` frames, of which it keeps a bit for each of the first `max_chunks`.
pub fn Overview(comptime columns: u16, comptime max_chunks: usize, comptime chunk_frames: u32) type {
    comptime std.debug.assert(columns != 0 and chunk_frames != 0);
    return struct {
        const Self = @This();

        columns: [columns]Column = @splat(silent),
        /// How many columns from the track's start are finished: the unbroken run. A column
        /// past it may be finished already and is not said to be.
        filled: u16 = 0,
        /// The track's length.
        frames: units.Frames = 0,
        /// Which chunks of the track have been taken in.
        seen: std.StaticBitSet(max_chunks) = .empty,

        /// A track of `frames` frames, nothing of it taken in. Columns that cover no frame (a
        /// track shorter than its columns, or of none) are silence, and finished.
        pub fn begin(self: *Self, frames: units.Frames) void {
            self.* = .{ .frames = frames };
            _ = self.settle();
        }

        /// The frames a column covers: from the first, up to and not including the end.
        fn span(self: *const Self, column: u32) struct { first: units.Frames, end: units.Frames } {
            return .{
                .first = @as(units.Frames, column) * self.frames / columns,
                .end = (@as(units.Frames, column) + 1) * self.frames / columns,
            };
        }

        /// Chunk `number` of the track, `frames` its frames, as many as the track has in that
        /// chunk: each column it touches takes the larger of its peak and the chunk's within
        /// it. True when more columns are finished from the start than before. A chunk taken
        /// in again changes nothing that was not already so.
        pub fn chunk(self: *Self, number: u32, frames: []const [2]f32) bool {
            if (number >= max_chunks or self.frames == 0) return false;
            const first = @as(units.Frames, number) * chunk_frames;
            const end = first + frames.len;
            var column: u32 = @intCast(@min(first * columns / self.frames, columns));
            while (column < columns) : (column += 1) {
                const covers = self.span(column);
                if (covers.first >= end) break;
                const from = @max(covers.first, first);
                const to = @min(covers.end, end);
                const peak = if (to > from) level(frames[@intCast(from - first)..@intCast(to - first)]) else 0;
                self.columns[column].peak = @max(self.columns[column].peak, peak);
            }
            self.seen.set(number);
            return self.settle();
        }

        /// `filled` moved on over every column whose chunks have all been taken in.
        fn settle(self: *Self) bool {
            const before = self.filled;
            while (self.filled < columns) {
                const covers = self.span(self.filled);
                if (covers.end > covers.first) {
                    const first_chunk = covers.first / chunk_frames;
                    const last_chunk = (covers.end - 1) / chunk_frames;
                    if (last_chunk >= max_chunks) break;
                    var c = first_chunk;
                    const whole = while (c <= last_chunk) : (c += 1) {
                        if (!self.seen.isSet(@intCast(c))) break false;
                    } else true;
                    if (!whole) break;
                }
                self.filled += 1;
            }
            return self.filled != before;
        }
    };
}

/// The rows a display shows beside the playhead's own: `behind`, before it in the track, and
/// `ahead`, after it.
pub const Sight = struct {
    behind: u32,
    ahead: u32,
};

/// A window of `rows` detail rows being made, from chunks of `chunk_frames` frames: begun at
/// a row, and moved to follow a playhead. A row is at most a chunk's frames at the rate given
/// at `begin`, so it lies in one chunk or across two.
pub fn Detail(comptime rows: u32, comptime chunk_frames: u32) type {
    comptime std.debug.assert(rows != 0 and chunk_frames != 0);
    return struct {
        const Self = @This();

        pub const count = rows;
        const per_second = constants.waveform.detail_rows_per_second;

        /// The track's row that `columns[0]` is: the window is the rows from it.
        first: u32 = 0,
        /// Which rows of the window are made. One that is not is not yet known.
        made: std.StaticBitSet(rows) = .empty,
        columns: [rows]Column = @splat(silent),
        /// The track's length, and its frames' rate.
        frames: units.Frames = 0,
        rate_hz: u32 = 0,
        /// For a row across two chunks, which of them have been taken in: the first, the
        /// second. A row in one chunk is made when that chunk is.
        early: std.StaticBitSet(rows) = .empty,
        late: std.StaticBitSet(rows) = .empty,

        /// A track of `frames` frames at `rate_hz`, its rows where `model.waveform.rowFrame` has
        /// them, the window from row `first`, nothing of it made. Rows
        /// past the track's end are silence, and made.
        pub fn begin(self: *Self, frames: units.Frames, rate_hz: u32, first: u32) void {
            std.debug.assert(rate_hz >= per_second and rate_hz <= per_second * chunk_frames);
            std.debug.assert(first <= std.math.maxInt(u32) - rows);
            self.* = .{ .first = first, .frames = frames, .rate_hz = rate_hz };
            self.silencePastEnd();
        }

        /// The playhead is in row `row` and the display shows `sight` beside it: the window
        /// moves before a row in sight is outside it, to have as many of its rows out of sight
        /// one side as the other. It moves when a side has less than a quarter of that left: a row
        /// is gained before it comes into sight, and a loop shorter than what the playhead may go
        /// between two moves finds its rows still there once it has been round: the first jump back
        /// may move the window. True when it moved: the rows it gained are to be made from the
        /// chunks there are (`wants`, `chunk`).
        pub fn follow(self: *Self, row: u32, sight: Sight) bool {
            if (self.frames == 0) return false;
            const shown = sight.behind + 1 + sight.ahead;
            std.debug.assert(shown < rows);
            const side = (rows - shown) / 2;
            const first = self.first;
            if (row >= first + sight.behind + side / 4 and row + sight.ahead + side / 4 < first + rows) return false;
            const to = row -| (sight.behind + side);
            if (to == first) return false;
            var moved: Self = .{ .first = to, .frames = self.frames, .rate_hz = self.rate_hz };
            // the rows in both windows are kept, with what was taken in of them
            var r: u32 = @max(first, to);
            while (r < @min(first, to) + rows) : (r += 1) {
                const from_i = r - first;
                const to_i = r - to;
                moved.columns[to_i] = self.columns[from_i];
                moved.made.setValue(to_i, self.made.isSet(from_i));
                moved.early.setValue(to_i, self.early.isSet(from_i));
                moved.late.setValue(to_i, self.late.isSet(from_i));
            }
            self.* = moved;
            self.silencePastEnd();
            return true;
        }

        /// Whether chunk `number` holds frames of a row of the window not yet made, that it
        /// has not given already: it is then worth taking in.
        pub fn wants(self: *const Self, number: u32) bool {
            const span = self.rowsOf(number) orelse return false;
            var i = span.from;
            while (i < span.to) : (i += 1) {
                if (self.made.isSet(i)) continue;
                const chunks = self.chunksOf(i);
                if (chunks.first == chunks.last) return true;
                if (number == chunks.first and !self.early.isSet(i)) return true;
                if (number == chunks.last and !self.late.isSet(i)) return true;
            }
            return false;
        }

        /// A row of the window's frames: from the first, up to and not including the end.
        fn rowSpan(self: *const Self, i: u32) struct { first: units.Frames, end: units.Frames } {
            const row = self.first + i;
            return .{
                .first = model.waveform.rowFrame(row, self.rate_hz, per_second),
                .end = @min(model.waveform.rowFrame(row + 1, self.rate_hz, per_second), self.frames),
            };
        }

        /// The chunks a row of the window lies in: one, or two.
        fn chunksOf(self: *const Self, i: u32) struct { first: units.Frames, last: units.Frames } {
            const span = self.rowSpan(i);
            return .{ .first = span.first / chunk_frames, .last = (span.end - 1) / chunk_frames };
        }

        /// Chunk `number` of the track, `frames` its frames, as many as the track has in that
        /// chunk. True when a row was made by it.
        pub fn chunk(self: *Self, number: u32, frames: []const [2]f32) bool {
            const span = self.rowsOf(number) orelse return false;
            const chunk_first = @as(units.Frames, number) * chunk_frames;
            const chunk_end = chunk_first + frames.len;
            var made_one = false;
            var i = span.from;
            while (i < span.to) : (i += 1) {
                if (self.made.isSet(i)) continue;
                const row = self.rowSpan(i);
                const from = @max(row.first, chunk_first);
                const to = @min(row.end, chunk_end);
                const peak = if (to > from) level(frames[@intCast(from - chunk_first)..@intCast(to - chunk_first)]) else 0;
                self.columns[i].peak = @max(self.columns[i].peak, peak);
                // made when every chunk the row lies in has been taken in
                const chunks = self.chunksOf(i);
                if (chunks.first == chunks.last) {
                    self.made.set(i);
                } else {
                    if (number == chunks.first) self.early.set(i) else self.late.set(i);
                    if (self.early.isSet(i) and self.late.isSet(i)) self.made.set(i);
                }
                if (self.made.isSet(i)) made_one = true;
            }
            return made_one;
        }

        /// The window's rows a chunk lies in, as indices into it; null when none.
        fn rowsOf(self: *const Self, number: u32) ?struct { from: u32, to: u32 } {
            if (self.frames == 0) return null;
            const chunk_first = @as(units.Frames, number) * chunk_frames;
            if (chunk_first >= self.frames) return null;
            const chunk_last = @min(chunk_first + chunk_frames, self.frames) - 1;
            const first_row = model.waveform.rowAt(chunk_first, self.rate_hz, per_second);
            const last_row = model.waveform.rowAt(chunk_last, self.rate_hz, per_second);
            const window_end = @as(units.Frames, self.first) + rows;
            if (last_row < self.first or first_row >= window_end) return null;
            return .{
                .from = @intCast(@max(first_row, self.first) - self.first),
                .to = @intCast(@min(last_row + 1, window_end) - self.first),
            };
        }

        /// Rows of the window past the track's end are silence, and made.
        fn silencePastEnd(self: *Self) void {
            var i: u32 = 0;
            while (i < rows) : (i += 1) {
                if (self.rowSpan(i).first >= self.frames) {
                    self.columns[i].peak = 0;
                    self.made.set(i);
                }
            }
        }
    };
}

const testing = std.testing;

/// An overview of 1,024 columns, from chunks of 256 frames, a track of at most 64 of them.
const Small = Overview(1024, 64, 256);

/// A chunk whose every frame is `value` on the left and nothing on the right.
fn chunkOf(value: f32) [256][2]f32 {
    return @splat(.{ value, 0 });
}

test "a peak as a column's byte: 256 a full scale, held to 255, either channel, either sign; not a number is 0" {
    try testing.expectEqual(@as(u8, 128), level(&.{ .{ 0.5, 0 }, .{ 0.25, 0 } }));
    try testing.expectEqual(@as(u8, 64), level(&.{.{ 0, -0.25 }}));
    try testing.expectEqual(@as(u8, 255), level(&.{.{ 1.0, 0 }}));
    try testing.expectEqual(@as(u8, 255), level(&.{.{ -3.0, 0 }}));
    try testing.expectEqual(@as(u8, 0), level(&.{}));
    try testing.expectEqual(@as(u8, 0), level(&.{.{ std.math.nan(f32), std.math.nan(f32) }}));
}

test "an overview's chunks in order: the columns fill from the start, each the largest sample of its frames" {
    var b: Small = .{};
    // 4,096 frames, 16 chunks: a column covers four frames, a chunk fills 64 columns
    b.begin(4096);
    try testing.expectEqual(@as(u16, 0), b.filled);
    try testing.expect(b.chunk(0, &chunkOf(0.5)));
    try testing.expectEqual(@as(u16, 64), b.filled);
    try testing.expectEqual(@as(u8, 128), b.columns[0].peak);
    try testing.expectEqual(@as(u8, 128), b.columns[63].peak);
    // the bands are 0: no analysis has run
    try testing.expectEqual(@as(u8, 0), b.columns[0].low);
    try testing.expectEqual(@as(u8, 0), b.columns[64].peak);
    // a sample's size, whichever way it goes
    try testing.expect(b.chunk(1, &chunkOf(-0.25)));
    try testing.expectEqual(@as(u16, 128), b.filled);
    try testing.expectEqual(@as(u8, 64), b.columns[127].peak);
    // and whichever channel it is in; full scale is the largest a column says
    var right = chunkOf(0);
    right[10] = .{ 0, 1.0 };
    try testing.expect(b.chunk(2, &right));
    try testing.expectEqual(@as(u8, 255), b.columns[128 + 2].peak);
    try testing.expectEqual(@as(u8, 0), b.columns[128 + 3].peak);
    for (3..16) |c| try testing.expect(b.chunk(@intCast(c), &chunkOf(0.1)));
    try testing.expectEqual(@as(u16, 1024), b.filled);
}

test "an overview's chunks out of order: what is said to be filled is the unbroken run from the start" {
    var b: Small = .{};
    // 1,024 frames, 4 chunks: a column is a frame, a chunk a quarter of the columns
    b.begin(1024);
    // the last chunk first, as after a jump: finished, and not said to be
    try testing.expect(!b.chunk(3, &chunkOf(0.5)));
    try testing.expectEqual(@as(u16, 0), b.filled);
    try testing.expectEqual(@as(u8, 128), b.columns[1023].peak);
    try testing.expect(b.chunk(0, &chunkOf(0.5)));
    try testing.expectEqual(@as(u16, 256), b.filled);
    try testing.expect(!b.chunk(2, &chunkOf(0.5)));
    // the gap behind is filled: the run reaches the end at once
    try testing.expect(b.chunk(1, &chunkOf(0.5)));
    try testing.expectEqual(@as(u16, 1024), b.filled);
    // a chunk taken in again changes nothing
    try testing.expect(!b.chunk(1, &chunkOf(0.5)));
}

test "an overview's column that spans chunks is finished when every one of them is taken in, and holds the larger of their samples; a chunk that is not whole" {
    // a track of 524,288 frames in chunks of 256: a column is 512 frames, two chunks
    const Long = Overview(1024, 4096, 256);
    var long: Long = .{};
    long.begin(2 * 256 * 1024);
    try testing.expect(!long.chunk(0, &chunkOf(0.25)));
    try testing.expectEqual(@as(u16, 0), long.filled);
    try testing.expect(long.chunk(1, &chunkOf(0.5)));
    try testing.expectEqual(@as(u16, 1), long.filled);
    try testing.expectEqual(@as(u8, 128), long.columns[0].peak);
    // a track of a chunk and a half
    var b: Small = .{};
    b.begin(384);
    try testing.expect(b.chunk(0, &chunkOf(0.5)));
    const half: [128][2]f32 = @splat(.{ 0.75, 0 });
    try testing.expect(b.chunk(1, &half));
    try testing.expectEqual(@as(u16, 1024), b.filled);
    try testing.expectEqual(@as(u8, 192), b.columns[1023].peak);
}

test "an overview of a track with fewer frames than columns: a column that covers no frame is silence, and finished" {
    var b: Small = .{};
    // 16 frames in 1,024 columns: one column in 64 covers a frame
    b.begin(16);
    try testing.expectEqual(@as(u16, 63), b.filled);
    const frames: [16][2]f32 = @splat(.{ 0.5, 0 });
    try testing.expect(b.chunk(0, &frames));
    try testing.expectEqual(@as(u16, 1024), b.filled);
    try testing.expectEqual(@as(u8, 0), b.columns[0].peak);
    try testing.expectEqual(@as(u8, 128), b.columns[63].peak);
    try testing.expectEqual(@as(u8, 0), b.columns[64].peak);
    try testing.expectEqual(@as(u8, 128), b.columns[127].peak);
}

test "an overview of no frames: every column covers nothing, and no chunk is taken in" {
    var b: Small = .{};
    b.begin(1024);
    _ = b.chunk(0, &chunkOf(0.5));
    b.begin(0);
    try testing.expectEqual(@as(u16, 1024), b.filled);
    try testing.expectEqual(@as(u8, 0), b.columns[0].peak);
    try testing.expect(!b.chunk(0, &chunkOf(0.5)));
}

test "an overview of fewer columns, as the desktop's row waveform: each column the largest of its frames" {
    const Row = Overview(4, 8, 4);
    var b: Row = .{};
    // 16 frames, 4 columns of 4 frames, chunks of 4
    b.begin(16);
    for (0..4) |c| {
        var frames: [4][2]f32 = @splat(.{ 0, 0 });
        frames[c] = .{ @as(f32, @floatFromInt(c + 1)) / 8.0, 0 };
        _ = b.chunk(@intCast(c), &frames);
    }
    try testing.expectEqual(@as(u16, 4), b.filled);
    for (0..4) |c| try testing.expectEqual(@as(u8, @intCast(32 * (c + 1))), b.columns[c].peak);
}

test "an overview of a track past 32 bits of frames: its columns are placed by 64-bit arithmetic" {
    // six hours at 192,000 Hz: 4,147,200,000 frames, in chunks of 2^22
    const Huge = Overview(1024, 1024, 1 << 22);
    var b: Huge = .{};
    const frames: units.Frames = 6 * 3600 * 192_000;
    b.begin(frames);
    // the last chunk, 988: its frames from 4,143,972,352 to the end
    const last: u32 = @intCast((frames - 1) >> 22);
    const tail: [4][2]f32 = @splat(.{ 0.5, 0 });
    _ = b.chunk(last, &tail);
    // its first frames lie in the column of frame 4,143,972,352: 1,023
    try testing.expectEqual(@as(u8, 128), b.columns[1023].peak);
    try testing.expectEqual(@as(u8, 0), b.columns[1022].peak);
}

/// Windows of 16 rows from chunks of 32 frames; rows of 10 frames are given at `begin`: a
/// row in one chunk or across two.
const Window = Detail(16, 32);
/// What a display of 6 rows shows of them: 10 of the window's are out of sight.
const near: Sight = .{ .behind = 2, .ahead = 3 };

/// A chunk whose frame i is `value` times (i + 1) / 32 on the left, nothing on the right.
fn rising(value: f32) [32][2]f32 {
    var frames: [32][2]f32 = undefined;
    for (&frames, 0..) |*f, i| f.* = .{ value * @as(f32, @floatFromInt(i + 1)) / 32.0, 0 };
    return frames;
}

test "a detail row within one chunk is made with it, each the largest sample of its frames; a row across two chunks waits for both" {
    var b: Window = .{};
    // 320 frames: 32 rows, 10 chunks
    b.begin(320, 2_000, 0);
    try testing.expectEqual(@as(usize, 0), b.made.count());
    // chunk 0 holds rows 0, 1 and 2 whole, and the start of row 3 (frames 30 to 39)
    try testing.expect(b.chunk(0, &rising(1.0)));
    try testing.expect(b.made.isSet(0) and b.made.isSet(2));
    try testing.expect(!b.made.isSet(3));
    // row 0 is frames 0 to 9: the largest is the tenth, 10/32 of full scale
    try testing.expectEqual(@as(u8, 80), b.columns[0].peak);
    try testing.expectEqual(@as(u8, 240), b.columns[2].peak);
    // chunk 1 finishes row 3, which takes the larger of its two parts
    try testing.expect(b.wants(1));
    try testing.expect(b.chunk(1, &rising(0.5)));
    try testing.expect(b.made.isSet(3));
    try testing.expectEqual(@as(u8, 255), b.columns[3].peak);
}

test "detail chunks out of order and twice: a row is made once both its chunks are taken in, whichever comes first; a chunk taken again changes nothing" {
    var b: Window = .{};
    b.begin(320, 2_000, 0);
    // chunk 1 is frames 32 to 63: rows 4 and 5 whole, made; the end of row 3, which is not
    try testing.expect(b.chunk(1, &rising(0.5)));
    try testing.expect(b.made.isSet(4) and b.made.isSet(5));
    try testing.expect(!b.made.isSet(3));
    // taken in again, it is still the later part of row 3 alone
    try testing.expect(!b.chunk(1, &rising(0.5)));
    try testing.expect(!b.made.isSet(3));
    _ = b.chunk(0, &rising(1.0));
    try testing.expect(b.made.isSet(3));
    // row 6 lies across chunks 1 and 2: chunk 1 has given its part, chunk 2 has not
    try testing.expect(!b.wants(0) and !b.wants(1));
    try testing.expect(b.wants(2));
    try testing.expect(!b.chunk(0, &rising(1.0)));
}

test "the detail window follows the playhead: still while enough of it is out of sight each side; moved to have as much on both, keeping what both windows hold; a chunk then wanted for the rows gained" {
    var b: Window = .{};
    // 1,000 frames: 100 rows, 32 chunks
    b.begin(1000, 2_000, 0);
    // chunks 0 and 1, frames 0 to 63: rows 0 to 5 made; row 6 (frames 60 to 69) waits
    _ = b.chunk(0, &rising(1.0));
    _ = b.chunk(1, &rising(1.0));
    try testing.expect(!b.follow(4, near));
    try testing.expect(!b.follow(11, near));
    // from row 12 rows 10 to 15 are in sight and none of the window's is left after them, of the
    // five a side it has in the middle: the window starts at row 5
    try testing.expect(b.follow(12, near));
    try testing.expectEqual(@as(u32, 5), b.first);
    // row 5 is kept, made, as the window's first; row 6 is not made
    try testing.expect(b.made.isSet(0));
    try testing.expect(!b.made.isSet(1));
    // row 5 is frames 50 to 59, chunk 1's 19th to 28th: 28/32 of full scale
    try testing.expectEqual(@as(u8, 224), b.columns[0].peak);
    // chunk 0 holds none of the window's rows; chunk 1 gave row 6's start, chunk 2 the rest
    try testing.expect(!b.wants(0) and !b.wants(1));
    try testing.expect(b.wants(2));
    // a jump far on: nothing kept, the chunks there wanted, the ones behind not
    try testing.expect(b.follow(60, near));
    try testing.expectEqual(@as(u32, 53), b.first);
    try testing.expectEqual(@as(usize, 0), b.made.count());
    try testing.expect(!b.wants(0));
    try testing.expect(b.wants(17));
    // and back before the track's start: the window starts at its first row
    try testing.expect(b.follow(3, near));
    try testing.expectEqual(@as(u32, 0), b.first);
}

test "detail rows past the track's end are silence and made; a short last chunk makes its last row; a track of no frames makes nothing and does not move" {
    var b: Window = .{};
    // 95 frames: rows 0 to 9, the last of 5 frames; the window's rows 10 to 15 are past it
    b.begin(95, 2_000, 0);
    try testing.expect(b.made.isSet(10) and b.made.isSet(15));
    try testing.expect(!b.made.isSet(9));
    const last = rising(1.0);
    // chunk 2 is frames 64 to 94: 31 of them
    _ = b.chunk(2, last[0..31]);
    _ = b.chunk(1, &rising(1.0));
    try testing.expect(b.made.isSet(9));
    try testing.expectEqual(@as(u8, 248), b.columns[9].peak);
    try testing.expect(!b.wants(3));
    b.begin(0, 2_000, 0);
    try testing.expect(!b.chunk(0, &rising(1.0)));
    try testing.expect(!b.follow(40, near));
}

test "a track that ends where a row begins has no such row: it is silence, and made" {
    // 441 frames are two rows
    var b: Detail(8, 1024) = .{};
    b.begin(441, 44_100, 0);
    try testing.expectEqual(@as(usize, 6), b.made.count());
    const frames: [441][2]f32 = @splat(.{ 0.5, 0 });
    try testing.expect(b.chunk(0, &frames));
    for (b.columns, 0..) |column, i| try testing.expectEqual(@as(u8, if (i < 2) 128 else 0), column.peak);
    try testing.expectEqual(@as(usize, 8), b.made.count());
    // the longest row there may be is a chunk
    b.begin(1024, 200 * 1024, 0);
    try testing.expect(b.chunk(0, &@as([1024][2]f32, @splat(.{ 0.5, 0 }))));
}

test "a detail window begun at a later row, as the desktop's stored chunk: only its rows are taken in, never moved" {
    var b: Window = .{};
    // 1,000 frames: the window from row 32, frames 320 to 479
    b.begin(1000, 2_000, 32);
    try testing.expectEqual(@as(u32, 32), b.first);
    try testing.expect(!b.wants(9));
    try testing.expect(b.wants(10));
    // chunk 10 is frames 320 to 351: rows 32, 33 and 34 whole, the start of row 35
    try testing.expect(b.chunk(10, &rising(1.0)));
    try testing.expect(b.made.isSet(0) and b.made.isSet(2) and !b.made.isSet(3));
    try testing.expectEqual(@as(u8, 80), b.columns[0].peak);
    // chunks 10 to 14 make every row of the window; chunk 15 holds none of them
    for (11..15) |c| _ = b.chunk(@intCast(c), &rising(1.0));
    try testing.expectEqual(@as(usize, 16), b.made.count());
    try testing.expect(!b.wants(15));
}

test "detail rows of no whole number of frames: 221 and 220 by turns at 44,100 Hz, each the largest sample of its own and no other's, with a chunk's edge in the middle of one" {
    const Wide = Detail(64, 4096);
    const at_frame = struct {
        fn of(row: u32) usize {
            return @intCast(model.waveform.rowFrame(row, 44_100, constants.waveform.detail_rows_per_second));
        }
    }.of;
    // row 18 is frames 3,969 to 4,189, across the first two chunks
    try testing.expectEqual(@as(usize, 3_969), at_frame(18));
    try testing.expectEqual(@as(usize, 4_190), at_frame(19));
    for ([_]u32{ 1, 2, 17, 18, 19 }) |row| {
        for ([_]usize{ at_frame(row), at_frame(row + 1) - 1 }) |click| {
            var frames: [3 * 4096][2]f32 = @splat(.{ 0, 0 });
            frames[click] = .{ 0, 0.5 };
            var b: Wide = .{};
            b.begin(frames.len, 44_100, 0);
            for ([_]u32{ 1, 0, 2 }) |c| _ = b.chunk(c, frames[c * 4096 ..][0..4096]);
            // 12,288 frames are 55 rows and a part of one; what is past them is silence, and made
            try testing.expectEqual(@as(usize, 64), b.made.count());
            for (b.columns, 0..) |column, i| try testing.expectEqual(@as(u8, if (i == row) 128 else 0), column.peak);
        }
    }
}

test "a window's rows are a whole track's, whatever the rate" {
    const Wide = Detail(64, 4096);
    for ([_]u32{ 11_025, 44_100, 48_000, 192_000 }) |rate| {
        var frames: [3 * 4096][2]f32 = undefined;
        for (&frames, 0..) |*f, i| f.* = .{ 0, @as(f32, @floatFromInt((i * 7_919) % 1_000)) / 1_000 };
        const length = 2 * 4096 + 1_001;
        var out: [256]Column = undefined;
        var rows: Rows = .begin(rate, constants.waveform.detail_rows_per_second);
        const made = rows.take(frames[0..length], null, true, &out);
        var b: Wide = .{};
        b.begin(length, rate, 0);
        for (0..3) |c| _ = b.chunk(@intCast(c), frames[c * 4096 .. @min((c + 1) * 4096, length)]);
        for (b.columns[0..@min(made, 64)], out[0..@min(made, 64)]) |a, w| try testing.expectEqual(w, a);
    }
}

/// A lane's, of 424 pixel rows with the playhead's the 305th, at two rows each.
const lane_sight: Sight = .{ .behind = 238, .ahead = 610 };

/// Whether every row of the track from `behind` rows before `row` to `ahead` after it is in
/// the window.
fn inSight(w: anytype, row: u32, sight: Sight) bool {
    return w.first <= row -| sight.behind and row + sight.ahead < w.first + @TypeOf(w.*).count;
}

test "no row in sight is outside the window, wherever the playhead goes: played on from the start a row at a time, back, and jumped" {
    const Lane = Detail(2048, 4096);
    const sight = lane_sight;
    var b: Lane = .{};
    b.begin(44_100 * 100, 44_100, 0);
    for (0..5_000) |row| {
        _ = b.follow(@intCast(row), sight);
        try testing.expect(inSight(&b, @intCast(row), sight));
    }
    for (0..5_000) |back| {
        const row: u32 = @intCast(5_000 - back);
        _ = b.follow(row, sight);
        try testing.expect(inSight(&b, row, sight));
    }
    for ([_]u32{ 9_000, 300, 19_999, 0, 700, 720, 1_100 }) |row| {
        _ = b.follow(row, sight);
        try testing.expect(inSight(&b, row, sight));
    }
}

test "played on, the window moves while the rows just out of sight are still in it: what comes into sight next was gained long before" {
    const Lane = Detail(2048, 4096);
    const sight = lane_sight;
    var b: Lane = .{};
    b.begin(44_100 * 100, 44_100, 0);
    // the rows from here on that no window has held yet
    var gained: u32 = Lane.count;
    for (1..5_000) |row| {
        const moved = b.follow(@intCast(row), sight);
        // 1,199 rows are out of sight, 599 a side when it has moved, a quarter of them the least:
        // 149 rows, 0.74 s
        if (moved) try testing.expect(@as(u32, @intCast(row)) + sight.ahead + 148 < gained);
        gained = b.first + Lane.count;
    }
}

test "a loop that has been round finds the rows it jumps back to in the window: every length to 904 rows, 4.52 s" {
    const Lane = Detail(2048, 4096);
    const sight = lane_sight;
    const in = 3_000;
    for (1..905) |len| {
        var b: Lane = .{};
        b.begin(44_100 * 100, 44_100, 0);
        // round once, the first jump to it from far away
        for (0..len) |i| _ = b.follow(@intCast(in + i), sight);
        for (0..2) |_| for (0..len) |i| {
            const row: u32 = @intCast(in + i);
            try testing.expect(inSight(&b, row, sight));
            _ = b.follow(row, sight);
        };
    }
}
