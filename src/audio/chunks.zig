//! The walk over a RIFF or FORM file's chunks: the one walk the WAV and AIFF readers, the
//! picture find and `tags.id3Chunk` share. docs/spec/audio.md.
//!
//! A RIFF file (a WAV) and a FORM file (an AIFF) are twelve bytes, a magic, a length and a
//! form type, then chunks: each an identifier, a length and a body padded to an even
//! length. RIFF's lengths are little endian, FORM's big: the container's order, whatever
//! order its samples are in.
const std = @import("std");
const constants = @import("../constants.zig");
const Span = @import("../units.zig").Span;

pub const Chunk = struct {
    id: [4]u8,
    body: Span,
};

/// Where the walk stands. A value: it holds no pointer, and a `ReadFailed` leaves it as it
/// was, so the walk is stepped again from the same place.
pub const Chunks = struct {
    /// The form type: `WAVE`, `AIFF`, `AIFC`, or another a reader refuses.
    form: [4]u8,
    order: std.builtin.Endian,
    /// Where the next chunk's header is.
    at: u64 = 12,
    seen: u32 = 0,

    /// The walk from the first chunk of the file in `source`; null when the file is neither
    /// RIFF nor FORM, or shorter than its twelve bytes.
    pub fn init(source: anytype) error{ReadFailed}!?Chunks {
        var head: [12]u8 = undefined;
        if (try source.readAt(0, &head) != head.len) return null;
        const order: std.builtin.Endian = if (std.mem.eql(u8, head[0..4], "RIFF")) .little else if (std.mem.eql(u8, head[0..4], "FORM")) .big else return null;
        return .{ .form = head[8..12].*, .order = order };
    }

    /// The next chunk; null at the file's end or after `constants.audio.max_chunks`.
    pub fn next(self: *Chunks, source: anytype) error{ReadFailed}!?Chunk {
        if (self.seen >= constants.audio.max_chunks) return null;
        var header: [8]u8 = undefined;
        if (try source.readAt(self.at, &header) != header.len) return null;
        const size: u64 = std.mem.readInt(u32, header[4..8], self.order);
        const chunk: Chunk = .{ .id = header[0..4].*, .body = .{ .offset = self.at + 8, .len = size } };
        self.at += 8 + size + (size & 1);
        self.seen += 1;
        return chunk;
    }
};

/// Whether a chunk is the one an ID3v2 tag is kept in: `id3 ` or `ID3 `, in either container.
pub fn isId3(id: [4]u8) bool {
    return std.ascii.eqlIgnoreCase(&id, "id3 ");
}

const testing = std.testing;
const Bytes = @import("../tags.zig").Bytes;

test "chunks are walked by their lengths in the container's order, an odd one with its padding" {
    const riff = "RIFF\x00\x00\x00\x00WAVE" ++ "abcd\x03\x00\x00\x00xyz\x00" ++ "efgh\x00\x00\x00\x00";
    var walk = (try Chunks.init(Bytes{ .bytes = riff })).?;
    try testing.expectEqualStrings("WAVE", &walk.form);
    const a = (try walk.next(Bytes{ .bytes = riff })).?;
    try testing.expectEqualStrings("abcd", &a.id);
    try testing.expectEqual(Span{ .offset = 20, .len = 3 }, a.body);
    const b = (try walk.next(Bytes{ .bytes = riff })).?;
    try testing.expectEqualStrings("efgh", &b.id);
    try testing.expectEqual(Span{ .offset = 32, .len = 0 }, b.body);
    try testing.expectEqual(@as(?Chunk, null), try walk.next(Bytes{ .bytes = riff }));

    // FORM's lengths are big endian
    const form = "FORM\x00\x00\x00\x00AIFC" ++ "COMM\x00\x00\x00\x02ab";
    var big = (try Chunks.init(Bytes{ .bytes = form })).?;
    try testing.expectEqual(Span{ .offset = 20, .len = 2 }, (try big.next(Bytes{ .bytes = form })).?.body);

    try testing.expectEqual(@as(?Chunks, null), try Chunks.init(Bytes{ .bytes = "fLaC\x00\x00\x00\x00\x00\x00\x00\x00" }));
    try testing.expectEqual(@as(?Chunks, null), try Chunks.init(Bytes{ .bytes = "RIFF" }));
}

test "the walk stops after its bound, whatever the file holds" {
    // more empty chunks than the bound
    const count = constants.audio.max_chunks + 2;
    var file: [12 + 8 * count]u8 = undefined;
    @memcpy(file[0..12], "RIFF\x00\x00\x00\x00WAVE");
    for (0..count) |i| @memcpy(file[12 + 8 * i ..][0..8], "pad \x00\x00\x00\x00");
    var walk = (try Chunks.init(Bytes{ .bytes = &file })).?;
    var seen: usize = 0;
    while (try walk.next(Bytes{ .bytes = &file })) |_| seen += 1;
    try testing.expectEqual(@as(usize, constants.audio.max_chunks), seen);
}

test "the ID3 chunk is named either way" {
    try testing.expect(isId3("id3 ".*));
    try testing.expect(isId3("ID3 ".*));
    try testing.expect(!isId3("ID32".*));
}
