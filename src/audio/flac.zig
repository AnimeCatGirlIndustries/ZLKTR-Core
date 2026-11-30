//! A FLAC file's header, and the walk over its metadata blocks that the header reader, the
//! picture find and the tag readers share. docs/spec/audio.md.
//!
//! A FLAC file is the four bytes `fLaC`, metadata blocks, then frames. A block is a byte
//! (the top bit set on the last block, the rest its kind), a 24-bit length, big endian,
//! and its body. The stream's facts are block 0, `STREAMINFO`.
const std = @import("std");
const constants = @import("../constants.zig");
const pcm = @import("pcm.zig");
const Span = @import("../tags.zig").Span;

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

/// Where the walk over the metadata blocks stands. A value: it holds no pointer, and a
/// `ReadFailed` leaves it as it was.
pub const Blocks = struct {
    /// Where the next block's header is.
    at: u64 = 4,
    seen: u32 = 0,
    done: bool = false,

    /// The walk from the first block; null when the file does not begin `fLaC`.
    pub fn init(source: anytype) error{ReadFailed}!?Blocks {
        var magic: [4]u8 = undefined;
        if (try source.readAt(0, &magic) != magic.len or !std.mem.eql(u8, &magic, "fLaC")) return null;
        return .{};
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
