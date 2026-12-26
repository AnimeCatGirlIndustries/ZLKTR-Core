//! A directory's entries as values, the same whatever holds the directory: a drive, or
//! another device over 9P. What lists a directory reads entries and never the form they
//! came in. docs/spec/ninep.md, A directory's entries.
//!
//! A listing's bytes are 9P's own: stat entries, one after another, as a directory's read
//! carries them (`ninep.codec.encodeStat`). So what another device's directory gives is a
//! listing as it stands, and a drive's entries are written into the same form. No I/O, no
//! allocation; each call is one pass over one entry.
const std = @import("std");
const p = @import("ninep/protocol.zig");
const codec = @import("ninep/codec.zig");

/// A hidden name: one that begins with a dot, as a drive's own folder (`.zlktr`), a Mac's
/// `._` files and `.Trashes` do. What shows a directory to a person leaves it out, and a
/// `ctl` line's path may not hold it. It is still a name: the file layer opens it
/// (`files.op.wellFormed`). An empty name is not hidden; it is no name.
pub fn hidden(name: []const u8) bool {
    return name.len > 0 and name[0] == '.';
}

/// One entry of a directory. A view: `name` lies in the listing it was read from.
pub const Entry = struct {
    name: []const u8,
    directory: bool,
    /// A file's length; 0 for a directory.
    bytes: u64,
    /// A number that is another when the file's contents are.
    version: u32,
};

pub const Error = error{
    /// Bytes that are no entry.
    Malformed,
};

/// The bytes an entry takes with a name this long: what a buffer must hold for one more.
pub fn entryBytes(name_bytes: usize) usize {
    return p.stat_fixed_bytes + name_bytes;
}

/// The entry at `at.*`, which is moved past it; null at the listing's end.
pub fn next(listing: []const u8, at: *usize) Error!?Entry {
    if (at.* >= listing.len) return null;
    const decoded = codec.decodeStat(listing[at.*..]) catch return error.Malformed;
    at.* += decoded.len;
    return .{
        .name = decoded.stat.name,
        .directory = decoded.stat.qid.type & p.qid_type.dir != 0,
        .bytes = decoded.stat.length,
        .version = decoded.stat.qid.version,
    };
}

/// An entry written at the start of `into`: the bytes it took, or null when it does not
/// fit. `Malformed` for a name 9P's text cannot carry (a zero byte, bytes that are not
/// UTF-8). When no entry is written, what `into` holds from its start is not an entry: the
/// caller counts only the bytes returned.
pub fn put(into: []u8, entry: Entry) Error!?usize {
    const stat: p.Stat = .{
        .type = 0,
        .dev = 0,
        .qid = .{ .type = if (entry.directory) p.qid_type.dir else p.qid_type.file, .version = entry.version, .path = 0 },
        .mode = if (entry.directory) p.dm.dir | 0o555 else 0o444,
        .atime = 0,
        .mtime = 0,
        .length = if (entry.directory) 0 else entry.bytes,
        .name = entry.name,
        .uid = "",
        .gid = "",
        .muid = "",
    };
    const wrote = codec.encodeStat(into, stat) catch |e| return switch (e) {
        error.NoSpace => null,
        else => error.Malformed,
    };
    return wrote.len;
}

/// A name held in a value, at most `bytes` of it: a page's row, kept past its listing.
pub fn Name(comptime bytes: usize) type {
    return struct {
        const Self = @This();

        buf: [bytes]u8 = undefined,
        len: std.math.IntFittingRange(0, bytes) = 0,

        /// Null when the text is longer than a name holds.
        pub fn of(text: []const u8) ?Self {
            if (text.len > bytes) return null;
            var out: Self = .{ .len = @intCast(text.len) };
            @memcpy(out.buf[0..text.len], text);
            return out;
        }

        pub fn slice(self: *const Self) []const u8 {
            return self.buf[0..self.len];
        }
    };
}

/// A page of a directory being taken: the `rows` entries nearest a boundary name, after it
/// or before it, in name order, from a listing's entries in any order. What it is handed it
/// keeps: what is not shown (a name beginning `.`) is its caller's to leave out.
/// docs/spec/files.md.
pub fn Page(comptime rows: u8, comptime name_bytes: usize) type {
    comptime std.debug.assert(rows != 0);
    return struct {
        const Self = @This();

        pub const Row = struct { name: Name(name_bytes), directory: bool, bytes: u64 };

        row: [rows]Row = undefined,
        count: u8 = 0,
        /// The name the page is after, or before; the empty name for the directory's start.
        boundary: Name(name_bytes) = .{},
        backwards: bool = false,
        /// An entry was left out for want of room: there is more beyond the page that way.
        overflow: bool = false,

        /// A page of the entries after `boundary`, or before it when `backwards`; from the
        /// start for the empty name. Null when the boundary is longer than a name holds.
        pub fn begin(boundary: []const u8, backwards: bool) ?Self {
            return .{ .boundary = Name(name_bytes).of(boundary) orelse return null, .backwards = backwards };
        }

        /// One entry of the listing: passed over when it lies at or beyond the boundary the
        /// wrong way, when the page holds it already, or when its name is longer than a name
        /// holds (false); else kept in name order, the page holding its `rows` nearest the
        /// boundary.
        pub fn take(self: *Self, entry: Entry) bool {
            const name = Name(name_bytes).of(entry.name) orelse return false;
            const order = std.mem.order(u8, entry.name, self.boundary.slice());
            if (if (self.backwards) order != .lt else order != .gt) return true;
            var place: usize = 0;
            while (place < self.count and std.mem.order(u8, self.row[place].name.slice(), entry.name) == .lt) : (place += 1) {}
            if (place < self.count and std.mem.eql(u8, self.row[place].name.slice(), entry.name)) return true;
            if (self.count == rows) {
                self.overflow = true;
                if (self.backwards) {
                    // kept nearest the boundary: the first gives way
                    if (place == 0) return true;
                    std.mem.copyForwards(Row, self.row[0 .. self.count - 1], self.row[1..self.count]);
                    place -= 1;
                } else if (place == self.count) return true;
                self.count -= 1;
            }
            std.mem.copyBackwards(Row, self.row[place + 1 .. self.count + 1], self.row[place..self.count]);
            self.row[place] = .{ .name = name, .directory = entry.directory, .bytes = entry.bytes };
            self.count += 1;
            return true;
        }

        pub fn rowsSlice(self: *const Self) []const Row {
            return self.row[0..self.count];
        }

        /// Whether entries lie before the page: a page after a name has the name and what is
        /// before it; a page before a name, those left out for want of room.
        pub fn before(self: *const Self) bool {
            return if (self.backwards) self.overflow else self.boundary.len != 0;
        }

        /// Whether entries lie after the page.
        pub fn after(self: *const Self) bool {
            return if (self.backwards) self.boundary.len != 0 else self.overflow;
        }
    };
}

const testing = std.testing;

test "entries written are the entries read, in order; one that does not fit is not written; bytes that are no entry are said" {
    var listing: [256]u8 = undefined;
    const entries = [_]Entry{
        .{ .name = "crate", .directory = true, .bytes = 0, .version = 4 },
        .{ .name = "a tone.wav", .directory = false, .bytes = 10_584_044, .version = 7 },
    };
    var len: usize = 0;
    for (entries) |e| len += (try put(listing[len..], e)).?;
    try testing.expectEqual(entryBytes("crate".len) + entryBytes("a tone.wav".len), len);
    var at: usize = 0;
    for (entries) |e| {
        const got = (try next(listing[0..len], &at)).?;
        try testing.expectEqualStrings(e.name, got.name);
        try testing.expectEqual(e.directory, got.directory);
        try testing.expectEqual(e.bytes, got.bytes);
        try testing.expectEqual(e.version, got.version);
    }
    try testing.expectEqual(@as(?Entry, null), try next(listing[0..len], &at));

    var short: [40]u8 = undefined;
    try testing.expectEqual(@as(?usize, null), try put(&short, entries[1]));
    var other: [128]u8 = undefined;
    try testing.expectError(error.Malformed, put(&other, .{ .name = "a\x00b", .directory = false, .bytes = 1, .version = 0 }));
    // a listing cut short within its second entry
    at = 0;
    _ = (try next(listing[0 .. len - 3], &at)).?;
    try testing.expectError(error.Malformed, next(listing[0 .. len - 3], &at));
}

/// A page of three rows, names of at most eight bytes.
const Small = Page(3, 8);

fn fileNamed(name: []const u8) Entry {
    return .{ .name = name, .directory = false, .bytes = 1, .version = 1 };
}

fn names(page: *const Small, out: *[3][]const u8) []const []const u8 {
    for (page.rowsSlice(), 0..) |*row, i| out[i] = row.name.slice();
    return out[0..page.count];
}

test "a page is in name order whatever the listing's order, its rows the nearest the start; a name held twice is held once" {
    var page = Small.begin("", false).?;
    for ([_][]const u8{ "e", "b", "d", "a", "b", "c" }) |n| try testing.expect(page.take(fileNamed(n)));
    var out: [3][]const u8 = undefined;
    try testing.expectEqualDeep(&[_][]const u8{ "a", "b", "c" }, names(&page, &out));
    // from the start: nothing before it; entries left out after it
    try testing.expect(!page.before());
    try testing.expect(page.after());
}

test "a page after a name holds the next rows; before a name, the rows just before it; each says what lies beyond" {
    const all = [_][]const u8{ "d", "a", "f", "c", "e", "b", "g" };
    var out: [3][]const u8 = undefined;
    var after = Small.begin("c", false).?;
    for (all) |n| _ = after.take(fileNamed(n));
    try testing.expectEqualDeep(&[_][]const u8{ "d", "e", "f" }, names(&after, &out));
    try testing.expect(after.before() and after.after());
    var before = Small.begin("e", true).?;
    for (all) |n| _ = before.take(fileNamed(n));
    try testing.expectEqualDeep(&[_][]const u8{ "b", "c", "d" }, names(&before, &out));
    try testing.expect(before.before() and before.after());
    // the last page after a name: nothing after it
    var last = Small.begin("e", false).?;
    for (all) |n| _ = last.take(fileNamed(n));
    try testing.expectEqualDeep(&[_][]const u8{ "f", "g" }, names(&last, &out));
    try testing.expect(last.before() and !last.after());
    // the first page before a name: nothing before it
    var first = Small.begin("c", true).?;
    for (all) |n| _ = first.take(fileNamed(n));
    try testing.expectEqualDeep(&[_][]const u8{ "a", "b" }, names(&first, &out));
    try testing.expect(!first.before() and first.after());
}

test "a page keeps a row's kind and length; a name longer than it holds is passed over, as is a boundary too long" {
    var page = Small.begin("", false).?;
    try testing.expect(page.take(.{ .name = "folder", .directory = true, .bytes = 0, .version = 1 }));
    try testing.expect(page.take(.{ .name = "tone.wav", .directory = false, .bytes = 4096, .version = 1 }));
    try testing.expect(!page.take(fileNamed("too long a name")));
    try testing.expectEqual(@as(u8, 2), page.count);
    try testing.expect(page.row[0].directory);
    try testing.expectEqual(@as(u64, 4096), page.row[1].bytes);
    try testing.expectEqual(@as(?Small, null), Small.begin("too long a name", false));
}

test "a hidden name begins with a dot; an empty name and a dot elsewhere are not hidden" {
    try std.testing.expect(hidden(".zlktr"));
    try std.testing.expect(hidden("._Track.wav"));
    try std.testing.expect(hidden("."));
    try std.testing.expect(hidden(".."));
    try std.testing.expect(!hidden(""));
    try std.testing.expect(!hidden("a.wav"));
    try std.testing.expect(!hidden("a."));
}
