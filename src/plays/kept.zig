//! What the device that holds a file does with a play reported to it: its answer, and the log
//! it keeps plays in where it has no library to keep them in. The log is text, a play a line.
const std = @import("std");
const ctl = @import("../ctl.zig");
const op = @import("../files/op.zig");
const Uid = @import("../ids.zig").Uid;
const WallMs = @import("../units.zig").WallMs;
const Refusal = @import("../refusal.zig").Refusal;

/// What a report comes to.
pub const Answer = union(enum) {
    /// To be kept: success once it is on the disk, and `busy` when it could not be put there.
    keep,
    /// Kept already: success, and nothing more is written.
    kept,
    refused: Refusal,
};

/// The answer to `played`, by a device whose library is `library`: `known`, whether it has kept
/// the play of that uid; `version`, that of the file at the path now, null when there is none.
/// A play known is answered so whatever has become of its file since, as the report may come
/// again long after the first answer was lost.
pub fn answer(played: ctl.Played, library: Uid, known: bool, version: ?u32) Answer {
    if (known) return .kept;
    if (played.library != library) return .{ .refused = .no_such_library };
    switch (played.what) {
        // no program has rows to name one by
        .track => return .{ .refused = .unknown_item },
        .file => |file| return if (version == file.version) .keep else .{ .refused = .unknown_item },
    }
}

/// A play in the log. A view of the text it was read from.
pub const Entry = struct {
    /// When the holder heard of it.
    at: WallMs,
    /// The device that played it.
    by: Uid,
    /// The play's own uid, which a report of it again is known by.
    play: Uid,
    /// The folder served that the file is in, by its uid: its name may be another folder's later.
    root: Uid,
    /// The file's version as the player saw it.
    version: u32,
    /// The file's path below the root.
    path: []const u8,

    /// The longest line: a time of any size, three uids, a version and the longest path.
    pub const bytes_most = 19 + 3 * (1 + Uid.text_bytes) + 1 + 10 + 1 + op.path_bytes + 1;

    /// The entry as the one line `Log` reads back, a newline at its end. Null for a path that
    /// names no file or has a newline in it, and for a time before 1970.
    pub fn write(entry: Entry, out: *[bytes_most]u8) ?[]const u8 {
        if (entry.at.value() < 0 or !isPath(entry.path)) return null;
        return std.fmt.bufPrint(out, "{d} {s} {s} {s} {d} {s}\n", .{
            entry.at.value(), &entry.by.text(), &entry.play.text(), &entry.root.text(), entry.version, entry.path,
        }) catch unreachable; // `bytes_most` holds the longest
    }

    fn read(line: []const u8) ?Entry {
        var fields = std.mem.splitScalar(u8, line, ' ');
        return .{
            .at = .from(number(i64, fields.next()) orelse return null),
            .by = Uid.parse(fields.next() orelse return null) orelse return null,
            .play = Uid.parse(fields.next() orelse return null) orelse return null,
            .root = Uid.parse(fields.next() orelse return null) orelse return null,
            .version = number(u32, fields.next()) orelse return null,
            .path = if (isPath(fields.rest())) fields.rest() else return null,
        };
    }

    fn isPath(path: []const u8) bool {
        return path.len != 0 and op.wellFormed(path) and std.mem.indexOfScalar(u8, path, '\n') == null;
    }

    fn number(comptime T: type, text: ?[]const u8) ?T {
        for (text orelse return null) |c| if (!std.ascii.isDigit(c)) return null;
        return std.fmt.parseInt(T, text.?, 10) catch null;
    }
};

/// A log's entries in order, over all its bytes. A line cut short, as by a power cut while it
/// was written, is no entry: the log ends at `whole`, where the next entry is to be written.
/// A play is one play however many entries have its uid. A view of `bytes`.
pub const Log = struct {
    bytes: []const u8,
    /// The bytes read so far, every line of them whole.
    whole: usize = 0,
    /// Whole lines that are no entry, passed over.
    wrong: u32 = 0,

    pub fn next(self: *Log) ?Entry {
        while (std.mem.indexOfScalarPos(u8, self.bytes, self.whole, '\n')) |end| {
            const line = self.bytes[self.whole..end];
            self.whole = end + 1;
            return Entry.read(line) orelse {
                self.wrong += 1;
                continue;
            };
        }
        return null;
    }
};

const testing = std.testing;
const ours: Uid = .from(0xaaaa_bbbb_cccc_dddd);
const deck: Uid = .from(0x1111_2222_3333_4444);

test "a report is kept for the file the player saw, once, and refused by name for any other" {
    const report: ctl.Played = .{ .library = ours, .play = .from(1), .what = .{ .file = .{ .version = 7, .path = "House/a.wav" } } };
    try testing.expectEqual(Answer.keep, answer(report, ours, false, 7));
    // asked again: the same answer, though the file is another now, or gone
    for ([_]?u32{ 7, 8, null }) |version| try testing.expectEqual(Answer.kept, answer(report, ours, true, version));
    // and though the library is another
    try testing.expectEqual(Answer.kept, answer(report, deck, true, null));
    try testing.expectEqual(Answer{ .refused = .unknown_item }, answer(report, ours, false, 8));
    try testing.expectEqual(Answer{ .refused = .unknown_item }, answer(report, ours, false, null));
    try testing.expectEqual(Answer{ .refused = .no_such_library }, answer(report, deck, false, 7));
    try testing.expectEqual(Answer{ .refused = .unknown_item }, answer(.{ .library = ours, .play = .from(1), .what = .{ .track = .from(2) } }, ours, false, 7));
}

fn entryOf(i: u64, path: []const u8) Entry {
    return .{ .at = .from(1_798_000_000_000), .by = deck, .play = .from(i), .root = ours, .version = 7, .path = path };
}

test "a log reads back as it was written; cut anywhere, it is the entries before the cut and where the next goes" {
    var bytes: std.ArrayList(u8) = .empty;
    defer bytes.deinit(testing.allocator);
    const paths = [_][]const u8{ "House/a tone.wav", "b.flac", "Ünï/c  d.mp3" };
    var ends: [paths.len]usize = undefined;
    for (paths, &ends, 1..) |path, *end, i| {
        var out: [Entry.bytes_most]u8 = undefined;
        try bytes.appendSlice(testing.allocator, entryOf(i, path).write(&out).?);
        end.* = bytes.items.len;
    }
    try testing.expectEqualStrings("1798000000000 1111222233334444 0000000000000001 aaaabbbbccccdddd 7 House/a tone.wav\n", bytes.items[0..ends[0]]);
    for (0..bytes.items.len + 1) |cut| {
        var log: Log = .{ .bytes = bytes.items[0..cut] };
        var n: usize = 0;
        while (log.next()) |entry| : (n += 1) try testing.expectEqualDeep(entryOf(n + 1, paths[n]), entry);
        var before: usize = 0;
        for (ends) |end| before += @intFromBool(end <= cut);
        try testing.expectEqual(before, n);
        try testing.expectEqual(if (before == 0) 0 else ends[before - 1], log.whole);
        try testing.expectEqual(0, log.wrong);
    }
}

test "a whole line that is no entry is passed over and counted, and the ones after it stand" {
    const rest = " 1111222233334444 0000000000000001 aaaabbbbccccdddd 7 a.wav\n";
    const wrong = [_][]const u8{
        "\n",
        "5\n",
        rest,
        "-5" ++ rest,
        "9999999999999999999" ++ rest,
        "5 1111222233334444 0000000000000001 aaaabbbbccccdddd 4294967296 a.wav\n",
        "5 1111222233334444 0000000000000001 7 a.wav\n",
        "5 1111222233334444 0000000000000001 aaaabbbbccccdddd 7\n",
        "5 1111222233334444 0000000000000001 aaaabbbbccccdddd 7 \n",
        "5 1111222233334444 0000000000000001 aaaabbbbccccdddd 7 ../a.wav\n",
    };
    inline for (wrong) |line| {
        var log: Log = .{ .bytes = "4" ++ rest ++ line ++ "5" ++ rest };
        try testing.expectEqual(4, log.next().?.at.value());
        try testing.expectEqual(5, log.next().?.at.value());
        try testing.expectEqual(null, log.next());
        try testing.expectEqual(1, log.wrong);
        try testing.expectEqual(log.bytes.len, log.whole);
    }
}

test "the longest entry fits its room, and one no line holds is not written" {
    var long: [op.path_bytes]u8 = undefined;
    for (&long, 0..) |*c, i| c.* = if (i % 5 == 4 and i != long.len - 1) '/' else 'a';
    var out: [Entry.bytes_most]u8 = undefined;
    var most = entryOf(std.math.maxInt(u64), &long);
    most.at = .from(std.math.maxInt(i64));
    most.version = std.math.maxInt(u32);
    const line = most.write(&out).?;
    try testing.expectEqual(out.len, line.len);
    var log: Log = .{ .bytes = line };
    try testing.expectEqualDeep(most, log.next().?);
    for ([_][]const u8{ "a\nb.wav", "", "../a.wav" }) |path| try testing.expectEqual(null, entryOf(1, path).write(&out));
    most.at = .from(-1);
    try testing.expectEqual(null, most.write(&out));
}
