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
    const wrote = codec.encodeStat(into, stat(entry, 0)) catch |e| return switch (e) {
        error.NoSpace => null,
        else => error.Malformed,
    };
    return wrote.len;
}

/// An entry as 9P sends it: to be read, never written. `path` is its qid's, which tells one
/// file of a device from another; `put` gives 0, where nothing asks for it. The name is
/// `entry`'s own.
pub fn stat(entry: Entry, path: u64) p.Stat {
    return .{
        .type = 0,
        .dev = 0,
        .qid = .{ .type = if (entry.directory) p.qid_type.dir else p.qid_type.file, .version = entry.version, .path = path },
        .mode = if (entry.directory) p.dm.dir | 0o555 else 0o444,
        // a version is a file's time in whole seconds (`files.op.versionOf`), as these are
        .atime = entry.version,
        .mtime = entry.version,
        .length = if (entry.directory) 0 else entry.bytes,
        .name = entry.name,
        .uid = "",
        .gid = "",
        .muid = "",
    };
}

/// A name held in a value, at most `bytes` of it: kept past the listing it came from.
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

test "an entry's stat carries its qid's path and its time in both of its times; put writes the same with path 0" {
    const file: Entry = .{ .name = "a.wav", .directory = false, .bytes = 1234, .version = 77 };
    const sent = stat(file, 9);
    try testing.expectEqual(p.Qid{ .type = p.qid_type.file, .version = 77, .path = 9 }, sent.qid);
    try testing.expectEqual(@as(u32, 0o444), sent.mode);
    try testing.expectEqual([2]u32{ 77, 77 }, [2]u32{ sent.atime, sent.mtime });
    try testing.expectEqual(@as(u64, 1234), sent.length);
    const folder = stat(.{ .name = "a", .directory = true, .bytes = 5, .version = 77 }, 9);
    try testing.expectEqual(p.qid_type.dir, folder.qid.type);
    try testing.expectEqual(p.dm.dir | 0o555, folder.mode);
    try testing.expectEqual(@as(u64, 0), folder.length);
    var bytes: [128]u8 = undefined;
    const wrote = (try put(&bytes, file)).?;
    try testing.expectEqualDeep(stat(file, 0), (try codec.decodeStat(bytes[0..wrote])).stat);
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

/// The page a listing gives, worked out plainly: the names after a boundary or before it, each
/// once, in order, and the `rows` of them nearest it. What a window's rows are held to.
fn Plain(comptime rows: usize) type {
    return struct {
        const Self = @This();

        held: [91]Entry = undefined,
        there: usize = 0,
        first: usize = 0,
        boundary: []const u8,
        backwards: bool,

        fn of(listed: []const Entry, boundary: []const u8, backwards: bool) Self {
            var self: Self = .{ .boundary = boundary, .backwards = backwards };
            next: for (listed) |entry| {
                if (std.mem.order(u8, entry.name, boundary) != @as(std.math.Order, if (backwards) .lt else .gt)) continue;
                for (self.held[0..self.there]) |one| if (std.mem.eql(u8, one.name, entry.name)) continue :next;
                self.held[self.there] = entry;
                self.there += 1;
            }
            std.mem.sort(Entry, self.held[0..self.there], {}, struct {
                fn less(_: void, a: Entry, b: Entry) bool {
                    return std.mem.order(u8, a.name, b.name) == .lt;
                }
            }.less);
            if (backwards) self.first = self.there -| rows;
            return self;
        }

        fn page(self: *const Self) []const Entry {
            return self.held[self.first..@min(self.first + rows, self.there)];
        }

        fn before(self: *const Self) bool {
            return if (self.backwards) self.first != 0 else self.boundary.len != 0;
        }

        fn after(self: *const Self) bool {
            return if (self.backwards) self.boundary.len != 0 else self.there > rows;
        }
    };
}

test "a window's rows are the pages a listing gives, forwards and back, whatever the order, under and over both its limits" {
    const rows = 5;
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
            var boundary: []const u8 = "";
            var first: usize = 0;
            var back = false;
            var listings: usize = 0;
            try testing.expect(window.begin("", false));
            var turns: usize = 0;
            var again = true;
            while (true) : (turns += 1) {
                random.shuffle(Entry, entries[0..listed]);
                const plain: Plain(rows) = .of(entries[0..listed], boundary, back);
                const page = plain.page();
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
                try testing.expectEqual(page.len, count);
                for (page, first..) |want, i| {
                    try testing.expectEqualStrings(want.name, window.row(i).name);
                    try testing.expectEqual(want.directory, window.row(i).directory);
                }
                try testing.expectEqual(plain.before(), window.before(first));
                try testing.expectEqual(plain.after(), window.after(first + count));
                if (window.whole()) try testing.expectEqual(folder, window.count);

                // on to the folder's end, then back to its start
                if (!back and !plain.after()) back = true;
                if (back and !plain.before()) break;
                if (back) {
                    boundary = page[0].name;
                    if (first >= rows) first -= rows else {
                        again = true;
                        try testing.expect(window.begin(window.row(first).name, true));
                    }
                } else {
                    boundary = page[page.len - 1].name;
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
            const plain: Plain(1) = .of(given, boundary, backwards);
            const want = plain.held[0..plain.there];
            try testing.expect(window.count <= want.len and (want.len == 0 or window.count != 0));
            try testing.expectEqual(window.count != want.len, window.overflow);
            const from = if (backwards) want.len - window.count else 0;
            for (want[from..][0..window.count], 0..) |entry, i| {
                try testing.expectEqualStrings(entry.name, window.row(i).name);
                try testing.expectEqual(entry.directory, window.row(i).directory);
            }
        }
    }
}
