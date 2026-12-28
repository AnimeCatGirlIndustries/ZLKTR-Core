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
    /// The file's version: by `files.op.versionOf`, or another device's qid's.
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

/// What a `Window` holds, at compile time.
pub const Shape = struct {
    /// The most names held.
    entries: u16,
    /// The bytes their names share.
    text: u32,
    /// The most names one listing buffer adds before they are merged.
    batch: u16,
    /// The most text one listing buffer adds: what is freed when the text is full.
    slack: u32,
    /// The longest name.
    name_bytes: u16,
};

/// The names of a directory nearest a boundary, after it or before it, in name order, from
/// a listing's entries in any order: as many as the shape holds, kept while the directory is
/// shown, so that a page of it is read from here and asks no op. What it is handed it keeps:
/// what is not shown is its caller's to leave out. docs/spec/files.md.
pub fn Window(comptime shape: Shape) type {
    comptime {
        std.debug.assert(shape.entries != 0 and shape.batch != 0 and shape.name_bytes != 0);
        // letting go for `slack` always leaves a name, and one more always fits then
        std.debug.assert(shape.slack >= shape.name_bytes and shape.text >= @as(u64, shape.slack) + shape.name_bytes);
        // the counts below are 16 bits wide, and a place in the text with a name's length 32
        std.debug.assert(@as(u32, shape.entries) + shape.batch <= std.math.maxInt(u16));
        std.debug.assert(@as(u64, shape.text) + shape.name_bytes <= std.math.maxInt(u32));
    }
    return struct {
        const Self = @This();
        const room = @as(usize, shape.entries) + shape.batch;
        const Held = packed struct(u64) { at: u32, len: u16, directory: bool, unused: u15 = 0 };

        /// A name held: a view, until the next `add`.
        pub const Row = struct { name: []const u8, directory: bool };

        /// In name order, `count` of them, with room for a merge before the farthest go.
        held: [room]Held = undefined,
        text: [shape.text]u8 = undefined,
        /// The names added since the last merge, `added` of them, and each one's place among
        /// the rows as they are merged.
        batch: [shape.batch]Held = undefined,
        place: [shape.batch]u16 = undefined,
        /// Where each row's text lies, as the text is closed up.
        lies: [shape.entries]u64 = undefined,
        count: u16 = 0,
        added: u16 = 0,
        /// The text's end, and how much of it before that names still have.
        used: u32 = 0,
        live: u32 = 0,
        boundary: Name(shape.name_bytes) = .{},
        backwards: bool = false,
        /// Names were left out for want of room: there are more beyond the window that way.
        overflow: bool = false,

        /// Begun again, in place: the names after `boundary`, or before it when `backwards`;
        /// from the start for the empty name. False, and nothing changed, when the boundary is
        /// longer than a name holds. The boundary may be a name this window holds.
        pub fn begin(self: *Self, boundary: []const u8, backwards: bool) bool {
            self.boundary = Name(shape.name_bytes).of(boundary) orelse return false;
            self.backwards = backwards;
            self.count = 0;
            self.added = 0;
            self.used = 0;
            self.live = 0;
            self.overflow = false;
            return true;
        }

        /// One entry of the listing, passed over when it lies at the boundary or beyond it the
        /// wrong way, or farther than what is held once names were left out. False when its
        /// name is longer than a name holds. It is a row once merged.
        pub fn add(self: *Self, entry: Entry) bool {
            if (entry.name.len > shape.name_bytes) return false;
            const order = std.mem.order(u8, entry.name, self.boundary.slice());
            if (if (self.backwards) order != .lt else order != .gt) return true;
            if (self.beyond(entry.name)) return true;
            if (self.added == shape.batch) self.merge();
            const len: u16 = @intCast(entry.name.len);
            if (self.used + len > shape.text) {
                self.merge();
                self.closeUp();
                if (self.beyond(entry.name)) return true;
            }
            @memcpy(self.text[self.used..][0..len], entry.name);
            self.batch[self.added] = .{ .at = self.used, .len = len, .directory = entry.directory };
            self.added += 1;
            self.used += len;
            self.live += len;
            return true;
        }

        /// The names added put among the rows, in one pass: at each listing buffer's end. Rows,
        /// `count` and what is asked of them tell of the names merged alone. Of a name come
        /// twice the first stays.
        pub fn merge(self: *Self) void {
            if (self.added == 0) return;
            const new = self.batch[0..self.added];
            self.added = 0;
            std.sort.pdq(Held, new, self, less);
            // each new name's place among the rows, one held already or come twice dropped
            var kept: u16 = 0;
            for (new) |one| {
                const at = self.find(self.name(one));
                const again = (at < self.count and std.mem.eql(u8, self.name(self.held[at]), self.name(one))) or
                    (kept != 0 and std.mem.eql(u8, self.name(new[kept - 1]), self.name(one)));
                if (again) {
                    self.live -= one.len;
                    continue;
                }
                new[kept] = one;
                self.place[kept] = at;
                kept += 1;
            }
            // from the last: the rows after each place moved once, straight to where they end
            var end = self.count;
            var left = kept;
            while (left != 0) : (left -= 1) {
                const at = self.place[left - 1];
                std.mem.copyBackwards(Held, self.held[at + left .. end + left], self.held[at..end]);
                self.held[at + left - 1] = new[left - 1];
                end = at;
            }
            self.count += kept;
            if (self.count > shape.entries) self.letGo(self.count - shape.entries);
        }

        /// The i-th name in order.
        pub fn row(self: *const Self, i: usize) Row {
            std.debug.assert(i < self.count);
            return .{ .name = self.name(self.held[i]), .directory = self.held[i].directory };
        }

        /// Whether names lie before the i-th, held or left out.
        pub fn before(self: *const Self, i: usize) bool {
            return i != 0 or if (self.backwards) self.overflow else self.boundary.len != 0;
        }

        /// Whether names lie from the i-th on, held or left out.
        pub fn after(self: *const Self, i: usize) bool {
            return i < self.count or if (self.backwards) self.boundary.len != 0 else self.overflow;
        }

        /// Whether the window is all of the directory, once its last buffer is merged: `count`
        /// is then how many names it has, less any `add` refused.
        pub fn whole(self: *const Self) bool {
            return self.boundary.len == 0 and !self.backwards and !self.overflow;
        }

        fn name(self: *const Self, one: Held) []const u8 {
            return self.text[one.at..][0..one.len];
        }

        /// By name, and by which came first where they are the same: the text of names added
        /// lies in the order they came.
        fn less(self: *const Self, a: Held, b: Held) bool {
            const order = std.mem.order(u8, self.name(a), self.name(b));
            return order == .lt or (order == .eq and a.at < b.at);
        }

        /// Whether a name is farther from the boundary than all held, names having been left out.
        fn beyond(self: *const Self, text: []const u8) bool {
            if (!self.overflow) return false;
            const farthest = self.name(self.held[if (self.backwards) 0 else self.count - 1]);
            const order = std.mem.order(u8, text, farthest);
            return if (self.backwards) order == .lt else order == .gt;
        }

        /// The first row not before `text`.
        fn find(self: *const Self, text: []const u8) u16 {
            var low: u16 = 0;
            var high = self.count;
            while (low < high) {
                const middle = low + (high - low) / 2;
                if (std.mem.order(u8, self.name(self.held[middle]), text) == .lt) low = middle + 1 else high = middle;
            }
            return low;
        }

        /// The `n` rows farthest from the boundary let go.
        fn letGo(self: *Self, n: u16) void {
            const gone = if (self.backwards) self.held[0..n] else self.held[self.count - n .. self.count];
            for (gone) |one| self.live -= one.len;
            if (self.backwards) std.mem.copyForwards(Held, self.held[0 .. self.count - n], self.held[n..self.count]);
            self.count -= n;
            self.overflow = true;
        }

        /// The text made to have `slack` free at its end: the farthest rows let go until it
        /// can, then the rest moved together in the order they lie. Nothing is waiting to merge.
        fn closeUp(self: *Self) void {
            var n: u16 = 0;
            var stays = self.live;
            while (stays > shape.text - shape.slack) : (n += 1) stays -= self.held[if (self.backwards) n else self.count - 1 - n].len;
            if (n != 0) self.letGo(n);
            const places = self.lies[0..self.count];
            for (places, self.held[0..self.count], 0..) |*lies, one, i| lies.* = @as(u64, one.at) << 32 | i;
            std.sort.pdq(u64, places, {}, std.sort.asc(u64));
            var to: u32 = 0;
            for (places) |lies| {
                const one = &self.held[@as(u32, @truncate(lies))];
                std.mem.copyForwards(u8, self.text[to..][0..one.len], self.text[one.at..][0..one.len]);
                one.at = to;
                to += one.len;
            }
            std.debug.assert(to == self.live);
            self.used = to;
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
    // what no reader takes is not written: a zero byte, bytes that are not UTF-8
    try testing.expectError(error.Malformed, put(&other, .{ .name = "a\x00b", .directory = false, .bytes = 1, .version = 0 }));
    try testing.expectError(error.Malformed, put(&other, .{ .name = "a\xffb", .directory = false, .bytes = 1, .version = 0 }));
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

test "a window's rows are the pages a listing gives, forwards and back, whatever the order, under and over both its limits" {
    const rows = 5;
    const P = Page(rows, 24);
    // the limit met first: neither, the names held, their text
    inline for (.{ .{ 200, 4096 }, .{ 16, 4096 }, .{ 200, 160 } }) |limit| {
        const W = Window(.{ .entries = limit[0], .text = limit[1], .batch = 7, .slack = 48, .name_bytes = 24 });
        var prng: std.Random.DefaultPrng = .init(limit[0] + limit[1]);
        const random = prng.random();
        for ([_]usize{ 0, 1, 4, 5, 6, 16, 17, 90 }) |folder| {
            var texts: [90][24]u8 = undefined;
            var entries: [91]Entry = undefined;
            for (entries[0..folder], texts[0..folder], 0..) |*entry, *text, i| {
                // lengths differ, and none is another's text
                const name = std.fmt.bufPrint(text, "{d:0>3}{s}", .{ (i * 37) % 90, "abcdefghijklmnopqrstu"[0 .. (i * 5) % 21] }) catch unreachable;
                entry.* = .{ .name = name, .directory = i % 3 == 0, .bytes = 0, .version = 0 };
            }
            // a name come twice is one row
            const listed = if (folder == 0) 0 else folder + 1;
            if (folder != 0) entries[folder] = entries[folder / 2];

            var window: W = .{};
            var page = P.begin("", false).?;
            var first: usize = 0;
            var back = false;
            var listings: usize = 0;
            try testing.expect(window.begin("", false));
            var turns: usize = 0;
            var again = true;
            while (true) : (turns += 1) {
                random.shuffle(Entry, entries[0..listed]);
                for (entries[0..listed]) |entry| try testing.expect(page.take(entry));
                if (again) {
                    listings += 1;
                    for (entries[0..listed], 0..) |entry, i| {
                        try testing.expect(window.add(entry));
                        if (i % 5 == 4) window.merge();
                    }
                    window.merge();
                    first = if (back) window.count -| rows else 0;
                    again = false;
                }
                const count = @min(rows, window.count - first);
                try testing.expectEqual(@as(usize, page.count), count);
                for (page.rowsSlice(), first..) |*want, i| {
                    try testing.expectEqualStrings(want.name.slice(), window.row(i).name);
                    try testing.expectEqual(want.directory, window.row(i).directory);
                }
                try testing.expectEqual(page.before(), window.before(first));
                try testing.expectEqual(page.after(), window.after(first + count));
                if (window.whole()) try testing.expectEqual(folder, window.count);

                // on to the folder's end, then back to its start
                if (!back and !page.after()) back = true;
                if (back and !page.before()) break;
                if (back) {
                    page = P.begin(page.row[0].name.slice(), true).?;
                    if (first >= rows) first -= rows else {
                        again = true;
                        try testing.expect(window.begin(window.row(first).name, true));
                    }
                } else {
                    page = P.begin(page.row[page.count - 1].name.slice(), false).?;
                    // a page that the window's end would cut short is listed for
                    if (first + 2 * rows <= window.count or (first + rows < window.count and window.whole())) first += rows else {
                        again = true;
                        try testing.expect(window.begin(window.row(first + count - 1).name, false));
                    }
                }
            }
            if (folder <= 16 and limit[1] == 4096) try testing.expectEqual(@as(usize, 1), listings);
            if (limit[0] == 200 and limit[1] == 4096) try testing.expectEqual(@as(usize, 1), listings);
            if (folder == 90 and turns > 0 and limit[0] == 16) try testing.expect(listings > 2 and listings < turns);
        }
    }
}

test "a window passes over a name too long, and a boundary too long changes nothing" {
    var window: Window(.{ .entries = 4, .text = 64, .batch = 2, .slack = 8, .name_bytes = 8 }) = .{};
    try testing.expect(window.add(.{ .name = "b", .directory = false, .bytes = 0, .version = 0 }));
    try testing.expect(!window.add(.{ .name = "ninebytes", .directory = false, .bytes = 0, .version = 0 }));
    window.merge();
    try testing.expect(!window.begin("ninebytes", false));
    try testing.expectEqual(@as(u16, 1), window.count);
    try testing.expectEqualStrings("b", window.row(0).name);
    try testing.expect(window.whole());
    // before the empty name there is nothing, which is not all of the directory
    try testing.expect(window.begin("", true));
    try testing.expect(!window.whole());
}

test "a window holds the names nearest its boundary with none missing, whatever is listed: lengths, names come twice, text let go for" {
    inline for (.{ .{ 3, 16, 1, 8, 8 }, .{ 1, 16, 4, 8, 8 }, .{ 12, 40, 5, 12, 8 }, .{ 40, 90, 6, 30, 8 }, .{ 40, 400, 40, 8, 8 } }) |n| {
        const W = Window(.{ .entries = n[0], .text = n[1], .batch = n[2], .slack = n[3], .name_bytes = n[4] });
        var prng: std.Random.DefaultPrng = .init(n[0]);
        const random = prng.random();
        var window: W = .{};
        for (0..600) |_| {
            var texts: [40][8]u8 = undefined;
            var listed: [40]Entry = undefined;
            const given = listed[0..random.uintAtMost(usize, listed.len)];
            for (given, texts[0..given.len], 0..) |*entry, *text, i| {
                const len = random.intRangeAtMost(usize, 1, text.len);
                for (text[0..len]) |*c| c.* = random.intRangeAtMost(u8, 'a', 'c');
                entry.* = .{ .name = text[0..len], .directory = i % 2 == 0, .bytes = 0, .version = 0 };
            }
            const backwards = random.boolean();
            const boundary = if (given.len == 0 or random.uintLessThan(u8, 4) == 0) "" else given[0].name;
            try testing.expect(window.begin(boundary, backwards));
            // merged in parts, or as one batch, whose names come twice are then the sort's to order
            const parted = random.boolean();
            for (given) |entry| {
                try testing.expect(window.add(entry));
                if (parted and random.uintLessThan(u8, 4) == 0) window.merge();
            }
            window.merge();

            // what there is to hold: each name's first coming, in order
            var want: [40]Entry = undefined;
            var there: usize = 0;
            next: for (given) |entry| {
                const order = std.mem.order(u8, entry.name, boundary);
                if (if (backwards) order != .lt else order != .gt) continue;
                for (want[0..there]) |one| if (std.mem.eql(u8, one.name, entry.name)) continue :next;
                want[there] = entry;
                there += 1;
            }
            std.mem.sort(Entry, want[0..there], {}, struct {
                fn less(_: void, a: Entry, b: Entry) bool {
                    return std.mem.order(u8, a.name, b.name) == .lt;
                }
            }.less);
            try testing.expect(window.count <= there and (there == 0 or window.count != 0));
            try testing.expectEqual(window.count != there, window.overflow);
            const from = if (backwards) there - window.count else 0;
            for (want[from..][0..window.count], 0..) |entry, i| {
                try testing.expectEqualStrings(entry.name, window.row(i).name);
                try testing.expectEqual(entry.directory, window.row(i).directory);
            }
        }
    }
}
