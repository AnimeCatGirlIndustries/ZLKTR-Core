//! An AIFF file: where its audio is and what it is. docs/spec/audio.md.
//!
//! An AIFF is a FORM container of chunks, big endian, in any order. The two that matter are
//! `COMM` (what the samples are: channels, frames, bits, and the rate as an 80-bit IEEE
//! extended number) and `SSND` (where they are, after an offset it gives). AIFF-C adds the
//! compression to `COMM`; what is taken of it is uncompressed: `NONE` and `twos` (big
//! endian), and `sowt` (little endian, as some programs write). What is taken: integer PCM,
//! stereo, 16 or 24 bits. Which rates load is the caller's to judge.
const std = @import("std");
const pcm = @import("pcm.zig");
const Span = @import("../units.zig").Span;
const Chunks = @import("chunks.zig").Chunks;

pub const Error = error{
    /// Not a FORM/AIFF or FORM/AIFC file, or its `COMM` or `SSND` does not hold together.
    NotAiff,
    /// No `COMM` or no `SSND` chunk among the chunks looked at.
    Incomplete,
    /// Compressed, or floating point.
    UnsupportedEncoding,
    /// Not stereo.
    UnsupportedChannels,
    /// Not 16 or 24 bits a sample.
    UnsupportedDepth,
    /// A rate that is no whole number of frames a second.
    UnsupportedRate,
    /// No audio in it.
    Empty,
    /// The source did not supply bytes the walk wanted.
    ReadFailed,
};

/// Read the header through `source` (`readAt(offset, buffer) error{ReadFailed}!usize`).
pub fn parse(source: anytype) Error!pcm.Info {
    var walk = try Chunks.init(source) orelse return error.NotAiff;
    if (walk.order != .big) return error.NotAiff;
    const compressed = if (std.mem.eql(u8, &walk.form, "AIFC")) true else if (std.mem.eql(u8, &walk.form, "AIFF")) false else return error.NotAiff;

    var format: ?struct { frames: u32, rate: u32, depth: pcm.Depth, order: std.builtin.Endian } = null;
    var sound: ?Span = null;
    while (format == null or sound == null) {
        const chunk = try walk.next(source) orelse return error.Incomplete;
        const body = chunk.body.offset;
        const size = chunk.body.len;
        if (std.mem.eql(u8, &chunk.id, "COMM")) {
            // channels (2), frames (4), bits (2), the rate (10); AIFF-C's compression (4)
            var comm: [22]u8 = undefined;
            const want: usize = if (compressed) 22 else 18;
            if (size < want or try source.readAt(body, comm[0..want]) != want) return error.NotAiff;
            const channels = std.mem.readInt(u16, comm[0..2], .big);
            const frames = std.mem.readInt(u32, comm[2..6], .big);
            const bits = std.mem.readInt(u16, comm[6..8], .big);
            const rate = rateOf(comm[8..18]) orelse return error.UnsupportedRate;
            const order: std.builtin.Endian = if (!compressed) .big else if (std.mem.eql(u8, comm[18..22], "NONE") or std.mem.eql(u8, comm[18..22], "twos")) .big else if (std.mem.eql(u8, comm[18..22], "sowt")) .little else return error.UnsupportedEncoding;
            if (channels != 2) return error.UnsupportedChannels;
            format = .{ .frames = frames, .rate = rate, .order = order, .depth = switch (bits) {
                16 => .s16,
                24 => .s24,
                else => return error.UnsupportedDepth,
            } };
        } else if (std.mem.eql(u8, &chunk.id, "SSND")) {
            // where the samples start after the chunk's own eight bytes, and its block size
            var ssnd: [8]u8 = undefined;
            if (size < 8 or try source.readAt(body, &ssnd) != ssnd.len) return error.NotAiff;
            const skip: u64 = std.mem.readInt(u32, ssnd[0..4], .big);
            if (skip > size - 8) return error.NotAiff;
            sound = .{ .offset = body + 8 + skip, .len = size - 8 - skip };
        }
    }
    const f = format.?;
    const s = sound.?;
    // the frames `COMM` says, and no more than the sound chunk holds
    const frames = @min(f.frames, s.len / f.depth.frameBytes());
    if (frames == 0) return error.Empty;
    return .{ .audio_offset = s.offset, .audio_bytes = s.len, .frames = frames, .rate = f.rate, .depth = f.depth, .order = f.order };
}

/// An 80-bit IEEE extended number, big endian (a sign and 15 bits of exponent, then a
/// 64-bit mantissa whose top bit is the whole part), as a whole number of frames a second;
/// null for one that is not a whole number, or not a rate. Integers only.
fn rateOf(bytes: *const [10]u8) ?u32 {
    const head = std.mem.readInt(u16, bytes[0..2], .big);
    const mantissa = std.mem.readInt(u64, bytes[2..10], .big);
    if (head & 0x8000 != 0 or mantissa == 0) return null;
    const exponent = @as(i32, head & 0x7FFF) - 16383;
    if (exponent < 0 or exponent > 31) return null;
    const shift: u6 = @intCast(63 - exponent);
    // what is below the point must be nothing
    if (mantissa & ((@as(u64, 1) << shift) - 1) != 0) return null;
    return @intCast(mantissa >> shift);
}

const testing = std.testing;

/// A rate as an 80-bit extended number: the exponent that puts its top bit at the
/// mantissa's top, and the mantissa.
fn extended(rate: u32) [10]u8 {
    var out: [10]u8 = undefined;
    const top: u6 = @intCast(31 - @clz(rate));
    std.mem.writeInt(u16, out[0..2], @as(u16, 16383) + top, .big);
    std.mem.writeInt(u64, out[2..10], @as(u64, rate) << (63 - top), .big);
    return out;
}

test "a rate is read from its 80-bit form: each rate a deck or a desktop meets, and one that is no whole number refused" {
    for ([_]u32{ 1, 8_000, 22_050, 32_000, 44_100, 48_000, 88_200, 96_000, 176_400, 192_000, 0xFFFF_FFFF }) |rate|
        try testing.expectEqual(@as(?u32, rate), rateOf(&extended(rate)));
    // 44,100.5: a bit below the point
    var half = extended(44_100);
    std.mem.writeInt(u64, half[2..10], std.mem.readInt(u64, half[2..10], .big) | (@as(u64, 1) << (63 - 16)), .big);
    try testing.expectEqual(@as(?u32, null), rateOf(&half));
    // negative; below 1; past 32 bits; zero
    var negative = extended(44_100);
    negative[0] |= 0x80;
    try testing.expectEqual(@as(?u32, null), rateOf(&negative));
    try testing.expectEqual(@as(?u32, null), rateOf(&.{ 0x3F, 0xFE, 0x80, 0, 0, 0, 0, 0, 0, 0 }));
    try testing.expectEqual(@as(?u32, null), rateOf(&.{ 0x40, 0x1F, 0x80, 0, 0, 0, 0, 0, 0, 0 }));
    try testing.expectEqual(@as(?u32, null), rateOf(&.{ 0x40, 0x0E, 0, 0, 0, 0, 0, 0, 0, 0 }));
}
