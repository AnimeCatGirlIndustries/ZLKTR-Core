//! The write batch: one call, one transaction, at most `constants.schema.transaction_rows`
//! edits, all written or none. docs/spec/schema.md, The write batch; tables.md, Changes and
//! their writers.
//!
//! The batch takes the library's next rev, stamps it on every row it writes, sets the self
//! row's counter to it and writes one `rev_writer` row naming the device that committed.
//! An edit names rows by their uids, as sync does (sync-records.md, A row's key), so a batch
//! may add a track and its points together; each uid is one descent of its unique index.
//! Nothing is allocated: an edit's text is bound from the caller's memory, borrowed for the
//! call, and a track's four sort keys are folded into 256 bytes of the call's stack.
const std = @import("std");
const core = @import("zlktr_core");
const constants = core.constants;
const sortkey = core.sortkey;
const enums = core.model.enums;
const model = core.model.library;
const Uid = core.ids.Uid;
const Rev = core.ids.Rev;
const WallMs = core.units.WallMs;
const sqlite = @import("sqlite.zig");
const connection = @import("connection.zig");
const Library = @import("open.zig").Library;

const Error = connection.Error;

/// A row of this file, by its rowid: never leaves the file.
pub const RowId = i64;

/// One row written. A view: its text is borrowed from the caller for the call.
pub const Edit = union(enum) {
    /// A device this library has met, by its uid: what a batch's `device` names.
    device: struct { uid: Uid, kind: enums.DeviceKind, name: []const u8, last_seen_ms: ?WallMs },
    /// A track added or replaced whole, by its uid; its sort keys are folded from its text
    /// with the library's articles (`UnknownFold` where the library's fold is not this
    /// build's). A tombstone is brought back. `comment` is written as given.
    track: model.Track,
    /// A track's tombstone.
    track_deleted: Uid,
    /// A point set: its track's uid, kind and slot name it (tables.md, `point`).
    point: struct { track: Uid, point: model.Point },
    /// A point cleared: the slot's tombstone, where the slot holds a point.
    point_cleared: struct { track: Uid, kind: enums.PointKind, slot: u8 },
    /// Stem `stem` of a track is the file whose row id is `file`.
    track_file: struct { track: Uid, stem: u8, file: RowId, name: ?[]const u8 },
    track_file_removed: struct { track: Uid, stem: u8 },
    /// A list's row at `position` is the track.
    list_track: struct { list: Uid, position: u32, track: Uid, added_ms: ?WallMs },
    list_track_removed: struct { list: Uid, position: u32 },
    track_tag: struct { track: Uid, tag: Uid },
    track_tag_removed: struct { track: Uid, tag: Uid },
    /// A session begun or changed, by its uid.
    session: model.Session,
    /// A play begun or ended, by its uid.
    play: model.Play,
};

/// What a batch wrote: the rev its rows carry, and how many rows it changed (an edit that
/// found nothing to change, such as clearing an empty slot, changes none).
pub const Written = struct { rev: Rev, rows: u32 };

/// Write `edits` in one transaction, as the device `device` (its `device` row, which may
/// be an edit of the same batch). Refused as `BatchTooLarge` past
/// `constants.schema.transaction_rows` edits and `UnknownFold` for a track where the fold
/// is not known, before anything is written; any other failure rolls the whole batch back.
/// An empty batch writes nothing and answers the rev now.
///
/// Cost: per edit, one descent of the row's key (and of each uid it names) and the pages
/// of the indexes its row is in: a track is in thirteen. Then the self row and one
/// `rev_writer` row. On a drive it commits with `synchronous=FULL`.
pub fn write(library: *Library, device: Uid, edits: []const Edit) Error!Written {
    if (edits.len > constants.schema.transaction_rows) return error.BatchTooLarge;
    for (edits) |edit| if (edit == .track) {
        _ = try library.articles();
    };
    const db = library.connection.db;
    const s = &library.statements;
    if (edits.len == 0) return .{ .rev = try selfRev(library), .rows = 0 };

    try run(db, s.get("begin"));
    errdefer run(db, s.get("rollback")) catch {};
    const rev = try selfRev(library) + 1;
    var rows: u32 = 0;
    for (edits) |*edit| rows += try apply(library, edit, rev);
    const set_rev = s.get("set_rev");
    try bind(db, set_rev, 1, rev);
    try run(db, set_rev);
    const writer = s.get("rev_writer");
    try bind(db, writer, 1, rev);
    try bind(db, writer, 2, device);
    try run(db, writer);
    try run(db, s.get("commit"));
    return .{ .rev = rev, .rows = rows };
}

fn selfRev(library: *Library) Error!Rev {
    const db = library.connection.db;
    const statement = library.statements.get("self_rev");
    defer sqlite.reset(statement);
    const has_row = sqlite.step(statement) catch return connection.errorOf(sqlite.code(db));
    if (!has_row) return error.Unreadable;
    return std.math.cast(Rev, sqlite.columnInt(statement, 0)) orelse error.Unreadable;
}

/// Step a statement that gives no rows, and reset it.
fn run(db: *sqlite.Db, statement: *sqlite.Statement) Error!void {
    defer sqlite.reset(statement);
    _ = sqlite.step(statement) catch return connection.errorOf(sqlite.code(db));
}

/// Bind one value of an edit: an integer of any width, a uid, a time, an enum, a bool, an
/// optional of one (NULL for null), or text.
fn bind(db: *sqlite.Db, statement: *sqlite.Statement, index: u31, value: anytype) Error!void {
    const T = @TypeOf(value);
    const result = switch (@typeInfo(T)) {
        .optional => if (value) |v| return bind(db, statement, index, v) else sqlite.bindNull(statement, index),
        .bool => sqlite.bindInt(statement, index, @intFromBool(value)),
        .int, .comptime_int => sqlite.bindInt(statement, index, std.math.cast(i64, value) orelse return error.Rejected),
        .@"enum" => switch (T) {
            Uid => sqlite.bindInt(statement, index, @bitCast(value.value())),
            WallMs, core.units.SessionMs, core.units.Colour => sqlite.bindInt(statement, index, value.value()),
            else => sqlite.bindInt(statement, index, @backingInt(value)),
        },
        .pointer => sqlite.bindText(statement, index, value),
        else => @compileError("no binding for " ++ @typeName(T)),
    };
    result catch return connection.errorOf(sqlite.code(db));
}

/// Bind `values` to ?1, ?2, ... in order.
fn bindAll(db: *sqlite.Db, statement: *sqlite.Statement, values: anytype) Error!void {
    inline for (values, 1..) |value, i| try bind(db, statement, i, value);
}

/// Write one edit at `rev`: the rows it changed.
fn apply(library: *Library, edit: *const Edit, rev: Rev) Error!u32 {
    const db = library.connection.db;
    const s = &library.statements;
    const statement = switch (edit.*) {
        .device => |d| blk: {
            const st = s.get("device");
            try bindAll(db, st, .{ d.uid, d.kind, d.name, d.last_seen_ms });
            break :blk st;
        },
        .track => |*t| return writeTrack(library, t, rev),
        .track_deleted => |uid| blk: {
            const st = s.get("track_deleted");
            try bindAll(db, st, .{ uid, rev });
            break :blk st;
        },
        .point => |p| blk: {
            const st = s.get("point");
            const q = p.point;
            try bindAll(db, st, .{ p.track, q.kind, q.slot, q.frame, q.end_frame, q.swatch, q.colour, q.name, rev });
            break :blk st;
        },
        .point_cleared => |p| blk: {
            const st = s.get("point_cleared");
            try bindAll(db, st, .{ p.track, p.kind, p.slot, rev });
            break :blk st;
        },
        .track_file => |f| blk: {
            const st = s.get("track_file");
            try bindAll(db, st, .{ f.track, f.stem, f.file, f.name, rev });
            break :blk st;
        },
        .track_file_removed => |f| blk: {
            const st = s.get("track_file_removed");
            try bindAll(db, st, .{ f.track, f.stem, rev });
            break :blk st;
        },
        .list_track => |l| blk: {
            const st = s.get("list_track");
            try bindAll(db, st, .{ l.list, l.position, l.track, l.added_ms, rev });
            break :blk st;
        },
        .list_track_removed => |l| blk: {
            const st = s.get("list_track_removed");
            try bindAll(db, st, .{ l.list, l.position, rev });
            break :blk st;
        },
        .track_tag => |t| blk: {
            const st = s.get("track_tag");
            try bindAll(db, st, .{ t.track, t.tag, rev });
            break :blk st;
        },
        .track_tag_removed => |t| blk: {
            const st = s.get("track_tag_removed");
            try bindAll(db, st, .{ t.track, t.tag, rev });
            break :blk st;
        },
        .session => |x| blk: {
            const st = s.get("session");
            try bindAll(db, st, .{ x.uid, x.device, x.name, x.started_ms, x.length_ms, rev });
            break :blk st;
        },
        .play => |p| blk: {
            const st = s.get("play");
            try bindAll(db, st, .{
                p.uid,      p.session,     p.track,      p.deck,     p.loaded_at_ms,    p.started_at_ms, p.ended_at_ms, p.played_ms,
                p.heard_ms, p.heard_basis, p.from_frame, p.to_frame, p.tempo_micro_bpm, p.key_shift,     p.counted,     rev,
            });
            break :blk st;
        },
    };
    try run(db, statement);
    return sqlite.changes(db);
}

fn foldKey(text: []const u8, articles: *const sortkey.Articles, out: *[sortkey.max_bytes]u8) Error![]u8 {
    return sortkey.key(text, articles, out) catch error.InvalidText;
}

fn writeTrack(library: *Library, t: *const model.Track, rev: Rev) Error!u32 {
    const db = library.connection.db;
    const articles = try library.articles();
    var keys: [4][sortkey.max_bytes]u8 = undefined;
    const title = try foldKey(t.title, articles, &keys[0]);
    const artist = try foldKey(t.artist, articles, &keys[1]);
    const album = try foldKey(t.album, articles, &keys[2]);
    const genre = try foldKey(t.genre, articles, &keys[3]);
    const st = library.statements.get("track");
    try bindAll(db, st, .{
        t.uid,             t.kind,           t.title,           title,            t.artist,           artist,
        t.album,           album,            t.genre,           genre,            t.label,            t.remixer,
        t.comment,         t.year,           t.tempo_micro_bpm, t.key,            t.gain_mdb,         t.frames,
        t.rate_hz,         t.colour,         t.rating,          t.added_ms,       t.content,          t.quality,
        t.variation_group, t.variation_kind, t.variation_label, t.variation_rank, t.variation_pinned, t.play_count,
        t.last_played_rev, t.last_played_ms, t.rotation,        rev,
    });
    // the keys are blobs: compared as bytes, and the empty text's key is not UTF-8
    inline for (.{ 4, 6, 8, 10 }, .{ title, artist, album, genre }) |index, k| {
        sqlite.bindBlob(st, index, k) catch return connection.errorOf(sqlite.code(db));
    }
    try run(db, st);
    return sqlite.changes(db);
}

// --- Tests -----------------------------------------------------------------------------------

const testing = std.testing;

/// A library made in the test's directory, opened in `library`. The caller closes it.
pub fn testLibrary(tmp: *const testing.TmpDir, library: *Library) !void {
    try sqlite.startForTests();
    var buffer: [256]u8 = undefined;
    const path = try connection.testPath(tmp, "library.db", &buffer);
    const made = try connection.create(path, null, .{ .drive = connection.test_drive }, connection.test_identity);
    library.open(made) catch |err| {
        made.close();
        return err;
    };
}

pub const test_device: Uid = .from(0xDEC);

/// A track with every column but its uid and text at its default.
pub fn testTrack(uid: u64, title: []const u8) model.Track {
    return .{
        .uid = .from(uid),
        .kind = .stem_set,
        .title = title,
        .artist = "",
        .album = "",
        .genre = "",
        .label = "",
        .remixer = "",
        .comment = "",
        .year = null,
        .tempo_micro_bpm = null,
        .key = null,
        .gain_mdb = null,
        .frames = 1000,
        .rate_hz = 44_100,
        .colour = null,
        .rating = .unrated,
        .added_ms = null,
        .content = .unknown,
        .quality = 0,
        .variation_group = null,
        .variation_kind = .original,
        .variation_label = null,
        .variation_rank = 0,
        .variation_pinned = false,
        .play_count = 0,
        .last_played_rev = null,
        .last_played_ms = null,
        .rotation = .cold,
    };
}

pub const device_edit: Edit = .{ .device = .{ .uid = test_device, .kind = .xdj_xz, .name = "deck", .last_seen_ms = null } };

fn queryInt(library: *Library, sql: []const u8) !i64 {
    const statement = try sqlite.prepare(library.connection.db, sql);
    defer sqlite.finalize(statement);
    try testing.expect(try sqlite.step(statement));
    return sqlite.columnInt(statement, 0);
}

test "a batch takes the next rev, stamps it on its rows, and names its writer in one rev_writer row" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var library: Library = undefined;
    try testLibrary(&tmp, &library);
    defer library.close();

    var track = testTrack(7, "The Prodigy");
    track.artist = "Björk";
    const first = try write(&library, test_device, &.{
        device_edit,
        .{ .track = track },
        .{ .point = .{ .track = .from(7), .point = .{ .kind = .hot_cue, .slot = 2, .frame = 500, .end_frame = null, .swatch = 3, .colour = null, .name = "drop" } } },
    });
    try testing.expectEqual(@as(Rev, 1), first.rev);
    try testing.expectEqual(@as(u32, 3), first.rows);
    try testing.expectEqual(@as(i64, 1), try queryInt(&library, "SELECT rev FROM library WHERE is_self = 1"));
    try testing.expectEqual(@as(i64, 1), try queryInt(&library, "SELECT rev FROM track WHERE uid = 7"));
    try testing.expectEqual(@as(i64, 1), try queryInt(&library, "SELECT rev FROM point WHERE slot = 2"));
    try testing.expectEqual(@as(i64, 1), try queryInt(&library, "SELECT count(*) FROM rev_writer WHERE rev = 1 AND device = (SELECT id FROM device WHERE uid = 3564)"));
    // the keys folded with the library's articles: "the" dropped, the accent folded
    try testing.expectEqual(@as(i64, 1), try queryInt(&library, "SELECT title_key = CAST('prodigy' AS BLOB) AND artist_key = CAST('bjork' AS BLOB) FROM track WHERE uid = 7"));

    // the point moved, then cleared; clearing it again changes nothing
    const second = try write(&library, test_device, &.{
        .{ .point = .{ .track = .from(7), .point = .{ .kind = .hot_cue, .slot = 2, .frame = 600, .end_frame = null, .swatch = null, .colour = null, .name = null } } },
    });
    try testing.expectEqual(@as(Rev, 2), second.rev);
    try testing.expectEqual(@as(i64, 600), try queryInt(&library, "SELECT frame FROM point WHERE slot = 2"));
    const third = try write(&library, test_device, &.{.{ .point_cleared = .{ .track = .from(7), .kind = .hot_cue, .slot = 2 } }});
    try testing.expectEqual(@as(u32, 1), third.rows);
    try testing.expectEqual(@as(i64, 1), try queryInt(&library, "SELECT deleted FROM point WHERE slot = 2"));
    try testing.expectEqual(@as(i64, 3), try queryInt(&library, "SELECT rev FROM point WHERE slot = 2"));
    const again = try write(&library, test_device, &.{.{ .point_cleared = .{ .track = .from(7), .kind = .hot_cue, .slot = 2 } }});
    try testing.expectEqual(@as(u32, 0), again.rows);
    try testing.expectEqual(@as(i64, 4), try queryInt(&library, "SELECT count(*) FROM rev_writer"));
    // an empty batch writes nothing and says the rev
    const empty = try write(&library, test_device, &.{});
    try testing.expectEqual(Written{ .rev = 4, .rows = 0 }, empty);
}

test "a track's files, lists and tags, set and removed, each a tombstone with its rev" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var library: Library = undefined;
    try testLibrary(&tmp, &library);
    defer library.close();
    const db = library.connection.db;
    try sqlite.exec(db, "INSERT INTO root (id, uid, path) VALUES (1, 70, '')");
    try sqlite.exec(db,
        \\INSERT INTO file (id, audio_key, root, path, size_bytes, mtime_ms, container, encoding,
        \\ rate_hz, channels, depth_bits, frames, region_offset, region_bytes, rev)
        \\ VALUES (5, 1, 1, 'a.wav', 1, 0, 0, 0, 44100, 2, 16, 1000, 44, 4000, 0)
    );
    try sqlite.exec(db, "INSERT INTO list (uid, kind, name, position, rev) VALUES (80, 1, 'Warmup', 0, 0)");
    try sqlite.exec(db, "INSERT INTO tag (uid, name, rev) VALUES (90, 'dub', 0)");
    _ = try write(&library, test_device, &.{
        device_edit,
        .{ .track = testTrack(7, "Sirens") },
        .{ .track_file = .{ .track = .from(7), .stem = 0, .file = 5, .name = null } },
        .{ .list_track = .{ .list = .from(80), .position = constants.schema.list_position_step, .track = .from(7), .added_ms = null } },
        .{ .track_tag = .{ .track = .from(7), .tag = .from(90) } },
    });
    try testing.expectEqual(@as(i64, 3), try queryInt(&library, "SELECT (SELECT count(*) FROM track_file WHERE rev = 1) + (SELECT count(*) FROM list_track WHERE rev = 1) + (SELECT count(*) FROM track_tag WHERE rev = 1)"));
    const removed = try write(&library, test_device, &.{
        .{ .track_file_removed = .{ .track = .from(7), .stem = 0 } },
        .{ .list_track_removed = .{ .list = .from(80), .position = constants.schema.list_position_step } },
        .{ .track_tag_removed = .{ .track = .from(7), .tag = .from(90) } },
        .{ .track_deleted = .from(7) },
    });
    try testing.expectEqual(Written{ .rev = 2, .rows = 4 }, removed);
    try testing.expectEqual(@as(i64, 4), try queryInt(&library, "SELECT (SELECT deleted FROM track_file) + (SELECT deleted FROM list_track) + (SELECT deleted FROM track_tag) + (SELECT deleted FROM track)"));
    // a track written again is brought back from its tombstone
    _ = try write(&library, test_device, &.{.{ .track = testTrack(7, "Sirens") }});
    try testing.expectEqual(@as(i64, 0), try queryInt(&library, "SELECT deleted FROM track"));
}

test "a session and its plays, begun and ended, by their uids" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var library: Library = undefined;
    try testLibrary(&tmp, &library);
    defer library.close();
    const session: model.Session = .{ .uid = .from(40), .device = test_device, .name = "", .started_ms = null, .length_ms = null };
    var play: model.Play = .{
        .uid = .from(41),
        .session = .from(40),
        .track = .from(7),
        .deck = 1,
        .loaded_at_ms = .from(1000),
        .started_at_ms = null,
        .ended_at_ms = null,
        .played_ms = 0,
        .heard_ms = null,
        .heard_basis = .none,
        .from_frame = null,
        .to_frame = null,
        .tempo_micro_bpm = null,
        .key_shift = -1,
        .counted = false,
    };
    _ = try write(&library, test_device, &.{ device_edit, .{ .track = testTrack(7, "Sirens") }, .{ .session = session }, .{ .play = play } });
    play.ended_at_ms = .from(90_000);
    play.played_ms = 80_000;
    play.counted = true;
    _ = try write(&library, test_device, &.{.{ .play = play }});
    try testing.expectEqual(@as(i64, 80_000), try queryInt(&library, "SELECT played_ms FROM play WHERE uid = 41 AND counted = 1 AND key_shift = -1 AND rev = 2"));
    try testing.expectEqual(@as(i64, 1), try queryInt(&library, "SELECT count(*) FROM play"));
    try testing.expectEqual(@as(i64, 1), try queryInt(&library, "SELECT count(*) FROM session WHERE device = (SELECT id FROM device WHERE uid = 3564)"));
}

test "past the cap, a refusal by name and nothing written; a row the schema refuses rolls the whole batch back" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var library: Library = undefined;
    try testLibrary(&tmp, &library);
    defer library.close();
    var many: [constants.schema.transaction_rows + 1]Edit = @splat(device_edit);
    try testing.expectError(error.BatchTooLarge, write(&library, test_device, &many));
    try testing.expectEqual(core.Refusal.batch_too_large, connection.refusal(error.BatchTooLarge));
    // at the cap it is taken
    _ = try write(&library, test_device, many[0..constants.schema.transaction_rows]);
    try testing.expectEqual(@as(i64, 1), try queryInt(&library, "SELECT rev FROM library WHERE is_self = 1"));

    // a point on a track the library has not: nothing of the batch is written
    try testing.expectError(error.Rejected, write(&library, test_device, &.{
        .{ .track = testTrack(8, "Kept out") },
        .{ .point = .{ .track = .from(999), .point = .{ .kind = .cue, .slot = 0, .frame = 0, .end_frame = null, .swatch = null, .colour = null, .name = null } } },
    }));
    try testing.expectEqual(@as(i64, 0), try queryInt(&library, "SELECT count(*) FROM track"));
    try testing.expectEqual(@as(i64, 1), try queryInt(&library, "SELECT rev FROM library WHERE is_self = 1"));
    // a writer the library has not met
    try testing.expectError(error.Rejected, write(&library, .from(12345), &.{.{ .track = testTrack(8, "Kept out") }}));
    // a stem past the schema's range
    try testing.expectError(error.Rejected, write(&library, test_device, &.{
        .{ .track = testTrack(8, "Kept out") },
        .{ .track_file = .{ .track = .from(8), .stem = constants.stems.max, .file = 1, .name = null } },
    }));
    try testing.expectEqual(core.Refusal.invalid_row, connection.refusal(error.Rejected));
    // text that is not UTF-8 cannot be folded
    try testing.expectError(error.InvalidText, write(&library, test_device, &.{.{ .track = testTrack(9, "\xc3") }}));
    // and the library is still written after each refusal
    _ = try write(&library, test_device, &.{.{ .track = testTrack(8, "Taken") }});
    try testing.expectEqual(@as(i64, 2), try queryInt(&library, "SELECT rev FROM library WHERE is_self = 1"));
}

test "a library whose fold is not this build's takes no track, and takes the rest" {
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var library: Library = undefined;
    try testLibrary(&tmp, &library);
    defer library.close();
    library.fold = .unknown;
    try testing.expectError(error.UnknownFold, write(&library, test_device, &.{.{ .track = testTrack(7, "Sirens") }}));
    _ = try write(&library, test_device, &.{device_edit});
}
