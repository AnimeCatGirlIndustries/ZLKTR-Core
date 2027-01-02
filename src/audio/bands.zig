//! A track's sound split into the three bands a waveform's column has: low, mid and high.
//! The split is by filters, one sample after another, so a band is as sharp in time as the
//! sound is, and a band's level is `waveform.level`'s of what is in it: the peak's own rule.
//! docs/spec/waveform.md, The bands.
//!
//! An edge is a pair of fourth-order Linkwitz-Riley filters: 24 dB an octave each side, and 6 dB
//! down in both bands on the edge itself. The sound is split at the lower edge, and what is
//! above that at the upper one.
const std = @import("std");
const constants = @import("../constants.zig");

/// A frame: left and right go through together.
const Pair = @Vector(2, f32);

/// The most a sample counts for, of either sign: what is past it is far past full scale, and a
/// filter's sums must stay numbers.
const most: Pair = @splat(8);

/// A second-order state-variable filter, trapezoidal, Butterworth: what is below its
/// frequency and what is above, from one state. It keeps its precision in 32 bits where the
/// frequency is a thousandth of the rate, as a direct form does not.
const Filter = struct {
    one: Pair = @splat(0),
    two: Pair = @splat(0),

    const Out = struct { low: Pair, high: Pair };

    inline fn take(self: *Filter, by: Edge, in: Pair) Out {
        const past = in - self.two;
        const band = by.a1 * self.one + by.a2 * past;
        const low = self.two + by.a2 * self.one + by.a3 * past;
        self.one = band + band - self.one;
        self.two = low + low - self.two;
        return .{ .low = low, .high = in - @as(Pair, @splat(k)) * band - low };
    }

    /// A state that has died away is none: what is left of it would be slow to work with.
    fn rest(self: *Filter) void {
        const least: Pair = @splat(1e-15);
        const none: Pair = @splat(0);
        self.one = @select(f32, @abs(self.one) < least, none, self.one);
        self.two = @select(f32, @abs(self.two) < least, none, self.two);
    }
};

/// A Butterworth filter's damping.
const k = std.math.sqrt2;

/// What a filter at an edge works with at a rate.
const Edge = struct {
    a1: Pair,
    a2: Pair,
    a3: Pair,

    /// Null where the rate has no sound above the edge, or next to none: with the edge over three
    /// eighths of the rate the filters would ring for far longer than `runIn`.
    fn at(edge_hz: u32, rate_hz: u32) ?Edge {
        if (edge_hz * 8 > rate_hz * 3) return null;
        const g = @tan(std.math.pi * @as(f64, @floatFromInt(edge_hz)) / @as(f64, @floatFromInt(rate_hz)));
        const a1 = 1 / (1 + g * (g + k));
        return .{ .a1 = @splat(@floatCast(a1)), .a2 = @splat(@floatCast(g * a1)), .a3 = @splat(@floatCast(g * g * a1)) };
    }
};

/// A sound split in two at an edge.
const Split = struct {
    first: Filter = .{},
    below: Filter = .{},
    above: Filter = .{},

    inline fn take(self: *Split, by: Edge, in: Pair) Filter.Out {
        const half = self.first.take(by, in);
        return .{ .low = self.below.take(by, half.low).low, .high = self.above.take(by, half.high).high };
    }

    fn rest(self: *Split) void {
        self.first.rest();
        self.below.rest();
        self.above.rest();
    }
};

/// A run of frames in its three bands, each as many frames as the run. The caller's memory.
pub const Parts = struct {
    low: [][2]f32,
    mid: [][2]f32,
    high: [][2]f32,

    /// The parts of the run's frames from `from` up to `to`.
    pub fn of(self: Parts, from: usize, to: usize) Parts {
        return .{ .low = self.low[from..to], .mid = self.mid[from..to], .high = self.high[from..to] };
    }
};

/// The frames before a row that the filters are to be given, from rest, for the row to be what
/// the whole track before it gives, to one level: a fiftieth of a second.
pub fn runIn(rate_hz: u32) u32 {
    return rate_hz / 50;
}

/// A track's split, in order from where it is begun, a run of any length at a time. A value.
pub const Bands = struct {
    lower: ?Edge,
    upper: ?Edge,
    low: Split = .{},
    high: Split = .{},

    /// A track of `rate_hz` from its start, or from `runIn` frames before the first wanted, as
    /// with silence before that.
    pub fn begin(rate_hz: u32) Bands {
        return .{
            .lower = .at(constants.waveform.low_edge_hz, rate_hz),
            .upper = .at(constants.waveform.high_edge_hz, rate_hz),
        };
    }

    /// The track's next frames, split into `out`. The same track gives the same levels
    /// however it is cut into runs. A sample that is not a number counts as 0.
    pub fn split(self: *Bands, frames: []const [2]f32, out: Parts) void {
        const none: Pair = @splat(0);
        for (frames, out.low, out.mid, out.high) |frame, *low, *mid, *high| {
            const given: Pair = frame;
            const in = @min(most, @max(-most, @select(f32, given == given, given, none)));
            const at_lower: Filter.Out = if (self.lower) |by| self.low.take(by, in) else .{ .low = in, .high = none };
            const at_upper: Filter.Out = if (self.upper) |by| self.high.take(by, at_lower.high) else .{ .low = at_lower.high, .high = none };
            low.* = at_lower.low;
            mid.* = at_upper.low;
            high.* = at_upper.high;
        }
        self.low.rest();
        self.high.rest();
    }
};

const testing = std.testing;
const waveform = @import("waveform.zig");
const model = @import("../model.zig");

/// A run of at most this many frames, and its parts.
const Room = struct {
    low: [4096][2]f32 = undefined,
    mid: [4096][2]f32 = undefined,
    high: [4096][2]f32 = undefined,

    fn parts(self: *Room, n: usize) Parts {
        return (Parts{ .low = &self.low, .mid = &self.mid, .high = &self.high }).of(0, n);
    }
};

/// The levels of a tone once the filters have settled: half a second of it, and the next tenth
/// looked at.
fn levelsOf(rate: u32, hz: f64, size: f64) [3]f64 {
    var bands: Bands = .begin(rate);
    var room: Room = .{};
    var most_seen: [3]f64 = @splat(0);
    var at: u64 = 0;
    while (at < rate * 6 / 10 + 64) {
        var frames: [64][2]f32 = undefined;
        for (&frames, 0..) |*f, i| f.* = @splat(@floatCast(size * @sin(2 * std.math.pi * hz * @as(f64, @floatFromInt(at + i)) / @as(f64, @floatFromInt(rate)))));
        const parts = room.parts(frames.len);
        bands.split(&frames, parts);
        if (at >= rate / 2) for ([_][][2]f32{ parts.low, parts.mid, parts.high }, &most_seen) |part, *m| {
            for (part) |f| m.* = @max(m.*, @abs(f[0]));
        };
        at += frames.len;
    }
    return most_seen;
}

test "a tone in the middle of a band is that band's alone, at every rate; on an edge it is half in each" {
    for ([_]u32{ 32_000, 44_100, 48_000, 96_000, 192_000 }) |rate| {
        for ([_]f64{ 50, 917, 9_001 }, 0..) |hz, own| {
            for (levelsOf(rate, hz, 1), 0..) |l, band| {
                if (band == own) try testing.expectApproxEqAbs(@as(f64, 1), l, 0.03) else try testing.expect(l < 0.02);
            }
        }
        const lower = levelsOf(rate, 300, 1);
        try testing.expectApproxEqAbs(@as(f64, 0.5), lower[0], 0.005);
        try testing.expectApproxEqAbs(@as(f64, 0.5), lower[1], 0.005);
        const upper = levelsOf(rate, 2_800, 1);
        try testing.expectApproxEqAbs(@as(f64, 0.5), upper[1], 0.005);
        try testing.expectApproxEqAbs(@as(f64, 0.5), upper[2], 0.005);
    }
}

test "each side of an edge falls 24 dB an octave, as the filter's own law has it" {
    // the law at a frequency warped as the transform warps it: a fourth power against its edge
    const rate = 96_000;
    for ([_]f64{ 25, 100, 400, 800, 1_250, 5_000, 10_000 }) |hz| {
        const warped = struct {
            fn of(f: f64) f64 {
                return @tan(std.math.pi * f / rate);
            }
        };
        const a = std.math.pow(f64, warped.of(hz) / warped.of(constants.waveform.low_edge_hz), 4);
        const b = std.math.pow(f64, warped.of(hz) / warped.of(constants.waveform.high_edge_hz), 4);
        const law = [3]f64{ 1 / (1 + a), a / (1 + a) / (1 + b), a / (1 + a) * b / (1 + b) };
        for (levelsOf(rate, hz, 1), law) |l, wanted| try testing.expectApproxEqAbs(wanted, l, 0.003);
    }
}

test "a rate with no sound above an edge has none in the bands above it, and loses none" {
    // an edge is there up to three eighths of the rate
    try testing.expect(Edge.at(300, 799) == null and Edge.at(300, 800) != null);
    try testing.expect(Edge.at(2_800, 7_466) == null and Edge.at(2_800, 7_467) != null);
    const at_5k = levelsOf(5_000, 997, 1);
    try testing.expectEqual(@as(f64, 0), at_5k[2]);
    try testing.expectApproxEqAbs(@as(f64, 1), at_5k[1], 0.01);
    const at_400 = levelsOf(400, 50, 1);
    try testing.expectEqual([2]f64{ 0, 0 }, at_400[1..].*);
    try testing.expect(at_400[0] > 0.99);
}

/// The sound of tools/band_vectors.py, which states it, from frame `at`.
const Made = struct {
    state: u32 = 1,
    at: u32 = 0,
    rate: u32,

    fn next(self: *Made) [2]f32 {
        const i = self.at;
        self.at += 1;
        self.state = (self.state *% 1_103_515_245 +% 12_345) & 0x7fff_ffff;
        const part = i * 100 / self.rate;
        const left: i32 = if (part < 8) (if ((i * 110 / self.rate) % 2 == 0) 12_000 else -12_000) else if (part < 16) 0 else @as(i32, @intCast(self.state >> 16)) - 16_384;
        var right: i32 = if (i % (self.rate / 20) == 0) 30_000 else 0;
        if (part >= 16) right += if ((i * 1_800 / self.rate) % 2 == 0) 9_000 else -9_000;
        return .{ @as(f32, @floatFromInt(left)) / 32_768, @as(f32, @floatFromInt(std.math.clamp(right, -32_768, 32_767))) / 32_768 };
    }
};

/// The sound's 0.24 s in rows, taken in runs of `run` frames.
fn rowsOf(out: *[50]model.waveform.Column, rate: u32, per_second: u32, run: usize) ![]model.waveform.Column {
    var made: Made = .{ .rate = rate };
    var bands: Bands = .begin(rate);
    var rows: waveform.Rows = .begin(rate, per_second);
    var room: Room = .{};
    var frames: [4096][2]f32 = undefined;
    const count = rate * 24 / 100;
    var finished: u32 = 0;
    while (made.at < count) {
        const n = @min(run, count - made.at);
        for (frames[0..n]) |*f| f.* = made.next();
        bands.split(frames[0..n], room.parts(n));
        finished += rows.take(frames[0..n], room.parts(n), made.at == count, out[finished..]);
    }
    return out[0..finished];
}

test "the rows of a made sound are those of a second implementation, to one level, however the track is cut" {
    var lines = std.mem.tokenizeScalar(u8, @embedFile("testdata/bands.txt"), '\n');
    var tried: u32 = 0;
    while (lines.next()) |line| {
        if (line[0] == '#') continue;
        var words = std.mem.tokenizeScalar(u8, line, ' ');
        const rate = try std.fmt.parseInt(u32, words.next().?, 10);
        const per_second = try std.fmt.parseInt(u32, words.next().?, 10);
        var wanted_room: [50 * 4]u8 = undefined;
        const wanted = try std.fmt.hexToBytes(&wanted_room, words.next().?);
        var made_room: [50]model.waveform.Column = undefined;
        const rows = try rowsOf(&made_room, rate, per_second, 4096);
        try testing.expectEqual(per_second * 24 / 100, rows.len);
        try testing.expectEqual(wanted.len, rows.len * 4);
        for (std.mem.sliceAsBytes(rows), wanted) |got, want| try testing.expect(@abs(@as(i16, got) - want) <= 1);
        for ([_]usize{ 1, 97, 441, 1_000 }) |run| {
            var again: [50]model.waveform.Column = undefined;
            try testing.expectEqualSlices(u8, std.mem.sliceAsBytes(rows), std.mem.sliceAsBytes(try rowsOf(&again, rate, per_second, run)));
        }
        tried += 1;
    }
    try testing.expectEqual(@as(u32, 6), tried);
}

test "a click is in the row that its frame is in and no other, at a row's first frame and its last; a last row cut short is made" {
    const silence: [700][2]f32 = @splat(.{ 0, 0 });
    var room: Room = .{};
    // rows of 221, 220 and 221 frames, and 38 more
    for ([_]usize{ 0, 220, 221, 440, 441, 661, 662, 699 }, [_]usize{ 0, 0, 1, 1, 2, 2, 3, 3 }) |frame, own| {
        var frames = silence;
        frames[frame] = .{ 0, -0.5 };
        var bands: Bands = .begin(44_100);
        bands.split(&frames, room.parts(frames.len));
        var rows: waveform.Rows = .begin(44_100, 200);
        var out: [waveform.Rows.most(44_100, 200, frames.len)]model.waveform.Column = undefined;
        try testing.expectEqual(@as(u32, 4), rows.take(&frames, room.parts(frames.len), true, &out));
        for (out[0..4], 0..) |row, r| try testing.expectEqual(@as(u8, if (r == own) 128 else 0), row.peak);
        // the track's end told after its frames, by a run of none
        rows = .begin(44_100, 200);
        try testing.expectEqual(@as(u32, 3), rows.take(&frames, room.parts(frames.len), false, &out));
        try testing.expectEqual(@as(u32, 1), rows.take(&.{}, room.parts(0), true, &out));
        try testing.expectEqual(@as(u8, if (own == 3) 128 else 0), out[0].peak);
        // told once more
        try testing.expectEqual(@as(u32, 0), rows.take(&.{}, room.parts(0), true, &out));
        // and a track that ends with a row has no more of them
        rows = .begin(44_100, 200);
        try testing.expectEqual(@as(u32, 2), rows.take(frames[0..441], room.parts(441), false, &out));
        try testing.expectEqual(@as(u32, 0), rows.take(&.{}, room.parts(0), true, &out));
    }
}

test "a run is given room for the rows it can finish, and no more than can be" {
    var room: Room = .{};
    const frames: [512][2]f32 = @splat(.{ 0, 0 });
    var out: [8]model.waveform.Column = undefined;
    for ([_]usize{ 1, 220, 221, 222, 442, 512 }) |run| {
        const room_for = waveform.Rows.most(44_100, 200, run);
        var seen: u32 = 0;
        // from each place in the first two rows, the run the track's last
        for (0..441) |before| {
            var rows: waveform.Rows = .begin(44_100, 200);
            _ = rows.take(frames[0..before], room.parts(before), false, &out);
            seen = @max(seen, rows.take(frames[0..run], room.parts(run), true, &out));
        }
        try testing.expect(seen <= room_for and seen + 1 >= room_for);
        if (run == 222) try testing.expectEqual(room_for, seen);
    }
}

test "a sound far over full scale, or far under what a level shows, is split as any is; one past all sense counts as 8" {
    for ([_]f64{ 4, 1e-6 }) |size| {
        const got = levelsOf(44_100, 917, size);
        try testing.expectApproxEqRel(size, got[1], 0.03);
        try testing.expect(got[0] < size * 0.02 and got[2] < size * 0.02);
    }
    const past = levelsOf(44_100, 50, 1e9);
    try testing.expect(past[0] > 7 and past[0] < 12);
}

test "a sample that is not a number, or past all sense, leaves the track's other rows as they are" {
    var bands: Bands = .begin(44_100);
    var room: Room = .{};
    var frames: [4096][2]f32 = @splat(.{ 0, 0 });
    frames[0] = .{ std.math.nan(f32), std.math.inf(f32) };
    frames[1] = .{ -std.math.floatMax(f32), std.math.nan(f32) };
    const parts = room.parts(frames.len);
    bands.split(&frames, parts);
    for ([_][][2]f32{ parts.low, parts.mid, parts.high }) |part| {
        for (part) |f| try testing.expect(std.math.isFinite(f[0]) and std.math.isFinite(f[1]));
        try testing.expectEqual(@as(u8, 0), waveform.level(part[2_205..]));
    }
}

test "after a sound has died away the filters hold nothing" {
    var bands: Bands = .begin(44_100);
    var room: Room = .{};
    var frames: [4096][2]f32 = @splat(.{ 1, -1 });
    bands.split(&frames, room.parts(frames.len));
    frames = @splat(.{ 0, 0 });
    for (0..4) |_| bands.split(&frames, room.parts(frames.len));
    for ([_]Split{ bands.low, bands.high }) |s| {
        for ([_]Filter{ s.first, s.below, s.above }) |f| try testing.expect(@reduce(.And, f.one == @as(Pair, @splat(0))) and @reduce(.And, f.two == @as(Pair, @splat(0))));
    }
}

test "what a sound before the run-in leaves in a row is a thousandth of a level at the most, and under a whole one at the lowest rate with an edge" {
    // the sum of what a click leaves after the run-in is the most that any sound can
    for ([_]u32{ 800, 1_000, 7_467, 8_000, 22_050, 44_100, 48_000, 96_000, 192_000 }) |rate| {
        var bands: Bands = .begin(rate);
        var room: Room = .{};
        var left: [3]f64 = @splat(0);
        var at: u32 = 0;
        while (at < rate / 5) : (at += 1) {
            bands.split(&.{.{ if (at == 0) 1 else 0, 0 }}, room.parts(1));
            if (at >= runIn(rate)) for (&left, [_]f32{ room.low[0][0], room.mid[0][0], room.high[0][0] }) |*l, v| {
                l.* += @abs(v) * 256;
            };
        }
        for (left) |l| try testing.expect(l < @as(f64, if (rate < 1_000) 1 else 0.001));
    }
}

test "a row made from a run-in before it is the one the whole track gives, to one level, wherever the run-in cuts the sound" {
    const rate = 44_100;
    const row = rate / 100;
    // 30 Hz at full scale, the slowest and loudest thing a cut can fall in, with noise on it
    var frames: [20 * row][2]f32 = undefined;
    var made: Made = .{ .rate = rate, .at = 16 * row };
    for (&frames, 0..) |*f, i| f.* = @splat(0.9 * @sin(2 * std.math.pi * 30 * @as(f32, @floatFromInt(i)) / rate) + 0.1 * made.next()[0]);
    var room: Room = .{};
    var whole: [20]model.waveform.Column = undefined;
    {
        var bands: Bands = .begin(rate);
        var rows: waveform.Rows = .begin(rate, 100);
        var n: u32 = 0;
        var at: usize = 0;
        while (at < frames.len) : (at += row) {
            bands.split(frames[at..][0..row], room.parts(row));
            n += rows.take(frames[at..][0..row], room.parts(row), false, whole[n..]);
        }
    }
    for (2..20) |r| {
        var bands: Bands = .begin(rate);
        const before = runIn(rate);
        bands.split(frames[r * row - before ..][0..before], room.parts(before));
        bands.split(frames[r * row ..][0..row], room.parts(row));
        var one: [3]model.waveform.Column = undefined;
        var rows: waveform.Rows = .begin(rate, 100);
        try testing.expectEqual(@as(u32, 1), rows.take(frames[r * row ..][0..row], room.parts(row), false, &one));
        for (std.mem.asBytes(&one[0]), std.mem.asBytes(&whole[r])) |a, b| try testing.expect(@abs(@as(i16, a) - b) <= 1);
    }
}
