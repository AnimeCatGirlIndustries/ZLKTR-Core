//! Where a sound lies between low and high: a transform's power weighed and summed, and the
//! one byte that the sums of a run of transforms come to. docs/spec/waveform.md, The spectral
//! value.
const std = @import("std");
const constants = @import("../constants.zig");

const spectral = constants.waveform.spectral;

/// The sums of any number of transforms: whole numbers, so that they come to the same in any
/// order and however they are put together.
pub const Sums = struct {
    /// The weights of the bins, in `unit`s.
    weight: u64 = 0,
    /// The weights, each × its bin's place.
    place: u64 = 0,

    /// What a power of 1 is: a tone at full scale in one channel.
    const unit: f32 = 1 << 36;

    pub fn add(self: *Sums, other: Sums) void {
        self.weight +|= other.weight;
        self.place +|= other.place;
    }

    /// The mean place as a byte, 1 for the lowest to 255 for the highest; 0 with no weight.
    pub fn value(self: Sums) u8 {
        if (self.weight == 0) return 0;
        const twice = @as(u128, self.weight) * 2;
        return @intCast(1 + (@as(u128, @min(self.place, self.weight)) * 2 * 254 + self.weight) / twice);
    }
};

/// The most points of a transform.
pub const points_most = spectral.transforms[spectral.transforms.len - 1].points;

/// A transform's points at a rate; null for a rate that has none.
pub fn pointsOf(rate_hz: u32) ?u32 {
    if (rate_hz == 0) return null;
    for (spectral.transforms) |t| if (rate_hz <= t.rate_most_hz) return t.points;
    return null;
}

/// A Fourier transform of a sound's two channels at once, and the sums of its power. It holds
/// its room: a value for the caller to keep, one a thread.
pub const Transform = struct {
    points: u32,
    /// The bins that count, from `first`, and each one's weight and place.
    first: u32,
    bins: u32,
    weights: [bins_most]f32,
    places: [bins_most]f32,
    re: [points_most]f32,
    im: [points_most]f32,

    /// The most bins under the highest frequency that counts: at the lowest rate of 4,096 points.
    const bins_most = spectral.high_hz * spectral.transforms[1].points / (spectral.transforms[0].rate_most_hz + 1) + 1;

    /// Ready for a track of `rate_hz`, which has points (`pointsOf`).
    pub fn begin(self: *Transform, rate_hz: u32) void {
        const points = pointsOf(rate_hz).?;
        self.points = points;
        // a bin's frequency is its number × the rate / the points
        self.first = std.math.divCeil(u32, spectral.low_hz * points, rate_hz) catch unreachable;
        const past_high = std.math.divCeil(u32, spectral.high_hz * points, rate_hz) catch unreachable;
        self.bins = @min(past_high, points / 2) -| self.first;
        for (self.weights[0..self.bins], self.places[0..self.bins], self.first..) |*weight, *place, bin| {
            const hz = @as(f64, @floatFromInt(bin)) * @as(f64, @floatFromInt(rate_hz)) / @as(f64, @floatFromInt(points));
            weight.* = @floatCast(std.math.pow(f64, hz / 1000, spectral.weight));
            place.* = @floatCast(@log2(hz / spectral.low_hz) / @log2(@as(f64, spectral.high_hz) / spectral.low_hz));
        }
    }

    /// The sums of the sound around a frame: `frames` are the `points` of them from half the
    /// points before it, in two runs, one after the other. A sample that is not a number counts
    /// as 0, and one past 8 times full scale as that, as in the bands.
    pub fn sums(self: *Transform, early: []const [2]f32, late: []const [2]f32) Sums {
        std.debug.assert(early.len + late.len == self.points);
        // a rate so low that no bin counts
        if (self.bins == 0) return .{};
        const shift: u5 = @intCast(@as(u32, 32) - std.math.log2_int(u32, self.points));
        const step = points_most / self.points;
        for ([_][]const [2]f32{ early, late }, [_]usize{ 0, early.len }) |run, from| {
            for (run, from..) |frame, n| {
                const to = @bitReverse(@as(u32, @intCast(n))) >> shift;
                self.re[to] = bounded(frame[0]) * window[n * step];
                self.im[to] = bounded(frame[1]) * window[n * step];
            }
        }
        var half: u32 = 1;
        while (half < self.points) : (half *= 2) self.stage(half);

        // Left and right went in as one complex sound, so bin b and the one as far from the other
        // end have between them twice both channels' power
        const n: f32 = @floatFromInt(self.points);
        const scale = 1.0 / (2 * (n / 4) * (n / 4) * 1.5);
        var weight: f32 = 0;
        var place: f32 = 0;
        for (self.weights[0..self.bins], self.places[0..self.bins], self.first..) |w, p, bin| {
            const other = self.points - bin;
            const power = self.re[bin] * self.re[bin] + self.im[bin] * self.im[bin] + self.re[other] * self.re[other] + self.im[other] * self.im[other];
            const weighed = power * scale * w;
            weight += weighed;
            place += weighed * p;
        }
        return .{ .weight = @intFromFloat(@round(weight * Sums.unit)), .place = @intFromFloat(@round(place * Sums.unit)) };
    }

    /// One pass of the transform: each pair of `half` points put together.
    fn stage(self: *Transform, half: u32) void {
        if (half < 8) return self.pairs(1, half);
        self.pairs(8, half);
    }

    inline fn pairs(self: *Transform, comptime wide: u32, half: u32) void {
        const V = @Vector(wide, f32);
        var at: u32 = 0;
        while (at < self.points) : (at += 2 * half) {
            var i: u32 = 0;
            while (i < half) : (i += wide) {
                const c: V = turns.re[half + i ..][0..wide].*;
                const s: V = turns.im[half + i ..][0..wide].*;
                const a_re: V = self.re[at + i ..][0..wide].*;
                const a_im: V = self.im[at + i ..][0..wide].*;
                const b_re: V = self.re[at + half + i ..][0..wide].*;
                const b_im: V = self.im[at + half + i ..][0..wide].*;
                const t_re = b_re * c - b_im * s;
                const t_im = b_re * s + b_im * c;
                self.re[at + i ..][0..wide].* = a_re + t_re;
                self.im[at + i ..][0..wide].* = a_im + t_im;
                self.re[at + half + i ..][0..wide].* = a_re - t_re;
                self.im[at + half + i ..][0..wide].* = a_im - t_im;
            }
        }
    }
};

fn bounded(sample: f32) f32 {
    return if (sample == sample) std.math.clamp(sample, -8, 8) else 0;
}

/// The window of the most points; one of fewer takes every second, or fourth, of it.
const window: [points_most]f32 = made: {
    @setEvalBranchQuota(points_most * 4);
    var w: [points_most]f32 = undefined;
    for (&w, 0..) |*v, n| v.* = @floatCast(0.5 - 0.5 * @cos(2 * std.math.pi * @as(f64, n) / points_most));
    break :made w;
};

/// The turns of every pass: those of `half` points lie from `half`, turn i being i / (2 half) of a
/// whole one, backwards.
const Turns = struct { re: [points_most]f32, im: [points_most]f32 };
const turns: Turns = made: {
    @setEvalBranchQuota(points_most * 8);
    var re: [points_most]f32 = @splat(0);
    var im: [points_most]f32 = @splat(0);
    var half = 1;
    while (half < points_most) : (half *= 2) {
        for (0..half) |i| {
            const angle = -std.math.pi * @as(f64, i) / @as(f64, half);
            re[half + i] = @floatCast(@cos(angle));
            im[half + i] = @floatCast(@sin(angle));
        }
    }
    break :made .{ .re = re, .im = im };
};

const testing = std.testing;

test "the sums of parts are those of the whole in any order, and the value is their mean, a half going up" {
    const parts = [_]Sums{ .{ .weight = 3, .place = 1 }, .{ .weight = 1 << 40, .place = 1 << 39 }, .{}, .{ .weight = 77, .place = 76 } };
    var on: Sums = .{};
    for (parts) |p| on.add(p);
    var back: Sums = .{};
    for (0..parts.len) |i| back.add(parts[parts.len - 1 - i]);
    try testing.expectEqual(on, back);
    try testing.expectEqual(@as(u8, 0), (Sums{}).value());
    try testing.expectEqual(@as(u8, 1), (Sums{ .weight = 5 }).value());
    try testing.expectEqual(@as(u8, 255), (Sums{ .weight = 5, .place = 5 }).value());
    try testing.expectEqual(@as(u8, 128), (Sums{ .weight = 2, .place = 1 }).value());
    // 254 × 1 / 508 is a half
    try testing.expectEqual(@as(u8, 2), (Sums{ .weight = 508, .place = 1 }).value());
    try testing.expectEqual(@as(u8, 1), (Sums{ .weight = 509, .place = 1 }).value());
    const full: Sums = .{ .weight = std.math.maxInt(u64), .place = std.math.maxInt(u64) };
    try testing.expectEqual(@as(u8, 255), full.value());
    var past = full;
    past.add(full);
    try testing.expectEqual(full, past);
}

test "a tone at full scale in one channel has a power of 1, at each count of points" {
    const transform = try testing.allocator.create(Transform);
    defer testing.allocator.destroy(transform);
    for ([_]u32{ 44_100, 96_000, 192_000 }) |rate| {
        transform.begin(rate);
        // on a bin, near 1,000 Hz, where the weight is near 1
        const bin = 1_000 * transform.points / rate;
        const hz = @as(f64, @floatFromInt(bin * rate)) / @as(f64, @floatFromInt(transform.points));
        var frames: [points_most][2]f32 = @splat(.{ 0, 0 });
        for (frames[0..transform.points], 0..) |*f, n| f[1] = @floatCast(@sin(2 * std.math.pi * hz * @as(f64, @floatFromInt(n)) / @as(f64, @floatFromInt(rate))));
        const got = transform.sums(frames[0..1000], frames[1000..transform.points]);
        try testing.expectApproxEqAbs(std.math.pow(f64, hz / 1000, spectral.weight), @as(f64, @floatFromInt(got.weight)) / Sums.unit, 0.001);
    }
}

test "a tone 104 dB under full scale has a weight, and one 120 dB under has none" {
    const transform = try testing.allocator.create(Transform);
    defer testing.allocator.destroy(transform);
    transform.begin(44_100);
    for ([_]f64{ 104, 120 }, [_]u64{ 3, 0 }) |under, weight| {
        var frames: [2048][2]f32 = undefined;
        // on bin 46, 990.5 Hz
        for (&frames, 0..) |*f, n| f.* = .{ @floatCast(std.math.pow(f64, 10, -under / 20) * @sin(2 * std.math.pi * 46 * @as(f64, @floatFromInt(n)) / 2048)), 0 };
        try testing.expectEqual(weight, transform.sums(&frames, &.{}).weight);
    }
}

test "the points for a rate, the bins that count at it, and the window" {
    for ([_]u32{ 1, 48_000, 48_001, 96_000, 96_001, 192_000 }, [_]u32{ 2048, 2048, 4096, 4096, 8192, 8192 }) |rate, points| try testing.expectEqual(points, pointsOf(rate).?);
    for ([_]u32{ 0, 192_001 }) |rate| try testing.expectEqual(null, pointsOf(rate));
    const transform = try testing.allocator.create(Transform);
    defer testing.allocator.destroy(transform);
    // bin 2 is on 40 Hz, and counts
    transform.begin(40_960);
    try testing.expectEqual(@as(u32, 2), transform.first);
    try testing.expectEqual(@as(f32, 0), transform.places[0]);
    // bin 1,024 is on 16 kHz, and does not; nor does one on half the rate
    for ([_]u32{ 64_000, 32_000, 8_000 }) |rate| {
        transform.begin(rate);
        try testing.expectEqual(@as(u32, 1024), transform.first + transform.bins);
    }
    // none under half the rate
    transform.begin(80);
    try testing.expectEqual(@as(u32, 0), transform.bins);
    try testing.expectEqual(@as(f32, 0), window[0]);
    try testing.expectEqual(@as(f32, 1), window[points_most / 2]);
}

test "a sample past 8 times full scale counts as that, and one that is not a number as 0" {
    const inf = std.math.inf(f32);
    for ([_]f32{ 7.5, -7.5, 8.5, -inf, std.math.nan(f32) }, [_]f32{ 7.5, -7.5, 8, -8, 0 }) |sample, counts| try testing.expectEqual(counts, bounded(sample));
}
