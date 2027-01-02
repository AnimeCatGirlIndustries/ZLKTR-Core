//! A ring cut into equal segments, and what goes with it: the ticks outside it and the dark
//! edge round it all. What of a pixel each covers, in integers. docs/spec/draw.md, A ring.
//!
//! Every measure is in 48ths of the square it is drawn in, so a ring is one shape at any
//! size. The first segment begins at twelve o'clock and the rest follow clockwise. Each
//! call is a constant amount of work for a ring of so many segments.
const std = @import("std");
const constants = @import("../constants.zig");

/// 48ths of the square's side: the ring's outside and its hole as radii, where its outer
/// quarter begins, the ticks' outer end, the gap between two segments and a tick's width,
/// and how far the edge reaches past what it is round and over how much it goes out.
const across = 48;
const outer = 18;
const hole = 10;
const rim = outer - (outer - hole) / 4;
const tick_end = 21;
const gap = 2;
const tick_width = 2;
const edge_reach = 3;
const edge_soft = 2;

/// What of a ring a command draws.
pub const Part = enum(u3) {
    /// Segments, whole.
    segments,
    /// The outer quarter of segments, and what is left of them without it.
    rim,
    within,
    /// A tick outside the ring where each of these segments begins.
    ticks,
    /// The edge round the whole ring and these ticks: their shape grown and softened.
    edge,
};

pub const Ring = struct {
    /// The most segments one is cut into.
    pub const max = constants.signature.max_count;

    /// How many segments the ring is cut into, 1 to `max`. One is a ring not cut.
    count: u8,
    part: Part,
    /// Which of them are drawn, or have a tick: bit 0 the first.
    which: u32,
};

/// A distance of 48ths of `side`, in 256ths of a pixel.
fn reach(side: u16, of: i32) i32 {
    return @divTrunc(@as(i32, side) * 256 * of, across);
}

/// How much of the pixel at `x`, `y` of a square `side` wide is covered, of 255: by how far
/// its middle is inside the shape, half at the shape's line.
pub fn cover(ring: Ring, side: u16, x: u16, y: u16) u8 {
    std.debug.assert(ring.count >= 1 and ring.count <= Ring.max);
    const px = (2 * @as(i32, x) + 1 - side) * 128;
    const py = (2 * @as(i32, y) + 1 - side) * 128;
    const r: i32 = @intCast(std.math.sqrt(@as(u64, @intCast(@as(i64, px) * px + @as(i64, py) * py))));
    var in: i32 = switch (ring.part) {
        .segments, .edge => @min(reach(side, outer) - r, r - reach(side, hole)),
        .rim => @min(reach(side, outer) - r, r - reach(side, rim)),
        .within => @min(reach(side, rim) - r, r - reach(side, hole)),
        .ticks => std.math.minInt(i32) / 2,
    };
    switch (ring.part) {
        .segments, .rim, .within => in = @min(in, inSegments(ring, side, px, py)),
        .ticks, .edge => in = @max(in, inTicks(ring, side, px, py)),
    }
    const share = if (ring.part == .edge)
        @divTrunc((in + reach(side, edge_reach)) * 256, reach(side, edge_soft))
    else
        in + 128;
    return @intCast((std.math.clamp(share, 0, 256) * 255 + 128) >> 8);
}

/// How far inside the nearest of the ring's segments a place is, by their sides alone.
fn inSegments(ring: Ring, side: u16, px: i32, py: i32) i32 {
    if (ring.count == 1) return if (ring.which & 1 != 0) std.math.maxInt(i32) else std.math.minInt(i32);
    var most: i32 = std.math.minInt(i32);
    for (0..ring.count) |k| {
        if (ring.which >> @intCast(k) & 1 == 0) continue;
        const from = Ray.of(ring.count, k).past(px, py);
        const to = -Ray.of(ring.count, (k + 1) % ring.count).past(px, py);
        most = @max(most, @min(from, to) - @divTrunc(reach(side, gap), 2));
    }
    return most;
}

/// How far inside the nearest of the ticks a place is.
fn inTicks(ring: Ring, side: u16, px: i32, py: i32) i32 {
    var most: i32 = std.math.minInt(i32) / 2;
    for (0..ring.count) |k| {
        if (ring.which >> @intCast(k) & 1 == 0) continue;
        const ray = Ray.of(ring.count, k);
        const out = ray.along(px, py);
        const wide = @divTrunc(reach(side, tick_width), 2) - @as(i32, @intCast(@abs(ray.past(px, py))));
        most = @max(most, @min(wide, out - reach(side, outer), reach(side, tick_end) - out));
    }
    return most;
}

/// A line from the ring's middle outwards, as its direction in 2^-14.
const Ray = struct {
    x: i16,
    y: i16,

    /// Where segment `k` of `count` begins.
    fn of(count: u8, k: usize) Ray {
        return table[count - 1][k];
    }

    /// How far past it, clockwise, a place is, and how far out along it.
    fn past(self: Ray, px: i32, py: i32) i32 {
        return @intCast((@as(i64, self.x) * py - @as(i64, self.y) * px) >> 14);
    }
    fn along(self: Ray, px: i32, py: i32) i32 {
        return @intCast((@as(i64, self.x) * px + @as(i64, self.y) * py) >> 14);
    }

    const table: [Ring.max][Ring.max]Ray = made: {
        @setEvalBranchQuota(20_000);
        var t: [Ring.max][Ring.max]Ray = @splat(@splat(.{ .x = 0, .y = -(1 << 14) }));
        for (&t, 1..) |*rays, count| {
            for (rays[0..count], 0..) |*ray, k| {
                const turn = 2.0 * std.math.pi * @as(comptime_float, k) / @as(comptime_float, count);
                ray.* = .{ .x = @round(@sin(turn) * (1 << 14)), .y = @round(-@cos(turn) * (1 << 14)) };
            }
        }
        break :made t;
    };
};

const testing = std.testing;

test "what each part of a ring covers, against values worked in floats apart from this" {
    // count part which side x y cover, made by tools/ring_vectors.py
    var lines = std.mem.tokenizeScalar(u8, @embedFile("../testdata/ring.txt"), '\n');
    var n: usize = 0;
    var partly: usize = 0;
    while (lines.next()) |line| {
        if (line[0] == '#') continue;
        var of = std.mem.tokenizeScalar(u8, line, ' ');
        const count = try std.fmt.parseInt(u8, of.next().?, 10);
        const part = std.meta.stringToEnum(Part, of.next().?).?;
        const which = try std.fmt.parseInt(u32, of.next().?, 10);
        const side = try std.fmt.parseInt(u16, of.next().?, 10);
        const x = try std.fmt.parseInt(u16, of.next().?, 10);
        const y = try std.fmt.parseInt(u16, of.next().?, 10);
        const expected = try std.fmt.parseInt(i32, of.next().?, 10);
        const got: i32 = cover(.{ .count = count, .part = part, .which = which }, side, x, y);
        // a 256th of a pixel's rounding each way, in as many as three places
        testing.expect(@abs(got - expected) <= 3) catch |err| {
            std.debug.print("{s}: {d}\n", .{ line, got });
            return err;
        };
        n += 1;
        if (expected > 0 and expected < 255) partly += 1;
    }
    try testing.expect(n >= 300 and partly >= 100);
}

/// How much a ring covers of its square, in whole pixels' 255ths.
fn sum(ring: Ring, side: u16) u64 {
    var s: u64 = 0;
    for (0..side) |y| for (0..side) |x| {
        s += cover(ring, side, @intCast(x), @intCast(y));
    };
    return s;
}

test "every segment of a ring is as large as the next, and none reaches into another" {
    for ([_]u8{ 2, 3, 4, 6, 7, 12 }) |count| {
        const all = sum(.{ .count = count, .part = .segments, .which = std.math.maxInt(u32) }, 48);
        var apart: u64 = 0;
        for (0..count) |k| {
            const one = sum(.{ .count = count, .part = .segments, .which = @as(u32, 1) << @intCast(k) }, 48);
            apart += one;
            try testing.expect(@abs(@as(i64, @intCast(one * count)) - @as(i64, @intCast(all))) * 50 < all);
        }
        try testing.expect(apart >= all and (apart - all) * 100 < all);
    }
}

test "the first segment is right of twelve o'clock and the rest go round clockwise" {
    // the middle of each quarter, in a square of 48: upper right, lower right, lower left, upper left
    const places = [4][2]u16{ .{ 33, 14 }, .{ 33, 33 }, .{ 14, 33 }, .{ 14, 14 } };
    for (0..4) |k| {
        for (places, 0..) |p, at| {
            const c = cover(.{ .count = 4, .part = .segments, .which = @as(u32, 1) << @intCast(k) }, 48, p[0], p[1]);
            try testing.expectEqual(@as(u8, if (at == k) 255 else 0), c);
        }
    }
}

test "a ring not cut has no gap, one of no segments is nothing, and a far segment's bit is no error" {
    for (0..48) |y| for (0..48) |x| {
        const at = .{ @as(u16, 48), @as(u16, @intCast(x)), @as(u16, @intCast(y)) };
        try testing.expectEqual(@as(u8, 0), @call(.auto, cover, .{Ring{ .count = 5, .part = .segments, .which = 0 }} ++ at));
        try testing.expectEqual(@as(u8, 0), @call(.auto, cover, .{Ring{ .count = 5, .part = .ticks, .which = 1 << 5 }} ++ at));
        // above the middle, where a cut ring has its first gap
        if (x == 23 and y >= 7 and y < 13) try testing.expectEqual(@as(u8, 255), @call(.auto, cover, .{Ring{ .count = 1, .part = .segments, .which = 1 }} ++ at));
    };
}

test "the outer quarter and what is within it are the segment, and the edge is under all of it" {
    const whole = sum(.{ .count = 6, .part = .segments, .which = 1 }, 96);
    const parts = sum(.{ .count = 6, .part = .rim, .which = 1 }, 96) + sum(.{ .count = 6, .part = .within, .which = 1 }, 96);
    try testing.expect(@abs(@as(i64, @intCast(whole)) - @as(i64, @intCast(parts))) * 100 < whole);
    for (0..48) |y| for (0..48) |x| {
        const at = .{ @as(u16, 48), @as(u16, @intCast(x)), @as(u16, @intCast(y)) };
        const edge = @call(.auto, cover, .{Ring{ .count = 6, .part = .edge, .which = 0b1001 }} ++ at);
        for ([_]Ring{ .{ .count = 6, .part = .segments, .which = 63 }, .{ .count = 6, .part = .ticks, .which = 0b1001 } }) |ring| {
            if (@call(.auto, cover, .{ring} ++ at) > 0) try testing.expectEqual(@as(u8, 255), edge);
        }
    };
}

test "the largest square, and the smallest" {
    for ([_]u16{ 0, 2047, 4095 }) |x| _ = cover(.{ .count = 32, .part = .edge, .which = std.math.maxInt(u32) }, 4096, x, 4095 - x);
    _ = cover(.{ .count = 32, .part = .edge, .which = std.math.maxInt(u32) }, 1, 0, 0);
}
