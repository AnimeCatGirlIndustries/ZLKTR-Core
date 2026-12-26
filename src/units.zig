//! The units, once: positions in audio, the three kinds of time, musical time and its
//! tempo forms, and a colour. docs/spec/units.md.
//!
//! Integers only: no function here takes or returns a float, reads a clock, or allocates.
//! Each is a constant amount of work. Conversions between tempo forms go through 128-bit
//! integers so they stay exact on a 32-bit target.
const std = @import("std");
const constants = @import("constants.zig");

// ---------------------------------------------------------------------------------------
// Audio

/// A position or a length in a file's own audio, in frames at the file's own rate. A
/// frame is one sample a channel.
pub const Frames = u64;

/// A position in audio at `from_hz` as the nearest frame of the same audio at `to_hz`: a
/// file's own frames to a deck's engine's and back. Exact in 128-bit integers; a half
/// rounds up. Where `to_hz >= from_hz` the way back gives the frame it started from; where
/// `to_hz < from_hz` a frame goes to its nearest, and that one comes back to itself after.
/// Neither rate is 0.
pub fn framesAt(frames: Frames, from_hz: u32, to_hz: u32) Frames {
    std.debug.assert(from_hz != 0 and to_hz != 0);
    const num: u128 = @as(u128, frames) * to_hz;
    return std.math.lossyCast(Frames, (2 * num + from_hz) / (2 * @as(u128, from_hz)));
}

// ---------------------------------------------------------------------------------------
// Bytes

/// A run of bytes: `len` of them, the first at `offset`. Whoever gives one says what the
/// offset is from: a file's beginning for a chunk's body, a tag, a PCM file's run of frames
/// or the audio key's region, the region's beginning for one of the key's windows.
pub const Span = struct { offset: u64, len: u64 };

// ---------------------------------------------------------------------------------------
// Time: three kinds that never convert to each other without a stated relation, so each
// is a type of its own and none is an integer a caller can add to another.

/// One device's monotonic clock, in nanoseconds. It means nothing on another device: it
/// is never stored, and never sent except beside what relates it.
pub const MonoNs = enum(u64) {
    _,

    pub fn from(ns: u64) MonoNs {
        return @fromBackingInt(@intCast(ns));
    }
    pub fn value(self: MonoNs) u64 {
        return @backingInt(self);
    }
    /// Nanoseconds from `earlier` to `self`; 0 when `earlier` is not earlier.
    pub fn since(self: MonoNs, earlier: MonoNs) u64 {
        return self.value() -| earlier.value();
    }
    pub fn after(self: MonoNs, ns: u64) MonoNs {
        return from(self.value() +| ns);
    }
};

/// Wall time: milliseconds since the Unix epoch, UTC. Optional wherever a device with no
/// clock may be the writer: a deck has none until a device that has one tells it.
pub const WallMs = enum(i64) {
    _,

    pub fn from(ms: i64) WallMs {
        return @fromBackingInt(@intCast(ms));
    }
    pub fn value(self: WallMs) i64 {
        return @backingInt(self);
    }
    /// The wall time of a moment `at` into a session that began at `self`.
    pub fn at(self: WallMs, offset: SessionMs) WallMs {
        return from(self.value() +| @as(i64, offset.value()));
    }
};

/// Time inside a session: milliseconds since the session began, monotonic. What a device
/// with no wall clock writes; 49 days of it fit.
pub const SessionMs = enum(u32) {
    _,

    pub fn from(ms: u32) SessionMs {
        return @fromBackingInt(@intCast(ms));
    }
    pub fn value(self: SessionMs) u32 {
        return @backingInt(self);
    }
    /// The session time at `now`, for a session that began at `began`, on one device's
    /// monotonic clock. Held at the type's end, never wrapped.
    pub fn of(now: MonoNs, began: MonoNs) SessionMs {
        return from(std.math.lossyCast(u32, now.since(began) / constants.time.ns_per_ms));
    }
};

// ---------------------------------------------------------------------------------------
// Musical time. A position is `Beats`. A tempo has two exact forms, each for its own
// clock, and one derived form for a column and a screen.

/// A musical position in micro-beats: a millionth of a beat.
pub const Beats = i64;
/// One beat.
pub const beat: Beats = constants.tempo.micro_per_beat;

/// A tempo as nanoseconds a beat, for a clock on a device's monotonic clock: 500,000,000
/// is 120 beats a minute.
pub const BeatNs = u64;

/// A tempo as frames a beat of a stated audio clock, in 32.32 fixed point: a grid's, in
/// the file's own frames; a deck's, in its stream's.
pub const BeatFrames = u64;

/// A tempo in millionths of a beat a minute: 128,000,000 is 128 beats a minute. Derived:
/// for a column to sort by and a screen to show. Exact enough to show (0.008 parts a
/// million at 120), and still never what a deck plays by: that is a grid or a `BeatFrames`.
pub const MicroBpm = u32;

/// The slowest and the fastest tempo a clock may have.
pub const slowest: BeatNs = constants.time.ns_per_min / constants.tempo.min_bpm;
pub const fastest: BeatNs = constants.time.ns_per_min / constants.tempo.max_bpm;
pub const min_micro_bpm: MicroBpm = constants.tempo.min_bpm * constants.tempo.micro_per_beat;
pub const max_micro_bpm: MicroBpm = constants.tempo.max_bpm * constants.tempo.micro_per_beat;

/// A tempo held to the limits, and whether it had to be.
pub const Held = struct { beat_ns: BeatNs, limited: bool };

pub fn hold(beat_ns: BeatNs) Held {
    if (beat_ns > slowest) return .{ .beat_ns = slowest, .limited = true };
    if (beat_ns < fastest) return .{ .beat_ns = fastest, .limited = true };
    return .{ .beat_ns = beat_ns, .limited = false };
}

/// Whether a tempo is one a clock may have.
pub fn inRange(micro_bpm: MicroBpm) bool {
    return micro_bpm >= min_micro_bpm and micro_bpm <= max_micro_bpm;
}

const micro_minute_ns: u128 = @as(u128, constants.time.ns_per_min) * constants.tempo.micro_per_beat;
const one_frame: u128 = @as(u128, 1) << constants.tempo.beat_frames_fraction_bits;

/// Rounded to the nearest. `den` is not 0.
fn divRound(num: u128, den: u128) u128 {
    return (num + den / 2) / den;
}

/// `beat_ns` is not 0. Held at the type's end for a tempo too fast to write.
pub fn microBpmFromBeatNs(beat_ns: BeatNs) MicroBpm {
    return std.math.lossyCast(MicroBpm, divRound(micro_minute_ns, beat_ns));
}

/// `micro_bpm` is not 0.
pub fn beatNsFromMicroBpm(micro_bpm: MicroBpm) BeatNs {
    return @intCast(divRound(micro_minute_ns, micro_bpm));
}

/// A tempo as frames a beat of audio at `rate_hz`. `micro_bpm` is not 0.
pub fn beatFramesFromMicroBpm(rate_hz: u32, micro_bpm: MicroBpm) BeatFrames {
    const frames_a_minute: u128 = @as(u128, rate_hz) * 60 * constants.tempo.micro_per_beat;
    return std.math.lossyCast(BeatFrames, divRound(frames_a_minute * one_frame, micro_bpm));
}

/// The other way. `beat_frames` is not 0.
pub fn microBpmFromBeatFrames(rate_hz: u32, beat_frames: BeatFrames) MicroBpm {
    const frames_a_minute: u128 = @as(u128, rate_hz) * 60 * constants.tempo.micro_per_beat;
    return std.math.lossyCast(MicroBpm, divRound(frames_a_minute * one_frame, beat_frames));
}

/// A tempo in frames a beat of audio at `from_hz` as frames a beat of the same audio at
/// `to_hz`: a grid's tail in a file's frames into a deck engine's and back. Rounded to the
/// nearest. Neither rate is 0.
pub fn beatFramesAt(beat_frames: BeatFrames, from_hz: u32, to_hz: u32) BeatFrames {
    std.debug.assert(from_hz != 0 and to_hz != 0);
    return std.math.lossyCast(BeatFrames, divRound(@as(u128, beat_frames) * to_hz, from_hz));
}

/// A frame's length on a device's monotonic clock, in nanoseconds, 32.32 fixed point:
/// MEASURED, as the slope of the fitted relation between an audio clock and the host
/// clock, not the nominal rate. Never 0. About 22,675.7 ns at 44.1 kHz.
pub const FrameNs = u64;

const one_ns: u128 = @as(u128, 1) << constants.tempo.frame_ns_fraction_bits;

/// The nominal frame length at `rate_hz`, for a device that has measured none yet.
pub fn frameNsFromRate(rate_hz: u32) FrameNs {
    std.debug.assert(rate_hz != 0);
    return @intCast(divRound(@as(u128, constants.time.ns_per_s) * one_ns, rate_hz));
}

/// A tempo on the host clock as frames a beat of an audio clock whose frame lasts `frame`.
/// `frame` is not 0.
pub fn beatFramesFromBeatNs(beat_ns: BeatNs, frame: FrameNs) BeatFrames {
    return std.math.lossyCast(BeatFrames, divRound(@as(u128, beat_ns) * one_frame * one_ns, frame));
}

/// The other way: frames a beat of that audio clock as nanoseconds a beat.
pub fn beatNsFromBeatFrames(beat_frames: BeatFrames, frame: FrameNs) BeatNs {
    return std.math.lossyCast(BeatNs, divRound(@as(u128, beat_frames) * frame, one_frame * one_ns));
}

// ---------------------------------------------------------------------------------------
// Colour

/// A colour: 0x00RRGGBB, sRGB as a panel shows it. The top byte is reserved, written 0 and
/// ignored by every reader; it is not alpha.
pub const Colour = enum(u32) {
    _,

    const rgb_mask = 0x00FF_FFFF;

    pub fn rgb(r: u8, g: u8, b: u8) Colour {
        return @fromBackingInt(@intCast(@as(u32, r) << 16 | @as(u32, g) << 8 | b));
    }
    /// From a stored or sent value: the reserved byte is dropped.
    pub fn from(stored: u32) Colour {
        return @fromBackingInt(@intCast(stored & rgb_mask));
    }
    pub fn value(self: Colour) u32 {
        return @backingInt(self) & rgb_mask;
    }
    pub fn red(self: Colour) u8 {
        return @truncate(self.value() >> 16);
    }
    pub fn green(self: Colour) u8 {
        return @truncate(self.value() >> 8);
    }
    pub fn blue(self: Colour) u8 {
        return @truncate(self.value());
    }
};

// ---------------------------------------------------------------------------------------

const testing = std.testing;

test "a position between a file's rate and an engine's, to the nearest frame" {
    try testing.expectEqual(@as(Frames, 44_100), framesAt(48_000, 48_000, 44_100));
    try testing.expectEqual(@as(Frames, 48_000), framesAt(44_100, 44_100, 48_000));
    try testing.expectEqual(@as(Frames, 7), framesAt(7, 44_100, 44_100));
    // 1 frame at 48 kHz is 0.91875 of a frame at 44.1 kHz: the nearest is 1
    try testing.expectEqual(@as(Frames, 1), framesAt(1, 48_000, 44_100));
    // the engine's frame A of a file at a higher rate comes back to A through the file's
    for ([_]u32{ 48_000, 88_200, 96_000, 192_000 }) |rate| {
        var a: Frames = 0;
        while (a < 100_000) : (a += 997) {
            try testing.expectEqual(a, framesAt(framesAt(a, 44_100, rate), rate, 44_100));
        }
    }
    // at a lower rate a frame goes to its nearest, and that one is then fixed
    var a: Frames = 0;
    while (a < 100_000) : (a += 991) {
        const once = framesAt(framesAt(a, 44_100, 22_050), 22_050, 44_100);
        try testing.expectEqual(once, framesAt(framesAt(once, 44_100, 22_050), 22_050, 44_100));
    }
    // an hour at 192 kHz, far from any overflow
    try testing.expectEqual(@as(Frames, 158_760_000), framesAt(691_200_000, 192_000, 44_100));
}

test "a tempo across rates, and on a measured audio clock" {
    // 22,050 frames a beat at 44.1 kHz is 24,000 at 48 kHz, and back
    const at44 = beatFramesFromMicroBpm(44_100, 120_000_000);
    const at48 = beatFramesAt(at44, 44_100, 48_000);
    try testing.expectEqual(@as(BeatFrames, 24_000 << 32), at48);
    try testing.expectEqual(at44, beatFramesAt(at48, 48_000, 44_100));
    // 500,000,000 ns a beat at exactly 1e9/44,100 ns a frame is 22,050 frames a beat
    const frame = frameNsFromRate(44_100);
    try testing.expectEqual(@as(BeatFrames, 22_050 << 32), beatFramesFromBeatNs(500_000_000, frame));
    try testing.expectEqual(@as(BeatNs, 500_000_000), beatNsFromBeatFrames(22_050 << 32, frame));
    // a clock 40 parts a million slow: its frames last longer, so fewer make a beat
    const slow: FrameNs = frame + frame / 25_000;
    try testing.expect(beatFramesFromBeatNs(500_000_000, slow) < 22_050 << 32);
    // the round trip over the whole tempo range, on a clock off nominal both ways, is
    // within a nanosecond of a beat
    for ([_]FrameNs{ frame - frame / 25_000, frame, frame + frame / 25_000, frameNsFromRate(48_000) }) |f| {
        for ([_]BeatNs{ fastest, 468_750_000, 500_000_000, slowest }) |b| {
            const back = beatNsFromBeatFrames(beatFramesFromBeatNs(b, f), f);
            try testing.expect(@max(back, b) - @min(back, b) <= 1);
        }
    }
}

test "a tempo on a measured clock is as the vectors say" {
    var lines = std.mem.tokenizeScalar(u8, @embedFile("testdata/tempo.txt"), '\n');
    var cases: u32 = 0;
    while (lines.next()) |line| {
        if (line[0] == '#') continue;
        var fields = std.mem.tokenizeScalar(u8, line, ' ');
        const frame = try std.fmt.parseInt(FrameNs, fields.next().?, 10);
        const beat_ns = try std.fmt.parseInt(BeatNs, fields.next().?, 10);
        const beat_frames = try std.fmt.parseInt(BeatFrames, fields.next().?, 10);
        const back = try std.fmt.parseInt(BeatNs, fields.next().?, 10);
        try testing.expectEqual(beat_frames, beatFramesFromBeatNs(beat_ns, frame));
        try testing.expectEqual(back, beatNsFromBeatFrames(beat_frames, frame));
        cases += 1;
    }
    try testing.expectEqual(@as(u32, 6), cases);
}

test "a tempo in its forms" {
    try testing.expectEqual(@as(MicroBpm, 120_000_000), microBpmFromBeatNs(500_000_000));
    try testing.expectEqual(@as(BeatNs, 500_000_000), beatNsFromMicroBpm(120_000_000));
    // at 44,100 Hz, 120 beats a minute is exactly 22,050 frames a beat
    const frames = beatFramesFromMicroBpm(44_100, 120_000_000);
    try testing.expectEqual(@as(BeatFrames, 22_050 << 32), frames);
    try testing.expectEqual(@as(MicroBpm, 120_000_000), microBpmFromBeatFrames(44_100, frames));
}

test "a tempo written in micro-BPM comes back from frames a beat exactly, and from nanoseconds a beat to a nanosecond" {
    for ([_]MicroBpm{ min_micro_bpm, 87_654_321, 128_000_000, 174_500_000, max_micro_bpm }) |m| {
        try testing.expectEqual(m, microBpmFromBeatFrames(48_000, beatFramesFromMicroBpm(48_000, m)));
        // a nanosecond of a beat is the grain of `BeatNs`: 17 micro-BPM at the fastest tempo
        const back = microBpmFromBeatNs(beatNsFromMicroBpm(m));
        try testing.expect(@max(m, back) - @min(m, back) <= 17);
    }
    try testing.expectEqual(@as(MicroBpm, 128_000_000), microBpmFromBeatNs(beatNsFromMicroBpm(128_000_000)));
}

test "a tempo is held to the limits" {
    try testing.expectEqual(@as(BeatNs, 3_000_000_000), slowest);
    try testing.expectEqual(Held{ .beat_ns = 500_000_000, .limited = false }, hold(500_000_000));
    try testing.expectEqual(Held{ .beat_ns = slowest, .limited = true }, hold(slowest + 1));
    try testing.expectEqual(Held{ .beat_ns = fastest, .limited = true }, hold(1));
    try testing.expect(inRange(128_000_000) and !inRange(19_999_999) and !inRange(999_000_001));
}

test "the kinds of time relate only where stated" {
    const began = MonoNs.from(5_000_000_000);
    const now = began.after(1_500 * constants.time.ns_per_ms);
    try testing.expectEqual(@as(u64, 1_500_000_000), now.since(began));
    try testing.expectEqual(@as(u64, 0), began.since(now));
    const at = SessionMs.of(now, began);
    try testing.expectEqual(@as(u32, 1_500), at.value());
    // a session dated afterwards by a device with a clock
    const started = WallMs.from(1_795_000_000_000);
    try testing.expectEqual(@as(i64, 1_795_000_001_500), started.at(at).value());
    // longer than the type holds is held at its end
    try testing.expectEqual(@as(u32, std.math.maxInt(u32)), SessionMs.of(MonoNs.from(std.math.maxInt(u64)), MonoNs.from(0)).value());
}

test "a colour keeps its three bytes and drops the reserved one" {
    const c = Colour.rgb(0xFF, 0xB3, 0x00);
    try testing.expectEqual(@as(u32, 0x00FFB300), c.value());
    try testing.expectEqual(c, Colour.from(0xAAFFB300));
    try testing.expectEqual([3]u8{ 0xFF, 0xB3, 0x00 }, [3]u8{ c.red(), c.green(), c.blue() });
}
