//! Reading a screen of rows: along a sort's index from a cursor, or along a text sort's
//! index through what a typed prefix finds. docs/spec/schema.md, Bounded work, and The
//! browse.
//!
//! The caller steps: `next` takes one row, which it reads in one of two forms, the view
//! (`listing`: every text whole, borrowed from the statement until the next step) or the
//! capped copy (`copy`: each text copied into the caller's fixed field, cut at a UTF-8
//! boundary, and marked so). No call loops over rows but `Screen.fill`, at most its
//! compile-time count of them.
//!
//! The order of a sort, ascending: the rows with a value, by `(value, id)`; then, for a
//! column that may be NULL (tempo, key, added, last played), the rows with none, by `id`.
//! Descending is the exact reverse: the rows with no value first. A screen from a cursor
//! is read in ranges, each one descent of the index: the rest of the cursor's value, the
//! values after it, the rows with no value.
const std = @import("std");
const core = @import("zlktr_core");
const constants = core.constants;
const sortkey = core.sortkey;
const enums = core.model.enums;
const model = core.model.library;
const units = core.units;
const Uid = core.ids.Uid;
const Rev = core.ids.Rev;
const sqlite = @import("sqlite.zig");
const connection = @import("connection.zig");
const statements = @import("statements.zig");
const Library = @import("open.zig").Library;
const RowId = @import("batch.zig").RowId;

const Error = connection.Error;
const Selected = statements.Selected;
const max_key = sortkey.max_bytes;

/// A sort: a column and a direction. Data, as `SortColumn` is.
pub const Sort = struct {
    column: enums.SortColumn,
    descending: bool = false,
};

/// The sorts a typed prefix searches: those whose value is a sort key. Their numbers are
/// `SortColumn`'s.
pub const TextColumn = enum(u8) {
    title = 0,
    artist = 1,
    album = 2,
    genre = 3,

    pub fn sortColumn(self: TextColumn) enums.SortColumn {
        return @fromBackingInt(@intCast(@backingInt(self)));
    }
};

/// A sort key's bytes, held. A value.
pub const Key = struct {
    bytes: [max_key]u8 = undefined,
    len: u8 = 0,

    pub fn of(bytes: []const u8) Key {
        var k: Key = .{ .len = @intCast(bytes.len) };
        @memcpy(k.bytes[0..bytes.len], bytes);
        return k;
    }

    pub fn slice(self: *const Key) []const u8 {
        return self.bytes[0..self.len];
    }
};

/// A row's value in the sorted column: a key for a text sort, else an integer.
pub const Value = union(enum) { int: i64, key: Key };

/// Where a screen begins: after the row it names. A value, held by the caller between
/// screens; it borrows nothing.
pub const Cursor = struct {
    /// For a typed prefix, which of its ranges; 0 for a sort.
    range: u8 = 0,
    at: At = .start,

    pub const At = union(enum) {
        /// before the first row of the order
        start,
        /// after the row with this value and this id
        value: struct { value: Value, id: RowId },
        /// after the row with no value and this id
        nulls: RowId,
    };
};

/// One range read along the index, and what its first parameter is bound to.
const Segment = struct {
    kind: Kind,
    value: Bound,
    /// ?2, for `same` and `nulls`
    id: RowId,
    /// a typed prefix's range
    prefix_range: u8 = 0,

    const Kind = enum { same, after, nulls, bounded };
    const Bound = enum {
        /// the cursor's value
        cursor,
        /// below every value: an integer under every one a sort's column holds, and every
        /// BLOB is above every integer
        lowest,
        /// above every value: a BLOB longer than any key, of FF bytes; every integer is
        /// below every BLOB
        highest,
        /// a typed prefix range's first key
        first,
    };
};

/// A screen being read. PLACED: begun in the caller's storage and not moved until it is
/// finished, since its statement is bound to bytes it holds. It borrows the library's
/// statements: one browse at a time a library, and a write batch only after `finish`.
pub const Browse = struct {
    library: *Library,
    column: enums.SortColumn,
    direction: statements.Direction,
    hidden: enums.Hidden,
    from: Cursor,
    /// a sort's ranges, in order; a typed prefix's are worked out as they are reached
    segments: [3]Segment,
    segment_count: u8,
    searching: bool,
    /// the typed prefix folded, and its ranges, whose `key` is re-pointed at `prefix_key`
    prefix_key: [max_key]u8,
    ranges: sortkey.Ranges,
    /// which range is being read, and its statement once bound
    at: u8,
    segment: Segment,
    statement: ?*sqlite.Statement,
    /// bytes a statement is bound to
    bound_value: [max_key + 1]u8,
    bound_past: [max_key]u8,
    /// after the last row taken; `from` until one is
    last: Cursor,
    /// whether the order has no row after `last`
    ended: bool,

    /// Begin a screen along `sort` from `from`, passing over `hidden`. `played` is not
    /// read here: what the running session played is the caller's to hold and skip.
    pub fn sorted(self: *Browse, library: *Library, sort: Sort, from: Cursor, hidden: enums.Hidden) void {
        self.begin(library, sort.column, if (sort.descending) .descending else .ascending, from, hidden);
        const nullable = statements.column(sort.column).nullable;
        var list: [3]Segment = undefined;
        var n: u8 = 0;
        switch (self.direction) {
            .ascending => switch (from.at) {
                .start => {
                    list[n] = .{ .kind = .after, .value = .lowest, .id = 0 };
                    n += 1;
                    if (nullable) {
                        list[n] = .{ .kind = .nulls, .value = .lowest, .id = std.math.minInt(RowId) };
                        n += 1;
                    }
                },
                .value => |v| {
                    list[0] = .{ .kind = .same, .value = .cursor, .id = v.id };
                    list[1] = .{ .kind = .after, .value = .cursor, .id = 0 };
                    n = 2;
                    if (nullable) {
                        list[n] = .{ .kind = .nulls, .value = .lowest, .id = std.math.minInt(RowId) };
                        n += 1;
                    }
                },
                .nulls => |row| {
                    list[0] = .{ .kind = .nulls, .value = .lowest, .id = row };
                    n = 1;
                },
            },
            .descending => switch (from.at) {
                .start => {
                    if (nullable) {
                        list[n] = .{ .kind = .nulls, .value = .highest, .id = std.math.maxInt(RowId) };
                        n += 1;
                    }
                    list[n] = .{ .kind = .after, .value = .highest, .id = 0 };
                    n += 1;
                },
                .value => |v| {
                    list[0] = .{ .kind = .same, .value = .cursor, .id = v.id };
                    list[1] = .{ .kind = .after, .value = .cursor, .id = 0 };
                    n = 2;
                },
                .nulls => |row| {
                    list[0] = .{ .kind = .nulls, .value = .highest, .id = row };
                    list[1] = .{ .kind = .after, .value = .highest, .id = 0 };
                    n = 2;
                },
            },
        }
        self.segments = list;
        self.segment_count = n;
    }

    /// Begin a screen of the rows whose key in `column` begins with `typed` folded, in key
    /// order, from `from` (a cursor this search gave, or `.{}`). The library's fold must be
    /// this build's (`UnknownFold`); `typed` must be UTF-8 (`InvalidText`). Each of the
    /// prefix's ranges (at most `constants.sort_key.max_prefix_ranges`) is two descents.
    pub fn search(self: *Browse, library: *Library, column: TextColumn, typed: []const u8, from: Cursor, hidden: enums.Hidden) Error!void {
        const articles = try library.articles();
        self.begin(library, column.sortColumn(), .ascending, from, hidden);
        self.searching = true;
        self.segment_count = 0;
        self.ranges = sortkey.prefix(typed, articles, &self.prefix_key) catch return error.InvalidText;
        if (from.range >= self.ranges.count) self.ended = true;
    }

    fn begin(self: *Browse, library: *Library, column: enums.SortColumn, direction: statements.Direction, from: Cursor, hidden: enums.Hidden) void {
        self.* = .{
            .library = library,
            .column = column,
            .direction = direction,
            .hidden = hidden,
            .from = from,
            .segments = undefined,
            .segment_count = 0,
            .searching = false,
            .prefix_key = undefined,
            .ranges = undefined,
            .at = 0,
            .segment = undefined,
            .statement = null,
            .bound_value = undefined,
            .bound_past = undefined,
            .last = from,
            .ended = false,
        };
    }

    /// Take the next row: true when there is one to read, false when the order has no more
    /// (and `ended` is set). A step is one row of a range, or the end of one range and the
    /// descent into the next: at most a sort's three, or a typed prefix's eighteen.
    pub fn next(self: *Browse) Error!bool {
        const db = self.library.connection.db;
        while (!self.ended) {
            if (self.statement) |statement| {
                const has_row = sqlite.step(statement) catch {
                    const err = connection.errorOf(sqlite.code(db));
                    self.finish();
                    return err;
                };
                if (has_row) {
                    try self.record(statement);
                    return true;
                }
                sqlite.reset(statement);
                self.statement = null;
                self.at += 1;
            }
            const segment = self.segmentAt(self.at) orelse {
                self.ended = true;
                break;
            };
            try self.bind(segment);
        }
        return false;
    }

    /// Release the statement: the browse holds no read of the file after it. `last` and
    /// `ended` stay.
    pub fn finish(self: *Browse) void {
        if (self.statement) |statement| sqlite.reset(statement);
        self.statement = null;
    }

    /// Where the next screen begins: after the last row taken.
    pub fn cursor(self: *const Browse) Cursor {
        return self.last;
    }

    /// The row's id in this file, for its cursor and what is read of it next.
    pub fn id(self: *const Browse) RowId {
        return sqlite.columnInt(self.statement.?, @backingInt(Selected.id));
    }

    /// The row taken, as a view: every text whole, borrowed from the statement until the
    /// next `next` or `finish`. `comment` is not read for a screen and is empty;
    /// `played_this_session` is false, the caller's to set.
    pub fn listing(self: *const Browse) Error!model.Listing {
        const st = self.statement.?;
        var track: model.Track = undefined;
        try readNumbers(st, &track);
        track.title = sqlite.columnText(st, @backingInt(Selected.title));
        track.artist = sqlite.columnText(st, @backingInt(Selected.artist));
        track.album = sqlite.columnText(st, @backingInt(Selected.album));
        track.genre = sqlite.columnText(st, @backingInt(Selected.genre));
        track.label = sqlite.columnText(st, @backingInt(Selected.label));
        track.remixer = sqlite.columnText(st, @backingInt(Selected.remixer));
        track.comment = "";
        const label_column = @backingInt(Selected.variation_label);
        track.variation_label = if (sqlite.columnIsNull(st, label_column)) null else sqlite.columnText(st, label_column);
        return .{
            .track = track,
            .played_this_session = false,
            .variations = try int(u16, st, .variations),
            .notes = try int(u16, st, .notes),
            .has_row_waveform = sqlite.columnInt(st, @backingInt(Selected.has_row_waveform)) != 0,
        };
    }

    /// The row taken, copied into `out` straight from its columns, each text cut to its cap.
    pub fn copy(self: *const Browse, comptime caps: Caps, out: *Capped(caps)) Error!void {
        const st = self.statement.?;
        out.id = self.id();
        try readNumbers(st, out);
        inline for (.{ "title", "artist", "album", "genre", "label", "remixer", "variation_label" }) |name| {
            @field(out, name).set(sqlite.columnText(st, @backingInt(@field(Selected, name))));
        }
        out.played_this_session = false;
        out.variations = try int(u16, st, .variations);
        out.notes = try int(u16, st, .notes);
        out.has_row_waveform = sqlite.columnInt(st, @backingInt(Selected.has_row_waveform)) != 0;
    }

    /// The `n`th range of this screen, or null past the last.
    fn segmentAt(self: *const Browse, n: u8) ?Segment {
        if (!self.searching) return if (n < self.segment_count) self.segments[n] else null;
        const r = self.from.range + n / 2;
        if (r >= self.ranges.count) return null;
        const from_cursor = r == self.from.range and self.from.at == .value;
        if (n % 2 == 0) {
            return .{ .kind = .same, .value = if (from_cursor) .cursor else .first, .id = if (from_cursor) self.from.at.value.id else std.math.minInt(RowId), .prefix_range = r };
        }
        return .{ .kind = .bounded, .value = if (from_cursor) .cursor else .first, .id = 0, .prefix_range = r };
    }

    fn bind(self: *Browse, segment: Segment) Error!void {
        const db = self.library.connection.db;
        const set = &self.library.statements;
        var kind = segment.kind;
        var past: ?[]const u8 = null;
        var first: []const u8 = "";
        if (self.searching) {
            var ranges = self.ranges;
            ranges.key = self.prefix_key[0..ranges.key.len];
            const range = ranges.get(segment.prefix_range, self.bound_value[0..max_key], &self.bound_past);
            first = range.first;
            past = range.past;
            if (kind == .bounded and past == null) kind = .after;
        }
        const statement = switch (kind) {
            .bounded => set.bounded[@backingInt(self.column)].?,
            .same => set.range(self.column, self.direction, .same).?,
            .after => set.range(self.column, self.direction, .after).?,
            .nulls => set.range(self.column, self.direction, .nulls).?,
        };
        errdefer sqlite.reset(statement);
        const result = blk: {
            switch (segment.value) {
                .cursor => switch (self.from.at.value.value) {
                    .int => |v| sqlite.bindInt(statement, 1, v) catch |e| break :blk e,
                    .key => |*k| sqlite.bindBlob(statement, 1, k.slice()) catch |e| break :blk e,
                },
                .lowest => sqlite.bindInt(statement, 1, std.math.minInt(i64)) catch |e| break :blk e,
                .highest => {
                    @memset(&self.bound_value, 0xFF);
                    sqlite.bindBlob(statement, 1, &self.bound_value) catch |e| break :blk e;
                },
                .first => sqlite.bindBlob(statement, 1, first) catch |e| break :blk e,
            }
            if (kind == .same or kind == .nulls) sqlite.bindInt(statement, 2, segment.id) catch |e| break :blk e;
            sqlite.bindInt(statement, 3, @intFromBool(self.hidden.contains(.explicit))) catch |e| break :blk e;
            sqlite.bindInt(statement, 4, @intFromBool(self.hidden.contains(.variations))) catch |e| break :blk e;
            if (kind == .bounded) sqlite.bindBlob(statement, 5, past.?) catch |e| break :blk e;
        };
        result catch return connection.errorOf(sqlite.code(db));
        self.segment = segment;
        self.statement = statement;
    }

    /// Keep where the row just taken is, as the cursor after it.
    fn record(self: *Browse, st: *sqlite.Statement) Error!void {
        const row = sqlite.columnInt(st, @backingInt(Selected.id));
        const value_column = @backingInt(Selected.sort_value);
        self.last = .{ .range = self.segment.prefix_range, .at = if (self.segment.kind == .nulls) .{ .nulls = row } else .{ .value = .{
            .id = row,
            .value = if (statements.column(self.column).key) blk: {
                const bytes = sqlite.columnBlob(st, value_column);
                if (bytes.len > max_key) return error.Unreadable;
                break :blk .{ .key = .of(bytes) };
            } else .{ .int = sqlite.columnInt(st, value_column) },
        } } };
    }
};

fn int(comptime T: type, st: *sqlite.Statement, comptime column: Selected) Error!T {
    return std.math.cast(T, sqlite.columnInt(st, @backingInt(column))) orelse error.Unreadable;
}

fn optional(comptime T: type, st: *sqlite.Statement, comptime column: Selected) Error!?T {
    if (sqlite.columnIsNull(st, @backingInt(column))) return null;
    return try int(T, st, column);
}

fn stored(comptime E: type, st: *sqlite.Statement, comptime column: Selected) Error!E {
    const Tag = @typeInfo(E).@"enum".tag_type;
    return enums.fromStored(E, try int(Tag, st, column)) orelse error.Unreadable;
}

/// Every column of a track that is not text, into `out`: a `model.Track` or a `Capped`. A
/// number out of its field's range, or an enum's number this build does not know, is
/// `Unreadable`.
fn readNumbers(st: *sqlite.Statement, out: anytype) Error!void {
    out.uid = .from(@bitCast(sqlite.columnInt(st, @backingInt(Selected.uid))));
    out.kind = try stored(enums.ItemKind, st, .kind);
    out.year = try optional(u16, st, .year);
    out.tempo_micro_bpm = try optional(units.MicroBpm, st, .tempo_micro_bpm);
    out.key = try optional(u8, st, .key);
    out.gain_mdb = try optional(i32, st, .gain_mdb);
    out.frames = try optional(units.Frames, st, .frames);
    out.rate_hz = try optional(u32, st, .rate_hz);
    out.colour = if (try optional(u32, st, .colour)) |c| .from(c) else null;
    out.rating = try stored(enums.Rating, st, .rating);
    out.added_ms = if (sqlite.columnIsNull(st, @backingInt(Selected.added_ms))) null else .from(sqlite.columnInt(st, @backingInt(Selected.added_ms)));
    out.content = try stored(enums.Content, st, .content);
    out.quality = try int(u32, st, .quality);
    out.variation_group = if (sqlite.columnIsNull(st, @backingInt(Selected.variation_group))) null else .from(@bitCast(sqlite.columnInt(st, @backingInt(Selected.variation_group))));
    out.variation_kind = try stored(enums.VariationKind, st, .variation_kind);
    out.variation_rank = try int(u16, st, .variation_rank);
    out.variation_pinned = sqlite.columnInt(st, @backingInt(Selected.variation_pinned)) != 0;
    out.play_count = try int(u32, st, .play_count);
    out.last_played_rev = try optional(Rev, st, .last_played_rev);
    out.last_played_ms = if (sqlite.columnIsNull(st, @backingInt(Selected.last_played_ms))) null else .from(sqlite.columnInt(st, @backingInt(Selected.last_played_ms)));
    out.rotation = try stored(enums.Rotation, st, .rotation);
}

// --- The capped copy ---------------------------------------------------------------------

/// The most bytes of each text a capped row holds: the caller's, given at compile time (a
/// machine fact). `comment` is not read for a screen.
pub const Caps = struct {
    title: u16,
    artist: u16,
    album: u16,
    genre: u16,
    label: u16,
    remixer: u16,
    variation_label: u16,
};

/// A text of at most `cap` bytes, held. A value. NULL and the empty text are both empty.
pub fn Text(comptime cap: u16) type {
    return struct {
        bytes: [cap]u8 = undefined,
        len: std.math.IntFittingRange(0, cap) = 0,
        /// the text was longer than `cap` and is cut
        cut: bool = false,

        const Self = @This();

        /// Hold `text`, cut at the last UTF-8 boundary within `cap` bytes.
        pub fn set(self: *Self, text: []const u8) void {
            const n = cutAt(text, cap);
            @memcpy(self.bytes[0..n], text[0..n]);
            self.len = @intCast(n);
            self.cut = n < text.len;
        }

        pub fn slice(self: *const Self) []const u8 {
            return self.bytes[0..self.len];
        }
    };
}

/// The longest prefix of `text` within `cap` bytes that ends at a code point's boundary:
/// no byte of a code point is kept without the rest.
pub fn cutAt(text: []const u8, cap: usize) usize {
    if (text.len <= cap) return text.len;
    var n = cap;
    while (n > 0 and text[n] & 0xC0 == 0x80) n -= 1;
    return n;
}

/// One row of a screen, held: `model.library.Listing` with each text in a field of fixed
/// size and no slice. A value: it may be published to another thread. A row whose `cut` is
/// true is never the source of a write or of a sync.
pub fn Capped(comptime caps: Caps) type {
    return struct {
        id: RowId,
        uid: Uid,
        kind: enums.ItemKind,
        title: Text(caps.title),
        artist: Text(caps.artist),
        album: Text(caps.album),
        genre: Text(caps.genre),
        label: Text(caps.label),
        remixer: Text(caps.remixer),
        year: ?u16,
        tempo_micro_bpm: ?units.MicroBpm,
        key: ?u8,
        gain_mdb: ?i32,
        frames: ?units.Frames,
        rate_hz: ?u32,
        colour: ?units.Colour,
        rating: enums.Rating,
        added_ms: ?units.WallMs,
        content: enums.Content,
        quality: u32,
        variation_group: ?Uid,
        variation_kind: enums.VariationKind,
        variation_label: Text(caps.variation_label),
        variation_rank: u16,
        variation_pinned: bool,
        play_count: u32,
        last_played_rev: ?Rev,
        last_played_ms: ?units.WallMs,
        rotation: enums.Rotation,
        played_this_session: bool,
        variations: u16,
        notes: u16,
        has_row_waveform: bool,

        /// Whether any text was cut.
        pub fn cut(self: *const @This()) bool {
            return self.title.cut or self.artist.cut or self.album.cut or self.genre.cut or
                self.label.cut or self.remixer.cut or self.variation_label.cut;
        }
    };
}

/// A screen of at most `rows` capped rows, in the caller's storage.
pub fn Screen(comptime caps: Caps, comptime rows: u16) type {
    return struct {
        rows: [rows]Capped(caps) = undefined,
        count: u16 = 0,
        /// where the screen after this one begins
        next: Cursor = .{},
        /// whether the order has no row after this screen
        ended: bool = false,

        /// Fill the screen from `browse`, begun, and finish it: a loop of at most `rows`
        /// steps, for a caller that puts nothing between them. The deck steps itself.
        pub fn fill(self: *@This(), browse: *Browse) Error!void {
            defer browse.finish();
            self.count = 0;
            while (self.count < rows) {
                if (!try browse.next()) break;
                try browse.copy(caps, &self.rows[self.count]);
                self.count += 1;
            }
            self.next = browse.cursor();
            self.ended = browse.ended;
        }

        pub fn slice(self: *const @This()) []const Capped(caps) {
            return self.rows[0..self.count];
        }
    };
}

// --- Tests -----------------------------------------------------------------------------------

const testing = std.testing;
const batch = @import("batch.zig");

const test_caps: Caps = .{ .title = 32, .artist = 4, .album = 16, .genre = 16, .label = 16, .remixer = 16, .variation_label = 16 };

/// Read every screen of `rows` rows from the start, and check the titles come in order.
fn expectOrder(library: *Library, comptime rows: u16, sort: Sort, hidden: enums.Hidden, expected: []const []const u8) !void {
    var browse: Browse = undefined;
    var screen: Screen(test_caps, rows) = .{};
    var from: Cursor = .{};
    var seen: usize = 0;
    while (true) {
        browse.sorted(library, sort, from, hidden);
        try screen.fill(&browse);
        for (screen.slice()) |*row| {
            if (seen >= expected.len or !std.mem.eql(u8, expected[seen], row.title.slice())) {
                std.debug.print("{s} {s}: row {d} is {s}\n", .{ @tagName(sort.column), if (sort.descending) "desc" else "asc", seen, row.title.slice() });
                return error.TestUnexpectedResult;
            }
            seen += 1;
        }
        from = screen.next;
        if (screen.ended) break;
    }
    try testing.expectEqual(expected.len, seen);
}

fn testTracks(library: *Library) !void {
    var tracks: [8]model.Track = undefined;
    const titles = [_][]const u8{ "The Prodigy", "10cc", "2 Unlimited", "Björk", "Motörhead", "", "Air", "808 State" };
    for (&tracks, titles, 0..) |*t, title, i| t.* = batch.testTrack(100 + i, title);
    tracks[0].tempo_micro_bpm = 128_000_000;
    tracks[1].tempo_micro_bpm = 120_000_000;
    tracks[3].tempo_micro_bpm = 120_000_000;
    tracks[6].tempo_micro_bpm = 90_000_000;
    tracks[0].rating = .five;
    tracks[2].rating = .five;
    tracks[4].rating = .five;
    tracks[7].rating = .five;
    // Motörhead is explicit; Air and 808 State are one group, Air explicit and first
    tracks[4].content = .explicit;
    tracks[6].content = .explicit;
    tracks[6].variation_group = .from(55);
    tracks[7].variation_group = .from(55);
    tracks[7].variation_rank = 1;
    var edits: [9]batch.Edit = undefined;
    edits[0] = batch.device_edit;
    for (edits[1..], tracks) |*e, t| e.* = .{ .track = t };
    _ = try batch.write(library, batch.test_device, &edits);
}

const no_hiding: enums.Hidden = .empty;

test "a sort read screen by screen from its cursor, either way, a short screen at the end" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var library: Library = undefined;
    try batch.testLibrary(&tmp, &library);
    defer library.close();
    try testTracks(&library);
    const by_title = [_][]const u8{ "2 Unlimited", "10cc", "808 State", "Air", "Björk", "Motörhead", "The Prodigy", "" };
    inline for (.{ 1, 2, 3, 8, 9 }) |rows| {
        try expectOrder(&library, rows, .{ .column = .title }, no_hiding, &by_title);
        var reversed = by_title;
        std.mem.reverse([]const u8, &reversed);
        try expectOrder(&library, rows, .{ .column = .title, .descending = true }, no_hiding, &reversed);
    }
}

test "rows with no value come after every value ascending, and first descending" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var library: Library = undefined;
    try batch.testLibrary(&tmp, &library);
    defer library.close();
    try testTracks(&library);
    // tempo: 90 Air; 120 10cc then Björk by id; 128 The Prodigy; then no tempo by id
    const by_tempo = [_][]const u8{ "Air", "10cc", "Björk", "The Prodigy", "2 Unlimited", "Motörhead", "", "808 State" };
    inline for (.{ 1, 2, 3, 4, 5, 8 }) |rows| {
        try expectOrder(&library, rows, .{ .column = .tempo }, no_hiding, &by_tempo);
        var reversed = by_tempo;
        std.mem.reverse([]const u8, &reversed);
        try expectOrder(&library, rows, .{ .column = .tempo, .descending = true }, no_hiding, &reversed);
    }
    // a rating's ties cross screens by id
    const by_rating = [_][]const u8{ "10cc", "Björk", "", "Air", "The Prodigy", "2 Unlimited", "Motörhead", "808 State" };
    inline for (.{ 1, 2, 3 }) |rows| try expectOrder(&library, rows, .{ .column = .rating }, no_hiding, &by_rating);
}

test "hidden rows are passed over: explicit, all but a group's first, and both together" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var library: Library = undefined;
    try batch.testLibrary(&tmp, &library);
    defer library.close();
    try testTracks(&library);
    var explicit: enums.Hidden = .empty;
    explicit.insert(.explicit);
    var variations: enums.Hidden = .empty;
    variations.insert(.variations);
    var both = explicit;
    both.insert(.variations);
    try expectOrder(&library, 2, .{ .column = .title }, explicit, &.{ "2 Unlimited", "10cc", "808 State", "Björk", "The Prodigy", "" });
    try expectOrder(&library, 2, .{ .column = .title }, variations, &.{ "2 Unlimited", "10cc", "Air", "Björk", "Motörhead", "The Prodigy", "" });
    // the group's first is explicit, so its best clean member stands for it
    try expectOrder(&library, 2, .{ .column = .title }, both, &.{ "2 Unlimited", "10cc", "808 State", "Björk", "The Prodigy", "" });
    try expectOrder(&library, 1, .{ .column = .tempo, .descending = true }, both, &.{ "808 State", "", "2 Unlimited", "The Prodigy", "Björk", "10cc" });
    // a tombstone is never shown
    _ = try batch.write(&library, batch.test_device, &.{.{ .track_deleted = .from(100) }});
    try expectOrder(&library, 3, .{ .column = .title }, explicit, &.{ "2 Unlimited", "10cc", "808 State", "Björk", "" });
}

test "the view holds every text whole and what was worked out; the capped copy cuts at a code point" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var library: Library = undefined;
    try batch.testLibrary(&tmp, &library);
    defer library.close();
    try testTracks(&library);
    const db = library.connection.db;
    var track = batch.testTrack(100, "The Prodigy");
    track.artist = "Motörhead";
    track.variation_label = "Club Mix";
    track.variation_group = .from(55);
    track.variation_rank = 2;
    track.tempo_micro_bpm = 128_000_000;
    _ = try batch.write(&library, batch.test_device, &.{.{ .track = track }});
    try sqlite.exec(db, "INSERT INTO note (uid, target_kind, target, body, rev) VALUES (1, 0, 100, 'a', 0), (2, 0, 100, 'b', 0), (3, 0, 100, 'c', 0)");
    try sqlite.exec(db, "UPDATE note SET deleted = 1 WHERE uid = 3");
    try sqlite.exec(db, "INSERT INTO row_waveform (track, columns) SELECT id, zeroblob(1024) FROM track WHERE uid = 100");

    var browse: Browse = undefined;
    browse.sorted(&library, .{ .column = .tempo, .descending = true }, .{ .at = .{ .value = .{ .value = .{ .int = 200_000_000 }, .id = 0 } } }, no_hiding);
    defer browse.finish();
    try testing.expect(try browse.next());
    const view = try browse.listing();
    try testing.expectEqualStrings("The Prodigy", view.track.title);
    try testing.expectEqualStrings("Motörhead", view.track.artist);
    try testing.expectEqualStrings("Club Mix", view.track.variation_label.?);
    try testing.expectEqual(@as(?units.MicroBpm, 128_000_000), view.track.tempo_micro_bpm);
    try testing.expectEqual(enums.Rating.unrated, view.track.rating);
    try testing.expectEqual(@as(u16, 2), view.variations);
    try testing.expectEqual(@as(u16, 2), view.notes);
    try testing.expect(view.has_row_waveform);
    var row: Capped(test_caps) = undefined;
    try browse.copy(test_caps, &row);
    // "Motö" is five bytes: a cap of four keeps "Mot" and says it cut
    try testing.expectEqualStrings("Mot", row.artist.slice());
    try testing.expect(row.artist.cut and row.cut());
    try testing.expectEqualStrings("The Prodigy", row.title.slice());
    try testing.expect(!row.title.cut);
    try testing.expectEqual(@as(?Uid, .from(55)), row.variation_group);
    try testing.expectEqual(@as(u16, 2), row.notes);
    try testing.expectEqual(@as(usize, 0), cutAt("é", 1));
    try testing.expectEqual(@as(usize, 2), cutAt("éa", 2));
}

test "a typed prefix finds the keys that begin with it, in key order, screen by screen" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var library: Library = undefined;
    try batch.testLibrary(&tmp, &library);
    defer library.close();
    try testTracks(&library);
    const tracks = [_]model.Track{ batch.testTrack(200, "The Beatles"), batch.testTrack(201, "Beat It"), batch.testTrack(202, "80s Child"), batch.testTrack(203, "Bjork Again") };
    _ = try batch.write(&library, batch.test_device, &.{ .{ .track = tracks[0] }, .{ .track = tracks[1] }, .{ .track = tracks[2] }, .{ .track = tracks[3] } });

    const cases = [_]struct { typed: []const u8, found: []const []const u8 }{
        .{ .typed = "the be", .found = &.{ "Beat It", "The Beatles" } },
        .{ .typed = "BJ", .found = &.{ "Björk", "Bjork Again" } },
        // "80" is a number of two digits or of three: 80s Child, then 808 State
        .{ .typed = "80", .found = &.{ "80s Child", "808 State" } },
        .{ .typed = "8", .found = &.{ "80s Child", "808 State" } },
        .{ .typed = "the", .found = &.{} },
        .{ .typed = "", .found = &.{""} },
    };
    for (cases) |case| {
        inline for (.{ 1, 4 }) |rows| {
            var browse: Browse = undefined;
            var screen: Screen(test_caps, rows) = .{};
            var from: Cursor = .{};
            var seen: usize = 0;
            while (true) {
                try browse.search(&library, .title, case.typed, from, no_hiding);
                try screen.fill(&browse);
                for (screen.slice()) |*row| {
                    try testing.expect(seen < case.found.len);
                    try testing.expectEqualStrings(case.found[seen], row.title.slice());
                    seen += 1;
                }
                from = screen.next;
                if (screen.ended) break;
            }
            try testing.expectEqual(case.found.len, seen);
        }
    }
    var browse: Browse = undefined;
    try testing.expectError(error.InvalidText, browse.search(&library, .artist, "\xff", .{}, no_hiding));
    library.fold = .unknown;
    try testing.expectError(error.UnknownFold, browse.search(&library, .title, "be", .{}, no_hiding));
    try testing.expectEqual(core.Refusal.unknown_fold, connection.refusal(error.UnknownFold));
}
