//! The pictures of a whole track that are kept: 1,024 columns for a strip, 96 for a list's
//! row, each column a peak and a spectral value. Made in one pass over the track's frames, in
//! order, a run of any length at a time. docs/spec/waveform-value.md.
const std = @import("std");
const constants = @import("../constants.zig");
const model = @import("../model.zig");
const units = @import("../units.zig");
const spectral = @import("spectral.zig");
const level = @import("waveform.zig").level;

const Tinted = model.waveform.Tinted;
const Sums = spectral.Sums;

/// One picture being made.
fn Picture(comptime columns: u32) type {
    return struct {
        const Self = @This();

        peaks: [columns]u8 = @splat(0),
        sums: [columns]Sums = @splat(.{}),
        /// Which columns have a transform of their own, or have been given the nearest.
        known: std.StaticBitSet(columns) = .empty,
        /// The column the next frame is in, and the one the next transform is.
        peak_at: u32 = 0,
        sums_at: u32 = 0,
        /// The columns before it have their sums, but for what a transform still to come adds.
        settled: u32 = 0,

        fn firstOf(column: u32, frames: units.Frames) units.Frames {
            return @intCast(@as(u128, column) * frames / columns);
        }

        /// The column that `frame` is in, from `from`, the one of a frame before it.
        fn columnOf(from: u32, frame: units.Frames, frames: units.Frames) u32 {
            var column = from;
            while (frame >= firstOf(column + 1, frames)) column += 1;
            return column;
        }

        fn take(self: *Self, first: units.Frames, run: []const [2]f32, frames: units.Frames) void {
            var at: usize = 0;
            while (at < run.len) {
                self.peak_at = columnOf(self.peak_at, first + at, frames);
                const to: usize = @intCast(@min(firstOf(self.peak_at + 1, frames) - first, run.len));
                self.peaks[self.peak_at] = @max(self.peaks[self.peak_at], level(run[at..to]));
                at = to;
            }
        }

        /// The sums of the transform for `frame`, and of the one before it, for `before`.
        fn add(self: *Self, frame: units.Frames, sums: Sums, before: units.Frames, previous: Sums, frames: units.Frames) void {
            self.sums_at = columnOf(self.sums_at, frame, frames);
            self.sums[self.sums_at].add(sums);
            self.known.set(self.sums_at);
            // the columns whose middle is passed, and which have no transform in them
            while (self.settled < columns) : (self.settled += 1) {
                const twice_middle = @as(u128, firstOf(self.settled, frames)) + firstOf(self.settled + 1, frames);
                if (twice_middle > @as(u128, frame) * 2) break;
                if (self.known.isSet(self.settled)) continue;
                const nearer_before = twice_middle - @as(u128, before) * 2 <= @as(u128, frame) * 2 - twice_middle;
                self.sums[self.settled] = if (nearer_before) previous else sums;
                self.known.set(self.settled);
            }
        }

        fn end(self: *Self, last: Sums, frames: units.Frames, out: *[columns]Tinted) void {
            for (out, self.peaks, &self.sums, 0..) |*o, peak, *sums, c| {
                const column: u32 = @intCast(c);
                // one of no frame has no sound
                if (firstOf(column, frames) == firstOf(column + 1, frames)) sums.* = .{} else if (!self.known.isSet(column)) sums.* = last;
                o.* = .{ .peak = peak, .value = sums.value() };
            }
        }
    };
}

/// Both pictures of a track being made. A value of about 160 KB, for the caller to keep.
pub const Pictures = struct {
    rate_hz: u32,
    /// The track's frames, and how many have been taken.
    frames: units.Frames,
    at: units.Frames,
    /// The next transform's number, and the frame it is for.
    number: u32,
    next: units.Frames,
    /// The transform before it: its frame and its sums.
    before: units.Frames,
    previous: Sums,
    /// The last of the frames taken, each at its number's place.
    recent: [spectral.points_most][2]f32,
    transform: spectral.Transform,
    whole: Picture(constants.waveform.overview_columns),
    small: Picture(constants.waveform.small_columns),

    /// A track of `frames` frames at `rate_hz`, from its start. False for a rate that has no
    /// transform: nothing is begun.
    pub fn begin(self: *Pictures, rate_hz: u32, frames: units.Frames) bool {
        if (spectral.pointsOf(rate_hz) == null) return false;
        self.rate_hz = rate_hz;
        self.frames = frames;
        self.at = 0;
        self.before = 0;
        self.previous = .{};
        self.recent = @splat(.{ 0, 0 });
        self.transform.begin(rate_hz);
        self.number = 0;
        // at a rate so low that no bin counts there is no transform to come
        self.next = if (self.transform.bins == 0) frames else 0;
        self.whole = .{};
        self.small = .{};
        return true;
    }

    /// The track's next frames, no more in all than it was begun with.
    pub fn take(self: *Pictures, run: []const [2]f32) void {
        std.debug.assert(run.len <= self.frames - self.at);
        self.whole.take(self.at, run, self.frames);
        self.small.take(self.at, run, self.frames);
        self.hear(run);
    }

    /// Every frame it was begun with has been taken: the pictures.
    pub fn end(self: *Pictures, whole: *[constants.waveform.overview_columns]Tinted, small: *[constants.waveform.small_columns]Tinted) void {
        std.debug.assert(self.at == self.frames);
        // past the track's end is silence
        const silence: [256][2]f32 = @splat(.{ 0, 0 });
        while (self.next < self.frames) self.hear(&silence);
        self.whole.end(self.previous, self.frames, whole);
        self.small.end(self.previous, self.frames, small);
    }

    /// The frames kept, and each transform made whose last frame is among them.
    fn hear(self: *Pictures, run: []const [2]f32) void {
        var rest = run;
        while (rest.len != 0) {
            const wanted = self.next + self.transform.points / 2;
            const at: usize = @intCast(self.at % spectral.points_most);
            const n: usize = @intCast(@min(rest.len, spectral.points_most - at, if (self.next < self.frames) wanted - self.at else rest.len));
            @memcpy(self.recent[at..][0..n], rest[0..n]);
            self.at += n;
            rest = rest[n..];
            if (self.at == wanted and self.next < self.frames) self.turn();
        }
    }

    /// The transform for frame `next`, whose last frame was just taken.
    fn turn(self: *Pictures) void {
        const points = self.transform.points;
        // before the track's start the frames kept are the silence they began as
        const from: usize = @intCast((self.at + spectral.points_most - points) % spectral.points_most);
        const early = self.recent[from..@min(from + points, spectral.points_most)];
        const sums = self.transform.sums(early, self.recent[0 .. points - early.len]);
        self.whole.add(self.next, sums, self.before, self.previous, self.frames);
        self.small.add(self.next, sums, self.before, self.previous, self.frames);
        self.before = self.next;
        self.previous = sums;
        self.number += 1;
        self.next = model.waveform.rowFrame(self.number, self.rate_hz, constants.waveform.spectral.per_second);
    }
};

const testing = std.testing;
const whole_columns = constants.waveform.overview_columns;
const small_columns = constants.waveform.small_columns;

/// The sound of tools/spectral_vectors.py, which states it, from its start.
const Made = struct {
    state: u32 = 1,
    at: u32 = 0,
    rate: u32,

    fn next(self: *Made) [2]f32 {
        const i = self.at;
        self.at += 1;
        self.state = (self.state *% 1_103_515_245 +% 12_345) & 0x7fff_ffff;
        const noise = @as(i32, @intCast(self.state >> 16)) - 16_384;
        const low: i32 = if ((i * 120 / self.rate) % 2 == 0) 12_000 else -12_000;
        const pair: [2]i32 = switch ((i * 10 / self.rate) % 5) {
            0 => .{ low, 0 },
            1 => .{ noise, noise },
            2 => .{ 0, 0 },
            3 => .{ 0, if ((i * 5_000 / self.rate) % 2 == 0) 9_000 else -9_000 },
            else => @splat(low + @divFloor(noise, 16)),
        };
        return .{ @as(f32, @floatFromInt(pair[0])) / 32_768, @as(f32, @floatFromInt(pair[1])) / 32_768 };
    }
};

/// The two pictures, the larger first.
const Both = [whole_columns + small_columns]Tinted;

/// The pictures of `frames` frames that `source` gives, taken in runs of `run`.
fn picturesOf(source: anytype, rate: u32, frames: u32, run: usize) !Both {
    const pictures = try testing.allocator.create(Pictures);
    defer testing.allocator.destroy(pictures);
    try testing.expect(pictures.begin(rate, frames));
    var room: [20_000][2]f32 = undefined;
    var left: usize = frames;
    while (left != 0) {
        const some = room[0..@min(left, run)];
        for (some) |*f| f.* = source.next();
        pictures.take(some);
        left -= some.len;
    }
    var out: Both = undefined;
    pictures.end(out[0..whole_columns], out[whole_columns..]);
    return out;
}

test "the pictures of a made sound are a second implementation's, and the same to the byte however it is cut" {
    var lines = std.mem.tokenizeScalar(u8, @embedFile("testdata/spectral.txt"), '\n');
    var checked: u32 = 0;
    while (lines.next()) |line| {
        if (line[0] == '#') continue;
        var words = std.mem.tokenizeScalar(u8, line, ' ');
        const rate = try std.fmt.parseInt(u32, words.next().?, 10);
        const frames = try std.fmt.parseInt(u32, words.next().?, 10);
        var wanted: Both = undefined;
        _ = try std.fmt.hexToBytes(std.mem.asBytes(&wanted), words.next().?);
        var first: ?Both = null;
        for ([_]usize{ 4096, 1, 997, 20_000 }) |run| {
            var made: Made = .{ .rate = rate };
            const got = try picturesOf(&made, rate, frames, run);
            if (first) |f| try testing.expectEqualSlices(u8, std.mem.asBytes(&f), std.mem.asBytes(&got)) else first = got;
        }
        for (first.?, wanted) |got, want| {
            try testing.expectEqual(want.peak, got.peak);
            // either side may round a value on a half its own way
            try testing.expect(@abs(@as(i16, want.value) - got.value) <= 1);
            try testing.expectEqual(want.value == 0, got.value == 0);
        }
        checked += 1;
    }
    try testing.expectEqual(@as(u32, 8), checked);
}

/// A tone, or the sum of two.
const Tone = struct {
    at: u32 = 0,
    rate: f64,
    hz: [2]f64,
    size: [2]f64,

    fn next(self: *Tone) [2]f32 {
        const t = @as(f64, @floatFromInt(self.at)) / self.rate;
        self.at += 1;
        var sum: f64 = 0;
        for (self.hz, self.size) |hz, size| sum += size * @sin(2 * std.math.pi * hz * t);
        return @splat(@floatCast(sum));
    }
};

test "a tone's value is its own place on the scale, at every rate and at any loudness" {
    for ([_]u32{ 32_000, 44_100, 48_000, 96_000, 192_000 }) |rate| {
        for ([_]f64{ 100, 1_000, 10_000 }) |hz| {
            for ([_]f64{ 1, 0.01 }) |size| {
                var tone: Tone = .{ .rate = @floatFromInt(rate), .hz = .{ hz, 0 }, .size = .{ size, 0 } };
                const got = try picturesOf(&tone, rate, rate, 4096);
                const place = 1 + 254 * @log2(hz / 40) / @log2(400.0);
                // away from the track's ends, which are a click
                for (got[whole_columns..][10..86]) |column| try testing.expectApproxEqAbs(place, @as(f64, @floatFromInt(column.value)), 2);
            }
        }
    }
}

test "a loud low sound beside a quiet high one comes out low, and the other way round high" {
    const rate = 44_100;
    var low: Tone = .{ .rate = rate, .hz = .{ 60, 8_000 }, .size = .{ 0.9, 0.02 } };
    for ((try picturesOf(&low, rate, rate, 4096))[whole_columns..][10..86]) |column| try testing.expect(column.value < 40);
    var high: Tone = .{ .rate = rate, .hz = .{ 60, 8_000 }, .size = .{ 0.02, 0.9 } };
    for ((try picturesOf(&high, rate, rate, 4096))[whole_columns..][10..86]) |column| try testing.expect(column.value > 200);
}

/// The frames of a slice.
const Given = struct {
    frames: []const [2]f32,
    at: usize = 0,

    fn next(self: *Given) [2]f32 {
        defer self.at += 1;
        return self.frames[self.at];
    }
};

test "a click at either end of a column is that column's alone, and the small picture's peaks are the greatest of what they span" {
    const frames = whole_columns * 50;
    const sound = try testing.allocator.create([frames][2]f32);
    defer testing.allocator.destroy(sound);
    for ([_]u32{ 700 * 50, 700 * 50 + 49 }) |at| {
        sound.* = @splat(.{ 0, 0 });
        sound[at] = .{ 0, -0.5 };
        var given: Given = .{ .frames = sound };
        const got = try picturesOf(&given, 44_100, frames, 333);
        for (got[0..whole_columns], 0..) |column, c| try testing.expectEqual(@as(u8, if (c == 700) 128 else 0), column.peak);
        for (got[whole_columns..], 0..) |column, c| try testing.expectEqual(@as(u8, if (c == 700 * small_columns / whole_columns) 128 else 0), column.peak);
    }
}

test "a column has no value for silence, for a sound that never swings, and with no frame; a track of no frames has none" {
    var silence: Tone = .{ .rate = 44_100, .hz = .{ 0, 0 }, .size = .{ 0, 0 } };
    for (try picturesOf(&silence, 44_100, 44_100, 4096)) |column| try testing.expectEqual(Tinted{ .peak = 0, .value = 0 }, column);
    const still: [44_100][2]f32 = @splat(.{ 0.5, 0.5 });
    var given: Given = .{ .frames = &still };
    // all but where it begins and ends, which are clicks
    for ((try picturesOf(&given, 44_100, still.len, 4096))[whole_columns..][10..86]) |column| try testing.expectEqual(Tinted{ .peak = 128, .value = 0 }, column);
    var few: Tone = .{ .rate = 44_100, .hz = .{ 3_000, 0 }, .size = .{ 1, 0 } };
    const short = try picturesOf(&few, 44_100, 50, 7);
    var with: u32 = 0;
    for (short[0..whole_columns]) |column| with += @intFromBool(column.value != 0);
    try testing.expectEqual(@as(u32, 50), with);
    for (try picturesOf(&few, 44_100, 0, 1)) |column| try testing.expectEqual(Tinted{ .peak = 0, .value = 0 }, column);
}

test "a sample that is not a number, or far past full scale, leaves the values after it as they would be" {
    const rate = 44_100;
    var sound: [rate][2]f32 = undefined;
    var tone: Tone = .{ .rate = rate, .hz = .{ 1_000, 0 }, .size = .{ 0.5, 0 } };
    for (&sound) |*f| f.* = tone.next();
    var given: Given = .{ .frames = &sound };
    const good = try picturesOf(&given, rate, rate, 4096);
    sound[20_000] = .{ std.math.nan(f32), std.math.inf(f32) };
    sound[20_001] = .{ -std.math.inf(f32), std.math.floatMax(f32) };
    given = .{ .frames = &sound };
    const bad = try picturesOf(&given, rate, rate, 4096);
    const at = 20_000 * small_columns / rate;
    for (good[whole_columns..], bad[whole_columns..], 0..) |a, b, c| {
        try testing.expect(b.value != 0);
        if (c + 4 < at or c > at + 4) try testing.expectEqual(a, b);
    }
}

test "a column with no transform in it has those of the nearest, and of two as near the earlier" {
    const a: Sums = .{ .weight = 1 };
    const b: Sums = .{ .weight = 2 };
    // columns of 10 frames: 15 is the middle of the second, as far from 5 as from 25
    for ([_]units.Frames{ 24, 25, 26 }, [_]Sums{ b, a, a }) |second, want| {
        var picture: Picture(4) = .{};
        picture.add(5, a, 0, .{}, 40);
        picture.add(second, b, 5, a, 40);
        try testing.expectEqual(want, picture.sums[1]);
    }
}

test "a transform is of the frames from half its points before its own, with silence past the track's ends" {
    const points = 2048;
    const pictures = try testing.allocator.create(Pictures);
    defer testing.allocator.destroy(pictures);
    const transform = try testing.allocator.create(spectral.Transform);
    defer testing.allocator.destroy(transform);
    transform.begin(44_100);
    for ([_]u32{ 300, 10_000 }) |frames| {
        var made: Made = .{ .rate = 44_100 };
        // noise alone, so that one frame off is another sum
        for (0..4_410) |_| _ = made.next();
        var sound: [points / 2 + 10_000 + points][2]f32 = @splat(.{ 0, 0 });
        for (sound[points / 2 ..][0..frames]) |*f| f.* = made.next();
        try testing.expect(pictures.begin(44_100, frames));
        pictures.take(sound[points / 2 ..][0..frames]);
        var out: Both = undefined;
        pictures.end(out[0..whole_columns], out[whole_columns..]);
        const last: usize = @intCast(pictures.before);
        try testing.expectEqual(@as(usize, (frames - 1) / 441 * 441), last);
        try testing.expectEqual(transform.sums(sound[last..][0..points], &.{}), pictures.previous);
    }
}

test "a rate with no transform begins nothing; a low one, and a long track, do" {
    const pictures = try testing.allocator.create(Pictures);
    defer testing.allocator.destroy(pictures);
    for ([_]u32{ 0, 192_001 }) |rate| try testing.expect(!pictures.begin(rate, 100));
    for ([_]u32{ 1, 79, 8_000, 48_001 }) |rate| {
        var made: Made = .{ .rate = rate };
        for ((try picturesOf(&made, rate, 300, 300))[whole_columns..]) |column| if (rate == 1) try testing.expectEqual(@as(u8, 0), column.value);
    }
    // none is made where no bin counts, and at the next rate one each 10 ms, as at any
    for ([_]u32{ 1, 80, 81 }, [_]u32{ 0, 0, 4_096 * 100 / 81 + 1 }) |rate, transforms| {
        try testing.expect(pictures.begin(rate, 4_096));
        pictures.take(&@as([4_096][2]f32, @splat(.{ 0.1, 0.1 })));
        var out: Both = undefined;
        pictures.end(out[0..whole_columns], out[whole_columns..]);
        try testing.expectEqual(transforms, pictures.number);
    }
    // a day at the highest rate: no frame's place passes what it is held in
    try testing.expect(pictures.begin(192_000, 24 * 3_600 * 192_000));
    pictures.take(&@as([10_000][2]f32, @splat(.{ 0.1, 0.1 })));
}
