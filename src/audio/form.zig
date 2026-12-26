//! A track in a deck's page form, as a file: a RIFF/WAVE of one fixed header whose samples
//! are the words a deck's page holds, with the conversion's mark at a fixed place, the
//! source's tags before the audio and its waveform and pictures after it. Here: where each
//! part lies, from the track's length and the sizes of its tags; the head, the mark and the
//! waveform's head to and from bytes; and frames to the words of `data`.
//! docs/spec/audio-form.md.
//!
//! The file, in order: RIFF's 12 bytes; `fmt `, plain, 16 bytes; the mark; `id3 ` where
//! the source has tags carried; `data`; the waveform; `id3 ` again with the source's
//! pictures, where it has any.
//!
//! Pure: no I/O, no allocation. Every number in the file is little endian.
const std = @import("std");
const constants = @import("../constants.zig");
const model = @import("../model.zig");
const sample = @import("sample.zig");

const c = constants.audio_form;

/// Bytes of a frame: two words.
pub const frame_bytes = 2 * constants.audio.word_bits / 8;

/// A chunk's head: its name and its body's size.
const chunk_head = 8;
/// RIFF's own head and its form type.
const riff_bytes = 12;
/// `fmt `'s body, the plain form.
const fmt_bytes = 16;
/// Where the mark's chunk is: after RIFF's bytes and `fmt ` whole.
const mark_at = riff_bytes + chunk_head + fmt_bytes;

/// The bytes a file in this form begins with, whatever it holds: RIFF's, `fmt ` and the
/// mark, each whole. One read of this many is the file's form and its mark.
pub const head_bytes = mark_at + chunk_head + Mark.bytes;

/// A chunk's size in the file, from its body's: its head, the body, and the pad byte an
/// odd body takes.
fn chunkBytes(body: u64) u64 {
    return chunk_head + body + (body & 1);
}

fn chunkHead(name: *const [4]u8, body: u32) [chunk_head]u8 {
    var out: [chunk_head]u8 = undefined;
    out[0..4].* = name.*;
    std.mem.writeInt(u32, out[4..8], body, .little);
    return out;
}

/// The conversion's mark: which conversion of which source a file's bytes are, and where
/// its parts lie. A value.
pub const Mark = struct {
    /// The converter's version: what made the file.
    converter: u32,
    /// The source's version, as its qid has it.
    source_version: u32,
    /// The source's own rate, Hz, and its count of frames at that rate.
    source_rate: u32,
    source_frames: u64,
    /// The converted track's frames: `data`'s size over `frame_bytes`.
    frames: u64,
    /// The bytes after `data`: the waveform's chunk and the pictures', each whole.
    after_data: u32,
    /// Where the first sample is in the file.
    audio_offset: u32,

    /// The mark's body in the file.
    pub const bytes = 40;

    pub fn encode(m: Mark) [bytes]u8 {
        var out: [bytes]u8 = @splat(0);
        out[0] = c.mark_layout;
        std.mem.writeInt(u32, out[4..8], m.converter, .little);
        std.mem.writeInt(u32, out[8..12], m.source_version, .little);
        std.mem.writeInt(u32, out[12..16], m.source_rate, .little);
        std.mem.writeInt(u64, out[16..24], m.source_frames, .little);
        std.mem.writeInt(u64, out[24..32], m.frames, .little);
        std.mem.writeInt(u32, out[32..36], m.after_data, .little);
        std.mem.writeInt(u32, out[36..40], m.audio_offset, .little);
        return out;
    }

    /// The mark `b` holds. A layout this reader does not know is refused by its first byte
    /// alone; the reserved bytes are not looked at.
    pub fn decode(b: *const [bytes]u8) error{UnknownLayout}!Mark {
        if (b[0] != c.mark_layout) return error.UnknownLayout;
        return .{
            .converter = std.mem.readInt(u32, b[4..8], .little),
            .source_version = std.mem.readInt(u32, b[8..12], .little),
            .source_rate = std.mem.readInt(u32, b[12..16], .little),
            .source_frames = std.mem.readInt(u64, b[16..24], .little),
            .frames = std.mem.readInt(u64, b[24..32], .little),
            .after_data = std.mem.readInt(u32, b[32..36], .little),
            .audio_offset = std.mem.readInt(u32, b[36..40], .little),
        };
    }
};

/// The waveform's chunk: a head, the overview, then every detail row from the track's
/// start, a `model.waveform.Column` each.
pub const Wave = struct {
    /// The chunk's own head, before the overview.
    pub const head = 16;
    /// The overview's bytes.
    pub const overview_bytes = constants.waveform.overview_columns * constants.waveform.column_bytes;
    /// Frames in a detail row, at the form's rate.
    pub const row_frames: u32 = model.waveform.detailRowFrames(c.rate_hz).?;

    /// The detail rows of a track of `frames`: the last row may be part of one.
    pub fn rows(frames: u64) u64 {
        return (frames + row_frames - 1) / row_frames;
    }

    /// The chunk's body for a track of `frames`.
    pub fn bodyBytes(frames: u64) u64 {
        return head + overview_bytes + rows(frames) * constants.waveform.column_bytes;
    }

    /// The head of the chunk's body for a track of `frames`. The track fits a `Layout`.
    pub fn encode(frames: u64) [head]u8 {
        var out: [head]u8 = @splat(0);
        out[0] = c.waveform_layout;
        std.mem.writeInt(u32, out[4..8], row_frames, .little);
        std.mem.writeInt(u32, out[8..12], constants.waveform.overview_columns, .little);
        std.mem.writeInt(u32, out[12..16], @intCast(rows(frames)), .little);
        return out;
    }

    /// Whether `b` is the head of the waveform of a track of `frames` as this reader's own
    /// constants make one: a layout it does not know is refused by the first byte; a row's
    /// frames, the overview's columns or the rows other than its own, `Mismatch`. A reader
    /// refused either way makes its own waveform.
    pub fn check(b: *const [head]u8, frames: u64) error{ UnknownLayout, Mismatch }!void {
        if (b[0] != c.waveform_layout) return error.UnknownLayout;
        if (std.mem.readInt(u32, b[4..8], .little) != row_frames) return error.Mismatch;
        if (std.mem.readInt(u32, b[8..12], .little) != constants.waveform.overview_columns) return error.Mismatch;
        if (std.mem.readInt(u32, b[12..16], .little) != rows(frames)) return error.Mismatch;
    }
};

/// Where each part of a file lies: worked from the track's length and its tags' sizes
/// alone, so a size is known before a sample is converted. A value.
pub const Layout = struct {
    /// The converted track's frames.
    frames: u64,
    /// The body of the `id3 ` chunk before the audio, the source's tags carried; 0 for a
    /// source with none, whose file has no such chunk.
    tags: u32 = 0,
    /// Whether the file has the waveform's chunk: every file of a converter's version or
    /// none.
    waveform: bool = true,
    /// The body of the `id3 ` chunk after the audio, the source's pictures; 0 for none.
    pictures: u64 = 0,

    /// Whether a file of this layout can be: it has audio, its tags are within the form's
    /// bound, and the whole is within what RIFF's size and the mark's fields count.
    pub fn fits(l: Layout) bool {
        if (l.frames == 0 or l.tags > c.tags_bytes_max) return false;
        const limit = std.math.maxInt(u32);
        if (l.pictures > limit or l.frames > limit / frame_bytes) return false;
        return l.size() - chunk_head <= limit;
    }

    /// Where the `id3 ` chunk of tags is; the file has it when `tags` is not 0.
    pub fn tagsAt(_: Layout) u64 {
        return head_bytes;
    }

    /// Where the first sample is.
    pub fn audioOffset(l: Layout) u64 {
        return head_bytes + (if (l.tags == 0) 0 else chunkBytes(l.tags)) + chunk_head;
    }

    /// The bytes of `data`'s body. Even: nothing pads it.
    pub fn audioBytes(l: Layout) u64 {
        return l.frames * frame_bytes;
    }

    /// Where the waveform's chunk is; the file has it when `waveform`.
    pub fn waveformAt(l: Layout) u64 {
        return l.audioOffset() + l.audioBytes();
    }

    fn waveformBytes(l: Layout) u64 {
        return if (l.waveform) chunkBytes(Wave.bodyBytes(l.frames)) else 0;
    }

    /// Where the `id3 ` chunk of pictures is; the file has it when `pictures` is not 0.
    pub fn picturesAt(l: Layout) u64 {
        return l.waveformAt() + l.waveformBytes();
    }

    /// The bytes after `data`.
    pub fn afterData(l: Layout) u64 {
        return l.waveformBytes() + (if (l.pictures == 0) 0 else chunkBytes(l.pictures));
    }

    /// The file's size.
    pub fn size(l: Layout) u64 {
        return l.waveformAt() + l.afterData();
    }

    /// The mark of a file of this layout. The layout `fits`.
    pub fn mark(l: Layout, converter: u32, source_version: u32, source_rate: u32, source_frames: u64) Mark {
        std.debug.assert(l.fits());
        return .{
            .converter = converter,
            .source_version = source_version,
            .source_rate = source_rate,
            .source_frames = source_frames,
            .frames = l.frames,
            .after_data = @intCast(l.afterData()),
            .audio_offset = @intCast(l.audioOffset()),
        };
    }

    /// The file's first `head_bytes`: RIFF's, `fmt ` and `m`, the layout's own mark.
    pub fn head(l: Layout, m: Mark) [head_bytes]u8 {
        std.debug.assert(l.fits());
        var out: [head_bytes]u8 = undefined;
        out[0..4].* = "RIFF".*;
        std.mem.writeInt(u32, out[4..8], @intCast(l.size() - chunk_head), .little);
        out[8..12].* = "WAVE".*;
        out[12..20].* = chunkHead("fmt ", fmt_bytes);
        std.mem.writeInt(u16, out[20..22], 1, .little);
        std.mem.writeInt(u16, out[22..24], 2, .little);
        std.mem.writeInt(u32, out[24..28], c.rate_hz, .little);
        std.mem.writeInt(u32, out[28..32], c.rate_hz * frame_bytes, .little);
        std.mem.writeInt(u16, out[32..34], frame_bytes, .little);
        std.mem.writeInt(u16, out[34..36], constants.audio.word_bits, .little);
        out[mark_at..][0..chunk_head].* = chunkHead(&c.mark_chunk, Mark.bytes);
        out[mark_at + chunk_head ..][0..Mark.bytes].* = m.encode();
        return out;
    }

    /// The head of the `id3 ` chunk of tags. `tags` is not 0.
    pub fn tagsHead(l: Layout) [chunk_head]u8 {
        return chunkHead("id3 ", l.tags);
    }

    /// The head of `data`: the 8 bytes before the first sample.
    pub fn dataHead(l: Layout) [chunk_head]u8 {
        return chunkHead("data", @intCast(l.audioBytes()));
    }

    /// The head of the waveform's chunk, with its body's own head.
    pub fn waveformHead(l: Layout) [chunk_head + Wave.head]u8 {
        return chunkHead(&c.waveform_chunk, @intCast(Wave.bodyBytes(l.frames))) ++ Wave.encode(l.frames);
    }

    /// The head of the `id3 ` chunk of pictures. `pictures` is not 0.
    pub fn picturesHead(l: Layout) [chunk_head]u8 {
        return chunkHead("id3 ", @intCast(l.pictures));
    }
};

/// The mark of a file that begins with `b`; null when the file is not in this form: not a
/// RIFF/WAVE, its `fmt ` not the form's own, or no mark where one is. A file with a mark
/// of a layout this reader does not know is in the form and refused by name.
pub fn markOf(b: *const [head_bytes]u8) error{UnknownLayout}!?Mark {
    const blank: Layout = .{ .frames = 1 };
    const own = blank.head(blank.mark(0, 0, 0, 0));
    // everything but RIFF's size and the mark's body is the same in every file
    if (!std.mem.eql(u8, b[0..4], own[0..4]) or !std.mem.eql(u8, b[8 .. mark_at + chunk_head], own[8 .. mark_at + chunk_head])) return null;
    return try Mark.decode(b[mark_at + chunk_head ..][0..Mark.bytes]);
}

/// `frames` as the words of `data`, into `out`, 6 bytes a frame: each sample by
/// `sample.wordOf`. How many samples were past full scale and held to it.
pub fn pack(frames: []const [2]f32, out: []u8) u32 {
    std.debug.assert(out.len == frames.len * frame_bytes);
    var held: u32 = 0;
    for (frames, 0..) |frame, i| {
        for (frame, 0..) |v, channel| {
            const word, const clipped = sample.wordOf(v * sample.full_scale);
            held += @intFromBool(clipped);
            std.mem.writeInt(i24, out[i * frame_bytes + channel * (frame_bytes / 2) ..][0 .. frame_bytes / 2], @intCast(word), .little);
        }
    }
    return held;
}

const testing = std.testing;
const tags = @import("../tags.zig");
const header = @import("header.zig");
const pcm = @import("pcm.zig");
const Chunks = @import("chunks.zig").Chunks;

/// A whole file of `l`, its bodies filled by their names' first letters: what a writer
/// makes from the layout's own parts, one after another.
fn fileOf(list: *std.ArrayList(u8), l: Layout, m: Mark) !void {
    const a = testing.allocator;
    try list.appendSlice(a, &l.head(m));
    if (l.tags != 0) {
        try testing.expectEqual(l.tagsAt(), list.items.len);
        try list.appendSlice(a, &l.tagsHead());
        try list.appendNTimes(a, 't', l.tags);
        if (l.tags & 1 == 1) try list.append(a, 0);
    }
    try list.appendSlice(a, &l.dataHead());
    try testing.expectEqual(l.audioOffset(), list.items.len);
    try list.appendNTimes(a, 'd', @intCast(l.audioBytes()));
    if (l.waveform) {
        try testing.expectEqual(l.waveformAt(), list.items.len);
        try list.appendSlice(a, &l.waveformHead());
        try list.appendNTimes(a, 'w', @intCast(Wave.bodyBytes(l.frames) - Wave.head));
    }
    if (l.pictures != 0) {
        try testing.expectEqual(l.picturesAt(), list.items.len);
        try list.appendSlice(a, &l.picturesHead());
        try list.appendNTimes(a, 'p', @intCast(l.pictures));
        if (l.pictures & 1 == 1) try list.append(a, 0);
    }
}

test "the mark's bytes are these, and come back the same mark" {
    const m: Mark = .{ .converter = 0x01020304, .source_version = 0x05060708, .source_rate = 48_000, .source_frames = 0x1112131415161718, .frames = 0x2122232425262728, .after_data = 0x31323334, .audio_offset = 0x41424344 };
    const want = [_]u8{ 1, 0, 0, 0 } ++
        [_]u8{ 0x04, 0x03, 0x02, 0x01 } ++
        [_]u8{ 0x08, 0x07, 0x06, 0x05 } ++
        [_]u8{ 0x80, 0xbb, 0x00, 0x00 } ++
        [_]u8{ 0x18, 0x17, 0x16, 0x15, 0x14, 0x13, 0x12, 0x11 } ++
        [_]u8{ 0x28, 0x27, 0x26, 0x25, 0x24, 0x23, 0x22, 0x21 } ++
        [_]u8{ 0x34, 0x33, 0x32, 0x31 } ++
        [_]u8{ 0x44, 0x43, 0x42, 0x41 };
    const got = m.encode();
    try testing.expectEqualSlices(u8, &want, &got);
    try testing.expectEqual(m, try Mark.decode(&got));
}

test "a mark of another layout is refused by its first byte, whatever its reserved bytes hold" {
    const m: Mark = .{ .converter = 1, .source_version = 2, .source_rate = 44_100, .source_frames = 3, .frames = 3, .after_data = 0, .audio_offset = 92 };
    var b = m.encode();
    b[1] = 0xff;
    try testing.expectEqual(m, try Mark.decode(&b));
    b[0] = 2;
    try testing.expectError(error.UnknownLayout, Mark.decode(&b));
}

test "the head is 84 bytes: a plain fmt of the form, and the mark at byte 36" {
    try testing.expectEqual(84, head_bytes);
    try testing.expectEqual(6, frame_bytes);
    const l: Layout = .{ .frames = 1000, .waveform = false };
    const h = l.head(l.mark(7, 9, 96_000, 2177));
    const want = "RIFF" ++ [_]u8{ 0xc4, 0x17, 0, 0 } ++ "WAVE" ++
        "fmt " ++ [_]u8{ 16, 0, 0, 0 } ++ [_]u8{ 1, 0, 2, 0 } ++
        [_]u8{ 0x44, 0xac, 0, 0 } ++ [_]u8{ 0x98, 0x09, 0x04, 0 } ++ [_]u8{ 6, 0, 24, 0 } ++
        "zlkm" ++ [_]u8{ 40, 0, 0, 0 };
    try testing.expectEqualSlices(u8, want, h[0..44]);
    // 84 bytes of head, `data`'s 8 and 6,000 of audio, less RIFF's own 8
    try testing.expectEqual(@as(u32, 84 + 8 + 6000 - 8), std.mem.readInt(u32, h[4..8], .little));
    try testing.expectEqual(@as(u32, 264_600), std.mem.readInt(u32, h[28..32], .little));
}

test "a file of every part: today's reader finds the audio where the layout says, the chunks in order, and the mark's two places are the file's" {
    // odd sizes of both tag chunks, and frames that are not a whole row
    const l: Layout = .{ .frames = 1000, .tags = 301, .pictures = 77 };
    try testing.expect(l.fits());
    const m = l.mark(3, 4, 44_100, 1000);
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(testing.allocator);
    try fileOf(&file, l, m);
    try testing.expectEqual(l.size(), file.items.len);
    try testing.expectEqual(@as(u32, @intCast(file.items.len - 8)), std.mem.readInt(u32, file.items[4..8], .little));

    const source: tags.Bytes = .{ .bytes = file.items };
    const info = (try header.parse(source)).pcm;
    try testing.expectEqual(l.audioOffset(), info.audio_offset);
    try testing.expectEqual(@as(u64, 1000), info.frames);
    try testing.expectEqual(@as(u32, 44_100), info.rate);
    try testing.expectEqual(pcm.Depth.s24, info.depth);

    var walk = (try Chunks.init(source)).?;
    const names = [_]*const [4]u8{ "fmt ", "zlkm", "id3 ", "data", "zlkw", "id3 " };
    const sizes = [_]u64{ 16, 40, 301, 6000, Wave.bodyBytes(1000), 77 };
    for (names, sizes) |name, bytes| {
        const chunk = (try walk.next(source)).?;
        try testing.expectEqualStrings(name, &chunk.id);
        try testing.expectEqual(bytes, chunk.body.len);
    }
    try testing.expectEqual(null, try walk.next(source));

    const read = (try markOf(file.items[0..head_bytes])).?;
    try testing.expectEqual(m, read);
    // the 8 bytes before the mark's offset are `data`'s head, of the size its frames give
    try testing.expectEqualSlices(u8, &l.dataHead(), file.items[read.audio_offset - 8 ..][0..8]);
    try testing.expectEqual(file.items.len, read.audio_offset + read.frames * frame_bytes + read.after_data);
    try testing.expectEqualStrings("zlkw", file.items[@intCast(l.waveformAt())..][0..4]);
    try testing.expectEqualStrings("id3 ", file.items[@intCast(l.picturesAt())..][0..4]);
    try Wave.check(file.items[@intCast(l.waveformAt() + 8)..][0..Wave.head], read.frames);
}

test "a file with no tags, no waveform and no picture is its head, data's head and the audio" {
    const l: Layout = .{ .frames = 5, .waveform = false };
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(testing.allocator);
    try fileOf(&file, l, l.mark(1, 1, 44_100, 5));
    try testing.expectEqual(@as(usize, 84 + 8 + 30), file.items.len);
    try testing.expectEqual(@as(u64, 92), l.audioOffset());
    try testing.expectEqual(@as(u64, 0), l.afterData());
    try testing.expectEqual(@as(u64, 92), (try header.parse(tags.Bytes{ .bytes = file.items })).pcm.audio_offset);
}

test "the most before the first sample is 65,636 bytes, and an hour's waveform chunk 1,444,120" {
    const hour: Layout = .{ .frames = 60 * 60 * 44_100, .tags = c.tags_bytes_max };
    try testing.expect(hour.fits());
    try testing.expectEqual(@as(u64, 65_636), hour.audioOffset());
    try testing.expectEqual(@as(u64, 360_000), Wave.rows(hour.frames));
    try testing.expectEqual(@as(u64, 1_444_120), hour.afterData());
    try testing.expectEqual(@as(u64, 100_120), (Layout{ .frames = 240 * 44_100 }).afterData());
}

test "a layout fits with audio, tags within their bound and a size RIFF can say" {
    try testing.expect(!(Layout{ .frames = 0 }).fits());
    try testing.expect((Layout{ .frames = 1, .tags = c.tags_bytes_max }).fits());
    try testing.expect(!(Layout{ .frames = 1, .tags = c.tags_bytes_max + 1 }).fits());
    // the last length whose file RIFF's 32 bits count, with no waveform: found from the size
    const most: u64 = (std.math.maxInt(u32) + 8 - 92) / 6;
    try testing.expect((Layout{ .frames = most, .waveform = false }).fits());
    try testing.expect(!(Layout{ .frames = most + 1, .waveform = false }).fits());
    try testing.expect(!(Layout{ .frames = most, .waveform = false, .pictures = 2 }).fits());
    try testing.expect(!(Layout{ .frames = std.math.maxInt(u64) / 8 }).fits());
}

test "a file that is not in the form has no mark: another rate, another depth, no mark's chunk, not a WAVE" {
    const l: Layout = .{ .frames = 10 };
    const good = l.head(l.mark(1, 2, 48_000, 11));
    try testing.expect(try markOf(&good) != null);
    var b = good;
    std.mem.writeInt(u32, b[24..28], 48_000, .little);
    try testing.expectEqual(null, try markOf(&b));
    b = good;
    std.mem.writeInt(u16, b[34..36], 16, .little);
    try testing.expectEqual(null, try markOf(&b));
    b = good;
    b[36..40].* = "LIST".*;
    try testing.expectEqual(null, try markOf(&b));
    b = good;
    b[8..12].* = "AVI ".*;
    try testing.expectEqual(null, try markOf(&b));
    // RIFF's size is the file's and not the form's
    b = good;
    std.mem.writeInt(u32, b[4..8], 12345, .little);
    try testing.expect(try markOf(&b) != null);
    b = good;
    b[44] = 9;
    try testing.expectError(error.UnknownLayout, markOf(&b));
}

test "the waveform's head: rows round up, and a head of other numbers is refused" {
    try testing.expectEqual(@as(u32, 441), Wave.row_frames);
    try testing.expectEqual(@as(u64, 0), Wave.rows(0));
    try testing.expectEqual(@as(u64, 1), Wave.rows(1));
    try testing.expectEqual(@as(u64, 1), Wave.rows(441));
    try testing.expectEqual(@as(u64, 2), Wave.rows(442));
    try testing.expectEqual(@as(u64, 16 + 4096 + 12), Wave.bodyBytes(1000));
    const h = Wave.encode(1000);
    try testing.expectEqualSlices(u8, &([_]u8{ 1, 0, 0, 0 } ++ [_]u8{ 0xb9, 0x01, 0, 0 } ++ [_]u8{ 0, 0x04, 0, 0 } ++ [_]u8{ 3, 0, 0, 0 }), &h);
    try Wave.check(&h, 1000);
    try Wave.check(&h, 883);
    try testing.expectError(error.Mismatch, Wave.check(&h, 882));
    try testing.expectError(error.Mismatch, Wave.check(&h, 1324));
    var b = h;
    b[4] += 1;
    try testing.expectError(error.Mismatch, Wave.check(&b, 1000));
    b = h;
    b[8] += 1;
    try testing.expectError(error.Mismatch, Wave.check(&b, 1000));
    b = h;
    b[0] = 2;
    try testing.expectError(error.UnknownLayout, Wave.check(&b, 1000));
}

test "frames packed are the words a 24-bit WAV's reader unpacks, and a sample past full scale is held and counted" {
    const frames = [_][2]f32{
        .{ 0, sample.scale },
        .{ -sample.scale, 0.5 },
        .{ -1, 1 },
        .{ 2, -2 },
        .{ 0x123456 * sample.scale, -0x123456 * sample.scale },
    };
    var bytes: [frames.len * frame_bytes]u8 = undefined;
    try testing.expectEqual(@as(u32, 3), pack(&frames, &bytes));
    try testing.expectEqualSlices(u8, &.{ 0, 0, 0, 1, 0, 0 }, bytes[0..6]);
    try testing.expectEqualSlices(u8, &.{ 0x56, 0x34, 0x12, 0xaa, 0xcb, 0xed }, bytes[24..30]);
    var words: [frames.len][2]i32 = undefined;
    pcm.unpack(.{ .audio_offset = 0, .audio_bytes = bytes.len, .frames = frames.len, .rate = c.rate_hz, .depth = .s24, .order = .little }, &bytes, &words);
    const want = [_][2]i32{ .{ 0, 1 }, .{ -1, sample.full_scale / 2 }, .{ sample.lowest, sample.highest }, .{ sample.highest, sample.lowest }, .{ 0x123456, -0x123456 } };
    try testing.expectEqualSlices([2]i32, &want, &words);
}
