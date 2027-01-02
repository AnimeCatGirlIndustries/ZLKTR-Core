//! The track store: a library's tracks as an Arrow file, a row a track. Its columns, its
//! writer, and how a track is found in it. docs/spec/store.md.
//!
//! Nothing here opens a file or allocates. Bytes come in through the caller's
//! `source.readAt(offset, buffer)` and go out through its `sink.writeAll(bytes)`.
const std = @import("std");
const arrow = @import("arrow.zig");
const all_constants = @import("constants.zig");
const constants = all_constants.store;
const ids = @import("ids.zig");
const Container = @import("import.zig").Container;
const pack = @import("pack.zig");
const Refusal = @import("refusal.zig").Refusal;
const sortkey = @import("sortkey.zig");
const tags = @import("tags.zig");
const units = @import("units.zig");
const wellFormed = @import("files/op.zig").wellFormed;
const XxHash64 = std.hash.XxHash64;

pub const metadata_bytes = all_constants.arrow.metadata_bytes;

pub const Column = enum {
    /// The rows are in its order, and no two have one.
    uid,
    /// The folder's number in the library's database; 0 is the drive that the library is on.
    root,
    /// From that folder, as the file system that holds it has the name.
    path,
    file_bytes,
    /// When the file was last written: `files.versionOf`.
    stamp,
    /// The word for why no deck plays it. None for one that plays.
    refusal,
    // Of its audio. A file whose header is refused has none of these. `format` is a word, and
    // `bits` only of a format that holds samples of one length.
    audio_key,
    rate_hz,
    frames,
    skip,
    format,
    bits,
    // What its tags say, each a case of `tags.Field`.
    title,
    artist,
    album,
    genre,
    label,
    remixer,
    comment,
    year,
    key,
    producer,
    tempo_micro_bpm,
    /// Stars, 1 to 5. None for an unrated one.
    rating,
    // Its pictures. `whole` and `rows` are entries of a pack: `PackPlace`.
    small,
    whole,
    rows,
    // Not of the row that they are in: two lists in the order of their keys, each key with its
    // row, and the rows in six orders.
    path_hash,
    path_row,
    audio_sorted,
    audio_row,
    by_title,
    by_artist,
    by_album,
    by_genre,
    by_tempo,
    by_path,

    pub fn column(self: Column) arrow.Column {
        return switch (self) {
            .uid, .file_bytes, .path_hash, .audio_sorted => .{ .holds = .u64 },
            .root, .stamp, .path_row, .by_title, .by_artist, .by_album, .by_genre, .by_tempo, .by_path => .{ .holds = .u32 },
            .path => .{ .holds = .bytes },
            .audio_key, .frames, .whole, .rows => .{ .holds = .u64, .absent = true },
            .rate_hz, .skip, .tempo_micro_bpm, .small, .audio_row => .{ .holds = .u32, .absent = true },
            .bits, .rating => .{ .holds = .u8, .absent = true },
            .refusal, .format, .title, .artist, .album, .genre, .label, .remixer, .comment, .year, .key, .producer => .{ .holds = .text, .absent = true },
        };
    }

    pub fn of(field: tags.Field) Column {
        return switch (field) {
            inline else => |is| @field(Column, @tagName(is)),
        };
    }
};

pub const Table = arrow.Table(Column);

/// Where an entry of a pack lies: the pack's number and the entry's first byte.
pub const PackPlace = struct {
    pack: u16,
    at: u32,

    /// As a store and a library's database keep it.
    pub fn value(self: PackPlace) u64 {
        std.debug.assert(good(self.pack, self.at));
        return @as(u64, self.pack) << 32 | self.at;
    }

    /// Null for a place that no pack has.
    pub fn from(stored: u64) ?PackPlace {
        const at: u32 = @truncate(stored);
        if (!good(stored >> 32, at)) return null;
        return .{ .pack = @intCast(stored >> 32), .at = at };
    }

    fn good(number: u64, at: u32) bool {
        return number >= 1 and number <= constants.packs_most and
            at < all_constants.pack.pack_bytes and at % pack.block_bytes == 0;
    }
};

/// Of a file's sound.
pub const Audio = struct {
    key: ids.AudioKey,
    rate_hz: u32,
    frames: u64,
    skip: u32,
    format: Container,
    /// Of a sample, as the file holds it. Null for an MP3, whose samples its decoder makes.
    bits: ?u8,
};

/// What a track's row says. Its slices are the caller's.
pub const Row = struct {
    uid: ids.Uid,
    root: u32,
    /// `files.wellFormed`, and not the root.
    path: []const u8,
    file_bytes: u64,
    stamp: u32,
    /// Null for one that plays.
    refusal: ?Refusal = null,
    audio: ?Audio,
    /// UTF-8; empty for none.
    texts: std.enums.EnumArray(tags.Field, []const u8) = .initFill(""),
    tempo: ?units.MicroBpm = null,
    /// The tags', 1 to 5, and null for none: `Facts.rating` gives a 0 for that.
    rating: ?u8 = null,
    small: ?u32 = null,
    whole: ?PackPlace = null,
    rows: ?PackPlace = null,
};

const sorted_texts = [_]tags.Field{ .title, .artist, .album, .genre };

/// What a writing needs for each row while it runs.
pub const Work = struct {
    path: Key,
    audio: Key,
    orders: [6]u32,
    folded: [sorted_texts.len][sortkey.max_bytes]u8,
    folded_len: [sorted_texts.len]u8,

    const Key = struct { key: u64, row: u32 };

    fn text(self: *const Work, which: usize) []const u8 {
        return self.folded[which][0..self.folded_len[which]];
    }
};

fn pathHash(root: u32, path: []const u8) u64 {
    var hash: XxHash64 = .init(0);
    var le: [4]u8 = undefined;
    std.mem.writeInt(u32, &le, root, .little);
    hash.update(&le);
    hash.update(path);
    return hash.final();
}

/// No row's: where a list of keys has one for a track with no audio.
const no_row = std.math.maxInt(u32);

/// The whole file, in order, and how many bytes it has. `rows` are in the order of their uids,
/// each its own. `work` has one for each, and `scratch` is the caller's: neither is kept.
/// Nothing is written where a text is not UTF-8.
pub fn write(
    sink: anytype,
    rows: []const Row,
    work: []Work,
    articles: sortkey.Articles,
    scratch: *[metadata_bytes]u8,
) !u64 {
    std.debug.assert(work.len == rows.len and rows.len <= all_constants.arrow.rows_most);
    for (rows, work, 0..) |*row, *w, i| {
        const n: u32 = @intCast(i);
        std.debug.assert(i == 0 or rows[i - 1].uid.value() < row.uid.value());
        std.debug.assert(row.path.len != 0 and wellFormed(row.path));
        if (row.rating) |stars| std.debug.assert(stars >= 1 and stars <= 5);
        for (row.texts.values) |text| if (!std.unicode.utf8ValidateSlice(text)) return error.InvalidUtf8;
        w.path = .{ .key = pathHash(row.root, row.path), .row = n };
        w.audio = if (row.audio) |audio| .{ .key = audio.key.value(), .row = n } else .{ .key = std.math.maxInt(u64), .row = no_row };
        w.orders = @splat(n);
        for (sorted_texts, 0..) |field, k|
            w.folded_len[k] = @intCast((try sortkey.key(row.texts.get(field), articles, &w.folded[k])).len);
    }
    std.sort.pdqContext(0, rows.len, ByKey(.path){ .work = work });
    std.sort.pdqContext(0, rows.len, ByKey(.audio){ .work = work });
    inline for (std.enums.values(Order)) |order|
        std.sort.pdqContext(0, rows.len, InOrder(order){ .work = work, .rows = rows });
    const values: Values = .{ .rows = rows, .work = work };
    const sizes = try Table.measure(values, @intCast(rows.len));
    return Table.write(sink, values, &sizes, constants.form, scratch);
}

fn ByKey(comptime which: enum { path, audio }) type {
    return struct {
        work: []Work,
        fn at(self: @This(), i: usize) *Work.Key {
            return &@field(self.work[i], @tagName(which));
        }
        pub fn lessThan(self: @This(), a: usize, b: usize) bool {
            const x = self.at(a);
            const y = self.at(b);
            return if (x.key == y.key) x.row < y.row else x.key < y.key;
        }
        pub fn swap(self: @This(), a: usize, b: usize) void {
            std.mem.swap(Work.Key, self.at(a), self.at(b));
        }
    };
}

/// The orders that a store has, each by what its name says. Rows alike in that go by the second, and alike in
/// both by their uids. A row with none comes last.
pub const Order = enum {
    title,
    artist,
    album,
    genre,
    tempo,
    path,

    fn column(self: Order) Column {
        return switch (self) {
            inline else => |is| @field(Column, "by_" ++ @tagName(is)),
        };
    }

    fn of(wanted: Column) ?Order {
        for (std.enums.values(Order)) |is| if (is.column() == wanted) return is;
        return null;
    }
};

fn InOrder(comptime order: Order) type {
    return struct {
        work: []Work,
        rows: []const Row,
        const k = @backingInt(order);

        pub fn lessThan(self: @This(), i: usize, j: usize) bool {
            const a = self.work[i].orders[k];
            const b = self.work[j].orders[k];
            const first = switch (order) {
                .title, .artist, .album, .genre => self.texts(k, a, b),
                .tempo => std.math.order(self.rows[a].tempo orelse no_row, self.rows[b].tempo orelse no_row),
                .path => std.math.order(self.rows[a].root, self.rows[b].root),
            };
            const second = switch (order) {
                .title, .genre => self.texts(1, a, b),
                .artist, .album, .tempo => self.texts(0, a, b),
                .path => std.mem.order(u8, self.rows[a].path, self.rows[b].path),
            };
            return first.differ() orelse second.differ() orelse std.math.order(a, b) == .lt;
        }
        fn texts(self: @This(), which: usize, a: u32, b: u32) std.math.Order {
            return std.mem.order(u8, self.work[a].text(which), self.work[b].text(which));
        }
        pub fn swap(self: @This(), i: usize, j: usize) void {
            std.mem.swap(u32, &self.work[i].orders[k], &self.work[j].orders[k]);
        }
    };
}

const Values = struct {
    rows: []const Row,
    work: []const Work,

    pub fn number(self: Values, column: Column, n: u32) ?u64 {
        const row = &self.rows[n];
        const w = &self.work[n];
        if (Order.of(column)) |order| return w.orders[@backingInt(order)];
        return switch (column) {
            .uid => row.uid.value(),
            .root => row.root,
            .file_bytes => row.file_bytes,
            .stamp => row.stamp,
            .audio_key => if (row.audio) |audio| audio.key.value() else null,
            .rate_hz => if (row.audio) |audio| audio.rate_hz else null,
            .frames => if (row.audio) |audio| audio.frames else null,
            .skip => if (row.audio) |audio| audio.skip else null,
            .bits => if (row.audio) |audio| audio.bits orelse return null else null,
            .rating => if (row.rating) |stars| stars else null,
            .tempo_micro_bpm => if (row.tempo) |tempo| tempo else null,
            .small => if (row.small) |place| place else null,
            .whole => if (row.whole) |place| place.value() else null,
            .rows => if (row.rows) |place| place.value() else null,
            .path_hash => w.path.key,
            .path_row => w.path.row,
            .audio_sorted => w.audio.key,
            .audio_row => if (w.audio.row == no_row) null else w.audio.row,
            else => unreachable,
        };
    }

    pub fn text(self: Values, column: Column, n: u32) ?[]const u8 {
        const row = &self.rows[n];
        switch (column) {
            .path => return row.path,
            .refusal => return if (row.refusal) |is| is.word() else null,
            .format => return if (row.audio) |audio| @tagName(audio.format) else null,
            else => for (std.enums.values(tags.Field)) |field| if (Column.of(field) == column) {
                const is = row.texts.get(field);
                return if (is.len == 0) null else is;
            },
        }
        unreachable;
    }
};

/// A store that is open. It holds places alone, and no byte of the file.
pub const Store = struct {
    table: Table,

    pub fn open(source: anytype, file: units.Span, scratch: *[metadata_bytes]u8) Table.OpenError!Store {
        return .{ .table = try .open(source, file, constants.form, scratch) };
    }

    /// Where one of its entries lies, null where it has none. `column` is `whole` or `rows`.
    pub fn entry(self: *const Store, source: anytype, column: Column, row: u32) Table.ReadError!?PackPlace {
        std.debug.assert(column == .whole or column == .rows);
        return PackPlace.from(try self.table.number(source, column, row) orelse return null) orelse error.Malformed;
    }

    /// The track's row, null where the store has none.
    pub fn byUid(self: *const Store, source: anytype, uid: ids.Uid) Table.ReadError!?u32 {
        return self.firstOf(source, .uid, uid.value());
    }

    /// The tracks of a file, by its folder and its path: one, or more where a person made more.
    /// `path` is read again by each `next`, and lives as long as what is given back.
    pub fn byPath(self: *const Store, source: anytype, root: u32, path: []const u8) Table.ReadError!Matches {
        const hash = pathHash(root, path);
        return .{ .key = hash, .at = try self.firstOf(source, .path_hash, hash) orelse self.table.rows, .of = .{ .path = .{ .root = root, .path = path } } };
    }

    /// The tracks whose file has that audio.
    pub fn byAudio(self: *const Store, source: anytype, key: ids.AudioKey) Table.ReadError!Matches {
        return .{ .key = key.value(), .at = try self.firstOf(source, .audio_sorted, key.value()) orelse self.table.rows, .of = .audio };
    }

    /// The rows of an order from place `from` on, as many as `out` holds, in one read. Those
    /// places are below the count of rows. A row that the store has not is `Malformed`.
    pub fn order(self: *const Store, source: anytype, which: Order, from: u32, out: []u32) Table.ReadError!void {
        try self.table.numbers(u32, source, which.column(), from, out);
        for (out) |row| if (row >= self.table.rows) return error.Malformed;
    }

    /// The rows found, one a call, `matches_most` at the most.
    pub const Matches = struct {
        key: u64,
        at: u32,
        seen: u32 = 0,
        of: union(enum) { audio, path: struct { root: u32, path: []const u8 } },

        pub fn next(self: *Matches, store: *const Store, source: anytype) Table.ReadError!?u32 {
            const table = &store.table;
            const keys: Column, const rows: Column = switch (self.of) {
                .audio => .{ .audio_sorted, .audio_row },
                .path => .{ .path_hash, .path_row },
            };
            while (self.at < table.rows and self.seen < constants.matches_most) {
                // the first was found by its key
                if (self.seen != 0 and try table.number(source, keys, self.at) != self.key) return null;
                const row = try table.number(source, rows, self.at) orelse return null;
                self.at += 1;
                self.seen += 1;
                if (row >= table.rows) return error.Malformed;
                const is = switch (self.of) {
                    .audio => true,
                    .path => |of| try table.number(source, .root, @intCast(row)) == of.root and
                        try store.textIs(source, .path, @intCast(row), of.path),
                };
                if (is) return @intCast(row);
            }
            return null;
        }
    };

    fn textIs(self: *const Store, source: anytype, column: Column, row: u32, wanted: []const u8) Table.ReadError!bool {
        const lies = try self.table.textAt(source, column, row) orelse return false;
        if (lies.len != wanted.len) return false;
        var held: [256]u8 = undefined;
        var at: usize = 0;
        while (at < wanted.len) {
            const part = held[0..@min(held.len, wanted.len - at)];
            if (try source.readAt(lies.offset + at, part) != part.len) return error.Malformed;
            if (!std.mem.eql(u8, part, wanted[at..][0..part.len])) return false;
            at += part.len;
        }
        return true;
    }

    /// The first row of a sorted column whose key is `wanted`, null where none is.
    /// Uids and hashes lie evenly, so the first read is made where the wanted one is to be
    /// expected: in a library of 50,000 it is mostly the last too. Tracks with no audio share
    /// the greatest key, and the more of them there are the more reads an audio takes. After
    /// three of those the rest is halved, so a search costs at most three reads and the
    /// halvings, however the keys lie.
    fn firstOf(self: *const Store, source: anytype, column: Column, wanted: u64) Table.ReadError!?u32 {
        // every key before `low` is below it, and none from `high` on is
        var low: u32 = 0;
        var high: u32 = self.table.rows;
        var least: u64 = 0;
        var greatest: u64 = std.math.maxInt(u64);
        var turn: u32 = 0;
        var held: [constants.keys_read]u64 = undefined;
        while (low < high) : (turn += 1) {
            const count = @min(high - low, held.len);
            const left = high - low;
            const expected: u32 = if (turn < 3 and greatest > least)
                @intCast(@as(u128, wanted -| least) * left / (@as(u128, greatest - least) + 1))
            else
                left / 2;
            const from = low + @min(@min(expected, left) -| count / 2, left - count);
            const keys = held[0..count];
            try self.table.numbers(u64, source, column, from, keys);
            if (keys[0] >= wanted) {
                high = from;
                greatest = keys[0];
            } else if (keys[count - 1] < wanted) {
                low = from + count;
                least = keys[count - 1];
            } else {
                const at = std.sort.partitionPoint(u64, keys, wanted, isBelow);
                return if (keys[at] == wanted) from + @as(u32, @intCast(at)) else null;
            }
        }
        // the one at `high` was read, but where that is the end
        return if (low < self.table.rows and greatest == wanted) low else null;
    }

    fn isBelow(wanted: u64, key: u64) bool {
        return key < wanted;
    }
};

// ---------------------------------------------------------------------------------------

const testing = std.testing;

const Memory = struct {
    bytes: []const u8,
    reads: u32 = 0,
    asked: u64 = 0,
    /// Where the file is in `bytes`, for a test that asks whether any read went past it.
    file: ?units.Span = null,
    outside: bool = false,

    pub fn readAt(self: *Memory, offset: u64, buffer: []u8) error{ReadFailed}!usize {
        self.reads += 1;
        self.asked += buffer.len;
        if (self.file) |file| if (offset < file.offset or offset + buffer.len > file.offset + file.len) {
            self.outside = true;
        };
        if (offset >= self.bytes.len) return 0;
        const n = @min(buffer.len, self.bytes.len - @as(usize, @intCast(offset)));
        @memcpy(buffer[0..n], self.bytes[@intCast(offset)..][0..n]);
        return n;
    }

    fn whole(self: *const Memory) units.Span {
        return .{ .offset = 0, .len = self.bytes.len };
    }
};

const Gathered = struct {
    list: std.ArrayList(u8) = .empty,
    pub fn writeAll(self: *Gathered, bytes: []const u8) !void {
        try self.list.appendSlice(testing.allocator, bytes);
    }
};

fn written(rows: []const Row) !Gathered {
    var out: Gathered = .{};
    errdefer out.list.deinit(testing.allocator);
    const scratch = try testing.allocator.create([metadata_bytes]u8);
    defer testing.allocator.destroy(scratch);
    const work = try testing.allocator.alloc(Work, rows.len);
    defer testing.allocator.free(work);
    @memset(std.mem.sliceAsBytes(work), 0xAA);
    const count = try write(&out, rows, work, .none, scratch);
    try testing.expectEqual(count, out.list.items.len);
    return out;
}

fn opened(source: *Memory) !Store {
    const scratch = try testing.allocator.create([metadata_bytes]u8);
    defer testing.allocator.destroy(scratch);
    return .open(source, source.whole(), scratch);
}

fn textsOf(title: []const u8, artist: []const u8, album: []const u8, genre: []const u8) @FieldType(Row, "texts") {
    var texts: @FieldType(Row, "texts") = .initFill("");
    texts.set(.title, title);
    texts.set(.artist, artist);
    texts.set(.album, album);
    texts.set(.genre, genre);
    return texts;
}

/// The rows that tools/store_vectors.py has too.
const few = [_]Row{
    .{ .uid = .from(3), .root = 0, .path = "B/two.mp3", .file_bytes = 9_000_000, .stamp = 1_700_000_000, .audio = .{ .key = .from(0xFFFF_0000_0000_0001), .rate_hz = 44_100, .frames = 13_230_000, .skip = 1105, .format = .mp3, .bits = null }, .rating = 5, .texts = textsOf("two", "ann", "first", ""), .tempo = 128_000_000, .small = 0, .whole = .{ .pack = 1, .at = 0 }, .rows = .{ .pack = 1, .at = 4096 } },
    .{ .uid = .from(5), .root = 0, .path = "B/two.mp3", .file_bytes = 9_000_000, .stamp = 1_700_000_000, .audio = .{ .key = .from(0xFFFF_0000_0000_0001), .rate_hz = 44_100, .frames = 13_230_000, .skip = 1105, .format = .mp3, .bits = null }, .texts = textsOf("two (mine)", "ann", "first", "house"), .tempo = 64_000_000 },
    .{ .uid = .from(0x10), .root = 2, .path = "a.wav", .file_bytes = 100, .stamp = 0, .refusal = .empty, .audio = null },
    .{ .uid = .from(0x8000_0000_0000_0000), .root = 0, .path = "a.wav", .file_bytes = 1 << 33, .stamp = std.math.maxInt(u32), .audio = .{ .key = .from(7), .rate_hz = 96_000, .frames = 1 << 33, .skip = 0, .format = .wav, .bits = 16 }, .rating = 1, .texts = textsOf("one", "bea", "", "house"), .tempo = 174_500_000, .small = 54_612, .whole = .{ .pack = 9999, .at = (1 << 30) - 4096 } },
    .{ .uid = .from(std.math.maxInt(u64)), .root = 0, .path = "H\xffuse/\u{97f3}.flac", .file_bytes = 5, .stamp = 1, .audio = .{ .key = .from(std.math.maxInt(u64)), .rate_hz = 48_000, .frames = 0, .skip = 0, .format = .flac, .bits = 24 }, .texts = textsOf("\u{97f3}\u{697d}", "", "second", "") },
};

test "each row is read back, and found by its uid, its path and its audio" {
    var out = try written(&few);
    defer out.list.deinit(testing.allocator);
    var source: Memory = .{ .bytes = out.list.items };
    const store = try opened(&source);
    try testing.expectEqual(@as(u32, few.len), store.table.rows);
    var room: [64]u8 = undefined;
    for (&few, 0..) |*row, i| {
        const n: u32 = @intCast(i);
        try testing.expectEqual(n, try store.byUid(&source, row.uid));
        try testing.expectEqual(row.whole, try store.entry(&source, .whole, n));
        try testing.expectEqual(row.rows, try store.entry(&source, .rows, n));
        try testing.expectEqualStrings(row.path, (try store.table.text(&source, .path, n, &room)).?);
        for (std.enums.values(tags.Field)) |field| {
            const is = try store.table.text(&source, .of(field), n, &room);
            try testing.expectEqualStrings(row.texts.get(field), is orelse "");
            try testing.expect(is == null or is.?.len != 0);
        }
        try testing.expectEqual(if (row.rating) |stars| @as(u64, stars) else null, try store.table.number(&source, .rating, n));
        var by_path = try store.byPath(&source, row.root, row.path);
        var found = false;
        while (try by_path.next(&store, &source)) |is| found = found or is == n;
        try testing.expect(found);
        const audio = row.audio orelse {
            for ([_]Column{ .audio_key, .rate_hz, .frames, .skip, .bits }) |column|
                try testing.expectEqual(null, try store.table.number(&source, column, n));
            try testing.expectEqual(null, try store.table.text(&source, .format, n, &room));
            continue;
        };
        try testing.expectEqual(audio.key.value(), try store.table.number(&source, .audio_key, n));
        try testing.expectEqual(if (audio.bits) |is| @as(u64, is) else null, try store.table.number(&source, .bits, n));
        try testing.expectEqualStrings(@tagName(audio.format), (try store.table.text(&source, .format, n, &room)).?);
        var by_audio = try store.byAudio(&source, audio.key);
        found = false;
        while (try by_audio.next(&store, &source)) |is| found = found or is == n;
        try testing.expect(found);
    }
    // a file with two tracks gives both, by their uids, and then no more
    var two = try store.byPath(&source, 0, "B/two.mp3");
    try testing.expectEqual(0, try two.next(&store, &source));
    try testing.expectEqual(1, try two.next(&store, &source));
    try testing.expectEqual(null, try two.next(&store, &source));
    // the greatest key there can be is not taken for the rows with none
    var last = try store.byAudio(&source, .from(std.math.maxInt(u64)));
    try testing.expectEqual(4, try last.next(&store, &source));
    try testing.expectEqual(null, try last.next(&store, &source));
}

test "what is not in it is not found: another folder, a path cut or longer, another uid and audio, and no rows at all" {
    var out = try written(&few);
    defer out.list.deinit(testing.allocator);
    var source: Memory = .{ .bytes = out.list.items };
    const store = try opened(&source);
    for ([_]struct { u32, []const u8 }{ .{ 1, "a.wav" }, .{ 0, "a.wa" }, .{ 0, "a.wavs" }, .{ 2, "B/two.mp3" }, .{ 0, "A.wav" } }) |is| {
        var matches = try store.byPath(&source, is[0], is[1]);
        try testing.expectEqual(null, try matches.next(&store, &source));
    }
    for ([_]u64{ 0, 4, 6, 0x8000_0000_0000_0001, std.math.maxInt(u64) - 1 }) |uid|
        try testing.expectEqual(null, try store.byUid(&source, .from(uid)));
    for ([_]u64{ 0, 8, std.math.maxInt(u64) - 1 }) |key| {
        var matches = try store.byAudio(&source, .from(key));
        try testing.expectEqual(null, try matches.next(&store, &source));
    }

    var none = try written(&.{});
    defer none.list.deinit(testing.allocator);
    var empty: Memory = .{ .bytes = none.list.items };
    const bare = try opened(&empty);
    try testing.expectEqual(0, bare.table.rows);
    try testing.expectEqual(null, try bare.byUid(&empty, .from(3)));
    var matches = try bare.byPath(&empty, 0, "a.wav");
    try testing.expectEqual(null, try matches.next(&bare, &empty));
}

test "an order is read by its places, and a row that the store has not is refused" {
    var out = try written(&few);
    defer out.list.deinit(testing.allocator);
    var source: Memory = .{ .bytes = out.list.items };
    const store = try opened(&source);
    // as tools/store_vectors.py has them
    const wanted = [_]struct { Order, [few.len]u32 }{
        .{ .title, .{ 3, 0, 1, 4, 2 } },
        .{ .artist, .{ 0, 1, 3, 4, 2 } },
        .{ .tempo, .{ 1, 0, 3, 4, 2 } },
        .{ .path, .{ 0, 1, 4, 3, 2 } },
    };
    for (wanted) |is| {
        var rows: [few.len]u32 = undefined;
        try store.order(&source, is[0], 0, &rows);
        try testing.expectEqualSlices(u32, &is[1], &rows);
        try store.order(&source, is[0], 3, rows[0..2]);
        try testing.expectEqualSlices(u32, is[1][3..], rows[0..2]);
    }
    for (std.enums.values(Order)) |which| for ([_]u32{ few.len, std.math.maxInt(u32) }) |bad| {
        const at: usize = @intCast(store.table.places.get(which.column()).values + 4);
        const was = out.list.items[at..][0..4].*;
        defer out.list.items[at..][0..4].* = was;
        std.mem.writeInt(u32, out.list.items[at..][0..4], bad, .little);
        var rows: [2]u32 = undefined;
        try testing.expectError(error.Malformed, store.order(&source, which, 0, &rows));
        try store.order(&source, which, 2, &rows);
    };
}

test "a path of one hash and other bytes is passed over, and no more than matches_most are gone through" {
    var rows: [constants.matches_most + 6]Row = undefined;
    for (&rows, 1..) |*row, uid| row.* = .{ .uid = .from(uid), .root = 0, .path = "one.wav", .file_bytes = 1, .stamp = 1, .audio = .{ .key = .from(9), .rate_hz = 44_100, .frames = 1, .skip = 0, .format = .wav, .bits = 16 } };
    var out = try written(&rows);
    defer out.list.deinit(testing.allocator);
    var source: Memory = .{ .bytes = out.list.items };
    const store = try opened(&source);
    var matches = try store.byAudio(&source, .from(9));
    var count: u32 = 0;
    while (try matches.next(&store, &source)) |row| : (count += 1) try testing.expectEqual(count, row);
    try testing.expectEqual(@as(u32, constants.matches_most), count);
    // the hash of one path asked with another's bytes, with its first or more, or another folder
    for ([_]struct { u32, []const u8 }{ .{ 0, "two.wav" }, .{ 0, "one.wa" }, .{ 0, "one.wave" }, .{ 1, "one.wav" } }) |is| {
        var other: Store.Matches = .{ .key = pathHash(0, "one.wav"), .at = 0, .of = .{ .path = .{ .root = is[0], .path = is[1] } } };
        try testing.expectEqual(null, try other.next(&store, &source));
        try testing.expectEqual(@as(u32, constants.matches_most), other.seen);
    }
}

test "the first of many rows with one key is found, where the read that meets them has nothing else" {
    const rows = try testing.allocator.alloc(Row, 1400);
    defer testing.allocator.free(rows);
    for (rows, 0..) |*row, n| row.* = .{ .uid = .from(n), .root = 0, .path = "one.wav", .file_bytes = 1, .stamp = 1, .audio = .{ .key = .from(if (n < 300) 1 else if (n < 1200) 1 << 63 else std.math.maxInt(u64)), .rate_hz = 44_100, .frames = 1, .skip = 0, .format = .wav, .bits = 16 } };
    var out = try written(rows);
    defer out.list.deinit(testing.allocator);
    var source: Memory = .{ .bytes = out.list.items };
    const store = try opened(&source);
    for ([_]struct { u64, ?u32 }{ .{ 0, null }, .{ 1, 0 }, .{ 2, null }, .{ 1 << 63, 300 }, .{ (1 << 63) + 1, null }, .{ std.math.maxInt(u64) - 1, null }, .{ std.math.maxInt(u64), 1200 } }) |is|
        try testing.expectEqual(is[1], try store.firstOf(&source, .audio_sorted, is[0]));
    // past every uid, as far as there can be one
    try testing.expectEqual(null, try store.byUid(&source, .from(std.math.maxInt(u64))));
}

test "a row is found in a few reads, and in no more than the halvings where the keys lie unevenly" {
    const count = 20_000;
    const rows = try testing.allocator.alloc(Row, count);
    defer testing.allocator.free(rows);
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    // uids that are not random, all at the low end
    for (rows, 1..) |*row, n| row.* = .{
        .uid = .from(n * 3),
        .root = 0,
        .path = try std.fmt.allocPrint(arena.allocator(), "music/{d}.flac", .{n}),
        .file_bytes = n,
        .stamp = 1,
        // one in twenty has none, and those share the greatest key
        .audio = if (n % 20 == 0) null else .{ .key = .from(std.hash.int(@as(u64, n))), .rate_hz = 44_100, .frames = n, .skip = 0, .format = .flac, .bits = 16 },
    };
    var out = try written(rows);
    defer out.list.deinit(testing.allocator);
    var source: Memory = .{ .bytes = out.list.items };
    const store = try opened(&source);
    const most = 3 + std.math.log2_int_ceil(u32, count / constants.keys_read) + 1;
    var total: u32 = 0;
    for (0..1000) |i| {
        const n: u32 = @intCast(i * 20 + i % 20);
        source.reads = 0;
        try testing.expectEqual(n, try store.byUid(&source, rows[n].uid));
        try testing.expect(source.reads <= most);
        source.reads = 0;
        _ = (try store.firstOf(&source, .path_hash, pathHash(0, rows[n].path))).?;
        total += source.reads;
        var matches = try store.byPath(&source, 0, rows[n].path);
        try testing.expectEqual(n, try matches.next(&store, &source));
        if (rows[n].audio) |audio| {
            source.reads = 0;
            var same = try store.byAudio(&source, audio.key);
            try testing.expect(source.reads <= most);
            // the row alone, as its key was met in the search
            source.reads = 0;
            try testing.expectEqual(n, try same.next(&store, &source));
            try testing.expectEqual(2, source.reads);
            try testing.expectEqual(null, try same.next(&store, &source));
        }
        try testing.expectEqual(null, try store.byUid(&source, .from(rows[n].uid.value() + 1)));
    }
    try testing.expect(total < 1100);
}

test "a store that is changed anywhere gives other values or an error, in no more reads" {
    var out = try written(&few);
    defer out.list.deinit(testing.allocator);
    // inside a larger file, so that a read past its end finds bytes
    const held = try testing.allocator.alloc(u8, out.list.items.len + 2000);
    defer testing.allocator.free(held);
    @memset(held, 0x5A);
    const file: units.Span = .{ .offset = 1000, .len = out.list.items.len };
    const bytes = held[1000..][0..out.list.items.len];
    @memcpy(bytes, out.list.items);
    const scratch = try testing.allocator.create([metadata_bytes]u8);
    defer testing.allocator.destroy(scratch);
    for (0..bytes.len) |at| {
        const was = bytes[at];
        defer bytes[at] = was;
        bytes[at] = was ^ ([_]u8{ 1, 0x80, 0xFF })[at % 3];
        var source: Memory = .{ .bytes = held, .file = file };
        defer testing.expect(!source.outside) catch @panic("read outside the file");
        const store = Store.open(&source, file, scratch) catch continue;
        source.reads = 0;
        _ = store.byUid(&source, few[3].uid) catch {};
        var matches = store.byPath(&source, few[1].root, few[1].path) catch continue;
        for (0..3) |_| _ = matches.next(&store, &source) catch break;
        for (0..@min(store.table.rows, 5)) |row| _ = store.entry(&source, .whole, @intCast(row)) catch {};
        var places: [5]u32 = undefined;
        store.order(&source, .title, 0, places[0..@min(store.table.rows, 5)]) catch {};
        try testing.expect(source.reads < 200);
    }
}

test "a place that no pack has is refused, and nothing is written of a text that is not UTF-8" {
    for ([_]u64{ 0, 4096, 1 << 32 | 1, 1 << 32 | 2048, 1 << 32 | 1 << 30, 10_000 << 32, 1 << 48 | 4096 }) |stored|
        try testing.expectEqual(null, PackPlace.from(stored));
    try testing.expectEqual(PackPlace{ .pack = 1, .at = 4096 }, PackPlace.from(1 << 32 | 4096));

    var rows = [1]Row{few[0]};
    for ([_]tags.Field{ .title, .comment }) |field| {
        rows[0].texts = .initFill("");
        rows[0].texts.set(field, "H\xffuse");
        var out: Gathered = .{};
        var work: [1]Work = undefined;
        const scratch = try testing.allocator.create([metadata_bytes]u8);
        defer testing.allocator.destroy(scratch);
        try testing.expectError(error.InvalidUtf8, write(&out, &rows, &work, .none, scratch));
        try testing.expectEqual(@as(usize, 0), out.list.items.len);
    }
}

test "the written store is the one that tools/store_vectors.py has read" {
    var out = try written(&few);
    defer out.list.deinit(testing.allocator);
    const hex = try std.fmt.allocPrint(testing.allocator, "{x}\n", .{out.list.items});
    defer testing.allocator.free(hex);
    try testing.expectEqualStrings(@embedFile("testdata/store.txt"), hex);
}
