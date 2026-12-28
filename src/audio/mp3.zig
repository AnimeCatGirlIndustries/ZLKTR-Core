//! An MP3 file's header (MPEG Layer III): its length and its delay, from the encoder's tag.
//! docs/spec/audio.md.
//!
//! An MP3 is frames, perhaps after an ID3v2 tag. A frame's header says its version, its
//! rate, its bit rate and how many samples it holds (1,152 in MPEG-1, 576 in MPEG-2 and
//! 2.5). The encoder's first frame carries no audio: its Xing or Info tag says how many
//! frames follow, and its LAME tag how many samples the encoder put before the audio and
//! after it. So the track's length is exact, and its first decoded samples, the encoder's
//! delay and the decoder's own (`constants.audio.mp3_decoder_delay`), are passed over. A
//! file without that tag is not taken: its length is not known until it is decoded whole.
const std = @import("std");
const constants = @import("../constants.zig");
const tags = @import("../tags.zig");

pub const Error = error{
    /// Not frames of MPEG Layer III, after an ID3v2 tag or none.
    NotMp3,
    /// No Xing or Info tag in its first frame giving its frames: its length is not said.
    Incomplete,
    /// No audio in it.
    Empty,
    /// The source did not supply bytes the walk wanted.
    ReadFailed,
};

/// The most samples a frame holds, each channel: MPEG-1's, the format's own.
pub const max_frame_samples = 1152;

/// An MP3's facts, from its header. A value.
pub const Info = struct {
    /// Where the first frame of audio begins: the frame after the encoder's tag.
    audio_offset: u64,
    /// The track's samples, each channel: what was encoded, no more.
    frames: u64,
    rate: u32,
    /// Decoded samples to pass over at the start: the encoder's delay and the decoder's.
    skip: u32,
    /// 1 or 2, by its first frame.
    channels: u8,
};

/// The longest a frame is: MPEG-1 at 320 kbit/s and 32,000 Hz, padded.
pub const max_frame_bytes = 144_000 * 320 / 32_000 + 1;

/// A frame's header: its version's samples a frame, its rate, its length in bytes, and the
/// side information's length (where a Xing tag begins), and its channels. A value.
pub const FrameHeader = struct {
    samples: u32,
    rate: u32,
    bytes: u32,
    side: u32,
    channels: u8,
};

/// The header of the frame whose first four bytes are `b`; null when they are not a
/// Layer III frame's. A decoder that is given whole frames reads their lengths here.
pub fn frameHeader(b: *const [4]u8) ?FrameHeader {
    if (b[0] != 0xFF or b[1] & 0xE0 != 0xE0) return null;
    const version: u2 = @intCast(b[1] >> 3 & 3);
    const layer: u2 = @intCast(b[1] >> 1 & 3);
    // Layer III only, and not the reserved version
    if (layer != 1 or version == 1) return null;
    const mpeg1 = version == 3;
    const bitrate_index = b[2] >> 4;
    const rate_index = b[2] >> 2 & 3;
    if (bitrate_index == 0 or bitrate_index == 15 or rate_index == 3) return null;
    const kbps: u32 = if (mpeg1)
        ([_]u16{ 0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320 })[bitrate_index]
    else
        ([_]u16{ 0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160 })[bitrate_index];
    const rate: u32 = switch (version) {
        3 => ([_]u32{ 44_100, 48_000, 32_000 })[rate_index],
        2 => ([_]u32{ 22_050, 24_000, 16_000 })[rate_index],
        else => ([_]u32{ 11_025, 12_000, 8_000 })[rate_index],
    };
    const padding: u32 = b[2] >> 1 & 1;
    const mono = b[3] >> 6 == 3;
    return .{
        .samples = if (mpeg1) max_frame_samples else 576,
        .rate = rate,
        .bytes = (if (mpeg1) @as(u32, 144_000) else 72_000) * kbps / rate + padding,
        .side = if (mpeg1) (if (mono) @as(u32, 17) else 32) else (if (mono) @as(u32, 9) else 17),
        .channels = if (mono) 1 else 2,
    };
}

/// Read the header through `source` (`readAt(offset, buffer) error{ReadFailed}!usize`).
pub fn parse(source: anytype) Error!Info {
    var offset: u64 = 0;
    var tag: [10]u8 = undefined;
    if (try source.readAt(0, &tag) != tag.len) return error.NotMp3;
    if (std.mem.eql(u8, tag[0..3], "ID3")) {
        // its length in four bytes of seven bits each, after its own ten; a footer of ten more
        const size = tags.syncsafe(tag[6..10]) orelse return error.NotMp3;
        offset = 10 + @as(u64, size) + (if (tag[5] & 0x10 != 0) @as(u64, 10) else 0);
    }
    var first: [4]u8 = undefined;
    if (try source.readAt(offset, &first) != first.len) return error.NotMp3;
    const header = frameHeader(&first) orelse return error.NotMp3;
    // the encoder's tag, after the frame's header and its side information
    var xing: [8 + 4 + 4 + 100 + 4 + 36]u8 = undefined;
    const got = try source.readAt(offset + 4 + header.side, &xing);
    if (got < 12 or !(std.mem.eql(u8, xing[0..4], "Xing") or std.mem.eql(u8, xing[0..4], "Info"))) return error.Incomplete;
    const flags = std.mem.readInt(u32, xing[4..8], .big);
    if (flags & 1 == 0) return error.Incomplete;
    const count = std.mem.readInt(u32, xing[8..12], .big);
    // past the fields it has, the LAME tag: the delay and the padding in twelve bits each,
    // 21 bytes in
    var p: usize = 12;
    if (flags & 2 != 0) p += 4;
    if (flags & 4 != 0) p += 100;
    if (flags & 8 != 0) p += 4;
    var delay: u32 = 0;
    var padding: u32 = 0;
    if (got >= p + 24 and std.mem.eql(u8, xing[p..][0..4], "LAME")) {
        const d = xing[p + 21 ..][0..3];
        delay = @as(u32, d[0]) << 4 | d[1] >> 4;
        padding = @as(u32, d[1] & 0x0F) << 8 | d[2];
    }
    const total = @as(u64, count) * header.samples;
    if (total <= delay + padding) return error.Empty;
    return .{ .audio_offset = offset + header.bytes, .frames = total - delay - padding, .rate = header.rate, .skip = delay + constants.audio.mp3_decoder_delay, .channels = header.channels };
}

test "a frame's header: each version's samples, rate and length; a reserved or other layer is none" {
    // MPEG-1, 128 kbit/s, 44,100 Hz, stereo: 417 bytes, 32 of side information
    const one = frameHeader(&.{ 0xFF, 0xFB, 0x90, 0x00 }).?;
    try std.testing.expectEqual(FrameHeader{ .samples = 1152, .rate = 44_100, .bytes = 417, .side = 32, .channels = 2 }, one);
    // joint stereo and two channels of their own are two channels as well
    for ([_]u8{ 0x40, 0x80 }) |mode| try std.testing.expectEqual(one, frameHeader(&.{ 0xFF, 0xFB, 0x90, mode }).?);
    // MPEG-2, 64 kbit/s, 22,050 Hz, mono, padded: 208 bytes and the padding's one
    const two = frameHeader(&.{ 0xFF, 0xF3, 0x82, 0xC0 }).?;
    try std.testing.expectEqual(FrameHeader{ .samples = 576, .rate = 22_050, .bytes = 208 + 1, .side = 9, .channels = 1 }, two);
    try std.testing.expectEqual(@as(?FrameHeader, null), frameHeader(&.{ 0xFF, 0xEB, 0x90, 0x00 }));
    try std.testing.expectEqual(@as(?FrameHeader, null), frameHeader(&.{ 0xFF, 0xFD, 0x90, 0x00 }));
    try std.testing.expectEqual(@as(?FrameHeader, null), frameHeader(&.{ 0xFF, 0xFB, 0xF0, 0x00 }));
}

test "no frame is longer than max_frame_bytes, and the longest is it" {
    var longest: u32 = 0;
    for ([_]u8{ 0xFB, 0xF3, 0xE3 }) |version| for (1..15) |kbps| for (0..3) |rate| for (0..2) |padding| {
        const b: [4]u8 = .{ 0xFF, version, @intCast(kbps << 4 | rate << 2 | padding << 1), 0 };
        longest = @max(longest, frameHeader(&b).?.bytes);
    };
    try std.testing.expectEqual(@as(u32, max_frame_bytes), longest);
}
