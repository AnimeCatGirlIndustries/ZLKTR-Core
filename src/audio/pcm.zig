//! The samples of a WAV or an AIFF as they lie: integer PCM, stereo, 16 or 24 bits a sample,
//! interleaved, in one byte order, from one place in the file. A container's reader says
//! where and what (`Info`), and a run of frames is found by arithmetic (docs/spec/audio.md);
//! the frames are unpacked at 24-bit scale (docs/spec/decoders.md).
const std = @import("std");
const Span = @import("../units.zig").Span;

pub const Depth = enum {
    s16,
    s24,

    /// Bytes a stereo frame.
    pub fn frameBytes(depth: Depth) u32 {
        return switch (depth) {
            .s16 => 4,
            .s24 => 6,
        };
    }
};

/// Where a file's audio is and what it is. A value.
pub const Info = struct {
    /// Where the first frame is in the file.
    audio_offset: u64,
    /// The bytes the file's chunk says its audio is: a WAV's `data`, an AIFF's `SSND` after
    /// its offset; for a `data` that does not say, the rest of the file. More than `frames` holds when a byte is left past the last frame, or an
    /// AIFF's `COMM` says fewer frames.
    audio_bytes: u64,
    /// Frames of audio, of the file's own rate.
    frames: u64,
    rate: u32,
    depth: Depth,
    /// The samples' byte order: little in a WAV, big in an AIFF unless it says `sowt`.
    order: std.builtin.Endian,

    /// Where the bytes of `count` frames from frame `first` lie in the file.
    pub fn bytesOf(info: Info, first: u64, count: u32) Span {
        const frame_bytes = info.depth.frameBytes();
        return .{ .offset = info.audio_offset + first * frame_bytes, .len = @as(u64, count) * frame_bytes };
    }
};

/// The file's frames out of its bytes: each sample at 24-bit scale, a 16-bit one times
/// 256 and a 24-bit one as it is. `bytes` holds `out.len` frames or fewer: a frame the
/// bytes do not hold (the file ended short of what its header said) is silence.
pub fn unpack(info: Info, bytes: []const u8, out: [][2]i32) void {
    const frame_bytes = info.depth.frameBytes();
    const have = @min(out.len, bytes.len / frame_bytes);
    for (out[0..have], 0..) |*frame, i| {
        const at = bytes[i * frame_bytes ..];
        frame.* = switch (info.depth) {
            .s16 => .{
                @as(i32, std.mem.readInt(i16, at[0..2], info.order)) * 256,
                @as(i32, std.mem.readInt(i16, at[2..4], info.order)) * 256,
            },
            .s24 => .{
                std.mem.readInt(i24, at[0..3], info.order),
                std.mem.readInt(i24, at[3..6], info.order),
            },
        };
    }
    @memset(out[have..], .{ 0, 0 });
}

const testing = std.testing;

test "where a run of frames lies, at each depth" {
    const sixteen: Info = .{ .audio_offset = 44, .audio_bytes = 4000, .frames = 1000, .rate = 44_100, .depth = .s16, .order = .little };
    const a = sixteen.bytesOf(10, 3);
    try testing.expectEqual(@as(u64, 44 + 40), a.offset);
    try testing.expectEqual(@as(u64, 12), a.len);
    var twenty_four = sixteen;
    twenty_four.depth = .s24;
    const b = twenty_four.bytesOf(10, 3);
    try testing.expectEqual(@as(u64, 44 + 60), b.offset);
    try testing.expectEqual(@as(u64, 18), b.len);
    // a frame past 32 bits of frames lies past 4 GiB, with no wrap
    const c = twenty_four.bytesOf(1 << 32, 1);
    try testing.expectEqual(@as(u64, 44 + 6 * (1 << 32)), c.offset);
}

test "a file's frames out of its bytes: a 16-bit sample times 256, a 24-bit one as it is, and silence past what the bytes hold" {
    const sixteen: Info = .{ .audio_offset = 0, .audio_bytes = 8, .frames = 2, .rate = 44_100, .depth = .s16, .order = .little };
    // two frames at 16 bits: (1, -1), (32767, -32768)
    var out: [3][2]i32 = undefined;
    unpack(sixteen, "\x01\x00\xff\xff" ++ "\xff\x7f\x00\x80", &out);
    try testing.expectEqual([2]i32{ 256, -256 }, out[0]);
    try testing.expectEqual([2]i32{ 32767 * 256, -32768 * 256 }, out[1]);
    // a third frame was asked and the bytes hold two
    try testing.expectEqual([2]i32{ 0, 0 }, out[2]);
    // one frame at 24 bits: the greatest and the least a sample can be
    var twenty_four = sixteen;
    twenty_four.depth = .s24;
    unpack(twenty_four, "\xff\xff\x7f" ++ "\x00\x00\x80", out[0..1]);
    try testing.expectEqual([2]i32{ 8_388_607, -8_388_608 }, out[0]);
}

test "big-endian samples, as an AIFF holds them, are the same frames" {
    var big: Info = .{ .audio_offset = 0, .audio_bytes = 4, .frames = 1, .rate = 44_100, .depth = .s16, .order = .big };
    var out: [1][2]i32 = undefined;
    unpack(big, "\x00\x01\xff\xff", &out);
    try testing.expectEqual([2]i32{ 256, -256 }, out[0]);
    big.depth = .s24;
    unpack(big, "\x7f\xff\xff" ++ "\x80\x00\x00", &out);
    try testing.expectEqual([2]i32{ 8_388_607, -8_388_608 }, out[0]);
}
