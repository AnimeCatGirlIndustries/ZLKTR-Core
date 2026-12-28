//! Text held in a value: kept past what it was read from, copied whole, pointing nowhere.
//! docs/spec/browser.md, "Text held in a value".
const std = @import("std");

/// Text of at most `most` bytes. The bytes past `len` are zero, so two of the same text are
/// equal field by field (`std.meta.eql`). `most` is no more than `len` counts, 65,535.
pub fn Text(comptime most: usize) type {
    comptime std.debug.assert(most <= std.math.maxInt(u16));
    return struct {
        const Self = @This();
        pub const max = most;

        bytes: [most]u8 = @splat(0),
        len: u16 = 0,

        /// Null when the text is longer than `most`: for a name that is used as one.
        pub fn of(text: []const u8) ?Self {
            return if (text.len > most) null else cut(text);
        }

        /// As much of the text as fits, cut at a character's end: for text that is only shown.
        pub fn cut(text: []const u8) Self {
            var keep = @min(text.len, most);
            // a byte that goes on a character is not where a text is cut
            if (keep < text.len) while (keep != 0 and text[keep] & 0xC0 == 0x80) : (keep -= 1) {};
            var out: Self = .{ .len = @intCast(keep) };
            @memcpy(out.bytes[0..keep], text[0..keep]);
            return out;
        }

        pub fn slice(self: *const Self) []const u8 {
            return self.bytes[0..self.len];
        }
    };
}

const testing = std.testing;

test "a text is held whole up to its limit; one longer is refused by of" {
    try testing.expectEqualStrings("", Text(4).of("").?.slice());
    try testing.expectEqualStrings("abcd", Text(4).of("abcd").?.slice());
    try testing.expectEqual(@as(?Text(4), null), Text(4).of("abcde"));
}

test "cut keeps what fits, never part of a character" {
    try testing.expectEqualStrings("abcd", Text(4).cut("abcd").slice());
    try testing.expectEqualStrings("abcd", Text(4).cut("abcde").slice());
    // characters of two, three and four bytes across the cut go whole, and stay when they end at it
    for ([_][]const u8{ "é", "…", "😀" }) |character| {
        var room: [16]u8 = undefined;
        const across = try std.fmt.bufPrint(&room, "abc{s}z", .{character});
        try testing.expectEqualStrings("abc", Text(4).cut(across).slice());
    }
    try testing.expectEqualStrings("abé", Text(4).cut("abéz").slice());
    try testing.expectEqualStrings("a…", Text(4).cut("a…z").slice());
    try testing.expectEqualStrings("😀", Text(4).cut("😀z").slice());
    // bytes that are no text are cut to nothing at the worst, never read past
    try testing.expectEqualStrings("", Text(2).cut("\x80\x80\x80").slice());
}

test "two of one text are equal, whatever one held before: the bytes past the end are zero" {
    var one = Text(8).of("a longer").?;
    one = Text(8).of("abc").?;
    try testing.expect(std.meta.eql(one, Text(8).cut("abc")));
    try testing.expectEqual([8]u8{ 'a', 'b', 'c', 0, 0, 0, 0, 0 }, one.bytes);
    try testing.expect(!std.meta.eql(one, Text(8).of("abd").?));
}
