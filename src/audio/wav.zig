//! A WAV file: where its audio is and what it is. docs/spec/audio.md.
//!
//! A WAV is a RIFF container of chunks in any order. The two that matter are `fmt ` (what
//! the samples are) and `data` (where they are); everything else is passed over by its
//! length. The audio is little endian and interleaved. What is taken: integer PCM, stereo,
//! 16 or 24 bits; the plain form and the extensible one. Which rates load is the caller's
//! to judge: a header gives its rate.
const std = @import("std");
const pcm = @import("pcm.zig");
const Chunks = @import("chunks.zig").Chunks;

pub const Error = error{
    /// Not a RIFF/WAVE file, or its format chunk does not hold together.
    NotWav,
    /// No `fmt ` or no `data` chunk among the chunks looked at, or `data` before `fmt `.
    Incomplete,
    /// Not integer PCM: compressed, or floating point.
    UnsupportedEncoding,
    /// Not stereo.
    UnsupportedChannels,
    /// Not 16 or 24 bits a sample.
    UnsupportedDepth,
    /// No audio in it.
    Empty,
    /// The source did not supply bytes the walk wanted.
    ReadFailed,
};

const format_pcm: u16 = 1;
const format_extensible: u16 = 0xFFFE;

/// Read the header through `source` (`readAt(offset, buffer) error{ReadFailed}!usize`).
pub fn parse(source: anytype) Error!pcm.Info {
    var walk = try Chunks.init(source) orelse return error.NotWav;
    if (walk.order != .little or !std.mem.eql(u8, &walk.form, "WAVE")) return error.NotWav;
    var format: ?struct { rate: u32, depth: pcm.Depth } = null;
    while (try walk.next(source)) |chunk| {
        if (std.mem.eql(u8, &chunk.id, "fmt ")) {
            var fmt: [40]u8 = undefined;
            const want: usize = @intCast(@min(chunk.body.len, fmt.len));
            if (want < 16 or try source.readAt(chunk.body.offset, fmt[0..want]) != want) return error.NotWav;
            var encoding = std.mem.readInt(u16, fmt[0..2], .little);
            const channels = std.mem.readInt(u16, fmt[2..4], .little);
            const rate = std.mem.readInt(u32, fmt[4..8], .little);
            const bits = std.mem.readInt(u16, fmt[14..16], .little);
            // the extensible form carries the real encoding in the first two bytes of its
            // sub-format, 24 bytes into the chunk
            if (encoding == format_extensible) {
                if (want < 26) return error.NotWav;
                encoding = std.mem.readInt(u16, fmt[24..26], .little);
            }
            if (encoding != format_pcm) return error.UnsupportedEncoding;
            if (channels != 2) return error.UnsupportedChannels;
            format = .{ .rate = rate, .depth = switch (bits) {
                16 => .s16,
                24 => .s24,
                else => return error.UnsupportedDepth,
            } };
        } else if (std.mem.eql(u8, &chunk.id, "data")) {
            const f = format orelse return error.Incomplete;
            const frames = chunk.body.len / f.depth.frameBytes();
            if (frames == 0) return error.Empty;
            return .{ .audio_offset = chunk.body.offset, .audio_bytes = chunk.body.len, .frames = frames, .rate = f.rate, .depth = f.depth, .order = .little };
        }
    }
    return error.Incomplete;
}

test "a RIFF file that is not a WAVE, and a FORM file, are not WAVs" {
    const Bytes = @import("../tags.zig").Bytes;
    try std.testing.expectError(error.NotWav, parse(Bytes{ .bytes = "RIFF\x00\x00\x00\x00AVI " }));
    try std.testing.expectError(error.NotWav, parse(Bytes{ .bytes = "FORM\x00\x00\x00\x00WAVE" }));
}
