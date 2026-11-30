//! The fixed set of statements: every SQL text a library runs after it is open, built at
//! compile time, prepared once at open and finalized at close. No text is made at run
//! time and none comes from a caller. docs/spec/schema.md, Bounded work, and The fixed
//! statements.
//!
//! A screen along a sort is read in ranges, each one descent of the sort's index (browse.zig
//! says in what order): the rest of the cursor's value, the values after it, and, for a
//! column that may be NULL, the rows whose value is NULL. A typed prefix adds a range with an
//! upper bound. A write is one statement an edit (batch.zig). The last test here holds every
//! text to a plan that searches and never scans or sorts.
const std = @import("std");
const core = @import("zlktr_core");
const enums = core.model.enums;
const sqlite = @import("sqlite.zig");

/// A column the browser sorts by, as the schema has it.
pub const Column = struct {
    /// the column of `track` a screen is ordered by: for text, its sort key
    name: []const u8,
    /// the index a screen is read along, `(name, id, deleted, content, variation_rank)`
    index: []const u8,
    /// whether a row's value may be NULL, so that the rows without one need a range of
    /// their own
    nullable: bool,
    /// whether the value is a sort key, a BLOB; otherwise an integer
    key: bool,
};

/// Each `SortColumn` by its number.
pub const columns = [_]Column{
    .{ .name = "title_key", .index = "track_title", .nullable = false, .key = true },
    .{ .name = "artist_key", .index = "track_artist", .nullable = false, .key = true },
    .{ .name = "album_key", .index = "track_album", .nullable = false, .key = true },
    .{ .name = "genre_key", .index = "track_genre", .nullable = false, .key = true },
    .{ .name = "tempo_micro_bpm", .index = "track_tempo", .nullable = true, .key = false },
    .{ .name = "key", .index = "track_key", .nullable = true, .key = false },
    .{ .name = "rating", .index = "track_rating", .nullable = false, .key = false },
    .{ .name = "added_ms", .index = "track_added", .nullable = true, .key = false },
    .{ .name = "play_count", .index = "track_play_count", .nullable = false, .key = false },
    .{ .name = "last_played_rev", .index = "track_last_played", .nullable = true, .key = false },
};

comptime {
    const info = @typeInfo(enums.SortColumn).@"enum";
    std.debug.assert(columns.len == info.field_values.len);
    for (info.field_values) |value| std.debug.assert(value < columns.len);
}

pub fn column(sort: enums.SortColumn) Column {
    return columns[@backingInt(sort)];
}

pub const Direction = enum(u1) { ascending, descending };

/// One range of a sort's index. The parameters, the same number in every text:
/// ?1 the value, ?2 the id, ?3 whether explicit tracks are hidden, ?4 whether all but a
/// group's first variation are, ?5 a typed prefix's bound past its range.
pub const Range = enum(u2) {
    /// `col = ?1 AND id > ?2` (or `<`, descending): the rest of the cursor's value
    same,
    /// `col > ?1` (or `<`): the values after it
    after,
    /// `col IS NULL AND id > ?2` (or `<`): the rows with no value; only a nullable column
    nulls,
};

/// The columns of a screen's row, in the order every browse text selects them.
pub const Selected = enum(u31) {
    id,
    uid,
    kind,
    title,
    artist,
    album,
    genre,
    label,
    remixer,
    year,
    tempo_micro_bpm,
    key,
    gain_mdb,
    frames,
    rate_hz,
    colour,
    rating,
    added_ms,
    content,
    quality,
    variation_group,
    variation_kind,
    variation_label,
    variation_rank,
    variation_pinned,
    play_count,
    last_played_rev,
    last_played_ms,
    rotation,
    /// the other members of its group, tombstones not counted
    variations,
    /// notes on the track, tombstones not counted
    notes,
    has_row_waveform,
    /// the sorted column's value, the cursor's
    sort_value,
};

/// The track's columns of `Selected`, up to `rotation`; `comment` is not read for a screen.
const track_columns = blk: {
    var text: []const u8 = "";
    for (std.meta.fieldNames(Selected)) |name| {
        if (std.mem.eql(u8, name, "variations")) break;
        text = text ++ (if (text.len == 0) "" else ", ") ++ "t." ++ name;
    }
    break :blk text;
};

const explicit = @backingInt(enums.Content.explicit);
const note_on_track = @backingInt(enums.NoteTarget.track);

/// What is worked out as a row is read: each a short search of its own (schema.md says
/// what a step costs).
const worked_out = std.fmt.comptimePrint(
    \\CASE WHEN t.variation_group IS NULL THEN 0 ELSE (SELECT count(*) FROM track AS v WHERE v.variation_group = t.variation_group AND v.deleted = 0) - 1 END, (SELECT count(*) FROM note AS n WHERE n.target_kind = {d} AND n.target = t.uid AND n.deleted = 0), EXISTS (SELECT 1 FROM row_waveform AS w WHERE w.track = t.id)
, .{note_on_track});

/// Tombstones passed over always; explicit tracks when ?3 is not 0; every variation but
/// its group's first when ?4 is not 0, and with both, a group's best member that is not
/// explicit (model.md, Hiding). The first three are columns of the sort's index, so a
/// hidden row is passed over without its table page; the group's search is made only when
/// both are hidden and the row is not its group's first.
const hidden = std.fmt.comptimePrint(
    \\t.deleted = 0 AND (?3 = 0 OR t.content <> {0d}) AND (?4 = 0 OR t.variation_rank = 0 OR (?3 <> 0 AND NOT EXISTS (SELECT 1 FROM track AS g WHERE g.variation_group = t.variation_group AND g.variation_rank < t.variation_rank AND g.content <> {0d} AND g.deleted = 0)))
, .{explicit});

/// The text of one range of one sort, either way.
pub fn browseText(comptime c: Column, comptime direction: Direction, comptime range: Range) [:0]const u8 {
    const less = direction == .descending;
    const cmp = if (less) "<" else ">";
    const order = if (less) " DESC" else "";
    const where = switch (range) {
        .same => std.fmt.comptimePrint("t.{s} = ?1 AND t.id {s} ?2", .{ c.name, cmp }),
        .after => std.fmt.comptimePrint("t.{s} {s} ?1", .{ c.name, cmp }),
        .nulls => std.fmt.comptimePrint("t.{s} IS NULL AND t.id {s} ?2", .{ c.name, cmp }),
    };
    const by = switch (range) {
        .same, .nulls => std.fmt.comptimePrint("t.id{s}", .{order}),
        .after => std.fmt.comptimePrint("t.{0s}{1s}, t.id{1s}", .{ c.name, order }),
    };
    return std.fmt.comptimePrint("SELECT {s}, {s}, t.{s} FROM track AS t WHERE {s} AND {s} ORDER BY {s}", .{ track_columns, worked_out, c.name, where, hidden, by });
}

/// A typed prefix's range after its first key, ascending: `col > ?1 AND col < ?5`. A
/// range with no bound past it is read with `browseText(.after)`.
pub fn boundedText(comptime c: Column) [:0]const u8 {
    std.debug.assert(c.key);
    return std.fmt.comptimePrint("SELECT {s}, {s}, t.{s} FROM track AS t WHERE t.{s} > ?1 AND t.{s} < ?5 AND {s} ORDER BY t.{s}, t.id", .{ track_columns, worked_out, c.name, c.name, c.name, hidden, c.name });
}

/// The sorts a typed prefix searches: the four whose value is a key.
pub const text_columns = 4;

comptime {
    for (columns, 0..) |c, i| std.debug.assert(c.key == (i < text_columns));
}

// --- Writes --------------------------------------------------------------------------------

/// A row named by its uid, as an edit names it: one descent of the uid's unique index.
fn idOf(comptime table: []const u8, comptime parameter: u8) []const u8 {
    return std.fmt.comptimePrint("(SELECT id FROM {s} WHERE uid = ?{d})", .{ table, parameter });
}

/// `INSERT ... ON CONFLICT (key) DO UPDATE`: `names` are the columns bound ?1, ?2, ... in
/// order, `values` overrides what one is given (a uid's lookup); every column not in
/// `key` is replaced, and a tombstone's `deleted` cleared where the table has one.
fn upsertText(
    comptime table: []const u8,
    comptime names: []const []const u8,
    comptime values: []const struct { []const u8, []const u8 },
    comptime key: []const []const u8,
    comptime has_deleted: bool,
) [:0]const u8 {
    return comptime blk: {
        @setEvalBranchQuota(100_000);
        var cols: []const u8 = "";
        var vals: []const u8 = "";
        var sets: []const u8 = "";
        for (names, 1..) |name, i| {
            const sep = if (i == 1) "" else ", ";
            cols = cols ++ sep ++ name;
            var value: []const u8 = std.fmt.comptimePrint("?{d}", .{i});
            for (values) |v| {
                if (std.mem.eql(u8, v[0], name)) value = v[1];
            }
            vals = vals ++ sep ++ value;
            var in_key = false;
            for (key) |k| in_key = in_key or std.mem.eql(u8, k, name);
            if (!in_key) sets = sets ++ (if (sets.len == 0) "" else ", ") ++ name ++ " = excluded." ++ name;
        }
        var keys: []const u8 = "";
        for (key, 0..) |k, i| keys = keys ++ (if (i == 0) "" else ", ") ++ k;
        if (has_deleted) sets = sets ++ ", deleted = 0";
        break :blk std.fmt.comptimePrint("INSERT INTO {s} ({s}) VALUES ({s}) ON CONFLICT ({s}) DO UPDATE SET {s}", .{ table, cols, vals, keys, sets });
    };
}

/// The columns of `track` an edit writes, bound in this order; the four keys are made by
/// the fold from the text before them.
pub const track_written = [_][]const u8{
    "uid",             "kind",           "title",           "title_key",      "artist",           "artist_key",
    "album",           "album_key",      "genre",           "genre_key",      "label",            "remixer",
    "comment",         "year",           "tempo_micro_bpm", "key",            "gain_mdb",         "frames",
    "rate_hz",         "colour",         "rating",          "added_ms",       "content",          "quality",
    "variation_group", "variation_kind", "variation_label", "variation_rank", "variation_pinned", "play_count",
    "last_played_rev", "last_played_ms", "rotation",        "rev",
};

pub const session_written = [_][]const u8{ "uid", "device", "name", "started_ms", "length_ms", "rev" };

pub const play_written = [_][]const u8{
    "uid",      "session",     "track",      "deck",     "loaded_at_ms",    "started_at_ms", "ended_at_ms", "played_ms",
    "heard_ms", "heard_basis", "from_frame", "to_frame", "tempo_micro_bpm", "key_shift",     "counted",     "rev",
};

/// The texts of a write batch, by name: each binds as its doc says.
pub const writes = struct {
    pub const begin = "BEGIN IMMEDIATE";
    pub const commit = "COMMIT";
    pub const rollback = "ROLLBACK";
    /// the library's change counter: its self row's rev
    pub const self_rev = "SELECT rev FROM library WHERE is_self = 1";
    /// ?1 the rev
    pub const set_rev = "UPDATE library SET rev = ?1 WHERE is_self = 1";
    /// ?1 the rev, ?2 the writing device's uid
    pub const rev_writer = "INSERT INTO rev_writer (rev, device) VALUES (?1, " ++ idOf("device", 2) ++ ")";
    /// ?1 uid, ?2 kind, ?3 name, ?4 last_seen_ms
    pub const device = upsertText("device", &.{ "uid", "kind", "name", "last_seen_ms" }, &.{}, &.{"uid"}, false);
    /// `track_written`, in order
    pub const track = upsertText("track", &track_written, &.{}, &.{"uid"}, true);
    /// ?1 the track's uid, ?2 the rev
    pub const track_deleted = "UPDATE track SET deleted = 1, rev = ?2 WHERE uid = ?1 AND deleted = 0";
    /// ?1 the track's uid, ?2 kind, ?3 slot, ?4 frame, ?5 end_frame, ?6 swatch, ?7 colour,
    /// ?8 name, ?9 the rev
    pub const point = upsertText(
        "point",
        &.{ "track", "kind", "slot", "frame", "end_frame", "swatch", "colour", "name", "rev" },
        &.{.{ "track", idOf("track", 1) }},
        &.{ "track", "kind", "slot" },
        true,
    );
    /// ?1 the track's uid, ?2 kind, ?3 slot, ?4 the rev
    pub const point_cleared = "UPDATE point SET deleted = 1, rev = ?4 WHERE track = " ++ idOf("track", 1) ++ " AND kind = ?2 AND slot = ?3 AND deleted = 0";
    /// ?1 the track's uid, ?2 stem, ?3 the file's id, ?4 name, ?5 the rev
    pub const track_file = upsertText(
        "track_file",
        &.{ "track", "stem", "file", "name", "rev" },
        &.{.{ "track", idOf("track", 1) }},
        &.{ "track", "stem" },
        true,
    );
    /// ?1 the track's uid, ?2 stem, ?3 the rev
    pub const track_file_removed = "UPDATE track_file SET deleted = 1, rev = ?3 WHERE track = " ++ idOf("track", 1) ++ " AND stem = ?2 AND deleted = 0";
    /// ?1 the list's uid, ?2 position, ?3 the track's uid, ?4 added_ms, ?5 the rev
    pub const list_track = upsertText(
        "list_track",
        &.{ "list", "position", "track", "added_ms", "rev" },
        &.{ .{ "list", idOf("list", 1) }, .{ "track", idOf("track", 3) } },
        &.{ "list", "position" },
        true,
    );
    /// ?1 the list's uid, ?2 position, ?3 the rev
    pub const list_track_removed = "UPDATE list_track SET deleted = 1, rev = ?3 WHERE list = " ++ idOf("list", 1) ++ " AND position = ?2 AND deleted = 0";
    /// ?1 the track's uid, ?2 the tag's uid, ?3 the rev
    pub const track_tag = upsertText(
        "track_tag",
        &.{ "track", "tag", "rev" },
        &.{ .{ "track", idOf("track", 1) }, .{ "tag", idOf("tag", 2) } },
        &.{ "track", "tag" },
        true,
    );
    /// ?1 the track's uid, ?2 the tag's uid, ?3 the rev
    pub const track_tag_removed = "UPDATE track_tag SET deleted = 1, rev = ?3 WHERE track = " ++ idOf("track", 1) ++ " AND tag = " ++ idOf("tag", 2) ++ " AND deleted = 0";
    /// `session_written`, in order, the device by its uid
    pub const session = upsertText("session", &session_written, &.{.{ "device", idOf("device", 2) }}, &.{"uid"}, true);
    /// `play_written`, in order, the session and the track by their uids
    pub const play = upsertText("play", &play_written, &.{ .{ "session", idOf("session", 2) }, .{ "track", idOf("track", 3) } }, &.{"uid"}, false);
};

/// The whole set, prepared. A handle for each text; owned by the library that prepared
/// them, from open until close, used by one thread at a time.
pub const Statements = struct {
    /// [sort column][direction][range]; null where the range does not apply (no NULL range
    /// for a column that cannot be NULL)
    browse: [columns.len][2][3]?*sqlite.Statement,
    /// a typed prefix's bounded range, by the text column
    bounded: [text_columns]?*sqlite.Statement,
    write: [write_names.len]?*sqlite.Statement,

    pub const write_names = std.meta.declarations(writes);

    /// The handle of a write's text, by its name in `writes`.
    pub fn get(self: *const Statements, comptime name: []const u8) *sqlite.Statement {
        inline for (write_names, 0..) |d, i| {
            if (comptime std.mem.eql(u8, d, name)) return self.write[i].?;
        }
        @compileError("no write named " ++ name);
    }

    /// The handle of one range of one sort; null for `nulls` on a column that cannot be NULL.
    pub fn range(self: *const Statements, sort: enums.SortColumn, direction: Direction, r: Range) ?*sqlite.Statement {
        return self.browse[@backingInt(sort)][@backingInt(direction)][@backingInt(r)];
    }

    /// Prepare every text on `db`. On failure what was prepared is finalized and SQLite's
    /// last result code on `db` says why.
    pub fn prepare(self: *Statements, db: *sqlite.Db) sqlite.Error!void {
        self.* = .{ .browse = @splat(@splat(@splat(null))), .bounded = @splat(null), .write = @splat(null) };
        errdefer self.finalize();
        inline for (columns, 0..) |c, i| {
            inline for (.{ Direction.ascending, Direction.descending }) |d| {
                inline for (.{ Range.same, Range.after, Range.nulls }) |r| {
                    if (r != .nulls or c.nullable) {
                        self.browse[i][@backingInt(d)][@backingInt(r)] = try sqlite.prepare(db, browseText(c, d, r));
                    }
                }
            }
        }
        inline for (0..text_columns) |i| self.bounded[i] = try sqlite.prepare(db, boundedText(columns[i]));
        inline for (write_names, 0..) |d, i| self.write[i] = try sqlite.prepare(db, @field(writes, d));
    }

    /// Finalize every statement prepared. After it, no handle of the set is used.
    pub fn finalize(self: *Statements) void {
        for (&self.browse) |*by_direction| for (by_direction) |*by_range| for (by_range) |*s| {
            if (s.*) |statement| sqlite.finalize(statement);
            s.* = null;
        };
        for (&self.bounded) |*s| {
            if (s.*) |statement| sqlite.finalize(statement);
            s.* = null;
        }
        for (&self.write) |*s| {
            if (s.*) |statement| sqlite.finalize(statement);
            s.* = null;
        }
    }
};

const testing = std.testing;
const schema = @import("schema.zig");

fn withSchema() !*sqlite.Db {
    try sqlite.startForTests();
    const db = try sqlite.open(":memory:", sqlite.open_readwrite | sqlite.open_create);
    errdefer sqlite.close(db);
    try sqlite.execScript(db, schema.sql);
    return db;
}

/// Fails when the plan of `text` scans or builds a temporary B-tree, or, where `search` is
/// given, when no line of it ends so: the index and the range SQLite seeks.
fn expectPlan(db: *sqlite.Db, text: []const u8, search: ?[]const u8) !void {
    var buffer: [4096]u8 = undefined;
    const statement = try sqlite.prepare(db, try std.fmt.bufPrint(&buffer, "EXPLAIN QUERY PLAN {s}", .{text}));
    defer sqlite.finalize(statement);
    var searched = search == null;
    while (try sqlite.step(statement)) {
        const detail = sqlite.columnText(statement, 3);
        if (std.mem.indexOf(u8, detail, "SCAN") != null or std.mem.indexOf(u8, detail, "TEMP B-TREE") != null) {
            std.debug.print("{s}\n  plans: {s}\n", .{ text, detail });
            return error.TestUnexpectedResult;
        }
        if (search) |s| if (std.mem.endsWith(u8, detail, s)) {
            searched = true;
        };
    }
    if (!searched) {
        std.debug.print("{s}\n  does not search {s}\n", .{ text, search.? });
        return error.TestUnexpectedResult;
    }
}

test "every range of every sort, either way, and every typed prefix's bounded range: a search of its index, never a scan or a sort" {
    const db = try withSchema();
    defer sqlite.close(db);
    var search: [128]u8 = undefined;
    inline for (columns) |c| {
        inline for (.{ Direction.ascending, Direction.descending }) |d| {
            const cmp = if (d == .descending) "<" else ">";
            try expectPlan(db, browseText(c, d, .same), try std.fmt.bufPrint(&search, "USING INDEX {s} ({s}=? AND id{s}?)", .{ c.index, c.name, cmp }));
            try expectPlan(db, browseText(c, d, .after), try std.fmt.bufPrint(&search, "USING INDEX {s} ({s}{s}?)", .{ c.index, c.name, cmp }));
            if (c.nullable) {
                try expectPlan(db, browseText(c, d, .nulls), try std.fmt.bufPrint(&search, "USING INDEX {s} ({s}=? AND id{s}?)", .{ c.index, c.name, cmp }));
            }
        }
    }
    inline for (columns[0..text_columns]) |c| {
        try expectPlan(db, boundedText(c), try std.fmt.bufPrint(&search, "USING INDEX {s} ({s}>? AND {s}<?)", .{ c.index, c.name, c.name }));
    }
}

test "what a row works out is searched: its group, its notes, its waveform" {
    const db = try withSchema();
    defer sqlite.close(db);
    const text = browseText(columns[0], .ascending, .after);
    try expectPlan(db, text, "SEARCH v USING INDEX track_variation (variation_group=?)");
    try expectPlan(db, text, "SEARCH n USING INDEX note_target (target_kind=? AND target=?)");
    try expectPlan(db, text, "SEARCH w USING INTEGER PRIMARY KEY (rowid=?)");
    try expectPlan(db, text, "SEARCH g USING INDEX track_variation (variation_group=? AND variation_rank<?)");
}

test "every write is a search by its key or by a uid, never a scan" {
    const db = try withSchema();
    defer sqlite.close(db);
    inline for (Statements.write_names) |d| {
        const text = @field(writes, d);
        if (comptime !std.mem.startsWith(u8, text, "BEGIN") and !std.mem.eql(u8, text, "COMMIT") and !std.mem.eql(u8, text, "ROLLBACK")) {
            try expectPlan(db, text, null);
        }
    }
    try expectPlan(db, writes.self_rev, "USING INDEX library_self (is_self=?)");
    try expectPlan(db, writes.point_cleared, "USING PRIMARY KEY (track=? AND kind=? AND slot=?)");
    try expectPlan(db, writes.track_deleted, "USING INDEX sqlite_autoindex_track_1 (uid=?)");
}

test "the whole set prepares and is finalized" {
    const db = try withSchema();
    defer sqlite.close(db);
    var set: Statements = undefined;
    try set.prepare(db);
    set.finalize();
}
