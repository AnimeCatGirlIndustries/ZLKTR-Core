//! A sample as a 24-bit word: the scale every program's audio is at, and the one way a
//! float becomes such a word. docs/spec/convert.md, "A sample as a word".
//!
//! A word is a signed whole number whose full scale is 2^23; as `f32` it is itself over
//! 2^23, exact, since an `f32` holds 24 bits whole. So a word made a float and made a word
//! again is the word it was.
//!
//! Pure: no I/O, no allocation, constant work a sample.
const std = @import("std");
const constants = @import("../constants.zig");

/// Full scale, 2^23: a sample of 1.0 is this many, one more than the greatest word.
pub const full_scale: f32 = @floatFromInt(1 << (constants.audio.word_bits - 1));
pub const highest: i32 = (1 << (constants.audio.word_bits - 1)) - 1;
pub const lowest: i32 = -(1 << (constants.audio.word_bits - 1));

/// One over full scale: a word times this is in [-1, 1).
pub const scale: f32 = 1.0 / full_scale;

/// The greatest `f32` under a half. Added to a value and cut to a whole number it rounds
/// to the nearest with a half going away from 0; a half itself would carry the value just
/// under a half up to 1.
const under_half: f32 = 0.5 - 0x1p-25;

comptime {
    // `under_half` and the range test in `wordOf` are exact because a 24-bit word and its
    // halves are whole in an `f32`: a wider word needs another rule, not another constant.
    // A narrower one would round right, but the tests and the spec are written to 24.
    if (constants.audio.word_bits != 24) @compileError("audio.sample.wordOf is written for a 24-bit word");
}

/// A value already at full scale (a sample times `full_scale`) as a word, and whether it
/// had to be held to full scale: to the nearest, a half away from 0; a whole number is
/// itself. What is not a number is silence, and said as held too: it is counted where
/// clips are.
pub inline fn wordOf(v: f32) struct { i32, bool } {
    // the greatest value that still rounds to the greatest word is the last `f32` under
    // half a word above it; below the least word no `f32` lies within half a word of it
    if (v >= @as(f32, @floatFromInt(lowest)) and v < @as(f32, @floatFromInt(highest)) + 0.5) {
        return .{ @intFromFloat(if (v < 0) v - under_half else v + under_half), false };
    }
    if (v != v) return .{ 0, true };
    return .{ if (v < 0) lowest else highest, true };
}

const testing = std.testing;

test "every 24-bit word, made a float and made a word again, is the word it was and is not held" {
    var w: i32 = lowest;
    while (w <= highest) : (w += 1) {
        // as a deck reads it: the word over full scale, and back at full scale
        const back, const held = wordOf(@as(f32, @floatFromInt(w)) * scale * full_scale);
        if (back != w or held) {
            std.debug.print("word {d} came back {d}, held {}\n", .{ w, back, held });
            return error.TestUnexpectedResult;
        }
    }
}

test "between two words the nearest, and a half goes away from 0, either sign" {
    const cases = [_]struct { f32, i32 }{
        .{ 0.0, 0 },                   .{ -0.0, 0 },
        .{ 0.5, 1 },                   .{ -0.5, -1 },
        .{ 1.5, 2 },                   .{ -1.5, -2 },
        .{ 2.5, 3 },                   .{ -2.5, -3 },
        .{ 1000.4, 1000 },             .{ -1000.4, -1000 },
        .{ 1000.6, 1001 },             .{ -1000.6, -1001 },
        // the last value under a half is nearer 0 than 1
        .{ 0x1.fffffep-2, 0 },         .{ -0x1.fffffep-2, 0 },
        // the values either side of a half far from 0, where a float's step is a half
        .{ 4_194_304.5, 4_194_305 },   .{ -4_194_304.5, -4_194_305 },
        .{ 8_388_606.5, 8_388_607 },   .{ -8_388_606.5, -8_388_607 },
        .{ -8_388_607.5, -8_388_608 },
    };
    for (cases) |case| {
        const w, const held = wordOf(case[0]);
        try testing.expectEqual(case[1], w);
        try testing.expect(!held);
    }
}

test "the floats either side of a half, at a run of words, round as the whole-number rule says and none is held" {
    // up to 4,096 floats each way from the half between a word and the next (every float
    // between the two words where there are fewer), of both signs,
    // against the rule stated on whole numbers: under a half down, a half and over up.
    // Near 0 that reaches down to 0.4998; the floats nearer 0 are in the test after.
    for ([_]f32{ 0, 1, 2, 3, 255, 256, 65_535, 1_048_575, 4_194_303, 4_194_304, 8_388_606 }) |base| {
        var v: f32 = base + 0.5;
        for (0..4096) |_| v = @max(base, std.math.nextAfter(f32, v, -std.math.inf(f32)));
        for (0..8192) |_| {
            const want: i32 = @as(i32, @intFromFloat(base)) + @intFromBool(v - base >= 0.5);
            try testing.expectEqual(.{ want, false }, wordOf(v));
            try testing.expectEqual(.{ -want, false }, wordOf(-v));
            v = @min(base + 1, std.math.nextAfter(f32, v, std.math.inf(f32)));
        }
    }
}

test "what is far under a half is silence, not held: the least floats, and the powers of two from 2^-126 to a quarter" {
    for ([_]f32{ std.math.floatTrueMin(f32), std.math.floatMin(f32), 0x1p-100, 0x1p-20, 0x1p-2, 0.4998 }) |v| {
        try testing.expectEqual(.{ 0, false }, wordOf(v));
        try testing.expectEqual(.{ 0, false }, wordOf(-v));
    }
    var v: f32 = 0x1p-126;
    while (v <= 0x1p-2) : (v *= 2) try testing.expectEqual(.{ 0, false }, wordOf(v));
}

test "the edge of full scale: the last float that is a word, and the first that is held" {
    // above: the greatest word is itself; half a word over it would round past full scale
    try testing.expectEqual(.{ highest, false }, wordOf(8_388_607.0));
    try testing.expectEqual(.{ highest, true }, wordOf(8_388_607.5));
    try testing.expectEqual(.{ highest, true }, wordOf(full_scale));
    // below: the least word is itself, and the next float under it is a whole word away
    try testing.expectEqual(.{ lowest, false }, wordOf(-full_scale));
    try testing.expectEqual(.{ lowest, true }, wordOf(std.math.nextAfter(f32, -full_scale, -std.math.inf(f32))));
}

test "what is beyond any number is held to full scale, and what is not a number is silence, held" {
    try testing.expectEqual(.{ highest, true }, wordOf(std.math.inf(f32)));
    try testing.expectEqual(.{ lowest, true }, wordOf(-std.math.inf(f32)));
    try testing.expectEqual(.{ highest, true }, wordOf(std.math.floatMax(f32)));
    try testing.expectEqual(.{ lowest, true }, wordOf(-std.math.floatMax(f32)));
    try testing.expectEqual(.{ 0, true }, wordOf(std.math.nan(f32)));
    try testing.expectEqual(.{ 0, true }, wordOf(-std.math.nan(f32)));
}
