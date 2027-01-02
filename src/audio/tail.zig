//! The tags that programs put behind an MP3's or a FLAC's audio, which are no part of it.
//! docs/spec/library.md, 1.
const std = @import("std");
const tags = @import("../tags.zig");

/// Where a file's audio ends, its first frame of audio being at `first`: the file's end less the tags
/// there. An ID3v1 tag, an APE tag and an ID3v2 tag with a footer are each taken off once, in
/// that order, where one lies at the end the one before left. A length that would leave no
/// audio is no tag's. At most three short reads.
pub fn endOf(source: anytype, first: u64, file_bytes: u64) error{ReadFailed}!u64 {
    var end = file_bytes;
    for ([_]Tail{ .id3v1, .ape, .id3v2 }) |tail| {
        var b: [32]u8 = undefined;
        const mark = b[0..tail.markBytes()];
        if (end -| first < mark.len) continue;
        // an ID3v1 tag's mark is its first bytes, the others' their last
        const at = if (tail == .id3v1) end -| id3v1_bytes else end - mark.len;
        if (try source.readAt(at, mark) != mark.len) return error.ReadFailed;
        const bytes = tail.bytes(mark) orelse continue;
        if (bytes < end - first) end -= bytes;
    }
    return end;
}

const id3v1_bytes = 128;

/// A tag at a file's end.
const Tail = enum {
    id3v1,
    ape,
    id3v2,

    /// How many of its bytes say that it is there and how long it is.
    fn markBytes(tail: Tail) usize {
        return switch (tail) {
            .id3v1 => 3,
            .ape => 32,
            .id3v2 => 10,
        };
    }

    /// The whole tag's length, or null when `b` is not its mark.
    fn bytes(tail: Tail, b: []const u8) ?u64 {
        switch (tail) {
            .id3v1 => return if (std.mem.eql(u8, b, "TAG")) id3v1_bytes else null,
            .ape => {
                if (!std.mem.eql(u8, b[0..8], "APETAGEX")) return null;
                // the items and this footer; a flag says that a header stands before them
                const size = std.mem.readInt(u32, b[12..16], .little);
                if (size < b.len) return null;
                const headed = std.mem.readInt(u32, b[20..24], .little) >> 31 == 1;
                return @as(u64, size) + (if (headed) b.len else 0);
            },
            .id3v2 => {
                if (!std.mem.eql(u8, b[0..3], "3DI")) return null;
                // what lies between its head and this footer, ten bytes each
                return 10 + @as(u64, tags.syncsafe(b[6..10]) orelse return null) + 10;
            },
        }
    }
};
