//! The samples of a WAV or an AIFF as they lie: integer PCM, stereo, 16 or 24 bits a sample,
//! interleaved, in one byte order, from one place in the file. A container's reader says
//! where and what (`Info`), and a run of frames is found by arithmetic. docs/spec/audio.md.
const std = @import("std");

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
    /// its offset. More than `frames` holds when a byte is left past the last frame, or an
    /// AIFF's `COMM` says fewer frames.
    audio_bytes: u64,
    /// Frames of audio, of the file's own rate.
    frames: u64,
    rate: u32,
    depth: Depth,
    /// The samples' byte order: little in a WAV, big in an AIFF unless it says `sowt`.
    order: std.builtin.Endian,

    /// Where the bytes of `count` frames from frame `first` lie in the file.
    pub fn bytesOf(info: Info, first: u64, count: u32) struct { offset: u64, len: u64 } {
        const frame_bytes = info.depth.frameBytes();
        return .{ .offset = info.audio_offset + first * frame_bytes, .len = @as(u64, count) * frame_bytes };
    }
};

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
