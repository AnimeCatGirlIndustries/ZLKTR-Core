//! A track in a deck's page form, as a file: a RIFF/WAVE of one fixed header whose samples
//! are the words a deck's page holds, with the conversion's mark at a fixed place, the
//! source's tags before the audio and its waveform and pictures after it. Here, for a
//! writer: where each part lies, from the track's length and the sizes of its tags
//! (`Layout`), the bytes between the bodies, and frames to the words of `data` (`pack`).
//! For a reader: whether a file is in the form and its mark, checked (`markOf`), and every
//! place it reads from the mark alone. docs/spec/audio-form.md.
//!
//! The file, in order: RIFF's 12 bytes; `fmt `, plain, 16 bytes; the mark; `id3 ` where
//! the source has tags carried; `data`; the waveform; `id3 ` again with the source's
//! pictures, where it has any.
//!
//! Pure: no I/O, no allocation. Every number in the file is little endian.
const std = @import("std");
const constants = @import("../constants.zig");
const model = @import("../model.zig");
const units = @import("../units.zig");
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

/// The most frames a file holds: `data`'s size is counted in 32 bits.
pub const frames_most = std.math.maxInt(u32) / frame_bytes;

/// The first sample's place with no tags before the audio, and with the most there may be.
const audio_offset_least = head_bytes + chunk_head;
const audio_offset_most = head_bytes + chunkBytes(c.tags_bytes_max) + chunk_head;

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
/// its parts lie. A value. One read from a file (`markOf`, `decode`) is within the form's
/// bounds, so every place worked from it is a sum that cannot overflow.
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
    pub const bytes = c.mark_bytes;

    pub const Error = error{
        /// A layout this reader does not know: refused by the first byte alone.
        UnknownLayout,
        /// A mark that can be of no file in the form: no frames; audio that begins where no
        /// file's does (before the head's end, past the most tags allow, at an odd byte, or
        /// after a chunk too small to be one); a whole past what RIFF's size counts; or a
        /// source whose rate and frames do not give the converted frames.
        BadMark,
    };

    /// Whether the mark's numbers are within the form's bounds.
    fn within(m: Mark) bool {
        if (m.frames < 1 or m.frames > frames_most) return false;
        if (m.audio_offset < audio_offset_least or m.audio_offset > audio_offset_most or m.audio_offset & 1 != 0) return false;
        // with tags before the audio, their chunk is its head and a body of a byte, padded
        if (m.audio_offset != audio_offset_least and m.audio_offset < audio_offset_least + chunkBytes(1)) return false;
        // each part is under 2^33: the sum is far within 64 bits
        return m.audio_offset + m.frames * frame_bytes + m.after_data - chunk_head <= std.math.maxInt(u32);
    }

    /// Whether the source's rate and frames give the converted frames, by the one length
    /// every program gives a converted track. So whoever maps a position by a mark read has
    /// a rate that is not 0, and a length that is the file's.
    fn sourceGives(m: Mark) bool {
        return m.source_rate != 0 and units.framesAt(m.source_frames, m.source_rate, c.rate_hz) == m.frames;
    }

    /// The mark's body, of a mark `decode` takes: its source gives its frames.
    pub fn encode(m: Mark) [bytes]u8 {
        std.debug.assert(m.within() and m.sourceGives());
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

    /// The mark `b` holds. The reserved bytes are not looked at.
    pub fn decode(b: *const [bytes]u8) Error!Mark {
        if (b[0] != c.mark_layout) return error.UnknownLayout;
        const m: Mark = .{
            .converter = std.mem.readInt(u32, b[4..8], .little),
            .source_version = std.mem.readInt(u32, b[8..12], .little),
            .source_rate = std.mem.readInt(u32, b[12..16], .little),
            .source_frames = std.mem.readInt(u64, b[16..24], .little),
            .frames = std.mem.readInt(u64, b[24..32], .little),
            .after_data = std.mem.readInt(u32, b[32..36], .little),
            .audio_offset = std.mem.readInt(u32, b[36..40], .little),
        };
        if (!m.within() or !m.sourceGives()) return error.BadMark;
        return m;
    }

    /// The bytes of `data`'s body. Even: nothing pads it.
    pub fn audioBytes(m: Mark) u64 {
        std.debug.assert(m.within());
        return m.frames * frame_bytes;
    }

    /// The size of a file this mark is true of: a reader holds it to the size a stat
    /// gives, and refuses a mark that says another.
    pub fn fileBytes(m: Mark) u64 {
        return m.audio_offset + m.audioBytes() + m.after_data;
    }

    /// Where `data`'s head is: the 8 bytes before the first sample.
    pub fn dataHeadAt(m: Mark) u64 {
        std.debug.assert(m.within());
        return m.audio_offset - chunk_head;
    }

    /// Whether `b`, the bytes at `dataHeadAt`, are `data`'s head of the size the mark's
    /// frames give. A reader refuses a mark they do not bear out.
    pub fn isDataHead(m: Mark, b: *const [chunk_head]u8) bool {
        return std.mem.eql(u8, b, &chunkHead("data", @intCast(m.audioBytes())));
    }

    /// Where what follows `data` begins: the waveform's chunk when the file has one, else
    /// the pictures'. A reader with `after_data` of `Wave.lead_bytes` or more takes that
    /// many from here: `Wave.check` says whether they begin the waveform.
    pub fn waveformAt(m: Mark) u64 {
        return m.audio_offset + m.audioBytes();
    }

    /// The waveform's chunk whole, when the file has one.
    fn waveformBytes(m: Mark) u64 {
        return chunkBytes(Wave.bodyBytes(m.frames));
    }

    /// Where the pictures' chunk is, to the file's end (`fileBytes`, where a file with none
    /// ends too), given whether `Wave.check` found the waveform at `waveformAt`.
    pub fn picturesAt(m: Mark, waveform: bool) u64 {
        return m.waveformAt() + (if (waveform) m.waveformBytes() else 0);
    }

    /// Where the overview's columns are: `Wave.overview_bytes` of them.
    pub fn overviewAt(m: Mark) u64 {
        return m.waveformAt() + Wave.lead_bytes;
    }

    /// Where detail row `row` is, a column of `constants.waveform.column_bytes`; the rows
    /// after it follow. `row` is under `Wave.rows(frames)`.
    pub fn rowAt(m: Mark, row: u32) u64 {
        std.debug.assert(row < Wave.rows(m.frames));
        return m.overviewAt() + Wave.overview_bytes + @as(u64, row) * constants.waveform.column_bytes;
    }
};

/// The waveform's chunk: its own head, the whole track's picture, a `model.waveform.Tinted` a
/// column, then every detail row from the track's start, a `model.waveform.Column` each.
pub const Wave = struct {
    /// The chunk's head and its body's own head: what a reader takes first.
    pub const lead_bytes = chunk_head + c.waveform_head_bytes;
    /// The overview's bytes.
    pub const overview_bytes = constants.waveform.overview_columns * @sizeOf(model.waveform.Tinted);
    const rows_per_second = constants.waveform.detail_rows_per_second;

    /// How much of the waveform is known.
    pub const Known = enum { whole, part };

    /// The bit of the head's flags that says a part: peaks alone, the bands and the spectral
    /// values 0. No other bit means anything.
    const part_flag: u8 = 1;

    /// The detail rows of a track of `frames`: the last row may be part of one.
    pub fn rows(frames: u64) u64 {
        return if (frames == 0) 0 else model.waveform.rowAt(frames - 1, c.rate_hz, rows_per_second) + 1;
    }

    /// The chunk's body for a track of `frames`, at most `frames_most`.
    pub fn bodyBytes(frames: u64) u64 {
        std.debug.assert(frames <= frames_most);
        return c.waveform_head_bytes + overview_bytes + rows(frames) * constants.waveform.column_bytes;
    }

    /// The chunk's head and its body's own head for a track of `frames`, at most
    /// `frames_most`.
    pub fn encode(frames: u64, known: Known) [Wave.lead_bytes]u8 {
        var out: [lead_bytes]u8 = @splat(0);
        out[0..chunk_head].* = chunkHead(&c.waveform_chunk, @intCast(bodyBytes(frames)));
        const body = out[chunk_head..];
        body[0] = c.waveform_layout;
        body[1] = if (known == .part) part_flag else 0;
        std.mem.writeInt(u32, body[4..8], rows_per_second, .little);
        std.mem.writeInt(u32, body[8..12], constants.waveform.overview_columns, .little);
        std.mem.writeInt(u32, body[12..16], @intCast(rows(frames)), .little);
        return out;
    }

    pub const Error = error{
        /// A layout this reader does not know: refused by the body's first byte.
        UnknownLayout,
        /// Not the waveform's chunk, or not the waveform this reader's own constants make
        /// of the mark's frames: its size, a flag it does not know, the rows a second, the overview's columns, the rows;
        /// or the mark leaves no room after `data` for the chunk whole.
        Mismatch,
    };

    /// How much is known of the waveform that `b`, the bytes at the mark's `waveformAt`, begin,
    /// of the mark's track as this reader makes one. A reader refused either way makes its own waveform.
    pub fn check(b: *const [Wave.lead_bytes]u8, m: Mark) Error!Known {
        if (!std.mem.eql(u8, b[0..4], &c.waveform_chunk)) return error.Mismatch;
        const body = b[chunk_head..];
        if (body[0] != c.waveform_layout) return error.UnknownLayout;
        if (std.mem.readInt(u32, b[4..8], .little) != bodyBytes(m.frames)) return error.Mismatch;
        if (m.after_data < chunkBytes(bodyBytes(m.frames))) return error.Mismatch;
        if (body[1] & ~part_flag != 0) return error.Mismatch;
        if (std.mem.readInt(u32, body[4..8], .little) != rows_per_second) return error.Mismatch;
        if (std.mem.readInt(u32, body[8..12], .little) != constants.waveform.overview_columns) return error.Mismatch;
        if (std.mem.readInt(u32, body[12..16], .little) != rows(m.frames)) return error.Mismatch;
        return if (body[1] & part_flag != 0) .part else .whole;
    }
};

/// Where each part of a file lies: worked from the track's length and its tags' sizes
/// alone, so a size is known before a sample is converted. A value. Every function but
/// `fits` takes a layout that fits.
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
        if (l.frames == 0 or l.frames > frames_most or l.tags > c.tags_bytes_max or l.pictures > std.math.maxInt(u32)) return false;
        // each part is now under 2^33, so the sums below are far within 64 bits
        return l.end() - chunk_head <= std.math.maxInt(u32);
    }

    fn audioAt(l: Layout) u64 {
        return head_bytes + (if (l.tags == 0) 0 else chunkBytes(l.tags)) + chunk_head;
    }

    fn waveformBytes(l: Layout) u64 {
        return if (l.waveform) chunkBytes(Wave.bodyBytes(l.frames)) else 0;
    }

    fn after(l: Layout) u64 {
        return l.waveformBytes() + (if (l.pictures == 0) 0 else chunkBytes(l.pictures));
    }

    fn end(l: Layout) u64 {
        return l.audioAt() + l.frames * frame_bytes + l.after();
    }

    /// Where the `id3 ` chunk of tags is; the file has it when `tags` is not 0.
    pub fn tagsAt(l: Layout) u64 {
        std.debug.assert(l.fits());
        return head_bytes;
    }

    /// Where the first sample is.
    pub fn audioOffset(l: Layout) u64 {
        std.debug.assert(l.fits());
        return l.audioAt();
    }

    /// The bytes of `data`'s body. Even: nothing pads it.
    pub fn audioBytes(l: Layout) u64 {
        std.debug.assert(l.fits());
        return l.frames * frame_bytes;
    }

    /// Where the waveform's chunk is; the file has it when `waveform`.
    pub fn waveformAt(l: Layout) u64 {
        return l.audioOffset() + l.audioBytes();
    }

    /// Where the `id3 ` chunk of pictures is; the file has it when `pictures` is not 0.
    pub fn picturesAt(l: Layout) u64 {
        return l.waveformAt() + l.waveformBytes();
    }

    /// The bytes after `data`.
    pub fn afterData(l: Layout) u64 {
        std.debug.assert(l.fits());
        return l.after();
    }

    /// The file's size.
    pub fn size(l: Layout) u64 {
        std.debug.assert(l.fits());
        return l.end();
    }

    /// What a file's mark says of its source: the rest of a mark is the layout's.
    pub const Source = struct {
        /// The converter's version.
        converter: u32,
        /// The source's version, as its qid has it; its own rate; its frames at that rate.
        version: u32,
        rate: u32,
        frames: u64,
    };

    /// The mark of a file of this layout made from `source`.
    pub fn mark(l: Layout, source: Source) Mark {
        return .{
            .converter = source.converter,
            .source_version = source.version,
            .source_rate = source.rate,
            .source_frames = source.frames,
            .frames = l.frames,
            .after_data = @intCast(l.afterData()),
            .audio_offset = @intCast(l.audioOffset()),
        };
    }

    /// The file's first `head_bytes`: RIFF's, `fmt ` and the mark.
    pub fn head(l: Layout, source: Source) [head_bytes]u8 {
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
        out[mark_at + chunk_head ..][0..Mark.bytes].* = l.mark(source).encode();
        return out;
    }

    /// The head of the `id3 ` chunk of tags. `tags` is not 0.
    pub fn tagsHead(l: Layout) [chunk_head]u8 {
        std.debug.assert(l.fits() and l.tags != 0);
        return chunkHead("id3 ", l.tags);
    }

    /// The head of `data`: the 8 bytes before the first sample.
    pub fn dataHead(l: Layout) [chunk_head]u8 {
        return chunkHead("data", @intCast(l.audioBytes()));
    }

    /// The head of the waveform's chunk, with its body's own head. The file has one.
    pub fn waveformHead(l: Layout, known: Wave.Known) [Wave.lead_bytes]u8 {
        std.debug.assert(l.fits() and l.waveform);
        return Wave.encode(l.frames, known);
    }

    /// The head of the `id3 ` chunk of pictures. `pictures` is not 0.
    pub fn picturesHead(l: Layout) [chunk_head]u8 {
        std.debug.assert(l.fits() and l.pictures != 0);
        return chunkHead("id3 ", @intCast(l.pictures));
    }
};

/// What every file in the form begins with but for RIFF's size and the mark's body.
const fixed_head = (Layout{ .frames = 1, .waveform = false }).head(.{ .converter = 0, .version = 0, .rate = c.rate_hz, .frames = 1 });

/// The mark of a file that begins with `b`; null when the file is not in this form: not a
/// RIFF/WAVE, its `fmt ` not the form's own, or no mark's chunk where one is. A file in
/// the form whose mark is of a layout this reader does not know, or cannot be true of any
/// file, is refused by name.
pub fn markOf(b: *const [head_bytes]u8) Mark.Error!?Mark {
    const body = mark_at + chunk_head;
    if (!std.mem.eql(u8, b[0..4], fixed_head[0..4]) or !std.mem.eql(u8, b[8..body], fixed_head[8..body])) return null;
    return try Mark.decode(b[body..][0..Mark.bytes]);
}

/// `frames` as the words of `data`, into `out`, 6 bytes a frame, left then right: each
/// sample by `sample.wordOf`. How many samples were past full scale, or not a number, and
/// held.
pub fn pack(frames: []const [2]f32, out: []u8) u32 {
    std.debug.assert(out.len == frames.len * frame_bytes);
    const word_bytes = frame_bytes / 2;
    var held: u32 = 0;
    for (frames, 0..) |frame, i| {
        for (frame, 0..) |v, channel| {
            const word, const clipped = sample.wordOf(v * sample.full_scale);
            held += @intFromBool(clipped);
            std.mem.writeInt(i24, out[i * frame_bytes + channel * word_bytes ..][0..word_bytes], @intCast(word), .little);
        }
    }
    return held;
}

const testing = std.testing;
const tags = @import("../tags.zig");
const header = @import("header.zig");
const pcm = @import("pcm.zig");
const Chunks = @import("chunks.zig").Chunks;

const some_source: Layout.Source = .{ .converter = 3, .version = 4, .rate = 48_000, .frames = 1088 };

/// A whole file of `l`, its bodies filled by their names' first letters: what a writer
/// makes from the layout's own parts, one after another.
fn fileOf(list: *std.ArrayList(u8), l: Layout, source: Layout.Source) !void {
    const a = testing.allocator;
    try list.appendSlice(a, &l.head(source));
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
        try list.appendSlice(a, &l.waveformHead(.whole));
        try list.appendNTimes(a, 'o', Wave.overview_bytes);
        try list.appendNTimes(a, 'r', @intCast(Wave.rows(l.frames) * 4));
    }
    if (l.pictures != 0) {
        try testing.expectEqual(l.picturesAt(), list.items.len);
        try list.appendSlice(a, &l.picturesHead());
        try list.appendNTimes(a, 'p', @intCast(l.pictures));
        if (l.pictures & 1 == 1) try list.append(a, 0);
    }
}

test "the mark's bytes are these, and come back the same mark" {
    const m: Mark = .{ .converter = 0x01020304, .source_version = 0x05060708, .source_rate = 44_100_000, .source_frames = 0x816d5944a0, .frames = 0x21222324, .after_data = 0x31323334, .audio_offset = 0x4142 };
    const want = [_]u8{ 1, 0, 0, 0 } ++
        [_]u8{ 0x04, 0x03, 0x02, 0x01 } ++
        [_]u8{ 0x08, 0x07, 0x06, 0x05 } ++
        [_]u8{ 0xa0, 0xe9, 0xa0, 0x02 } ++
        [_]u8{ 0xa0, 0x44, 0x59, 0x6d, 0x81, 0x00, 0x00, 0x00 } ++
        [_]u8{ 0x24, 0x23, 0x22, 0x21, 0, 0, 0, 0 } ++
        [_]u8{ 0x34, 0x33, 0x32, 0x31 } ++
        [_]u8{ 0x42, 0x41, 0x00, 0x00 };
    try testing.expectEqual(40, Mark.bytes);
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

test "a mark that lies is refused: no frames, more than data counts, audio before the head's end or past the most tags allow, a source that does not give its frames" {
    const good: Mark = .{ .converter = 1, .source_version = 2, .source_rate = 44_100, .source_frames = 3, .frames = 3, .after_data = 0, .audio_offset = 92 };
    const Case = struct { at: usize, value: u64, bytes: usize, ok: bool };
    const cases = [_]Case{
        .{ .at = 24, .value = 0, .bytes = 8, .ok = false },
        .{ .at = 24, .value = 1, .bytes = 8, .ok = true },
        // with the first sample at 92, the last length RIFF's size counts:
        // (4,294,967,295 + 8 - 92) over 6, and one more
        .{ .at = 24, .value = 715_827_868, .bytes = 8, .ok = true },
        .{ .at = 24, .value = 715_827_869, .bytes = 8, .ok = false },
        .{ .at = 24, .value = std.math.maxInt(u64), .bytes = 8, .ok = false },
        .{ .at = 24, .value = 1 << 61, .bytes = 8, .ok = false },
        .{ .at = 36, .value = 0, .bytes = 4, .ok = false },
        .{ .at = 36, .value = 91, .bytes = 4, .ok = false },
        .{ .at = 36, .value = 92, .bytes = 4, .ok = true },
        // an odd byte; a tags' chunk of no body; the least there is, 8 and a byte padded
        .{ .at = 36, .value = 93, .bytes = 4, .ok = false },
        .{ .at = 36, .value = 100, .bytes = 4, .ok = false },
        .{ .at = 36, .value = 102, .bytes = 4, .ok = true },
        .{ .at = 36, .value = 65_636, .bytes = 4, .ok = true },
        .{ .at = 36, .value = 65_637, .bytes = 4, .ok = false },
        .{ .at = 36, .value = 65_638, .bytes = 4, .ok = false },
        // 92 and 18 of audio, less RIFF's 8, leave 4,294,967,193 after the audio
        .{ .at = 32, .value = 4_294_967_193, .bytes = 4, .ok = true },
        .{ .at = 32, .value = 4_294_967_194, .bytes = 4, .ok = false },
        // the source's rate: none; one at which three frames are not three
        .{ .at = 12, .value = 0, .bytes = 4, .ok = false },
        .{ .at = 12, .value = 96_000, .bytes = 4, .ok = false },
        // its frames: none, one more, and more than any file has
        .{ .at = 16, .value = 0, .bytes = 8, .ok = false },
        .{ .at = 16, .value = 4, .bytes = 8, .ok = false },
        .{ .at = 16, .value = std.math.maxInt(u64), .bytes = 8, .ok = false },
    };
    for (cases) |case| {
        var b = good.encode();
        if (case.bytes == 8) std.mem.writeInt(u64, b[case.at..][0..8], case.value, .little) else std.mem.writeInt(u32, b[case.at..][0..4], @intCast(case.value), .little);
        // a source at the form's rate has the converted frames, so that they alone are tried
        if (case.at == 24) std.mem.writeInt(u64, b[16..24], case.value, .little);
        if (case.ok) {
            _ = try Mark.decode(&b);
        } else try testing.expectError(error.BadMark, Mark.decode(&b));
    }
    // a mark built by hand is held to the same bounds where it is used
    const largest: Mark = .{ .converter = 0, .source_version = 0, .source_rate = 44_100, .source_frames = 3, .frames = 3, .after_data = 4_294_967_193, .audio_offset = 92 };
    try testing.expectEqual(@as(u64, 4_294_967_303), (try Mark.decode(&largest.encode())).fileBytes());
}

test "the head is 84 bytes, these: a plain fmt of the form, and the mark at byte 36" {
    try testing.expectEqual(84, head_bytes);
    try testing.expectEqual(6, frame_bytes);
    const l: Layout = .{ .frames = 1000, .waveform = false };
    const h = l.head(.{ .converter = 7, .version = 9, .rate = 96_000, .frames = 2177 });
    // 84 bytes of head, `data`'s 8 and 6,000 of audio, less RIFF's own 8: 6,084
    const want = "RIFF" ++ [_]u8{ 0xc4, 0x17, 0, 0 } ++ "WAVE" ++
        "fmt " ++ [_]u8{ 16, 0, 0, 0 } ++ [_]u8{ 1, 0, 2, 0 } ++
        // 44,100; 264,600; 6 and 24
        [_]u8{ 0x44, 0xac, 0, 0 } ++ [_]u8{ 0x98, 0x09, 0x04, 0 } ++ [_]u8{ 6, 0, 24, 0 } ++
        "zlkm" ++ [_]u8{ 40, 0, 0, 0 } ++
        [_]u8{ 1, 0, 0, 0 } ++ [_]u8{ 7, 0, 0, 0 } ++ [_]u8{ 9, 0, 0, 0 } ++
        // 96,000; 2,177 frames of the source; 1,000 converted
        [_]u8{ 0x00, 0x77, 0x01, 0x00 } ++ [_]u8{ 0x81, 0x08, 0, 0, 0, 0, 0, 0 } ++ [_]u8{ 0xe8, 0x03, 0, 0, 0, 0, 0, 0 } ++
        // nothing after `data`; the first sample at byte 92
        [_]u8{ 0, 0, 0, 0 } ++ [_]u8{ 92, 0, 0, 0 };
    try testing.expectEqualSlices(u8, want, &h);
}

test "a file of every part: today's reader finds the audio where the layout says, the chunks in order, and a reader's places from the mark are the file's" {
    // odd sizes of both tag chunks, and frames that are not a whole row
    const l: Layout = .{ .frames = 1000, .tags = 301, .pictures = 77 };
    try testing.expect(l.fits());
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(testing.allocator);
    try fileOf(&file, l, some_source);
    // 84; tags 8 + 301 + 1; data 8 + 6,000; waveform 8 + 16 + 2,048 + 20; pictures 8 + 77 + 1
    try testing.expectEqual(@as(usize, 84 + 310 + 6008 + 2092 + 86), file.items.len);
    try testing.expectEqual(l.size(), file.items.len);
    try testing.expectEqual(@as(u32, @intCast(file.items.len - 8)), std.mem.readInt(u32, file.items[4..8], .little));

    const source: tags.Bytes = .{ .bytes = file.items };
    const info = (try header.parse(source, file.items.len)).pcm;
    try testing.expectEqual(@as(u64, 84 + 310 + 8), info.audio_offset);
    try testing.expectEqual(l.audioOffset(), info.audio_offset);
    try testing.expectEqual(@as(u64, 1000), info.frames);
    try testing.expectEqual(@as(u32, 44_100), info.rate);
    try testing.expectEqual(pcm.Depth.s24, info.depth);

    var walk = (try Chunks.init(source)).?;
    const names = [_]*const [4]u8{ "fmt ", "zlkm", "id3 ", "data", "zlkw", "id3 " };
    const sizes = [_]u64{ 16, 40, 301, 6000, 2084, 77 };
    for (names, sizes) |name, bytes| {
        const chunk = (try walk.next(source)).?;
        try testing.expectEqualStrings(name, &chunk.id);
        try testing.expectEqual(bytes, chunk.body.len);
    }
    try testing.expectEqual(null, try walk.next(source));

    // a reader: the first 84 bytes and the file's size, no layout
    const m = (try markOf(file.items[0..head_bytes])).?;
    try testing.expectEqual(l.mark(some_source), m);
    try testing.expectEqual(@as(u64, file.items.len), m.fileBytes());
    try testing.expectEqual(@as(u64, 394), m.dataHeadAt());
    try testing.expectEqualStrings("data\x70\x17\x00\x00", file.items[@intCast(m.dataHeadAt())..][0..8]);
    try testing.expect(m.isDataHead(file.items[@intCast(m.dataHeadAt())..][0..8]));
    try testing.expectEqual(@as(u8, 'd'), file.items[m.audio_offset]);
    try testing.expectEqual(@as(u8, 'd'), file.items[@intCast(m.audio_offset + m.audioBytes() - 1)]);
    try testing.expectEqual(@as(u64, 6402 + 2092), m.picturesAt(true));
    try testing.expectEqual(l.picturesAt(), m.picturesAt(true));
    try testing.expectEqual(@as(u64, 86), m.fileBytes() - m.picturesAt(true));
    try testing.expectEqual(l.waveformAt(), m.waveformAt());
    try testing.expectEqual(Wave.Known.whole, try Wave.check(file.items[@intCast(m.waveformAt())..][0..Wave.lead_bytes], m));
    try testing.expectEqual(@as(u8, 'o'), file.items[@intCast(m.overviewAt())]);
    try testing.expectEqual(@as(u8, 'o'), file.items[@intCast(m.rowAt(0) - 1)]);
    try testing.expectEqual(@as(u8, 'r'), file.items[@intCast(m.rowAt(0))]);
    try testing.expectEqual(@as(u8, 'r'), file.items[@intCast(m.rowAt(4) + 3)]);
    try testing.expectEqualStrings("id3 ", file.items[@intCast(m.rowAt(4) + 4)..][0..4]);
    try testing.expectEqualStrings("id3 ", file.items[@intCast(l.picturesAt())..][0..4]);
}

test "data's head is borne out only by data of the mark's frames" {
    const m = (Layout{ .frames = 1000 }).mark(some_source);
    try testing.expect(m.isDataHead("data\x70\x17\x00\x00"));
    try testing.expect(!m.isDataHead("data\x6a\x17\x00\x00"));
    try testing.expect(!m.isDataHead("zlkw\x70\x17\x00\x00"));
}

test "a file with no tags, no waveform and no picture is its head, data's head and the audio" {
    const l: Layout = .{ .frames = 5, .waveform = false };
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(testing.allocator);
    // five frames at 48,000 Hz are nearest to five at 44,100
    try fileOf(&file, l, .{ .converter = 3, .version = 4, .rate = 48_000, .frames = 5 });
    try testing.expectEqual(@as(usize, 84 + 8 + 30), file.items.len);
    try testing.expectEqual(@as(u64, 92), l.audioOffset());
    try testing.expectEqual(@as(u64, 0), l.afterData());
    try testing.expectEqual(@as(u64, 92), (try header.parse(tags.Bytes{ .bytes = file.items }, file.items.len)).pcm.audio_offset);
    const m = (try markOf(file.items[0..head_bytes])).?;
    try testing.expectEqual(@as(u64, 122), m.fileBytes());
    try testing.expectEqual(@as(u64, 122), m.picturesAt(false));
}

test "the most before the first sample is 65,636 bytes, and an hour's waveform chunk 2,882,072" {
    const hour: Layout = .{ .frames = 60 * 60 * 44_100, .tags = c.tags_bytes_max };
    try testing.expect(hour.fits());
    try testing.expectEqual(@as(u64, 65_636), hour.audioOffset());
    try testing.expectEqual(@as(u64, 720_000), Wave.rows(hour.frames));
    try testing.expectEqual(@as(u64, 2_882_072), hour.afterData());
    try testing.expectEqual(@as(u64, 194_072), (Layout{ .frames = 240 * 44_100 }).afterData());
}

test "a layout fits with audio, tags within their bound and a size RIFF can say" {
    try testing.expect(!(Layout{ .frames = 0 }).fits());
    try testing.expect((Layout{ .frames = 1, .tags = c.tags_bytes_max }).fits());
    try testing.expect(!(Layout{ .frames = 1, .tags = c.tags_bytes_max + 1 }).fits());
    // 92 and 6 of audio and the pictures' head of 8, less RIFF's 8, leave 4,294,967,197
    try testing.expect((Layout{ .frames = 1, .waveform = false, .pictures = 4_294_967_196 }).fits());
    try testing.expect(!(Layout{ .frames = 1, .waveform = false, .pictures = 4_294_967_198 }).fits());
    try testing.expect(!(Layout{ .frames = 1, .waveform = false, .pictures = 4_294_967_296 }).fits());
    // with no waveform, the last length RIFF's 32 bits count: (4,294,967,295 + 8 - 92) / 6
    const most: u64 = 715_827_868;
    try testing.expect((Layout{ .frames = most, .waveform = false }).fits());
    try testing.expect(!(Layout{ .frames = most + 1, .waveform = false }).fits());
    try testing.expect(!(Layout{ .frames = most, .waveform = false, .pictures = 2 }).fits());
    try testing.expect(!(Layout{ .frames = std.math.maxInt(u64) / 8 }).fits());
    try testing.expect(!(Layout{ .frames = std.math.maxInt(u64) }).fits());
}

test "with a waveform the longest file that fits is 713,669,791 frames, its size RIFF's most but one" {
    // 441 frames are 2,646 bytes of audio and 8 of two rows. Of 4,294,967,295 + 8 less 92 and
    // the waveform's 2,072 before its rows, 1,618,298 such pairs and 2,247 bytes over: a row of
    // 221 frames, then a part row's 4 and 152 frames more
    const l: Layout = .{ .frames = 713_669_791 };
    try testing.expect(l.fits());
    try testing.expectEqual(@as(u64, 4_294_967_302), l.size());
    try testing.expect(!(Layout{ .frames = 713_669_792 }).fits());
}

test "a file with pictures and no waveform: what follows the audio is not taken for a waveform, and the pictures are found" {
    // pictures as large as the waveform's chunk of the same track would be
    const l: Layout = .{ .frames = 1000, .waveform = false, .pictures = 2084 };
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(testing.allocator);
    try fileOf(&file, l, some_source);
    const m = (try markOf(file.items[0..head_bytes])).?;
    try testing.expectEqual(@as(u32, 2092), m.after_data);
    try testing.expectError(error.Mismatch, Wave.check(file.items[@intCast(m.waveformAt())..][0..Wave.lead_bytes], m));
    try testing.expectEqual(@as(u64, 92 + 6000), m.picturesAt(false));
    try testing.expectEqualStrings("id3 ", file.items[@intCast(m.picturesAt(false))..][0..4]);
}

test "a file that is not in the form has no mark, by each part of its head" {
    const l: Layout = .{ .frames = 10 };
    const good = l.head(.{ .converter = 3, .version = 4, .rate = 48_000, .frames = 11 });
    try testing.expect(try markOf(&good) != null);
    const Change = struct { at: usize, bytes: []const u8 };
    const not_the_form = [_]Change{
        .{ .at = 0, .bytes = "RIFX" },
        .{ .at = 0, .bytes = "FORM" },
        .{ .at = 8, .bytes = "AVI " },
        .{ .at = 12, .bytes = "LIST" },
        // the extensible form's `fmt ` of 40 bytes
        .{ .at = 16, .bytes = &.{ 40, 0, 0, 0 } },
        // float, and the extensible tag
        .{ .at = 20, .bytes = &.{ 3, 0 } },
        .{ .at = 20, .bytes = &.{ 0xfe, 0xff } },
        // one channel
        .{ .at = 22, .bytes = &.{ 1, 0 } },
        // 48,000 Hz
        .{ .at = 24, .bytes = &.{ 0x80, 0xbb, 0, 0 } },
        // a byte rate and a block align of 16 bits
        .{ .at = 28, .bytes = &.{ 0x10, 0xb1, 0x02, 0 } },
        .{ .at = 32, .bytes = &.{ 4, 0 } },
        .{ .at = 34, .bytes = &.{ 16, 0 } },
        .{ .at = 36, .bytes = "LIST" },
        // a mark's chunk of another size is not this mark
        .{ .at = 40, .bytes = &.{ 44, 0, 0, 0 } },
    };
    for (not_the_form) |change| {
        var b = good;
        @memcpy(b[change.at..][0..change.bytes.len], change.bytes);
        try testing.expectEqual(null, try markOf(&b));
    }
    // RIFF's size is the file's and not the form's
    var b = good;
    std.mem.writeInt(u32, b[4..8], 12345, .little);
    try testing.expect(try markOf(&b) != null);
    // in the form, and refused by name
    b = good;
    b[44] = 9;
    try testing.expectError(error.UnknownLayout, markOf(&b));
    b = good;
    b[80] = 0;
    try testing.expectError(error.BadMark, markOf(&b));
}

test "the waveform's head: rows round up, and a head of other numbers is refused" {
    try testing.expectEqual(24, Wave.lead_bytes);
    try testing.expectEqual(@as(u64, 0), Wave.rows(0));
    try testing.expectEqual(@as(u64, 1), Wave.rows(1));
    // rows of 221 and 220 frames by turns
    try testing.expectEqual(@as(u64, 1), Wave.rows(221));
    try testing.expectEqual(@as(u64, 2), Wave.rows(222));
    try testing.expectEqual(@as(u64, 2), Wave.rows(441));
    try testing.expectEqual(@as(u64, 3), Wave.rows(442));
    // no sum to overflow, whatever a file says: 2^64 - 1 is 441 x 41,829,351,641,064,742 and 393
    try testing.expectEqual(@as(u64, 2 * 41_829_351_641_064_742 + 2), Wave.rows(std.math.maxInt(u64)));
    try testing.expectEqual(@as(u64, 16 + 2048 + 20), Wave.bodyBytes(1000));
    const h = Wave.encode(1000, .part);
    // the chunk of 2,084 bytes; layout 2, a part; 200 rows a second; 1,024 columns; 5 rows
    try testing.expectEqualSlices(u8, "zlkw" ++ [_]u8{ 0x24, 0x08, 0, 0 } ++ [_]u8{ 2, 1, 0, 0 } ++ [_]u8{ 200, 0, 0, 0 } ++ [_]u8{ 0, 0x04, 0, 0 } ++ [_]u8{ 5, 0, 0, 0 }, &h);
    const of = struct {
        fn frames(n: u64) Mark {
            return (Layout{ .frames = n }).mark(some_source);
        }
    }.frames;
    try testing.expectEqual(Wave.Known.part, try Wave.check(&h, of(1000)));
    try testing.expectEqual(Wave.Known.whole, try Wave.check(&Wave.encode(1000, .whole), of(1000)));
    _ = try Wave.check(&h, of(883));
    try testing.expectError(error.Mismatch, Wave.check(&h, of(882)));
    _ = try Wave.check(&h, of(1103));
    try testing.expectError(error.Mismatch, Wave.check(&h, of(1104)));
    // each number changed alone: the name, the size, the rows a second, the columns, the rows
    for ([_]usize{ 0, 4, 12, 16, 20 }) |at| {
        var b = h;
        b[at] += 1;
        try testing.expectError(error.Mismatch, Wave.check(&b, of(1000)));
    }
    var b = h;
    for ([_]u8{ 1, 3 }) |layout| {
        b[8] = layout;
        try testing.expectError(error.UnknownLayout, Wave.check(&b, of(1000)));
    }
    // a flag that is not known
    b = h;
    b[9] = 3;
    try testing.expectError(error.Mismatch, Wave.check(&b, of(1000)));
    // a reserved byte is not looked at
    b = h;
    b[10] = 0xff;
    _ = try Wave.check(&b, of(1000));
    // a mark with no room after `data` for the chunk whole: its 2,092 bytes less one
    var cramped = of(1000);
    try testing.expectEqual(@as(u32, 2092), cramped.after_data);
    cramped.after_data = 2091;
    try testing.expectError(error.Mismatch, Wave.check(&h, cramped));
}

test "frames packed are the words a 24-bit WAV's reader unpacks, and a sample past full scale or not a number is held and counted" {
    const frames = [_][2]f32{
        .{ 0, sample.scale },
        .{ -sample.scale, 0.5 },
        .{ -1, 1 },
        .{ 2, -2 },
        .{ 0x123456 * sample.scale, -0x123456 * sample.scale },
        .{ std.math.nan(f32), std.math.inf(f32) },
        .{ -std.math.inf(f32), 0.25 },
    };
    var bytes: [frames.len * frame_bytes]u8 = undefined;
    // held: 1, 2, -2, not a number, and the two without end
    try testing.expectEqual(@as(u32, 6), pack(&frames, &bytes));
    try testing.expectEqualSlices(u8, &.{ 0, 0, 0, 1, 0, 0 }, bytes[0..6]);
    try testing.expectEqualSlices(u8, &.{ 0x56, 0x34, 0x12, 0xaa, 0xcb, 0xed }, bytes[24..30]);
    var words: [frames.len][2]i32 = undefined;
    pcm.unpack(.{ .audio_offset = 0, .audio_bytes = bytes.len, .frames = frames.len, .rate = c.rate_hz, .depth = .s24, .order = .little }, &bytes, &words);
    const want = [_][2]i32{
        .{ 0, 1 },
        .{ -1, 4_194_304 },
        .{ -8_388_608, 8_388_607 },
        .{ 8_388_607, -8_388_608 },
        .{ 0x123456, -0x123456 },
        .{ 0, 8_388_607 },
        .{ -8_388_608, 2_097_152 },
    };
    try testing.expectEqualSlices([2]i32, &want, &words);
    // and each is `wordOf` of the sample, the one rule
    for (frames, words) |frame, pair| {
        for (frame, pair) |v, w| try testing.expectEqual(sample.wordOf(v * sample.full_scale)[0], w);
    }
}
