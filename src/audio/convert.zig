//! A file's frames at a player's rate, made a chunk at a time: which of a file's frames a
//! chunk of the converted track needs, and the chunk made from exactly those through this
//! library's resampler, at a step of the file's rate over the player's. A file is converted
//! once, at its load; nothing after it knows the file had another rate. docs/spec/convert.md.
//!
//! A chunk is made alone. The place in the file of every block of a chunk is worked from the
//! block's own first frame and the two rates by whole-number division, never by a sum carried
//! from the block before: so chunks made in any order, on any day, are the same chunks, they
//! meet exactly at their edges, and nothing drifts along a track.
//!
//! The converted track's length is `units.framesAt(file_frames, file_rate, target_rate)`,
//! rounded to the nearest frame: the one length every program gives a converted track.
//!
//! Pure: no I/O, no allocation; its working memory is the call's stack, a block at a time.
const std = @import("std");
const units = @import("../units.zig");
const sinc = @import("../sinc.zig");
const sample = @import("sample.zig");

/// The resampler at the shape both programs play with (`constants.sinc`).
const resample = sinc.Resampler(sinc.shape.shared);

const Position = sinc.Position;
const Step = sinc.Step;

/// A chunk's frames made by one call: the working memory is this many output frames and the
/// source frames under them.
pub const block = 128;

/// The most source frames one block reads.
const block_source = resample.spanFrames(block);

/// A source sample's scale: 24 bits, full scale at 2^23.
const scale = sample.scale;

/// A run of a file's frames, in the file's own frames: `count` of them from `first`.
pub const Frames = struct {
    first: units.Frames = 0,
    count: u32 = 0,
};

/// One player's conversion: to `target_rate`, in chunks of `chunk_frames`.
pub fn Convert(comptime target_rate: u32, comptime chunk_frames: u32) type {
    comptime {
        std.debug.assert(target_rate != 0);
        std.debug.assert(chunk_frames != 0 and chunk_frames % block == 0);
    }
    return struct {
        /// Whether a file at `file_rate` of `file_frames` frames is converted: its rate within
        /// what the resampler's kernel narrows for, so nothing folds, and not 0; its frames as
        /// many as the resampler's walk counts, 32 bits of them. Asked before `needs` and
        /// `make`, which take it as given: a file it refuses is refused by its caller, by
        /// name (`too_long` for its length).
        pub fn fits(file_rate: u32, file_frames: units.Frames) bool {
            if (file_rate == 0 or @as(u64, file_rate) > @as(u64, target_rate) * sinc.shape.shared.narrowing) return false;
            return file_frames <= std.math.maxInt(u32);
        }

        /// Which of a file's frames chunk `chunk` of its track needs: at the target rate, the
        /// chunk's own; at another, the frames under the chunk and the kernel's reach either
        /// side. Cut to the file: a chunk past its end needs none. The chunk's plan, worked
        /// once and handed to `make` with the frames. The file `fits`.
        pub fn needs(chunk: u32, file_rate: u32, file_frames: units.Frames) Frames {
            std.debug.assert(fits(file_rate, file_frames));
            const frames: u32 = @intCast(file_frames);
            const first = @as(u64, chunk) * chunk_frames;
            if (file_rate == target_rate) {
                if (first >= frames) return .{};
                return .{ .first = first, .count = @intCast(@min(chunk_frames, frames - first)) };
            }
            // the step is the same for every block and goes forwards, so each block's span
            // starts and ends no earlier than the one before: the chunk's frames run from its
            // first block's first to the end of its last block that reads any
            const low = spanOf(first, file_rate, frames);
            if (low.count == 0) return .{};
            var last: u32 = chunk_frames - block;
            const high = while (true) : (last -= block) {
                const span = spanOf(first + last, file_rate, frames);
                if (span.count != 0) break span;
            };
            return .{ .first = low.first, .count = high.first + high.count - low.first };
        }

        /// The calls of `make` a chunk is made in: at the target rate the chunk is the file's
        /// frames as they are, at once; at another, each of the resampler's blocks.
        pub fn blocksOf(file_rate: u32) u32 {
            return if (file_rate == target_rate) 1 else chunk_frames / block;
        }

        /// Make block `b` of chunk `chunk` of a track into its place in `out`, from `source`:
        /// the frames of `named`, what `needs` gave for the same chunk, rate and length, each
        /// sample at 24-bit scale. What the file does not have is silence. A chunk is made by
        /// its blocks in any order, each of them once (`blocksOf`). The file `fits`.
        pub fn make(chunk: u32, b: u32, source: []const [2]i32, named: Frames, file_rate: u32, file_frames: units.Frames, out: *[chunk_frames][2]f32) void {
            std.debug.assert(fits(file_rate, file_frames));
            std.debug.assert(source.len == named.count and b < blocksOf(file_rate));
            if (file_rate == target_rate) {
                for (out[0..source.len], source) |*o, s| o.* = floatOf(s);
                @memset(out[source.len..], .{ 0, 0 });
                return;
            }
            converted(chunk, b, source, named, file_rate, @intCast(file_frames), out);
        }

        /// A block of a chunk made through the resampler, from its own exact place.
        fn converted(chunk: u32, b: u32, source: []const [2]i32, named: Frames, file_rate: u32, file_frames: u32, out: *[chunk_frames][2]f32) void {
            const done = b * block;
            const step = stepOf(file_rate);
            // the block's walk, made once: where each of its frames is read, and which of the
            // file's frames that takes
            var places: [block]u64 = undefined;
            const walked = resample.walk(&places, placeOf(@as(u64, chunk) * chunk_frames + done, file_rate), step, step, null, file_frames);
            const span = walked.spans.before;
            // the block's source frames, as the resampler reads them. A block past the file's
            // end reads none, and its span names no place
            const from: usize = if (span.count == 0) 0 else @intCast(span.first - named.first);
            var floats: [block_source][2]f32 = undefined;
            for (floats[0..span.count], source[from..][0..span.count]) |*f, s| f.* = floatOf(s);
            resample.fill(out[done..][0..block], .{ .before = floats[0..span.count], .after = &.{} }, &places, walked);
        }

        /// A file's frames a track's frame, in 2^-32 of a frame: the resampler's step.
        fn stepOf(file_rate: u32) Step {
            return @intCast((@as(u64, file_rate) << 32) / target_rate);
        }

        /// Where track frame `frame` is in its file: exact, to 2^-32 of a file's frame.
        fn placeOf(frame: u64, file_rate: u32) Position {
            return Position.of(@intCast((@as(u128, frame) * file_rate << 32) / target_rate));
        }

        /// The file's frames one block reads, from track frame `frame` on.
        fn spanOf(frame: u64, file_rate: u32, file_frames: u32) sinc.reach.Span {
            var places: [block]u64 = undefined;
            const walked = resample.walk(&places, placeOf(frame, file_rate), stepOf(file_rate), stepOf(file_rate), null, file_frames);
            std.debug.assert(walked.spans.before.count <= block_source);
            return walked.spans.before;
        }
    };
}

/// A 24-bit sample as the resampler reads it: exact.
fn floatOf(s: [2]i32) [2]f32 {
    return .{ @as(f32, @floatFromInt(s[0])) * scale, @as(f32, @floatFromInt(s[1])) * scale };
}

const testing = std.testing;

/// Chunks of 256 frames, two blocks, at 44,100 Hz.
const Small = Convert(44_100, 256);
const small_frames = 256;

/// The rates the tests convert from: the deck's, and MPEG's lower ones.
const rates = [_]u32{ 44_100, 48_000, 88_200, 96_000, 32_000, 24_000, 22_050, 16_000, 12_000, 11_025, 8_000 };

/// A tone of `hz` at `file_rate`, `amplitude` of full scale, as a file's frames at 24-bit
/// scale; the right channel is the left's negative.
fn tone(comptime n: usize, hz: f64, file_rate: u32, amplitude: f64) [n][2]i32 {
    @setEvalBranchQuota(200 * n);
    var frames: [n][2]i32 = undefined;
    for (&frames, 0..) |*f, i| {
        const x = amplitude * @sin(2 * std.math.pi * hz * @as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(file_rate)));
        const v: i32 = @intFromFloat(@round(x * sample.full_scale));
        f.* = .{ v, -v };
    }
    return frames;
}

/// Make chunk `chunk` of a file's track as a caller does: ask what it needs, hand exactly
/// that over, a block at a time.
fn chunkOf(file: []const [2]i32, chunk: u32, file_rate: u32) [small_frames][2]f32 {
    const named = Small.needs(chunk, file_rate, file.len);
    var out: [small_frames][2]f32 = undefined;
    for (0..Small.blocksOf(file_rate)) |b| {
        Small.make(chunk, @intCast(b), file[@intCast(named.first)..][0..named.count], named, file_rate, file.len, &out);
    }
    return out;
}

/// Which of a file's frames a chunk needs, found the long way: every block's span, the lowest
/// first to the highest end. What `needs` gives from its first and last blocks.
fn needsOfEveryBlock(chunk: u32, file_rate: u32, file_frames: u32) Frames {
    if (file_rate == 44_100) return Small.needs(chunk, file_rate, file_frames);
    var low: u64 = std.math.maxInt(u64);
    var high: u64 = 0;
    var done: u32 = 0;
    while (done < small_frames) : (done += block) {
        const span = Small.spanOf(@as(u64, chunk) * small_frames + done, file_rate, file_frames);
        if (span.count == 0) continue;
        low = @min(low, span.first);
        high = @max(high, @as(u64, span.first) + span.count);
    }
    if (high == 0) return .{};
    return .{ .first = low, .count = @intCast(high - low) };
}

test "a chunk's frames found from its first and last blocks are those every block of it reads, at every rate, to past the file's end" {
    for (rates) |r| {
        for ([_]u32{ 1, 2, 255, 256, 300, 4_000, 100_000 }) |file_frames| {
            var c: u32 = 0;
            while (c < 20) : (c += 1) try testing.expectEqual(needsOfEveryBlock(c, r, file_frames), Small.needs(c, r, file_frames));
        }
    }
}

test "a file fits within the kernel's narrowing and 32 bits of frames: a length one past them is refused" {
    for (rates) |r| try testing.expect(Small.fits(r, 1000));
    // four times the target rate is the most the kernel narrows for
    try testing.expect(Small.fits(176_400, 1000));
    try testing.expect(!Small.fits(176_401, 1000));
    try testing.expect(!Small.fits(0, 1000));
    try testing.expect(Small.fits(48_000, std.math.maxInt(u32)));
    try testing.expect(!Small.fits(48_000, @as(units.Frames, std.math.maxInt(u32)) + 1));
}

test "the converted track's length is the file's at the target rate, to the nearest frame" {
    // 1,000 frames at 48,000 Hz are 918.75 at 44,100: 919
    try testing.expectEqual(@as(units.Frames, 919), units.framesAt(1000, 48_000, 44_100));
    try testing.expectEqual(@as(units.Frames, 2000), units.framesAt(1000, 22_050, 44_100));
    try testing.expectEqual(@as(units.Frames, 1000), units.framesAt(1000, 44_100, 44_100));
}

test "a chunk of a file at the target rate needs its own frames, cut to the file's end" {
    try testing.expectEqual(Frames{ .first = 0, .count = 256 }, Small.needs(0, 44_100, 1000));
    try testing.expectEqual(Frames{ .first = 512, .count = 256 }, Small.needs(2, 44_100, 1000));
    // the file ends in chunk 3: 1000 - 768 frames of it
    try testing.expectEqual(Frames{ .first = 768, .count = 232 }, Small.needs(3, 44_100, 1000));
    try testing.expectEqual(Frames{}, Small.needs(4, 44_100, 1000));
    try testing.expectEqual(Frames{}, Small.needs(0, 44_100, 0));
}

test "a chunk of a file at another rate needs the frames under it and the kernel's reach either side" {
    // 48,000 over 44,100: the kernel reaches 18 frames either side. Chunk 0 is track frames
    // 0 to 255; its last is at 255 x 48,000 / 44,100 = 277.55 of the file, so the file's
    // frames to 277 + 18. Nothing is before a file's first frame.
    try testing.expectEqual(Frames{ .first = 0, .count = 296 }, Small.needs(0, 48_000, 100_000));
    // chunk 1 is track frames 256 to 511: from 278.64 of the file, so from 278 - 18 + 1, to
    // 556.19, so to 556 + 18
    try testing.expectEqual(Frames{ .first = 261, .count = 314 }, Small.needs(1, 48_000, 100_000));
    // 96,000: a reach of 35. Chunk 1 from 557.28, so from 557 - 35 + 1, to 1112.38, so to 1112 + 35
    try testing.expectEqual(Frames{ .first = 523, .count = 625 }, Small.needs(1, 96_000, 100_000));
    // cut to the file's end, and none past it
    try testing.expectEqual(Frames{ .first = 261, .count = 39 }, Small.needs(1, 48_000, 300));
    try testing.expectEqual(Frames{}, Small.needs(2, 48_000, 300));
}

test "a chunk of a file at the target rate is the file's frames as they are, and silence past its end" {
    const file = tone(300, 1000, 44_100, 0.5);
    const first = chunkOf(&file, 0, 44_100);
    for (first, file[0..256]) |got, want| try testing.expectEqual(floatOf(want), got);
    // chunk 1 holds the file's last 44 frames and then nothing
    const second = chunkOf(&file, 1, 44_100);
    for (second[0..44], file[256..300]) |got, want| try testing.expectEqual(floatOf(want), got);
    for (second[44..]) |got| try testing.expectEqual([2]f32{ 0, 0 }, got);
}

test "a file at the target rate taken as it is is the conversion made cheaply: the same chunk comes of the resampler" {
    // a chunk taken as it is, and the same chunk put through the resampler at a step of
    // exactly 1: the kernel is 1 on the frame and 0 on every other, so they are one chunk
    const file = tone(700, 3000, 44_100, 0.9);
    const taken = chunkOf(&file, 1, 44_100);
    var through: [small_frames][2]f32 = undefined;
    // every frame of the file handed over, named as such, so the resampler finds each
    for (0..small_frames / block) |b| Small.converted(1, @intCast(b), &file, .{ .first = 0, .count = 700 }, 44_100, 700, &through);
    try testing.expectEqualSlices([2]f32, &taken, &through);
}

test "a 1 kHz tone in a file at 48,000 Hz is a 1 kHz tone at 44,100, at its level, whole across the chunks' edges" {
    // four chunks made each alone, the last first; then every frame held to the tone it
    // should be: the same level, and a phase that runs on across each edge
    const file = tone(1000, 1000, 48_000, 0.5);
    var track: [4 * small_frames][2]f32 = undefined;
    for ([_]u32{ 3, 0, 2, 1 }) |c| track[c * small_frames ..][0..small_frames].* = chunkOf(&file, c, 48_000);
    // the file's 1,000 frames are 918.75 of the track's: the tone to there, away from the
    // file's very ends where the kernel has no frames to read on one side
    for (track[32..890], 32..) |frame, n| {
        const want: f32 = @floatCast(0.5 * @sin(2 * std.math.pi * 1000.0 * @as(f64, @floatFromInt(n)) / 44_100.0));
        try testing.expectApproxEqAbs(want, frame[0], 0.0001);
        try testing.expectApproxEqAbs(-want, frame[1], 0.0001);
    }
    // and silence from where the file has ended
    for (track[940..]) |frame| try testing.expectEqual([2]f32{ 0, 0 }, frame);
}

test "a chunk converted is the same chunk whenever it is made, and each block of it is at its own exact place" {
    const file = tone(4000, 440, 96_000, 0.7);
    const once = chunkOf(&file, 5, 96_000);
    _ = chunkOf(&file, 2, 96_000);
    const again = chunkOf(&file, 5, 96_000);
    try testing.expectEqualSlices([2]f32, &once, &again);
    // track frame 1,408 (chunk 5's second block) is at 1,408 x 96,000 / 44,100 of the file:
    // frame 3,065 and 3,774,873,600 / 2^32 of the way to the next, to the last place
    const at = Small.placeOf(5 * small_frames + block, 96_000);
    try testing.expectEqual(@as(u32, 3065), at.frame);
    try testing.expectEqual(@as(u32, @intCast((@as(u128, 1408) * 96_000 << 32) / 44_100 & 0xFFFF_FFFF)), at.part);
    // the same place whether worked for the block or for the frame alone
    try testing.expectEqual(Small.placeOf(1408, 96_000), at);
}

test "a chunk asks only for frames the file has, and is made from exactly those" {
    // every chunk of a short file at each rate: what it names lies in the file, and making
    // the chunk from that and nothing else does not read outside it (the safety checks would
    // stop the test)
    for (rates) |r| {
        const file = tone(1500, 500, 48_000, 0.3);
        var c: u32 = 0;
        while (c < 8) : (c += 1) {
            const named = Small.needs(c, r, 1500);
            try testing.expect(named.first + named.count <= 1500);
            _ = chunkOf(&file, c, r);
        }
    }
}
