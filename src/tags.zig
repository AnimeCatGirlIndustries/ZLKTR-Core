//! Where an audio file's tags are and what they hold. Pure: it asks its caller for bytes at
//! an offset (`readAt(offset, buffer) error{ReadFailed}!usize`, as every reader here does)
//! and reads no more than a header at a time, so a tag with megabytes of artwork costs a
//! few short reads. docs/spec/tags.md.
//!
//! A WAV and an AIFF carry tags as one ID3v2 tag in a chunk of their own: `id3 ` or `ID3 `
//! in a RIFF file, usually after the audio; `ID3 ` in a FORM file. An ID3v2 tag is a
//! header and then frames, each an identifier, a length and a body. A FLAC carries them
//! as comments, `KEY=value`, in one of its metadata blocks. `readObject` and `tempo` give
//! what a zlktr program reads from either. The chunks and the blocks are walked by the
//! audio readers' walks (`audio/chunks.zig`, `audio/flac.zig`), which the picture find
//! shares, as it shares `Frames`.
const std = @import("std");
const builtin = @import("builtin");
const bounds = @import("constants.zig").tags;
const units = @import("units.zig");
const chunks = @import("audio/chunks.zig");
const blocks = @import("audio/flac.zig");

pub const Error = error{
    /// The source could not supply bytes it said it had.
    ReadFailed,
    /// The tag or a frame does not hold together, or is stored in a way this reader does
    /// not undo (unsynchronised).
    Malformed,
};

/// A run of bytes in the file.
pub const Span = struct { offset: u64, len: u64 };

/// The body of the file's ID3 chunk, or null when it has none.
pub fn id3Chunk(source: anytype) Error!?Span {
    var walk = try chunks.Chunks.init(source) orelse return null;
    while (try walk.next(source)) |chunk| if (chunks.isId3(chunk.id)) return chunk.body;
    return null;
}

pub const Frame = struct {
    /// Four letters or digits; a version 2.2 frame's three, then a space.
    id: [4]u8,
    body: Span,
};

/// The frames of an ID3v2 tag, one at a time.
pub const Frames = struct {
    /// Where the next frame's header is, and where the frames end.
    at: u64,
    end: u64,
    /// The tag's major version: 2, 3 or 4. 2.2's frame headers are six bytes, a
    /// three-letter identifier and a 24-bit length; 2.3's and 2.4's ten, which differ in
    /// how the length is written.
    version: u8,
    seen: usize = 0,

    /// Read the tag's header at `tag`. Null when it is not an ID3v2.2, 2.3 or 2.4 tag.
    pub fn init(source: anytype, tag: Span) Error!?Frames {
        var h: [10]u8 = undefined;
        if (tag.len < h.len or try source.readAt(tag.offset, &h) != h.len) return null;
        if (!std.mem.eql(u8, h[0..3], "ID3")) return null;
        if (h[3] < 2 or h[3] > 4) return null;
        if (h[5] & 0x80 != 0) return error.Malformed;
        // 2.2's second flag says the tag is compressed, by a scheme never defined
        if (h[3] == 2 and h[5] & 0x40 != 0) return error.Malformed;
        const size = syncsafe(h[6..10]) orelse return error.Malformed;
        var at = tag.offset + 10;
        const end = @min(at + size, tag.offset + tag.len);
        if (h[3] >= 3 and h[5] & 0x40 != 0) {
            // an extended header sits before the frames: its length is written without
            // its own four bytes in 2.3, and with them, syncsafe, in 2.4
            var x: [4]u8 = undefined;
            if (try source.readAt(at, &x) != x.len) return error.Malformed;
            at += if (h[3] == 3) 4 + @as(u64, std.mem.readInt(u32, &x, .big)) else (syncsafe(&x) orelse return error.Malformed);
        }
        return .{ .at = at, .end = end, .version = h[3] };
    }

    /// The next frame, or null at the tag's end (its padding, or `bounds.max_frames` looked at).
    pub fn next(self: *Frames, source: anytype) Error!?Frame {
        const head_len: usize = if (self.version == 2) 6 else 10;
        const id_len: usize = if (self.version == 2) 3 else 4;
        if (self.seen >= bounds.max_frames or self.at + head_len > self.end) return null;
        var h: [10]u8 = undefined;
        if (try source.readAt(self.at, h[0..head_len]) != head_len) return error.Malformed;
        // padding is zeros
        if (h[0] == 0) return null;
        for (h[0..id_len]) |c| if (!std.ascii.isUpper(c) and !std.ascii.isDigit(c)) return error.Malformed;
        const size: u64 = switch (self.version) {
            2 => std.mem.readInt(u24, h[3..6], .big),
            3 => std.mem.readInt(u32, h[4..8], .big),
            else => syncsafe(h[4..8]) orelse return error.Malformed,
        };
        const body = self.at + head_len;
        if (body + size > self.end) return error.Malformed;
        self.at = body + size;
        self.seen += 1;
        var id: [4]u8 = @splat(' ');
        @memcpy(id[0..id_len], h[0..id_len]);
        return .{ .id = id, .body = .{ .offset = body, .len = size } };
    }
};

/// A general object (`GEOB`): what it calls itself and where its bytes are.
pub const Object = struct {
    /// Its description, in `buffer`.
    description: []const u8,
    data: Span,
};

/// Read a `GEOB` frame's lead: an encoding byte, then a type, a file name and a
/// description, each ended by a zero, then the object's bytes. Null when the description
/// does not fit `buffer` or is not in a one-byte encoding: no object a zlktr program reads
/// is written so.
pub fn object(source: anytype, frame: Frame, buffer: []u8) Error!?Object {
    var lead: [160]u8 = undefined;
    const want: usize = @intCast(@min(frame.body.len, lead.len));
    if (try source.readAt(frame.body.offset, lead[0..want]) != want) return error.Malformed;
    if (want < 4) return error.Malformed;
    // Latin-1 or UTF-8: one zero ends a string
    if (lead[0] != 0 and lead[0] != 3) return null;
    var at: usize = 1;
    var description: []const u8 = "";
    for (0..3) |field| {
        const end = std.mem.indexOfScalarPos(u8, lead[0..want], at, 0) orelse return null;
        if (field == 2) description = lead[at..end];
        at = end + 1;
    }
    if (description.len > buffer.len) return null;
    @memcpy(buffer[0..description.len], description);
    return .{ .description = buffer[0..description.len], .data = .{ .offset = frame.body.offset + at, .len = frame.body.len - at } };
}

/// The objects Serato keeps in a file's tags that a zlktr program reads.
pub const Serato = enum {
    beat_grid,
    markers,

    /// What an ID3 tag's general object is called.
    fn id3Name(self: Serato) []const u8 {
        return switch (self) {
            .beat_grid => "Serato BeatGrid",
            .markers => "Serato Markers2",
        };
    }

    /// The comment a FLAC keeps it in.
    fn flacKey(self: Serato) []const u8 {
        return switch (self) {
            .beat_grid => "SERATO_BEATGRID",
            .markers => "SERATO_MARKERS_V2",
        };
    }
};

/// The bytes of one of Serato's objects from the file's tags, into `out`: as much of it as
/// `out` holds. Null when the file has none. A WAV or an AIFF keeps it as a general object
/// of its ID3 tag; a FLAC as a comment whose value is the same object in base64, behind
/// the type, an empty file name and the object's name, each ended by a zero.
pub fn readObject(source: anytype, which: Serato, out: []u8) Error!?[]const u8 {
    var magic: [4]u8 = undefined;
    if (try source.readAt(0, &magic) != magic.len) return null;
    if (std.mem.eql(u8, &magic, "fLaC")) {
        var value_bytes: [bounds.comment_bytes]u8 = undefined;
        const value = try comment(source, which.flacKey(), &value_bytes) orelse return null;
        // decoded in place: what comes out is never longer than what went in
        const raw = base64(value, &value_bytes);
        var at: usize = 0;
        for (0..3) |_| at = (std.mem.indexOfScalarPos(u8, raw, at, 0) orelse return error.Malformed) + 1;
        const n = @min(raw.len - at, out.len);
        @memcpy(out[0..n], raw[at..][0..n]);
        return out[0..n];
    }
    const span = try findObject(source, which.id3Name()) orelse return null;
    const want: usize = @intCast(@min(span.len, out.len));
    if (try source.readAt(span.offset, out[0..want]) != want) return error.Malformed;
    return out[0..want];
}

/// The tempo the file's tags state: an ID3 tag's `TBPM`, a FLAC's `BPM` comment, as
/// millionths of a beat a minute. Null when there is none or it is not a decimal number
/// (`microBpm`). Whether it is a tempo a clock may have (`units.inRange`) is the caller's
/// to judge, so that a tempo out of range is told from no tempo.
pub fn tempo(source: anytype) Error!?units.MicroBpm {
    var magic: [4]u8 = undefined;
    if (try source.readAt(0, &magic) != magic.len) return null;
    var digits: [16]u8 = undefined;
    if (std.mem.eql(u8, &magic, "fLaC")) {
        var value_bytes: [32]u8 = undefined;
        const value = try comment(source, "BPM", &value_bytes) orelse return null;
        return microBpm(value);
    }
    const chunk = try id3Chunk(source) orelse return null;
    var walk = try Frames.init(source, chunk) orelse return null;
    while (try walk.next(source)) |frame| {
        if (std.mem.eql(u8, &frame.id, "TBPM")) return microBpm(try text(source, frame, &digits));
    }
    return null;
}

/// Decimal text as millionths of a beat a minute, with integers only: digits, then an
/// optional point and at most six more digits, with spaces around. "127.98" is exactly
/// 127,980,000. Anything else, or a value a `MicroBpm` cannot hold, is null.
pub fn microBpm(text_value: []const u8) ?units.MicroBpm {
    const trimmed = std.mem.trim(u8, text_value, " ");
    const point = std.mem.indexOfScalar(u8, trimmed, '.');
    const whole = trimmed[0 .. point orelse trimmed.len];
    const fraction = if (point) |at| trimmed[at + 1 ..] else "";
    if (whole.len == 0 or fraction.len > 6) return null;
    if (point != null and fraction.len == 0) return null;
    var value: u64 = 0;
    for (whole) |c| {
        if (!std.ascii.isDigit(c)) return null;
        value = value * 10 + (c - '0');
        if (value > std.math.maxInt(units.MicroBpm)) return null;
    }
    var scale: u64 = 1_000_000;
    value *= scale;
    for (fraction) |c| {
        if (!std.ascii.isDigit(c)) return null;
        scale /= 10;
        value += (c - '0') * scale;
    }
    return if (value > std.math.maxInt(units.MicroBpm)) null else @intCast(value);
}

/// The value of a FLAC's comment `key` (compared without regard to case), into `buffer`:
/// as much of it as `buffer` holds. Null when the file has no such comment. A FLAC's
/// comments are one metadata block: a vendor's name, a count, then each comment as a
/// length and `KEY=value`; lengths here are little endian, unlike the rest of a FLAC.
fn comment(source: anytype, key: []const u8, buffer: []u8) Error!?[]const u8 {
    var walk = try blocks.Blocks.init(source) orelse return null;
    while (try walk.next(source)) |block| {
        const len = block.body.len;
        const body = block.body.offset;
        if (block.kind == 4) {
            var word: [4]u8 = undefined;
            if (try source.readAt(body, &word) != 4) return error.Malformed;
            var at = body + 4 + std.mem.readInt(u32, &word, .little);
            if (try source.readAt(at, &word) != 4) return error.Malformed;
            const count = std.mem.readInt(u32, &word, .little);
            at += 4;
            for (0..@min(count, bounds.max_comments)) |_| {
                if (at + 4 > body + len or try source.readAt(at, &word) != 4) return error.Malformed;
                const size: u64 = std.mem.readInt(u32, &word, .little);
                at += 4;
                if (at + size > body + len) return error.Malformed;
                var lead: [40]u8 = undefined;
                const have = try source.readAt(at, lead[0..@intCast(@min(size, lead.len))]);
                if (have > key.len and lead[key.len] == '=' and std.ascii.eqlIgnoreCase(lead[0..key.len], key)) {
                    const want: usize = @intCast(@min(size - key.len - 1, buffer.len));
                    if (try source.readAt(at + key.len + 1, buffer[0..want]) != want) return error.Malformed;
                    return buffer[0..want];
                }
                at += size;
            }
            return null;
        }
    }
    return null;
}

/// Base64 as Serato writes it, into `out`, which may be the text's own bytes: characters
/// outside the alphabet (line breaks, padding) are passed over, and the text may end
/// without its padding or with one stray character, which carries no whole byte.
pub fn base64(encoded: []const u8, out: []u8) []const u8 {
    var n: usize = 0;
    var acc: u32 = 0;
    var bits: u5 = 0;
    for (encoded) |c| {
        const v: u32 = switch (c) {
            'A'...'Z' => c - 'A',
            'a'...'z' => c - 'a' + 26,
            '0'...'9' => c - '0' + 52,
            '+' => 62,
            '/' => 63,
            else => continue,
        };
        acc = (acc << 6 | v) & 0xFFFFFF;
        bits += 6;
        if (bits >= 8) {
            bits -= 8;
            if (n == out.len) break;
            out[n] = @truncate(acc >> bits);
            n += 1;
        }
    }
    return out[0..n];
}

/// Where the bytes of an ID3 tag's general object called `name` are, or null when the
/// file's tag holds none.
fn findObject(source: anytype, name: []const u8) Error!?Span {
    const chunk = try id3Chunk(source) orelse return null;
    var walk = try Frames.init(source, chunk) orelse return null;
    var description: [64]u8 = undefined;
    while (try walk.next(source)) |frame| {
        if (!std.mem.eql(u8, &frame.id, "GEOB")) continue;
        const o = try object(source, frame, &description) orelse continue;
        if (std.mem.eql(u8, o.description, name)) return o.data;
    }
    return null;
}

/// A text frame's text (`TBPM` and the like) as its plain characters, into `buffer`: the
/// encoding byte, a byte-order mark and the zeros of a two-byte encoding are left out,
/// which is exact for the digits and letters such frames hold.
pub fn text(source: anytype, frame: Frame, buffer: []u8) Error![]const u8 {
    var raw: [64]u8 = undefined;
    const want: usize = @intCast(@min(frame.body.len, raw.len));
    if (try source.readAt(frame.body.offset, raw[0..want]) != want) return error.Malformed;
    var n: usize = 0;
    for (raw[0..want], 0..) |c, i| {
        if (i == 0 or c == 0 or c == 0xFF or c == 0xFE) continue;
        if (n == buffer.len) break;
        buffer[n] = c;
        n += 1;
    }
    return buffer[0..n];
}

/// A length written seven bits a byte, so that no byte looks like a frame's start; null
/// when a byte has its top bit set. An ID3v2 tag's length, a 2.4 frame's, and the tag the
/// MP3 reader passes over (`audio/mp3.zig`).
pub fn syncsafe(b: *const [4]u8) ?u32 {
    var v: u32 = 0;
    for (b) |c| {
        if (c & 0x80 != 0) return null;
        v = v << 7 | c;
    }
    return v;
}

const testing = std.testing;

/// A file held in memory, for tests.
pub const Bytes = struct {
    bytes: []const u8,

    pub fn readAt(self: Bytes, offset: u64, buffer: []u8) error{ReadFailed}!usize {
        if (offset >= self.bytes.len) return 0;
        const n = @min(buffer.len, self.bytes.len - @as(usize, @intCast(offset)));
        @memcpy(buffer[0..n], self.bytes[@intCast(offset)..][0..n]);
        return n;
    }
};

/// Test files: a container's chunk, an ID3v2.3 tag, its frames. In a test build only: they
/// take the testing allocator, which a program never calls.
pub const build = if (builtin.is_test) struct {
    pub fn chunk(out: *std.ArrayList(u8), id: *const [4]u8, body: []const u8, endian: std.builtin.Endian) !void {
        try out.appendSlice(testing.allocator, id);
        var size: [4]u8 = undefined;
        std.mem.writeInt(u32, &size, @intCast(body.len), endian);
        try out.appendSlice(testing.allocator, &size);
        try out.appendSlice(testing.allocator, body);
        if (body.len % 2 == 1) try out.append(testing.allocator, 0);
    }

    pub fn frame(out: *std.ArrayList(u8), id: *const [4]u8, body: []const u8) !void {
        try out.appendSlice(testing.allocator, id);
        var size: [4]u8 = undefined;
        std.mem.writeInt(u32, &size, @intCast(body.len), .big);
        try out.appendSlice(testing.allocator, &size);
        try out.appendSlice(testing.allocator, &.{ 0, 0 });
        try out.appendSlice(testing.allocator, body);
    }

    pub fn geob(out: *std.ArrayList(u8), description: []const u8, data: []const u8) !void {
        var body: std.ArrayList(u8) = .empty;
        defer body.deinit(testing.allocator);
        try body.appendSlice(testing.allocator, "\x00application/octet-stream\x00\x00");
        try body.appendSlice(testing.allocator, description);
        try body.append(testing.allocator, 0);
        try body.appendSlice(testing.allocator, data);
        try frame(out, "GEOB", body.items);
    }

    /// An ID3v2.3 tag around `frames`, with some padding after them.
    pub fn tag(out: *std.ArrayList(u8), frames: []const u8) !void {
        const padding = 16;
        const size: u32 = @intCast(frames.len + padding);
        try out.appendSlice(testing.allocator, &.{ 'I', 'D', '3', 3, 0, 0, @intCast(size >> 21 & 0x7F), @intCast(size >> 14 & 0x7F), @intCast(size >> 7 & 0x7F), @intCast(size & 0x7F) });
        try out.appendSlice(testing.allocator, frames);
        try out.appendNTimes(testing.allocator, 0, padding);
    }

    /// A FLAC's first bytes: a stream header (zeros, which this reader passes over) and a
    /// comment block holding `comments`, each `KEY=value`.
    pub fn flac(out: *std.ArrayList(u8), comments: []const []const u8) !void {
        try out.appendSlice(testing.allocator, "fLaC");
        try out.appendSlice(testing.allocator, &.{ 0, 0, 0, 34 });
        try out.appendNTimes(testing.allocator, 0, 34);
        var body: std.ArrayList(u8) = .empty;
        defer body.deinit(testing.allocator);
        var word: [4]u8 = undefined;
        std.mem.writeInt(u32, &word, 6, .little);
        try body.appendSlice(testing.allocator, &word);
        try body.appendSlice(testing.allocator, "vendor");
        std.mem.writeInt(u32, &word, @intCast(comments.len), .little);
        try body.appendSlice(testing.allocator, &word);
        for (comments) |c| {
            std.mem.writeInt(u32, &word, @intCast(c.len), .little);
            try body.appendSlice(testing.allocator, &word);
            try body.appendSlice(testing.allocator, c);
        }
        try out.appendSlice(testing.allocator, &.{ 0x84, @intCast(body.items.len >> 16), @intCast(body.items.len >> 8 & 0xFF), @intCast(body.items.len & 0xFF) });
        try out.appendSlice(testing.allocator, body.items);
    }

    /// One of Serato's objects as a FLAC's comment holds it: in base64, behind the type,
    /// an empty file name and the object's name.
    pub fn flacComment(out: *std.ArrayList(u8), key: []const u8, name: []const u8, data: []const u8) !void {
        var raw: std.ArrayList(u8) = .empty;
        defer raw.deinit(testing.allocator);
        try raw.appendSlice(testing.allocator, "application/octet-stream\x00\x00");
        try raw.appendSlice(testing.allocator, name);
        try raw.append(testing.allocator, 0);
        try raw.appendSlice(testing.allocator, data);
        try out.appendSlice(testing.allocator, key);
        try out.append(testing.allocator, '=');
        const alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
        var i: usize = 0;
        var column: usize = 0;
        while (i < raw.items.len) : (i += 3) {
            const a = raw.items[i];
            const b: u8 = if (i + 1 < raw.items.len) raw.items[i + 1] else 0;
            const c: u8 = if (i + 2 < raw.items.len) raw.items[i + 2] else 0;
            const quad = [4]u8{ alphabet[a >> 2], alphabet[(a & 3) << 4 | b >> 4], alphabet[(b & 15) << 2 | c >> 6], alphabet[c & 63] };
            const keep: usize = if (i + 2 < raw.items.len) 4 else if (i + 1 < raw.items.len) 3 else 2;
            for (quad[0..keep]) |q| {
                try out.append(testing.allocator, q);
                column += 1;
                if (column % 72 == 0) try out.append(testing.allocator, '\n');
            }
        }
    }

    /// A RIFF file whose only chunks are a stand-in for the audio and then the tag.
    pub fn wav(out: *std.ArrayList(u8), id3: []const u8) !void {
        try out.appendSlice(testing.allocator, "RIFF\x00\x00\x00\x00WAVE");
        try chunk(out, "data", "audio", .little);
        try chunk(out, "id3 ", id3, .little);
    }
} else struct {};

test "the tag is the id3 chunk, wherever it is among the chunks; a file with none has none" {
    var f: std.ArrayList(u8) = .empty;
    defer f.deinit(testing.allocator);
    try build.wav(&f, "the tag");
    const found = (try id3Chunk(Bytes{ .bytes = f.items })).?;
    try testing.expectEqualStrings("the tag", f.items[@intCast(found.offset)..][0..@intCast(found.len)]);

    var aiff: std.ArrayList(u8) = .empty;
    defer aiff.deinit(testing.allocator);
    try aiff.appendSlice(testing.allocator, "FORM\x00\x00\x00\x00AIFF");
    try build.chunk(&aiff, "ID3 ", "big", .big);
    try testing.expectEqual(@as(u64, 3), (try id3Chunk(Bytes{ .bytes = aiff.items })).?.len);

    try testing.expectEqual(@as(?Span, null), try id3Chunk(Bytes{ .bytes = "RIFF\x00\x00\x00\x00WAVEdata\x00\x00\x00\x00" }));
    try testing.expectEqual(@as(?Span, null), try id3Chunk(Bytes{ .bytes = "fLaC not a container of ours" }));
}

test "frames are walked by their lengths to the padding; an object says its description and its bytes" {
    var frames: std.ArrayList(u8) = .empty;
    defer frames.deinit(testing.allocator);
    try build.frame(&frames, "TBPM", "\x00128.5");
    try build.geob(&frames, "Serato BeatGrid", "grid bytes");
    var t: std.ArrayList(u8) = .empty;
    defer t.deinit(testing.allocator);
    try build.tag(&t, frames.items);
    const source: Bytes = .{ .bytes = t.items };

    var walk = (try Frames.init(source, .{ .offset = 0, .len = t.items.len })).?;
    const bpm = (try walk.next(source)).?;
    try testing.expectEqualStrings("TBPM", &bpm.id);
    var buffer: [32]u8 = undefined;
    try testing.expectEqualStrings("128.5", try text(source, bpm, &buffer));

    const geob = (try walk.next(source)).?;
    try testing.expectEqualStrings("GEOB", &geob.id);
    const o = (try object(source, geob, &buffer)).?;
    try testing.expectEqualStrings("Serato BeatGrid", o.description);
    try testing.expectEqualStrings("grid bytes", t.items[@intCast(o.data.offset)..][0..@intCast(o.data.len)]);

    try testing.expectEqual(@as(?Frame, null), try walk.next(source));
}

test "a tag of another version is no tag of ours; an unsynchronised one, a compressed 2.2 one and a frame past the end are malformed" {
    try testing.expectEqual(@as(?Frames, null), try Frames.init(Bytes{ .bytes = "ID3\x05\x00\x00\x00\x00\x00\x10" ++ "\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00" }, .{ .offset = 0, .len = 26 }));
    try testing.expectEqual(@as(?Frames, null), try Frames.init(Bytes{ .bytes = "ID3\x01\x00\x00\x00\x00\x00\x10" ++ "\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00" }, .{ .offset = 0, .len = 26 }));
    try testing.expectError(error.Malformed, Frames.init(Bytes{ .bytes = "ID3\x02\x00\x40\x00\x00\x00\x10" ++ "\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00" }, .{ .offset = 0, .len = 26 }));
    try testing.expectError(error.Malformed, Frames.init(Bytes{ .bytes = "ID3\x03\x00\x80\x00\x00\x00\x10" ++ "\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00" }, .{ .offset = 0, .len = 26 }));
    const long = "ID3\x03\x00\x00\x00\x00\x00\x14" ++ "TBPM\x00\x00\x01\x00\x00\x00" ++ "\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00";
    var walk = (try Frames.init(Bytes{ .bytes = long }, .{ .offset = 0, .len = long.len })).?;
    try testing.expectError(error.Malformed, walk.next(Bytes{ .bytes = long }));
}

test "a 2.2 tag's frames: six-byte headers, three letters and a space, a 24-bit length" {
    const t = "ID3\x02\x00\x00\x00\x00\x00\x14" ++ "TBP\x00\x00\x04\x00128" ++ "PIC\x00\x00\x02ab" ++ "\x00\x00";
    const source: Bytes = .{ .bytes = t };
    var walk = (try Frames.init(source, .{ .offset = 0, .len = t.len })).?;
    try testing.expectEqual(@as(u8, 2), walk.version);
    const a = (try walk.next(source)).?;
    try testing.expectEqualStrings("TBP ", &a.id);
    try testing.expectEqual(Span{ .offset = 16, .len = 4 }, a.body);
    const b = (try walk.next(source)).?;
    try testing.expectEqualStrings("PIC ", &b.id);
    try testing.expectEqual(Span{ .offset = 26, .len = 2 }, b.body);
    try testing.expectEqual(@as(?Frame, null), try walk.next(source));
}

test "a two-byte text frame gives its plain characters" {
    var frames: std.ArrayList(u8) = .empty;
    defer frames.deinit(testing.allocator);
    try build.frame(&frames, "TBPM", "\x01\xFF\xFE1\x002\x000\x00");
    var t: std.ArrayList(u8) = .empty;
    defer t.deinit(testing.allocator);
    try build.tag(&t, frames.items);
    const source: Bytes = .{ .bytes = t.items };
    var walk = (try Frames.init(source, .{ .offset = 0, .len = t.items.len })).?;
    var buffer: [8]u8 = undefined;
    try testing.expectEqualStrings("120", try text(source, (try walk.next(source)).?, &buffer));
}

test "an object is the same bytes from an ID3 tag and from a FLAC's comment; a file with none has none" {
    var out: [64]u8 = undefined;

    var frames: std.ArrayList(u8) = .empty;
    defer frames.deinit(testing.allocator);
    try build.geob(&frames, "Serato Overview", "not it");
    try build.geob(&frames, "Serato BeatGrid", "the grid's bytes");
    var t: std.ArrayList(u8) = .empty;
    defer t.deinit(testing.allocator);
    try build.tag(&t, frames.items);
    var wav: std.ArrayList(u8) = .empty;
    defer wav.deinit(testing.allocator);
    try build.wav(&wav, t.items);
    try testing.expectEqualStrings("the grid's bytes", (try readObject(Bytes{ .bytes = wav.items }, .beat_grid, &out)).?);
    try testing.expectEqual(@as(?[]const u8, null), try readObject(Bytes{ .bytes = wav.items }, .markers, &out));

    var grid_comment: std.ArrayList(u8) = .empty;
    defer grid_comment.deinit(testing.allocator);
    try build.flacComment(&grid_comment, "SERATO_BEATGRID", "Serato BeatGrid", "the grid's bytes");
    var flac: std.ArrayList(u8) = .empty;
    defer flac.deinit(testing.allocator);
    try build.flac(&flac, &.{ "TITLE=a song", grid_comment.items, "bpm=128.5" });
    try testing.expectEqualStrings("the grid's bytes", (try readObject(Bytes{ .bytes = flac.items }, .beat_grid, &out)).?);
    try testing.expectEqual(@as(?[]const u8, null), try readObject(Bytes{ .bytes = flac.items }, .markers, &out));
    // an object longer than the caller's room is given as far as the room goes
    var small: [8]u8 = undefined;
    try testing.expectEqualStrings("the grid", (try readObject(Bytes{ .bytes = flac.items }, .beat_grid, &small)).?);

    // the tempo: an ID3 tag's TBPM, a FLAC's BPM comment whatever its case
    try testing.expectEqual(@as(?units.MicroBpm, 128_500_000), try tempo(Bytes{ .bytes = flac.items }));
    try testing.expectEqual(@as(?units.MicroBpm, null), try tempo(Bytes{ .bytes = wav.items }));
    try testing.expectEqual(@as(?[]const u8, null), try readObject(Bytes{ .bytes = "fLaC\x80\x00\x00\x00" }, .beat_grid, &out));
}

test "a FLAC's comment block that does not hold together is malformed" {
    var out: [64]u8 = undefined;
    // a comment said to be longer than its block
    const bad = "fLaC" ++ "\x84\x00\x00\x10" ++ "\x00\x00\x00\x00" ++ "\x01\x00\x00\x00" ++ "\xff\x00\x00\x00" ++ "KEY=";
    try testing.expectError(error.Malformed, readObject(Bytes{ .bytes = bad }, .beat_grid, &out));
}

test "a stated tempo is read as millionths of a beat a minute with integers only, and anything else is none" {
    try testing.expectEqual(@as(?units.MicroBpm, 127_980_000), microBpm("127.98"));
    try testing.expectEqual(@as(?units.MicroBpm, 128_000_000), microBpm(" 128 "));
    try testing.expectEqual(@as(?units.MicroBpm, 99_999_999), microBpm("99.999999"));
    for ([_][]const u8{ "", ".5", "128.", "12a", "1.2.3", "99.9999999", "-120", "5000" }) |bad|
        try testing.expectEqual(@as(?units.MicroBpm, null), microBpm(bad));
}
