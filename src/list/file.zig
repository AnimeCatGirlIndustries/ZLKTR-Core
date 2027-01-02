//! A list, and its tie to a primary where it has one, as the bytes of one file: a drive's
//! `.zlktr/prepare.list`. docs/spec/profiles.md, "What is on the drive".
//!
//! One record (record.zig) and then the XxHash64 of its bytes, so that a file cut short or
//! changed anywhere is refused and never read as another list. Written and read whole.
//!
//! The record: the form's number (`u8`); the list's uid (`u64`) and revision (its count and its
//! id, `u64` each); a tie, when it has one: the revision last taken, then the marks taken and
//! those sent, each a count (`u16`) and for each its uid and its place's id; then the entries, a
//! count (`u16`) and for each its uid, its place's id, title, artist, and its reference in the
//! order of `Reference.write`. What was sent to remove is not in it: an entry that is not in the
//! list is owed again. Vectors: `src/testdata/list.txt`.
const std = @import("std");
const constants = @import("../constants.zig").list;
const record = @import("../record.zig");
const Uid = @import("../ids.zig").Uid;
const Reference = @import("reference.zig").Reference;
const value = @import("value.zig");
const List = value.List;
const Revision = value.Revision;
const tie_file = @import("tie.zig");
const Tie = tie_file.Tie;
const Marks = tie_file.Marks;

const hash_bytes = 8;
const revision_bytes = 8 + 8;
const mark_bytes = 8 + 8;
/// The most an entry takes, but for its paths' own bytes.
pub const entry_bytes = 8 + 8 + (2 + constants.title_bytes) + (2 + constants.artist_bytes) + Reference.fixed_bytes;

/// No file is longer: a list full of entries and of paths, all of them sent and not answered.
pub const bytes_most = record.length_bytes + 1 + 8 + revision_bytes +
    1 + revision_bytes + 2 * (2 + value.entries_most * mark_bytes) +
    2 + value.entries_most * entry_bytes + constants.paths_bytes + hash_bytes;

/// The file's bytes, a slice of `out`.
pub fn write(list: *const List, tie: ?*const Tie, out: *[bytes_most]u8) []const u8 {
    // `bytes_most` holds the longest, and a list holds only what a record can
    return encode(list, tie, out) catch unreachable;
}

fn encode(list: *const List, tie: ?*const Tie, out: *[bytes_most]u8) record.EncodeError![]const u8 {
    var w = try record.Writer.init(out[0 .. out.len - hash_bytes]);
    try w.int(u8, constants.form);
    try w.int(u64, list.uid.value());
    try writeRevision(&w, list.revision);
    try w.boolean(tie != null);
    if (tie) |is| {
        try writeRevision(&w, is.revision);
        const none: Marks = .{ .of = undefined };
        for ([_]*const Marks{ &is.taken, if (is.sent_is == .put) &is.sent else &none }) |marks| {
            try w.int(u16, marks.count);
            for (marks.slice()) |mark| {
                try w.int(u64, mark.uid.value());
                try w.int(u64, mark.place.value());
            }
        }
    }
    try w.int(u16, list.count);
    for (0..list.count) |i| {
        const entry = list.at(i);
        try w.int(u64, entry.uid.value());
        try w.int(u64, entry.place.value());
        try w.text(entry.title);
        try w.text(entry.artist);
        try entry.track.write(&w);
    }
    const len = w.finish().len;
    std.mem.writeInt(u64, out[len..][0..hash_bytes], hash(out[0..len]), .little);
    return out[0 .. len + hash_bytes];
}

/// Reads the file into `list` and `tie`, and says whether it had a tie. `Malformed` for
/// what is no such file, or is one of another form: `list` and `tie` then hold nothing of use.
pub fn read(bytes: []const u8, list: *List, tie: *Tie) record.DecodeError!bool {
    if (bytes.len < hash_bytes) return error.Malformed;
    const body = bytes[0 .. bytes.len - hash_bytes];
    if (std.mem.readInt(u64, bytes[body.len..][0..hash_bytes], .little) != hash(body)) return error.Malformed;
    const whole = try record.Reader.init(body);
    if (whole.len != body.len) return error.Malformed;
    var r = whole.reader;
    if (try r.int(u8) != constants.form) return error.Malformed;
    list.init(.from(try r.int(u64)));
    list.revision = try readRevision(&r);
    const tied = try r.boolean();
    tie.* = .{};
    if (tied) {
        tie.revision = try readRevision(&r);
        for ([_]*Marks{ &tie.taken, &tie.sent }) |marks| {
            const count = try r.int(u16);
            if (count > value.entries_most) return error.Malformed;
            for (0..count) |_| if (!marks.set(.{ .uid = .from(try r.int(u64)), .place = .from(try r.int(u64)) })) return error.Malformed;
            // one uid twice
            if (marks.count != count) return error.Malformed;
        }
    }
    for (0..try r.int(u16)) |i| {
        const entry: value.Entry = .{
            .uid = .from(try r.int(u64)),
            .place = .from(try r.int(u64)),
            .title = try r.text(),
            .artist = try r.text(),
            .track = try Reference.read(&r),
        };
        if (!entry.valid() or !list.fits(1, entry.pathBytes()) or list.find(entry.uid) != null) return error.Malformed;
        list.insert(i, entry);
    }
    // what a later writer added at the record's end is passed over
    return tied;
}

fn hash(bytes: []const u8) u64 {
    return std.hash.XxHash64.hash(0, bytes);
}

fn writeRevision(w: *record.Writer, revision: Revision) record.EncodeError!void {
    try w.int(u64, revision.count);
    try w.int(u64, revision.id.value());
}

fn readRevision(r: *record.Reader) record.DecodeError!Revision {
    return .{ .count = try r.int(u64), .id = .from(try r.int(u64)) };
}

const testing = std.testing;
const made = @import("testing.zig");

const Bench = struct { lists: [2]List, ties: [2]Tie, out: [bytes_most]u8 };

test "a list and its tie read back; cut at any length, or with any byte changed, the file is refused" {
    const b = try testing.allocator.create(Bench);
    defer testing.allocator.destroy(b);
    for ([_]bool{ false, true }) |tied| {
        made.fill(&b.lists[0], &.{ 4, 35, 2, 9 });
        b.lists[0].revision = .{ .count = 3, .id = .from(77) };
        b.ties[0] = .{};
        b.ties[0].take(&b.lists[0]);
        try testing.expect(b.ties[0].sent.set(.{ .uid = .from(9), .place = .from(10) }));
        const bytes = write(&b.lists[0], if (tied) &b.ties[0] else null, &b.out);
        try testing.expectEqual(tied, try read(bytes, &b.lists[1], &b.ties[1]));
        try made.expectEqual(&b.lists[0], &b.lists[1]);
        try testing.expectEqual(b.lists[0].uid, b.lists[1].uid);
        try testing.expectEqual(b.lists[0].revision, b.lists[1].revision);
        if (tied) {
            try testing.expectEqual(b.ties[0].revision, b.ties[1].revision);
            try testing.expectEqualSlices(tie_file.Mark, b.ties[0].taken.slice(), b.ties[1].taken.slice());
            try testing.expectEqualSlices(tie_file.Mark, b.ties[0].sent.slice(), b.ties[1].sent.slice());
        }
        for (0..bytes.len) |cut| try testing.expectError(error.Malformed, read(bytes[0..cut], &b.lists[1], &b.ties[1]));
        for (0..bytes.len) |at| for ([_]u8{ 0x01, 0x80, 0xFF }) |flip| {
            b.out[at] ^= flip;
            defer b.out[at] ^= flip;
            try testing.expectError(error.Malformed, read(bytes, &b.lists[1], &b.ties[1]));
        };
    }
}

test "a file whose hash is right and whose contents are no list is refused, and never read past" {
    const b = try testing.allocator.create(Bench);
    defer testing.allocator.destroy(b);
    made.fill(&b.lists[0], &.{ 4, 35, 2 });
    b.ties[0] = .{};
    b.ties[0].take(&b.lists[0]);
    const bytes = write(&b.lists[0], &b.ties[0], &b.out);
    const body = b.out[0 .. bytes.len - hash_bytes];
    var refused: usize = 0;
    for (0..body.len) |at| for ([_]u8{ 0x01, 0x80, 0xFF }) |flip| {
        b.out[at] ^= flip;
        defer b.out[at] ^= flip;
        std.mem.writeInt(u64, b.out[body.len..][0..hash_bytes], hash(body), .little);
        _ = read(bytes, &b.lists[1], &b.ties[1]) catch {
            refused += 1;
            continue;
        };
        for (0..b.lists[1].count) |i| try testing.expect(b.lists[1].at(i).valid());
    };
    try testing.expect(refused != 0);
}

test "the longest file is as long as is set aside for one" {
    const b = try testing.allocator.create(Bench);
    defer testing.allocator.destroy(b);
    b.lists[0].init(.from(1));
    b.ties[0] = .{};
    const title: [constants.title_bytes]u8 = @splat('t');
    var path: [constants.paths_bytes / value.entries_most + 100]u8 = @splat('p');
    path[1] = '/';
    for (0..value.entries_most) |i| {
        const left = constants.paths_bytes - b.lists[0].paths_len;
        const copy = 1;
        const source = if (i == value.entries_most - 1) left - copy else constants.paths_bytes / value.entries_most - copy;
        b.lists[0].insert(i, .{
            .uid = .from(i),
            .place = .from(i),
            .title = &title,
            .artist = title[0..constants.artist_bytes],
            .track = .{
                .on = .{ .desktop = .from(1) },
                .source = .{ .path = path[0..source], .length = 1, .stamp = 1 },
                .track = .{ .uid = .from(1), .library = .from(1) },
                .audio = .{ .key = .from(1), .rule = 1, .rate = 1, .frames = 1 },
                .copy = .{ .path = "c", .length = 1, .stamp = 1 },
            },
        });
        try testing.expect(b.ties[0].sent.set(.{ .uid = .from(i), .place = .from(i) }));
    }
    b.ties[0].taken = b.ties[0].sent;
    // a served file's library takes less than a drive, which has no copy
    const spare = value.entries_most * (1 + 8 + 4 + 8 - 8);
    try testing.expectEqual(bytes_most - spare, write(&b.lists[0], &b.ties[0], &b.out).len);
}

/// The list and the tie that the vectors say.
fn fromVectors(list: *List, tie: *Tie) void {
    list.init(.from(0xA1));
    list.revision = .{ .count = 7, .id = .from(0xB2) };
    const entries = [_]value.Entry{
        .{
            .uid = .from(0x11),
            .place = .from(0x12),
            .title = "Title",
            .artist = "Ärtist",
            .track = .{
                .on = .{ .drive = .{ .uid = null, .serial = 0xCAFEF00D, .sectors = 0x1_0000_0001 } },
                .source = .{ .path = "House/a\xff.wav", .length = 0x1_0000_0002, .stamp = 0x65000000 },
            },
        },
        .{
            .uid = .from(0x21),
            .place = .from(0x22),
            .title = "",
            .artist = "",
            .track = .{
                .on = .{ .desktop = .from(0x31) },
                .source = .{ .path = "Music/b.mp3", .length = 5, .stamp = 6 },
                .track = .{ .uid = .from(0x41), .library = .from(0x42) },
                .audio = .{ .key = .from(0x51), .rule = 1, .rate = 44_100, .frames = null },
                .copy = .{ .path = "b.mp3", .length = 7, .stamp = 8 },
            },
        },
        .{
            .uid = .from(0x61),
            .place = .from(0x62),
            .title = "x",
            .artist = "y",
            .track = .{
                .on = .{ .drive = .{ .uid = .from(0x71), .serial = 1, .sectors = 2 } },
                .source = .{ .path = "c.flac", .length = 3, .stamp = 4 },
                .audio = .{ .key = .from(0x81), .rule = 1, .rate = 48_000, .frames = 9 },
            },
        },
    };
    for (entries, 0..) |entry, i| list.insert(i, entry);
    tie.* = .{ .revision = .{ .count = 6, .id = .from(0xC3) } };
    std.debug.assert(tie.taken.set(.{ .uid = .from(0x11), .place = .from(0x12) }));
    std.debug.assert(tie.taken.set(.{ .uid = .from(0x21), .place = .from(0x99) }));
    std.debug.assert(tie.sent.set(.{ .uid = .from(0x61), .place = .from(0x62) }));
}

test "a list's file is as the vectors say, both ways" {
    const b = try testing.allocator.create(Bench);
    defer testing.allocator.destroy(b);
    var lines = std.mem.tokenizeScalar(u8, @embedFile("../testdata/list.txt"), '\n');
    var cases: u32 = 0;
    var room: [12 * 1024]u8 = undefined;
    while (lines.next()) |line| {
        if (line[0] == '#') continue;
        cases += 1;
        var fields = std.mem.tokenizeScalar(u8, line, ' ');
        const name = fields.next().?;
        const bytes = try std.fmt.hexToBytes(&room, fields.next().?);
        errdefer std.debug.print("{s}\n", .{name});
        if (std.mem.startsWith(u8, name, "malformed")) {
            try testing.expectError(error.Malformed, read(bytes, &b.lists[1], &b.ties[1]));
            continue;
        }
        fromVectors(&b.lists[0], &b.ties[0]);
        if (std.mem.eql(u8, name, "empty")) while (b.lists[0].count != 0) b.lists[0].remove(0);
        const tied = std.mem.eql(u8, name, "tied") or std.mem.eql(u8, name, "later");
        try testing.expectEqual(tied, try read(bytes, &b.lists[1], &b.ties[1]));
        try made.expectEqual(&b.lists[0], &b.lists[1]);
        try testing.expectEqual(b.lists[0].uid, b.lists[1].uid);
        try testing.expectEqual(b.lists[0].revision, b.lists[1].revision);
        if (tied) {
            try testing.expectEqual(b.ties[0].revision, b.ties[1].revision);
            try testing.expectEqualSlices(tie_file.Mark, b.ties[0].taken.slice(), b.ties[1].taken.slice());
            try testing.expectEqualSlices(tie_file.Mark, b.ties[0].sent.slice(), b.ties[1].sent.slice());
        }
        if (!std.mem.eql(u8, name, "later")) try testing.expectEqualSlices(u8, bytes, write(&b.lists[0], if (tied) &b.ties[0] else null, &b.out));
    }
    try testing.expectEqual(15, cases);
}

test "a file with more paths than a list holds is refused" {
    const b = try testing.allocator.create(Bench);
    defer testing.allocator.destroy(b);
    b.lists[0].init(.from(1));
    const path: [200]u8 = @splat('p');
    var room: made.Room = undefined;
    var entry = made.entry(&room, 1);
    entry.track.source.path = &path;
    const most = constants.paths_bytes / path.len;
    for (0..most) |i| {
        entry.uid = .from(i);
        b.lists[0].insert(i, entry);
    }
    const whole = write(&b.lists[0], null, &b.out).len - hash_bytes;
    // one more than was written, of the bytes of the last, with a uid of its own
    const fixed = record.length_bytes + 1 + 8 + revision_bytes + 1;
    const one = (whole - fixed - 2) / most;
    @memcpy(b.out[whole..][0..one], b.out[whole - one ..][0..one]);
    std.mem.writeInt(u64, b.out[whole..][0..8], most, .little);
    std.mem.writeInt(u16, b.out[fixed..][0..2], most + 1, .little);
    const body = b.out[0 .. whole + one];
    std.mem.writeInt(u32, body[0..record.length_bytes], @intCast(body.len - record.length_bytes), .little);
    std.mem.writeInt(u64, b.out[body.len..][0..hash_bytes], hash(body), .little);
    try testing.expectError(error.Malformed, read(b.out[0 .. body.len + hash_bytes], &b.lists[1], &b.ties[1]));
    // it is the paths alone that are too many
    try testing.expectEqual(most, b.lists[1].count);
}

test "what was sent to remove is not in the file, and is owed again" {
    const b = try testing.allocator.create(Bench);
    defer testing.allocator.destroy(b);
    made.fill(&b.lists[0], &.{ 1, 2 });
    b.ties[0] = .{};
    b.ties[0].take(&b.lists[0]);
    b.lists[0].remove(0);
    b.ties[0].sending(.{ .remove = &.{.from(1)} });
    try testing.expect(try read(write(&b.lists[0], &b.ties[0], &b.out), &b.lists[1], &b.ties[1]));
    try testing.expectEqual(0, b.ties[1].sent.count);
    const room = try testing.allocator.create(tie_file.Room);
    defer testing.allocator.destroy(room);
    try testing.expectEqualSlices(Uid, &.{.from(1)}, b.ties[1].owed(&b.lists[1], room).?.remove);
}
