//! A FLAC file's header, and the walk over its metadata blocks that the header reader, the
//! picture find and the tag readers share (docs/spec/audio.md); and a frame decoded, from
//! bytes its caller holds into samples of its caller's, by the header's facts
//! (docs/spec/decoders.md).
//!
//! A FLAC file is the four bytes `fLaC`, metadata blocks, then frames. A block is a byte
//! (the top bit set on the last block, the rest its kind), a 24-bit length, big endian,
//! and its body. The stream's facts are block 0, `STREAMINFO`. Some taggers put an ID3v2 tag
//! before the `fLaC`: it is passed over, and is no FLAC's tags.
const std = @import("std");
const constants = @import("../constants.zig");
const pcm = @import("pcm.zig");
const tags = @import("../tags.zig");
const Span = @import("../units.zig").Span;

pub const Error = error{
    /// Not a FLAC file, or its metadata does not hold together.
    NotFlac,
    /// It does not say how many frames it holds.
    Incomplete,
    /// Not stereo.
    UnsupportedChannels,
    /// Not 16 or 24 bits a sample.
    UnsupportedDepth,
    /// A frame holds more samples than `constants.audio.flac_max_block`, or fewer than 16.
    UnsupportedBlock,
    /// No audio in it.
    Empty,
    /// The source did not supply bytes the walk wanted.
    ReadFailed,
};

/// A FLAC file's facts, from its header. A value.
pub const Info = struct {
    /// Where the first frame's first byte is in the file.
    audio_offset: u64,
    /// Stereo frames of audio.
    frames: u64,
    rate: u32,
    depth: pcm.Depth,
    /// The fewest and the most samples a frame holds; equal when every frame but the last
    /// holds the same.
    min_block: u16,
    max_block: u16,

    pub fn bits(self: Info) u6 {
        return switch (self.depth) {
            .s16 => 16,
            .s24 => 24,
        };
    }
};

pub const Block = struct {
    kind: u7,
    last: bool,
    body: Span,
};

/// Where the file's `fLaC` is: its first byte, or the first after an ID3v2 tag. Null when the
/// file is no FLAC.
pub fn startOf(source: anytype) error{ReadFailed}!?u64 {
    var head: [10]u8 = undefined;
    const got = try source.readAt(0, &head);
    const at = tags.pastTag(head[0..got]) orelse 0;
    if (at == 0) return if (got >= 4 and std.mem.eql(u8, head[0..4], "fLaC")) 0 else null;
    return if (try source.readAt(at, head[0..4]) == 4 and std.mem.eql(u8, head[0..4], "fLaC")) at else null;
}

/// Where the walk over the metadata blocks stands. A value: it holds no pointer, and a
/// `ReadFailed` leaves it as it was.
pub const Blocks = struct {
    /// Where the next block's header is.
    at: u64,
    seen: u32 = 0,
    done: bool = false,

    /// The walk from the first block; null when the file is no FLAC.
    pub fn init(source: anytype) error{ReadFailed}!?Blocks {
        return .{ .at = 4 + (try startOf(source) orelse return null) };
    }

    /// The next block; null after the last, at the file's end, or after
    /// `constants.audio.max_blocks`.
    pub fn next(self: *Blocks, source: anytype) error{ReadFailed}!?Block {
        if (self.done or self.seen >= constants.audio.max_blocks) return null;
        var head: [4]u8 = undefined;
        if (try source.readAt(self.at, &head) != head.len) return null;
        const block: Block = .{
            .kind = @intCast(head[0] & 0x7F),
            .last = head[0] & 0x80 != 0,
            .body = .{ .offset = self.at + 4, .len = std.mem.readInt(u24, head[1..4], .big) },
        };
        self.at = block.body.offset + block.body.len;
        self.seen += 1;
        self.done = block.last;
        return block;
    }
};

/// Read the header through `source` (`readAt(offset, buffer) error{ReadFailed}!usize`).
pub fn parse(source: anytype) Error!Info {
    var walk = try Blocks.init(source) orelse return error.NotFlac;
    var info: ?Info = null;
    while (try walk.next(source)) |block| {
        if (block.kind == 0) {
            var s: [34]u8 = undefined;
            if (block.body.len < s.len or try source.readAt(block.body.offset, &s) != s.len) return error.NotFlac;
            // rate 20 bits, channels less one 3 bits, bits a sample less one 5 bits, samples 36 bits
            const packed_fields = std.mem.readInt(u64, s[10..18], .big);
            const rate: u32 = @intCast(packed_fields >> 44);
            const channels = (packed_fields >> 41 & 7) + 1;
            const sample_bits = (packed_fields >> 36 & 31) + 1;
            if (channels != 2) return error.UnsupportedChannels;
            const largest = std.mem.readInt(u16, s[2..4], .big);
            if (largest > constants.audio.flac_max_block or largest < 16) return error.UnsupportedBlock;
            info = .{
                .audio_offset = 0,
                .frames = packed_fields & 0xF_FFFF_FFFF,
                .rate = rate,
                .depth = switch (sample_bits) {
                    16 => .s16,
                    24 => .s24,
                    else => return error.UnsupportedDepth,
                },
                .min_block = std.mem.readInt(u16, s[0..2], .big),
                .max_block = largest,
            };
        } else if (block.kind == 127) return error.NotFlac;
        if (block.last) {
            var i = info orelse return error.NotFlac;
            if (i.frames == 0) return if (i.rate == 0) error.NotFlac else error.Incomplete;
            i.audio_offset = walk.at;
            return i;
        }
    }
    return error.NotFlac;
}

/// The most samples a frame holds, each channel: the format's, as the header reader takes it.
const max_block = constants.audio.flac_max_block;

pub const FrameError = error{
    /// The bytes do not begin with a frame, or the frame does not hold together.
    BadFrame,
    /// The frame's own check of itself failed: the bytes are not what was written.
    BadChecksum,
    /// The frame ends past the bytes given: more of the file is needed.
    Truncated,
    /// The frame is not as the file's header said: other channels or depth, or more
    /// samples than `max_block`.
    Mismatch,
};

/// What a decoded frame was.
pub const Frame = struct {
    /// The track's frame its first sample is.
    first: u64,
    /// How many samples it holds, each channel.
    samples: u16,
    /// How many bytes it took.
    bytes: usize,
};

/// A frame's samples, each channel its own: the caller's, and too large for a stack. (A
/// metadata block is `Block`.)
pub const Samples = [2][max_block]i32;

/// A frame's header: what it holds, before any of it is decoded.
pub const FrameHeader = struct {
    /// The track's frame its first sample is.
    first: u64,
    /// How many samples it holds, each channel.
    samples: u16,
    /// How the two channels are written: 1 as they are, 8 left and difference, 9 difference
    /// and right, 10 middle and difference.
    channels: u4,
    /// The header's length in bytes, its own check included.
    len: usize,
};

/// Read the frame header that begins `bytes` and check it against itself and the file:
/// the sync code, the header's own check, and the channels, depth and block the file's
/// header allows. A place in the file that passes is a frame's start.
pub fn frameHeader(info: *const Info, bytes: []const u8) FrameError!FrameHeader {
    var r: Bits = .{ .bytes = bytes };
    // the sync code, fourteen ones' worth: 0b11111111_111110, then a reserved zero
    if (try r.take(15) != 0x7FFC) return error.BadFrame;
    const variable = try r.take(1) == 1;
    const block_code = try r.take(4);
    const rate_code = try r.take(4);
    const channel_code = try r.take(4);
    const depth_code = try r.take(3);
    if (try r.take(1) != 0) return error.BadFrame;
    const number = try r.number();
    const samples: u32 = switch (block_code) {
        0 => return error.BadFrame,
        1 => 192,
        2...5 => @as(u32, 576) << @intCast(block_code - 2),
        6 => try r.take(8) + 1,
        7 => try r.take(16) + 1,
        else => @as(u32, 256) << @intCast(block_code - 8),
    };
    // a rate given in the frame is the file's own again: only its bytes are passed over
    switch (rate_code) {
        12 => _ = try r.take(8),
        13, 14 => _ = try r.take(16),
        15 => return error.BadFrame,
        else => {},
    }
    const header_len = r.at / 8;
    const header_crc = try r.take(8);
    if (crc8(bytes[0..header_len]) != header_crc) return error.BadChecksum;

    if (samples > max_block or samples > info.max_block) return error.Mismatch;
    const bits_a_sample: u6 = switch (depth_code) {
        0 => info.bits(),
        4 => 16,
        6 => 24,
        else => return error.Mismatch,
    };
    if (bits_a_sample != info.bits()) return error.Mismatch;
    if (channel_code != 1 and (channel_code < 8 or channel_code > 10)) return error.Mismatch;
    // a file whose frames are all one size numbers its frames; one whose sizes vary
    // numbers each frame's first sample
    const first = if (variable) number else number * info.min_block;
    if (first >= info.frames) return error.Mismatch;
    return .{ .first = first, .samples = @intCast(samples), .channels = @intCast(channel_code), .len = header_len + 1 };
}

/// Decode the frame that begins `bytes`, into `out[0]` (left) and `out[1]` (right).
/// `bytes` may run past the frame's end; `Truncated` means it ends before it.
pub fn decode(info: *const Info, bytes: []const u8, out: *Samples) FrameError!Frame {
    const h = try frameHeader(info, bytes);
    var r: Bits = .{ .bytes = bytes, .at = h.len * 8 };
    const samples = h.samples;
    const channel_code = h.channels;
    const bits_a_sample = info.bits();
    const n: usize = samples;
    for (0..2) |ch| {
        // the difference of two channels needs one bit more than either
        const is_side = (channel_code == 8 and ch == 1) or (channel_code == 9 and ch == 0) or (channel_code == 10 and ch == 1);
        try subframe(&r, out[ch][0..n], bits_a_sample + @intFromBool(is_side));
    }
    r.alignToByte();
    const body_len = r.at / 8;
    const frame_crc = try r.take(16);
    if (crc16(bytes[0..body_len]) != frame_crc) return error.BadChecksum;

    switch (channel_code) {
        8 => for (out[0][0..n], out[1][0..n]) |left, *side| {
            side.* = left - side.*;
        },
        9 => for (out[0][0..n], out[1][0..n]) |*side, right| {
            side.* = side.* + right;
        },
        10 => for (out[0][0..n], out[1][0..n]) |*mid, *side| {
            // the middle was halved when written; the difference's low bit is the bit lost
            const m = (mid.* << 1) | (side.* & 1);
            const s = side.*;
            mid.* = (m + s) >> 1;
            side.* = (m - s) >> 1;
        },
        else => {},
    }
    return .{ .first = h.first, .samples = samples, .bytes = r.at / 8 };
}

fn subframe(r: *Bits, out: []i32, sample_bits: u6) FrameError!void {
    if (try r.take(1) != 0) return error.BadFrame;
    const kind = try r.take(6);
    // low bits that are zero in every sample of the subframe are left out and put back
    var wasted: u6 = 0;
    if (try r.take(1) == 1) {
        const more = try r.unary();
        if (more + 1 >= sample_bits) return error.BadFrame;
        wasted = @intCast(more + 1);
    }
    const depth: u6 = sample_bits - wasted;
    if (kind == 0) {
        const v = try r.signed(depth);
        @memset(out, v);
    } else if (kind == 1) {
        for (out) |*s| s.* = try r.signed(depth);
    } else if (kind >= 8 and kind <= 12) {
        const order: usize = kind - 8;
        if (order > out.len) return error.BadFrame;
        for (out[0..order]) |*s| s.* = try r.signed(depth);
        try residual(r, out, order);
        switch (order) {
            0 => {},
            1 => for (1..out.len) |i| {
                out[i] +%= out[i - 1];
            },
            2 => for (2..out.len) |i| {
                out[i] +%= 2 *% out[i - 1] -% out[i - 2];
            },
            3 => for (3..out.len) |i| {
                out[i] +%= 3 *% out[i - 1] -% 3 *% out[i - 2] +% out[i - 3];
            },
            else => for (4..out.len) |i| {
                out[i] +%= 4 *% out[i - 1] -% 6 *% out[i - 2] +% 4 *% out[i - 3] -% out[i - 4];
            },
        }
    } else if (kind >= 32) {
        const order: usize = kind - 31;
        if (order > out.len) return error.BadFrame;
        for (out[0..order]) |*s| s.* = try r.signed(depth);
        const precision = try r.take(4);
        if (precision == 15) return error.BadFrame;
        const shift = try r.signed(5);
        if (shift < 0) return error.BadFrame;
        var coefficients: [32]i32 = undefined;
        for (coefficients[0..order]) |*c| c.* = try r.signed(@intCast(precision + 1));
        try residual(r, out, order);
        for (order..out.len) |i| {
            var sum: i64 = 0;
            for (coefficients[0..order], 0..) |c, j| sum += @as(i64, c) * out[i - 1 - j];
            out[i] +%= @truncate(sum >> @intCast(shift));
        }
    } else return error.BadFrame;
    if (wasted != 0) for (out) |*s| {
        s.* <<= @intCast(wasted);
    };
}

/// What prediction left over, for the samples after the first `order`: the block is cut
/// into equal parts, each with its own Rice parameter, or its values written as they are.
fn residual(r: *Bits, out: []i32, order: usize) FrameError!void {
    const method = try r.take(2);
    if (method > 1) return error.BadFrame;
    const parameter_bits: u6 = if (method == 0) 4 else 5;
    const escape: u32 = if (method == 0) 15 else 31;
    const partition_order: u5 = @intCast(try r.take(4));
    const parts = @as(usize, 1) << partition_order;
    if (out.len % parts != 0) return error.BadFrame;
    const each = out.len / parts;
    if (each < order and parts > 1) return error.BadFrame;
    var at: usize = order;
    for (0..parts) |p| {
        const end = (p + 1) * each;
        if (end < at) return error.BadFrame;
        const parameter = try r.take(parameter_bits);
        if (parameter == escape) {
            const raw: u6 = @intCast(try r.take(5));
            for (out[at..end]) |*s| s.* = if (raw == 0) 0 else try r.signed(raw);
        } else {
            const k: u6 = @intCast(parameter);
            for (out[at..end]) |*s| {
                const high = try r.unary();
                const low = if (k == 0) 0 else try r.take(k);
                const folded: u32 = (high << @intCast(k)) | low;
                // even numbers are zero and up, odd ones below zero
                s.* = @as(i32, @intCast(folded >> 1)) ^ -@as(i32, @intCast(folded & 1));
            }
        }
        at = end;
    }
}

/// Bits from the top of each byte.
const Bits = struct {
    bytes: []const u8,
    /// How many bits have been taken.
    at: usize = 0,

    fn take(self: *Bits, count: u6) FrameError!u32 {
        std.debug.assert(count <= 32);
        if (self.at + count > self.bytes.len * 8) return error.Truncated;
        var v: u64 = 0;
        var need: usize = count;
        while (need > 0) {
            const byte = self.bytes[self.at / 8];
            const have = 8 - self.at % 8;
            const n = @min(have, need);
            const shifted = (byte >> @intCast(have - n)) & ((@as(u16, 1) << @intCast(n)) - 1);
            v = v << @intCast(n) | shifted;
            self.at += n;
            need -= n;
        }
        return @intCast(v);
    }

    fn signed(self: *Bits, count: u6) FrameError!i32 {
        if (count == 0) return 0;
        const v = try self.take(count);
        if (count == 32) return @bitCast(v);
        const sign = @as(u32, 1) << @intCast(count - 1);
        return @as(i32, @intCast(v ^ sign)) - @as(i32, @intCast(sign));
    }

    /// How many zeros before the next one, which is taken too.
    fn unary(self: *Bits) FrameError!u32 {
        var zeros: u32 = 0;
        while (true) {
            if (self.at >= self.bytes.len * 8) return error.Truncated;
            const byte = self.bytes[self.at / 8];
            const have: u4 = @intCast(8 - self.at % 8);
            const rest: u8 = byte & @as(u8, @truncate((@as(u16, 1) << have) - 1));
            if (rest == 0) {
                zeros += have;
                self.at += have;
                continue;
            }
            // the top one among the bits left in this byte
            const lead: u32 = @clz(rest) - (8 - @as(u32, have));
            zeros += lead;
            self.at += lead + 1;
            return zeros;
        }
    }

    /// A frame's number or its first sample's, written as UTF-8 writes a character, up to
    /// 36 bits.
    fn number(self: *Bits) FrameError!u64 {
        const first = try self.take(8);
        if (first < 0x80) return first;
        const extra: u32 = @clz(~@as(u8, @intCast(first))) - 1;
        if (extra == 0 or extra > 6) return error.BadFrame;
        var v: u64 = if (extra == 6) 0 else first & ((@as(u32, 0x3F) >> @intCast(extra)));
        for (0..extra) |_| {
            const next = try self.take(8);
            if (next & 0xC0 != 0x80) return error.BadFrame;
            v = v << 6 | (next & 0x3F);
        }
        return v;
    }

    fn alignToByte(self: *Bits) void {
        self.at = (self.at + 7) / 8 * 8;
    }
};

fn crc8(bytes: []const u8) u8 {
    var crc: u8 = 0;
    for (bytes) |b| {
        crc ^= b;
        for (0..8) |_| crc = if (crc & 0x80 != 0) (crc << 1) ^ 0x07 else crc << 1;
    }
    return crc;
}

const crc16_table: [256]u16 = table: {
    @setEvalBranchQuota(10_000);
    var t: [256]u16 = undefined;
    for (&t, 0..) |*e, i| {
        var crc: u16 = @as(u16, @intCast(i)) << 8;
        for (0..8) |_| crc = if (crc & 0x8000 != 0) (crc << 1) ^ 0x8005 else crc << 1;
        e.* = crc;
    }
    break :table t;
};

fn crc16(bytes: []const u8) u16 {
    var crc: u16 = 0;
    for (bytes) |b| crc = (crc << 8) ^ crc16_table[(crc >> 8) ^ b];
    return crc;
}

const testing = std.testing;

test "the walk over blocks ends at the last, and at its bound when none is last" {
    const Bytes = @import("../tags.zig").Bytes;
    const two = "fLaC" ++ "\x01\x00\x00\x02ab" ++ "\x84\x00\x00\x01c" ++ "\x00\x00\x00\x00";
    var walk = (try Blocks.init(Bytes{ .bytes = two })).?;
    const a = (try walk.next(Bytes{ .bytes = two })).?;
    try std.testing.expectEqual(Block{ .kind = 1, .last = false, .body = .{ .offset = 8, .len = 2 } }, a);
    const b = (try walk.next(Bytes{ .bytes = two })).?;
    try std.testing.expectEqual(Block{ .kind = 4, .last = true, .body = .{ .offset = 14, .len = 1 } }, b);
    try std.testing.expectEqual(@as(?Block, null), try walk.next(Bytes{ .bytes = two }));

    const count = constants.audio.max_blocks + 2;
    var file: [4 + 4 * count]u8 = undefined;
    @memcpy(file[0..4], "fLaC");
    for (0..count) |i| @memcpy(file[4 + 4 * i ..][0..4], "\x01\x00\x00\x00");
    var long = (try Blocks.init(Bytes{ .bytes = &file })).?;
    var seen: usize = 0;
    while (try long.next(Bytes{ .bytes = &file })) |_| seen += 1;
    try std.testing.expectEqual(@as(usize, constants.audio.max_blocks), seen);

    try std.testing.expectEqual(@as(?Blocks, null), try Blocks.init(Bytes{ .bytes = "RIFF" }));
}

test "a frame's header checks itself: one byte changed fails its check, and one cut short asks for more" {
    const info: Info = .{ .audio_offset = 42, .frames = 100_000, .rate = 44_100, .depth = .s16, .min_block = 4096, .max_block = 4096 };
    // a frame header: sync, a size given at its end (7) with the stream's rate, independent
    // channels, 16 bits; frame 0; 4,096 samples; its check
    var frame = [_]u8{ 0xFF, 0xF8, 0x70, 0x18, 0x00, 0x0F, 0xFF, 0 };
    frame[7] = crc8(frame[0..7]);
    const h = try frameHeader(&info, &frame);
    try testing.expectEqual(@as(u64, 0), h.first);
    try testing.expectEqual(@as(u16, 4096), h.samples);
    frame[4] ^= 1;
    try testing.expectError(error.BadChecksum, frameHeader(&info, &frame));
    try testing.expectError(error.Truncated, frameHeader(&info, frame[0..5]));
}

/// A frame of `samples` samples, 16 bits, each channel one value throughout (a constant
/// subframe), numbered `number` in a file of fixed blocks: 16 bytes.
fn constantFrame(number: u7, samples: u16, left: i16, right: i16) [16]u8 {
    var out: [16]u8 = undefined;
    // sync, fixed blocks; a size given at the header's end in 16 bits, the stream's rate;
    // two channels as they are, 16 bits; the frame's number; its samples less one; its check
    out[0..4].* = .{ 0xFF, 0xF8, 0x70, 0x18 };
    out[4] = number;
    std.mem.writeInt(u16, out[5..7], samples - 1, .big);
    out[7] = crc8(out[0..7]);
    // a subframe each: constant, no wasted bits, then its one value
    out[8] = 0;
    std.mem.writeInt(i16, out[9..11], left, .big);
    out[11] = 0;
    std.mem.writeInt(i16, out[12..14], right, .big);
    std.mem.writeInt(u16, out[14..16], crc16(out[0..14]), .big);
    return out;
}

const decoding_file = @import("decoding.zig");

const NoMp3 = @import("decoding.zig").NoMp3;

/// Too large for a stack.
var file_decoding: decoding_file.Decoding(4096, NoMp3) = .{};

/// Four frames of 4,096 samples: frame `i` holds `i + 1` on the left and twice its
/// negative on the right.
fn fourFrames() [64]u8 {
    var out: [64]u8 = undefined;
    for (0..4) |i| {
        const v: i16 = @intCast(i + 1);
        out[i * 16 ..][0..16].* = constantFrame(@intCast(i), 4096, v, -2 * v);
    }
    return out;
}

const four_header: @import("header.zig").Header = .{ .flac = .{ .audio_offset = 0, .frames = 4 * 4096, .rate = 44_100, .depth = .s16, .min_block = 4096, .max_block = 4096 } };

/// Whether `frames`, a run from the track's frame `first`, are the four frames' samples at
/// 24-bit scale.
fn expectFour(first: usize, frames: []const [2]i32) !void {
    for (frames, first..) |f, at| {
        const v: i32 = @intCast(at / 4096 + 1);
        try testing.expectEqual([2]i32{ v * 256, -2 * v * 256 }, f);
    }
}

test "a file's decoding of a FLAC: a run across frames at 24-bit scale, a frame a call the same frames as all at once, and again from its resume point" {
    const file = fourFrames();
    const window: decoding_file.Window = .{ .bytes = &file, .file_bytes = file.len, .read_end = true };
    const d = &file_decoding;
    // a run that begins in the second frame and ends in the third
    const run: @import("convert.zig").Frames = .{ .first = 6000, .count = 4096 };

    d.begin(four_header);
    try expectFour(6000, d.frames(four_header, window, run, std.math.maxInt(u32)).ready);
    try testing.expectEqual(@as(u32, 3), d.frames_decoded);
    try testing.expectEqual(@as(u64, 48), d.cursor);
    // asked before any frame was decoded, its resume point is the file's start
    try testing.expectEqual(@as(?decoding_file.Point, null), d.noted);
    // asked as a pass asks, after the runs before it: the frame at or before its first,
    // the second, at byte 16
    d.begin(four_header);
    try expectFour(0, d.frames(four_header, window, .{ .first = 0, .count = 4096 }, std.math.maxInt(u32)).ready);
    try expectFour(4096, d.frames(four_header, window, .{ .first = 4096, .count = 1904 }, std.math.maxInt(u32)).ready);
    try testing.expectEqual(@as(?decoding_file.Point, .{ .byte = 0, .frame = 0 }), d.noted);
    try expectFour(6000, d.frames(four_header, window, run, std.math.maxInt(u32)).ready);
    try testing.expectEqual(@as(?decoding_file.Point, .{ .byte = 16, .frame = 4096 }), d.noted);

    // a frame a call: later twice, each with one more decoded, then the same frames
    d.begin(four_header);
    try testing.expectEqual(decoding_file.Supply.later, d.frames(four_header, window, run, 1));
    try testing.expectEqual(@as(u32, 1), d.frames_decoded);
    try testing.expectEqual(decoding_file.Supply.later, d.frames(four_header, window, run, 1));
    try testing.expectEqual(@as(u32, 2), d.frames_decoded);
    try expectFour(6000, d.frames(four_header, window, run, 1).ready);
    try testing.expectEqual(@as(u32, 3), d.frames_decoded);
    try testing.expectEqual(@as(u64, 48), d.cursor);
    // the run after it, asked a frame a call: the fourth frame is the track's last, and
    // the call that decodes it is ready
    try expectFour(10_096, d.frames(four_header, window, .{ .first = 10_096, .count = 4096 }, 1).ready);
    try testing.expect(d.decoded_end);

    // again from the first run's point, with only the bytes from there: two frames decoded
    d.resumeAt(four_header, .{ .byte = 16, .frame = 4096 });
    try testing.expectEqual(@as(u64, 16), d.keepFrom(four_header, run));
    const resumed: decoding_file.Window = .{ .bytes = file[16..], .base = 16, .file_bytes = file.len, .read_end = true };
    try expectFour(6000, d.frames(four_header, resumed, run, std.math.maxInt(u32)).ready);
    try testing.expectEqual(@as(u32, 2), d.frames_decoded);

    // the track's last run reaches past it: its frames and then silence
    const got = d.frames(four_header, resumed, .{ .first = 14_000, .count = 4096 }, std.math.maxInt(u32)).ready;
    try expectFour(14_000, got[0 .. 16_384 - 14_000]);
    for (got[16_384 - 14_000 ..]) |f| try testing.expectEqual([2]i32{ 0, 0 }, f);
}

test "a file's decoding of a FLAC: a frame that fails its check, one out of its place, and bytes that end early are lost and said; bytes still coming wait" {
    const d = &file_decoding;
    const run: @import("convert.zig").Frames = .{ .first = 4096, .count = 4096 };
    // the second frame's value changed under its check
    var file = fourFrames();
    file[16 + 10] ^= 1;
    d.begin(four_header);
    try testing.expectEqual(decoding_file.Supply.lost, d.frames(four_header, .{ .bytes = &file, .file_bytes = file.len, .read_end = true }, run, std.math.maxInt(u32)));
    try testing.expectEqual(@as(?decoding_file.Failed, .{ .at = 16, .why = .bad_checksum }), d.failed);
    try testing.expectEqual(@as(u32, 1), d.frames_decoded);

    // the third frame where the second should be
    file = fourFrames();
    file[16..32].* = file[32..48].*;
    d.begin(four_header);
    try testing.expectEqual(decoding_file.Supply.lost, d.frames(four_header, .{ .bytes = &file, .file_bytes = file.len, .read_end = true }, run, std.math.maxInt(u32)));
    try testing.expectEqual(@as(?decoding_file.Failed, .{ .at = 16, .why = .out_of_place }), d.failed);

    // bytes that are no frame
    file = fourFrames();
    file[16] = 0;
    d.begin(four_header);
    try testing.expectEqual(decoding_file.Supply.lost, d.frames(four_header, .{ .bytes = &file, .file_bytes = file.len, .read_end = true }, run, std.math.maxInt(u32)));
    try testing.expectEqual(@as(?decoding_file.Failed, .{ .at = 16, .why = .bad_frame }), d.failed);

    // a frame and a half arrived: more is wanted while more comes; the drive gone, lost,
    // with no frame to blame
    file = fourFrames();
    d.begin(four_header);
    try testing.expectEqual(decoding_file.Supply.wait, d.frames(four_header, .{ .bytes = file[0..24], .file_bytes = file.len, .read_end = false }, run, std.math.maxInt(u32)));
    try testing.expectEqual(@as(u32, 1), d.frames_decoded);
    try testing.expectEqual(decoding_file.Supply.lost, d.frames(four_header, .{ .bytes = file[0..24], .file_bytes = file.len, .read_end = true }, run, std.math.maxInt(u32)));
    try testing.expectEqual(@as(?decoding_file.Failed, null), d.failed);
}

test "a file's decoding of a FLAC: runs with everything held let go between them are the frames a front-to-back decode gives, and a first frame not numbered 0 is refused" {
    const file = fourFrames();
    const window: decoding_file.Window = .{ .bytes = &file, .file_bytes = file.len, .read_end = true };
    const d = &file_decoding;
    d.begin(four_header);
    // each run begins past every frame held, in a later frame or the one after: all that
    // is held is let go, and the next frame decoded is still the one expected
    for ([_]u64{ 0, 4196, 9000, 12_288, 16_000 }) |first| {
        try expectFour(@intCast(first), d.frames(four_header, window, .{ .first = first, .count = 100 }, std.math.maxInt(u32)).ready);
        try testing.expectEqual(@as(?decoding_file.Failed, null), d.failed);
    }
    try testing.expectEqual(@as(u32, 4), d.frames_decoded);
    // and a pass's own order, a run after a run with nothing between, a frame a call
    d.begin(four_header);
    var first: u64 = 0;
    while (first < 4 * 4096) : (first += 1000) {
        const frames = while (true) {
            switch (d.frames(four_header, window, .{ .first = first, .count = 1000 }, 1)) {
                .later => {},
                .ready => |frames| break frames,
                .wait, .lost => return error.TestUnexpectedResult,
            }
        };
        try expectFour(@intCast(first), frames[0..@intCast(@min(1000, 4 * 4096 - first))]);
    }

    // a file cut out of a longer one and not numbered again: its first frame is the
    // second's number, and it is refused by name at its first byte
    d.begin(four_header);
    try testing.expectEqual(decoding_file.Supply.lost, d.frames(four_header, .{ .bytes = file[16..], .file_bytes = file.len - 16, .read_end = true }, .{ .first = 0, .count = 100 }, std.math.maxInt(u32)));
    try testing.expectEqual(@as(?decoding_file.Failed, .{ .at = 0, .why = .out_of_place }), d.failed);
}

/// Too large for a stack.
var file_converting: @import("converting.zig").Converting(NoMp3) = .{};

test "a FLAC converted: its frames as the form's words, chunk after chunk over the frames' edges" {
    const converting = @import("converting.zig");
    const file = fourFrames();
    const window: decoding_file.Window = .{ .bytes = &file, .file_bytes = file.len, .read_end = true };
    const c = &file_converting;
    try testing.expectEqual(@as(?u64, 4 * 4096), converting.framesOf(four_header));
    c.begin(four_header);
    var out: [converting.chunk_bytes]u8 = undefined;
    var rows: [converting.chunk_rows]@import("../model.zig").waveform.Column = undefined;
    var chunk: usize = 0;
    while (true) : (chunk += 1) {
        const made = switch (c.step(window, &out, &rows)) {
            .made => |made| made,
            .done => break,
            .wait, .lost => return error.TestUnexpectedResult,
        };
        try testing.expectEqual(@as(u32, 4096), made.frames);
        // frame `chunk` of the file: its 16-bit values, a zero byte under each
        const v: i16 = @intCast(chunk + 1);
        var want: [6]u8 = @splat(0);
        std.mem.writeInt(i16, want[1..3], v, .little);
        std.mem.writeInt(i16, want[4..6], -2 * v, .little);
        for (0..4096) |i| try testing.expectEqualSlices(u8, &want, out[i * 6 ..][0..6]);
    }
    try testing.expectEqual(@as(usize, 4), chunk);
    try testing.expectEqual(@as(u32, 0), c.held());
}

test "a FLAC converted in memory that held something else: begin sets all it reads, for more frames than the decoding keeps places of" {
    const converting = @import("converting.zig");
    var file: [100 * 16]u8 = undefined;
    for (0..100) |i| file[i * 16 ..][0..16].* = constantFrame(@intCast(i), 4096, @intCast(i + 1), 0);
    var header = four_header;
    header.flac.frames = 100 * 4096;
    const c = &file_converting;
    @memset(std.mem.asBytes(c), 0xAB);
    c.begin(header);
    var out: [converting.chunk_bytes]u8 = undefined;
    var rows: [converting.chunk_rows]@import("../model.zig").waveform.Column = undefined;
    for (0..100) |i| {
        const step = c.step(.{ .bytes = &file, .file_bytes = file.len, .read_end = true }, &out, &rows);
        try testing.expectEqual(@as(u32, 4096), step.made.frames);
        try testing.expectEqualSlices(u8, &.{ 0, @intCast(i + 1), 0, 0, 0, 0 }, out[0..6]);
    }
    try testing.expect(c.step(.{ .bytes = &file, .file_bytes = file.len, .read_end = true }, &out, &rows) == .done);
    try testing.expectEqual(@as(u32, 0), c.held());
}

test "a FLAC converted as it arrives, a frame's bytes at a time, with what is before keepFrom let go: the same words, and keepFrom the next frame's byte" {
    const converting = @import("converting.zig");
    const file = fourFrames();
    const c = &file_converting;
    c.begin(four_header);
    var out: [converting.chunk_bytes]u8 = undefined;
    var rows: [converting.chunk_rows]@import("../model.zig").waveform.Column = undefined;
    var arrived: usize = 0;
    var chunk: usize = 0;
    var waits: u32 = 0;
    while (true) {
        // after the last chunk nothing more is wanted, and it stays where it was
        try testing.expectEqual(@as(u64, @min(chunk, 3)) * 16, c.keepFrom());
        const from: usize = @intCast(@min(c.keepFrom(), arrived));
        const window: decoding_file.Window = .{ .bytes = file[from..arrived], .base = from, .file_bytes = file.len, .read_end = arrived == file.len };
        switch (c.step(window, &out, &rows)) {
            .made => |made| {
                try testing.expectEqual(@as(u32, 4096), made.frames);
                const v: i16 = @intCast(chunk + 1);
                var want: [6]u8 = @splat(0);
                std.mem.writeInt(i16, want[1..3], v, .little);
                std.mem.writeInt(i16, want[4..6], -2 * v, .little);
                for (0..4096) |i| try testing.expectEqualSlices(u8, &want, out[i * 6 ..][0..6]);
                chunk += 1;
            },
            .wait => {
                waits += 1;
                arrived += 16;
            },
            .done => break,
            .lost => return error.TestUnexpectedResult,
        }
    }
    try testing.expectEqual(@as(usize, 4), chunk);
    try testing.expectEqual(@as(u32, 4), waits);
}
