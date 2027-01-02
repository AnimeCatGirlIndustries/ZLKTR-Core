//! A file's header, whatever its container: the one choice among them, by its first four
//! bytes, and each fault as a refusal of the shared set. docs/spec/audio.md.
const std = @import("std");
const Span = @import("../units.zig").Span;
const Refusal = @import("../refusal.zig").Refusal;
const pcm = @import("pcm.zig");
const wav = @import("wav.zig");
const aiff = @import("aiff.zig");
const flac = @import("flac.zig");
const mp3 = @import("mp3.zig");
const tail = @import("tail.zig");

/// What a file's header says: its samples as they lie (a WAV's, an AIFF's), where a run of
/// frames is found by arithmetic; or a FLAC's or an MP3's, which are decoded in order. A
/// value.
pub const Header = union(enum) {
    pcm: pcm.Info,
    flac: flac.Info,
    mp3: mp3.Info,

    /// Frames of audio, of the file's own rate.
    pub fn frames(header: Header) u64 {
        return switch (header) {
            inline else => |info| info.frames,
        };
    }

    pub fn rate(header: Header) u32 {
        return switch (header) {
            inline else => |info| info.rate,
        };
    }

    /// Bits a sample as the file holds them; none for an MP3, whose samples its decoder
    /// makes.
    pub fn bits(header: Header) ?u8 {
        return switch (header) {
            .pcm => |info| if (info.depth == .s16) 16 else 24,
            .flac => |info| info.bits(),
            .mp3 => null,
        };
    }

    /// Where the audio begins in the file: the first sample, the first frame.
    pub fn audioOffset(header: Header) u64 {
        return switch (header) {
            inline else => |info| info.audio_offset,
        };
    }

    /// The audio key's region (docs/spec/audio-key.md) in a file of `file_bytes`: a WAV's
    /// or an AIFF's audio bytes that are present; a FLAC's or an MP3's from its first frame of
    /// audio to the tags at the file's end, which are looked for through `source` (`readAt`, as
    /// `parse`'s) in at most three short reads.
    pub fn region(header: Header, source: anytype, file_bytes: u64) error{ReadFailed}!Span {
        const offset, const len = switch (header) {
            .pcm => |info| .{ info.audio_offset, @min(info.audio_bytes, file_bytes -| info.audio_offset) },
            inline .flac, .mp3 => |info| .{ info.audio_offset, try tail.endOf(source, info.audio_offset, file_bytes) -| info.audio_offset },
        };
        return .{ .offset = offset, .len = len };
    }
};

pub const Error = wav.Error || aiff.Error || flac.Error || mp3.Error || error{
    /// None of the containers taken.
    UnknownFormat,
};

/// Read the header of a file of `file_bytes` through `source` (`readAt(offset, buffer) error{ReadFailed}!usize`),
/// by the container its first bytes name, an ID3v2 tag before a FLAC's passed over. Nothing is kept: a `ReadFailed` is called
/// again when the source holds more. An MP3 whose tag does not say its length is read to its
/// end: a caller that holds only part of a file at once asks `start` instead.
pub fn parse(source: anytype, file_bytes: u64) Error!Header {
    switch (try start(source, file_bytes)) {
        .said => |header| return header,
        .count => |found| {
            var counting = found;
            return .{ .mp3 = try counting.run(source) };
        },
    }
}

/// What a file's start says: its header, or that it is an MP3 whose frames are to be counted.
pub const Start = union(enum) {
    said: Header,
    count: mp3.Counting,
};

/// Read a file's start through `source`, as `parse`, and no frame after an MP3's first two.
pub fn start(source: anytype, file_bytes: u64) Error!Start {
    var magic: [4]u8 = undefined;
    if (try source.readAt(0, &magic) != magic.len) return error.UnknownFormat;
    if (std.mem.eql(u8, &magic, "RIFF")) return .{ .said = .{ .pcm = try wav.parse(source, file_bytes) } };
    if (std.mem.eql(u8, &magic, "FORM")) return .{ .said = .{ .pcm = try aiff.parse(source) } };
    if (try flac.startOf(source) != null) return .{ .said = .{ .flac = try flac.parse(source) } };
    // an ID3v2 tag, or a frame's sync at the file's start
    if (std.mem.eql(u8, magic[0..3], "ID3") or (magic[0] == 0xFF and magic[1] & 0xE0 == 0xE0)) return switch (try mp3.start(source)) {
        .said => |info| .{ .said = .{ .mp3 = info } },
        .count => |counting| .{ .count = counting },
    };
    return error.UnknownFormat;
}

/// The refusal a header's fault is, in the one set every program shares.
pub fn refusal(e: Error) Refusal {
    return switch (e) {
        error.UnknownFormat => .unknown_format,
        error.NotWav => .not_wav,
        error.NotAiff => .not_aiff,
        error.NotFlac => .not_flac,
        error.NotMp3 => .not_mp3,
        error.UnsupportedBlock => .unsupported_block,
        error.Incomplete => .incomplete,
        error.UnsupportedEncoding => .unsupported_encoding,
        error.UnsupportedChannels => .unsupported_channels,
        error.UnsupportedDepth => .unsupported_depth,
        error.UnsupportedRate => .unsupported_rate,
        error.Empty => .empty,
        error.ReadFailed => .read_failed,
    };
}

const testing = std.testing;
const Bytes = @import("../tags.zig").Bytes;

test "each fault is its own refusal of the shared set" {
    const faults = @typeInfo(Error).error_set.error_names.?;
    var seen: std.EnumSet(Refusal) = .empty;
    inline for (faults) |name| {
        const r = refusal(@field(Error, name));
        try testing.expect(!seen.contains(r));
        seen.insert(r);
    }
    try testing.expectEqual(Refusal.not_mp3, refusal(error.NotMp3));
    try testing.expectEqual(@as(u16, 44), @backingInt(Refusal.not_mp3));
}

test "the accessors read each kind alike" {
    const p: Header = .{ .pcm = .{ .audio_offset = 44, .audio_bytes = 4001, .frames = 1000, .rate = 48_000, .depth = .s24, .order = .little } };
    try testing.expectEqual(@as(u64, 1000), p.frames());
    try testing.expectEqual(@as(u32, 48_000), p.rate());
    try testing.expectEqual(@as(?u8, 24), p.bits());
    try testing.expectEqual(@as(u64, 44), p.audioOffset());
    const m: Header = .{ .mp3 = .{ .audio_offset = 417, .frames = 1, .rate = 44_100, .skip = 529 } };
    try testing.expectEqual(@as(?u8, null), m.bits());
}

test "a WAV's region is the audio's present bytes, whole and cut short, and needs no byte of the file" {
    var none: u32 = 0;
    const unread: Failing = .{ .left = &none };
    const p: Header = .{ .pcm = .{ .audio_offset = 44, .audio_bytes = 4001, .frames = 1000, .rate = 44_100, .depth = .s16, .order = .little } };
    // the chunk's odd byte past the last frame is in it; what follows the chunk is not
    try testing.expectEqual(Span{ .offset = 44, .len = 4001 }, try p.region(unread, 44 + 4002 + 100));
    // a file cut short of what its chunk says is keyed by what it holds
    try testing.expectEqual(Span{ .offset = 44, .len = 1000 }, try p.region(unread, 44 + 1000));
    try testing.expectEqual(Span{ .offset = 44, .len = 0 }, try p.region(unread, 10));
}

/// A file in memory whose reads are counted.
const Counted = struct {
    bytes: []const u8,
    reads: *u32,

    pub fn readAt(self: Counted, offset: u64, buffer: []u8) error{ReadFailed}!usize {
        self.reads.* += 1;
        return (Bytes{ .bytes = self.bytes }).readAt(offset, buffer);
    }
};

/// A file in memory that answers `left` reads and no more.
const Failing = struct {
    bytes: []const u8 = "",
    left: *u32,

    pub fn readAt(self: Failing, offset: u64, buffer: []u8) error{ReadFailed}!usize {
        if (self.left.* == 0) return error.ReadFailed;
        self.left.* -= 1;
        return (Bytes{ .bytes = self.bytes }).readAt(offset, buffer);
    }
};

test "the region vectors: an MP3's or a FLAC's audio is the same bytes whatever tags stand before and after it" {
    var lines = std.mem.tokenizeScalar(u8, @embedFile("testdata/regions.txt"), '\n');
    var count: usize = 0;
    var file: [4096]u8 = undefined;
    while (lines.next()) |line| {
        if (line[0] == '#') continue;
        var fields = std.mem.tokenizeScalar(u8, line, ' ');
        const name = fields.next().?;
        const bytes = try std.fmt.hexToBytes(&file, fields.next().?);
        const expected: Span = .{ .offset = try std.fmt.parseInt(u64, fields.next().?, 10), .len = try std.fmt.parseInt(u64, fields.next().?, 10) };
        var reads: u32 = 0;
        const source: Counted = .{ .bytes = bytes, .reads = &reads };
        const header = try parse(source, bytes.len);
        reads = 0;
        testing.expectEqual(expected, try header.region(source, bytes.len)) catch |e| {
            std.debug.print("vector {s}\n", .{name});
            return e;
        };
        try testing.expect(reads <= 3);
        // whichever read is not answered, there is no region, and never another
        for (0..reads) |answered| {
            var left: u32 = @intCast(answered);
            try testing.expectError(error.ReadFailed, header.region(Failing{ .bytes = bytes, .left = &left }, bytes.len));
        }
        count += 1;
    }
    try testing.expectEqual(@as(usize, 77), count);
}

test "a tag put behind a FLAC leaves its audio key as it was" {
    const audio_key = @import("../audio_key.zig");
    var info: [34]u8 = @splat(0);
    // 4,096 frames a block; 44,100 Hz, two channels, 16 bits, 1,000 frames
    info[0] = 0x10;
    info[2] = 0x10;
    std.mem.writeInt(u64, info[10..18], 44_100 << 44 | 1 << 41 | 15 << 36 | 1000, .big);
    const head = "fLaC\x80\x00\x00\x22";
    const sound: [300]u8 = @splat(7);
    const text: [125]u8 = @splat('t');
    var file: [head.len + info.len + sound.len + 128]u8 = undefined;
    var w: std.Io.Writer = .fixed(&file);
    try w.print("{s}{s}{s}TAG{s}", .{ head, &info, &sound, &text });
    var scratch: [audio_key.window_bytes]u8 = undefined;
    var keys: [2]@import("../ids.zig").AudioKey = undefined;
    for (&keys, [_][]const u8{ file[0 .. file.len - 128], &file }) |*key, bytes| {
        const source: Bytes = .{ .bytes = bytes };
        const header = try parse(source, bytes.len);
        key.* = try audio_key.compute(source, try header.region(source, bytes.len), &scratch);
    }
    try testing.expectEqual(keys[0], keys[1]);
}

/// A header written as the vectors write it.
fn written(header: Header, out: []u8) ![]const u8 {
    return switch (header) {
        .pcm => |i| std.fmt.bufPrint(out, "pcm:offset={d},bytes={d},frames={d},rate={d},depth={d},order={s}", .{ i.audio_offset, i.audio_bytes, i.frames, i.rate, header.bits().?, @tagName(i.order) }),
        .flac => |i| std.fmt.bufPrint(out, "flac:offset={d},frames={d},rate={d},depth={d},min={d},max={d}", .{ i.audio_offset, i.frames, i.rate, i.bits(), i.min_block, i.max_block }),
        .mp3 => |i| std.fmt.bufPrint(out, "mp3:offset={d},frames={d},rate={d},skip={d}", .{ i.audio_offset, i.frames, i.rate, i.skip }),
    };
}

test "a header's reads are as many as docs/spec/audio.md says" {
    const id3 = "ID3\x04\x00\x00\x00\x00\x00\x05hello";
    const frame = "\xFF\xFB\x90\x00" ++ @as([413]u8, @splat(0));
    const xing = "\xFF\xFB\x90\x00" ++ @as([32]u8, @splat(0)) ++ "Xing\x00\x00\x00\x01\x00\x00\x00\x14" ++ @as([369]u8, @splat(0));
    const vbri = "\xFF\xFB\x90\x00" ++ @as([32]u8, @splat(0)) ++ "VBRI" ++ @as([377]u8, @splat(0));
    const gap: [700]u8 = @splat(0);
    for ([_]struct { []const u8, u32 }{
        .{ xing ++ frame, 5 },
        .{ vbri ++ frame, 6 },
        .{ frame ++ frame, 7 },
        .{ id3 ++ xing ++ frame, 6 },
        .{ id3 ++ frame ++ frame, 8 },
        .{ id3 ++ gap ++ xing ++ frame, 11 },
        .{ id3 ++ id3 ++ xing ++ frame, 8 },
    }) |case| {
        var reads: u32 = 0;
        _ = try start(Counted{ .bytes = case[0], .reads = &reads }, case[0].len);
        try testing.expectEqual(case[1], reads);
    }
}

test "the header vectors: each file's header, or the refusal it is, as testdata/headers.txt says" {
    var lines = std.mem.tokenizeScalar(u8, @embedFile("testdata/headers.txt"), '\n');
    var count: usize = 0;
    var file: [4096]u8 = undefined;
    var text: [160]u8 = undefined;
    while (lines.next()) |line| {
        if (line[0] == '#') continue;
        var fields = std.mem.tokenizeScalar(u8, line, ' ');
        const name = fields.next().?;
        const bytes = try std.fmt.hexToBytes(&file, fields.next().?);
        const expected = fields.next().?;
        const said = if (parse(Bytes{ .bytes = bytes }, bytes.len)) |h| try written(h, &text) else |e| refusal(e).word();
        testing.expectEqualStrings(expected, said) catch |e| {
            std.debug.print("vector {s}\n", .{name});
            return e;
        };
        count += 1;
    }
    try testing.expectEqual(@as(usize, 68), count);
}
