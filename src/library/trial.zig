//! What a trial library's database holds and how it is asked: folders, files, the tracks that
//! changed since the store in use was written, and which store that is. docs/spec/schema.md,
//! "The trial".
//!
//! Used from one thread at a time, as its connection is. A text or a path that is given back is
//! SQLite's, until the next call on the library.
const std = @import("std");
const core = @import("zlktr_core");
const connection = @import("connection.zig");
const sqlite = @import("sqlite.zig");
const ids = core.ids;
const store = core.store;
const tags = core.tags;

pub const Error = connection.Error || error{
    /// A track that no store can have: a text that is not UTF-8, or a path that is not
    /// `files.wellFormed` or is the folder itself.
    InvalidRow,
};

/// The number of the folder that is the drive a library is on.
pub const drive_root = 0;

pub const Root = struct {
    id: u32,
    uid: ids.Uid,
    /// On the computer; empty for the drive.
    path: []const u8,
    /// What it is served under.
    name: []const u8,
};

/// What a scan asks of a file that it meets.
pub const File = struct {
    file_bytes: u64,
    stamp: u32,
    reader: u32,
    audio_key: ?ids.AudioKey,
    track: ids.Uid,
};

/// The store that a library is read from: its number, and what its bytes must be.
pub const InUse = struct {
    store: u32,
    store_bytes: u64,
    store_hash: u64,
};

/// A track that changed since the store in use was written.
pub const Pending = struct {
    number: u64,
    track: ids.Uid,
    /// The track whole, null for one that is gone.
    row: ?store.Row,
};

const Sql = enum {
    begin,
    commit,
    rollback,
    roots,
    root_add,
    root_remove,
    file,
    file_move,
    file_put,
    file_of,
    file_remove,
    root_tracks,
    root_files_remove,
    pending_put,
    pending_gone,
    pending_next,
    pending_of,
    pending_last,
    pending_done,
    in_use,
    name,
    small,
    small_name,

    fn text(self: Sql) []const u8 {
        return switch (self) {
            .begin => "BEGIN IMMEDIATE",
            .commit => "COMMIT",
            .rollback => "ROLLBACK",
            .roots => "SELECT id, uid, path, name FROM root WHERE id > ?1 ORDER BY id LIMIT 1",
            .root_add => "INSERT INTO root (id, uid, path, name) VALUES (?1, ?2, ?3, ?4)",
            .root_remove => "DELETE FROM root WHERE id = ?1",
            .file => "SELECT file_bytes, stamp, reader, audio_key, track FROM file WHERE root = ?1 AND path = ?2",
            .file_move => "DELETE FROM file WHERE track = ?1 AND NOT (root = ?2 AND path = ?3)",
            .file_put => "INSERT INTO file (root, path, file_bytes, stamp, reader, audio_key, track) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)" ++
                " ON CONFLICT (root, path) DO UPDATE SET file_bytes = ?3, stamp = ?4, reader = ?5, audio_key = ?6, track = ?7",
            .file_of => "SELECT root, path FROM file WHERE track = ?1",
            .file_remove => "DELETE FROM file WHERE root = ?1 AND path = ?2 RETURNING track",
            .root_tracks => "SELECT id, track FROM file WHERE root = ?1 AND id > ?2 ORDER BY id LIMIT 1",
            .root_files_remove => "DELETE FROM file WHERE root = ?1",
            // a track's older change goes, and the new one gets a number of its own, so a
            // store that was begun between the two does not take it for written
            .pending_put => "INSERT OR REPLACE INTO pending (track, gone, " ++ columns ++ ") VALUES (?1, 0" ++ holes ++ ")",
            .pending_gone => "INSERT OR REPLACE INTO pending (track, gone) VALUES (?1, 1)",
            .pending_next => "SELECT number, track, gone, " ++ columns ++ " FROM pending WHERE number > ?1 ORDER BY number LIMIT 1",
            .pending_of => "SELECT number, track, gone, " ++ columns ++ " FROM pending WHERE track = ?1",
            .pending_last => "SELECT max(number) FROM pending",
            .pending_done => "DELETE FROM pending WHERE number <= ?1",
            .in_use => "SELECT store, store_bytes, store_hash FROM library",
            .name => "UPDATE library SET store = ?1, store_bytes = ?2, store_hash = ?3",
            .small => "SELECT small FROM library",
            .small_name => "UPDATE library SET small = ?1",
        };
    }
};

/// A pending row's columns behind `gone`, in the order that `bindRow` and `rowAt` have them.
const Field = enum { root, path, file_bytes, stamp, refusal, audio_key, rate_hz, frames, skip, format, bits, title, artist, album, genre, label, remixer, comment, year, key, producer, tempo_micro_bpm, rating, small, whole, rows };
const fields = std.enums.values(Field);

const columns = text: {
    var all: []const u8 = "";
    for (fields, 0..) |field, i| all = all ++ (if (i == 0) "" else ", ") ++ @tagName(field);
    break :text all;
};
const holes = text: {
    var all: []const u8 = "";
    for (0..fields.len) |i| all = all ++ std.fmt.comptimePrint(", ?{d}", .{i + 2});
    break :text all;
};

/// SQLite's numbers are signed, and 64 bits are kept in them as they are.
fn signed(value: u64) i64 {
    return @bitCast(value);
}

pub const Library = struct {
    db: *sqlite.Db,
    statements: std.enums.EnumArray(Sql, *sqlite.Statement),

    /// Over a connection that stays the caller's: it is closed after this.
    pub fn open(over: connection.Connection) Error!Library {
        var self: Library = .{ .db = over.db, .statements = undefined };
        var made: usize = 0;
        errdefer for (std.enums.values(Sql)[0..made]) |sql| sqlite.finalize(self.statements.get(sql));
        for (std.enums.values(Sql)) |sql| {
            self.statements.set(sql, sqlite.prepare(self.db, sql.text()) catch return connection.errorOf(sqlite.code(self.db)));
            made += 1;
        }
        return self;
    }

    pub fn close(self: *Library) void {
        for (self.statements.values) |statement| sqlite.finalize(statement);
        self.* = undefined;
    }

    pub const Kind = enum { drive, local };

    /// The one row of a library just made, and for a drive's its one folder.
    pub fn found(over: connection.Connection, its: ids.Uid, kind: Kind) Error!void {
        var text: [200]u8 = undefined;
        sqlite.execScript(over.db, std.mem.printSentinel(&text, "INSERT INTO library (id, uid) VALUES (1, {d});{s}", .{
            signed(its.value()),
            if (kind == .drive) std.fmt.comptimePrint("INSERT INTO root (id, uid, path, name) SELECT {d}, uid, x'', '' FROM library;", .{drive_root}) else "",
        }, 0) catch unreachable) catch return connection.errorOf(sqlite.code(over.db));
    }

    pub fn uid(self: *Library) Error!ids.Uid {
        const statement = sqlite.prepare(self.db, "SELECT uid FROM library") catch return self.failed();
        defer sqlite.finalize(statement);
        if (!(sqlite.step(statement) catch return self.failed())) return error.Unreadable;
        return .from(@bitCast(sqlite.columnInt(statement, 0)));
    }

    /// What follows is kept together or not at all, and is on the disk once `commit` is back.
    pub fn begin(self: *Library) Error!void {
        try self.run(.begin, .{});
    }
    pub fn commit(self: *Library) Error!void {
        try self.run(.commit, .{});
    }
    pub fn rollback(self: *Library) void {
        self.run(.rollback, .{}) catch {};
    }

    // --- Folders

    pub fn addRoot(self: *Library, root: Root) Error!void {
        try self.run(.root_add, .{ @as(i64, root.id), signed(root.uid.value()), Blob{ .bytes = root.path }, Text{ .bytes = root.name } });
    }

    /// The folder after number `after`, null behind the last. Give null for the first.
    pub fn nextRoot(self: *Library, after: ?u32) Error!?Root {
        const s = try self.ask(.roots, .{if (after) |id| @as(i64, id) else -1}) orelse return null;
        return .{
            .id = try number(u32, s, 0),
            .uid = .from(@bitCast(sqlite.columnInt(s, 1))),
            .path = sqlite.columnBlob(s, 2),
            .name = sqlite.columnText(s, 3),
        };
    }

    /// Takes a folder out, its files and their tracks with it. Inside `begin` and `commit`.
    pub fn removeRoot(self: *Library, id: u32) Error!void {
        var after: i64 = 0;
        while (try self.ask(.root_tracks, .{ @as(i64, id), after })) |s| {
            after = sqlite.columnInt(s, 0);
            try self.run(.pending_gone, .{sqlite.columnInt(s, 1)});
        }
        try self.run(.root_files_remove, .{@as(i64, id)});
        try self.run(.root_remove, .{@as(i64, id)});
    }

    // --- Files

    /// What is known of the file there, null for one that is not in the library.
    pub fn file(self: *Library, root: u32, path: []const u8) Error!?File {
        const s = try self.ask(.file, .{ @as(i64, root), Blob{ .bytes = path } }) orelse return null;
        return .{
            .file_bytes = try number(u64, s, 0),
            .stamp = try number(u32, s, 1),
            .reader = try number(u32, s, 2),
            .audio_key = if (sqlite.columnIsNull(s, 3)) null else .from(@bitCast(sqlite.columnInt(s, 3))),
            .track = .from(@bitCast(sqlite.columnInt(s, 4))),
        };
    }

    /// Takes in what was read of a file, as `row` says it and as the number `reader` read it.
    /// A track that was at another path has moved. Another track that was at this path is gone.
    /// Inside `begin` and `commit`.
    pub fn put(self: *Library, row: *const store.Row, reader: u32) Error!void {
        const root: i64 = row.root;
        const path: Blob = .{ .bytes = row.path };
        const track = signed(row.uid.value());
        if (try self.file(row.root, row.path)) |was| if (was.track != row.uid) try self.run(.pending_gone, .{signed(was.track.value())});
        try self.run(.file_move, .{ track, root, path });
        try self.run(.file_put, .{ root, path, signed(row.file_bytes), @as(i64, row.stamp), @as(i64, reader), if (row.audio) |audio| signed(audio.key.value()) else null, track });
        try self.change(row);
    }

    /// The track as it now is, where only what is kept beside its file changed, as its pictures'
    /// places. Inside `begin` and `commit`.
    pub fn change(self: *Library, row: *const store.Row) Error!void {
        if (row.path.len == 0 or !core.files.op.wellFormed(row.path)) return error.InvalidRow;
        for (row.texts.values) |text| if (!std.unicode.utf8ValidateSlice(text)) return error.InvalidRow;
        const s = self.statements.get(.pending_put);
        sqlite.reset(s);
        defer sqlite.reset(s);
        sqlite.clear(s);
        try self.bind(s, 1, signed(row.uid.value()));
        for (fields, 2..) |field, i| try self.bindField(s, @intCast(i), row, field);
        if (sqlite.step(s) catch return self.failed()) return error.Unreadable;
    }

    /// The file is not there any more, nor its track. Whose it was, null where there was none.
    /// Inside `begin` and `commit`.
    pub fn remove(self: *Library, root: u32, path: []const u8) Error!?ids.Uid {
        const s = try self.ask(.file_remove, .{ @as(i64, root), Blob{ .bytes = path } }) orelse return null;
        const track = sqlite.columnInt(s, 0);
        // the statement ends before the next one writes
        if (sqlite.step(s) catch return self.failed()) return error.Unreadable;
        try self.run(.pending_gone, .{track});
        return .from(@bitCast(track));
    }

    // --- What the store in use has not

    /// The change after number `after`, null behind the last.
    pub fn nextPending(self: *Library, after: u64) Error!?Pending {
        return try pendingAt(try self.ask(.pending_next, .{signed(after)}) orelse return null);
    }

    /// What changed of one track, null where the store in use has it as it is.
    pub fn pendingOf(self: *Library, track: ids.Uid) Error!?Pending {
        return try pendingAt(try self.ask(.pending_of, .{signed(track.value())}) orelse return null);
    }

    /// The number of the last change, 0 where there is none.
    pub fn lastPending(self: *Library) Error!u64 {
        const s = try self.ask(.pending_last, .{}) orelse return 0;
        return number(u64, s, 0);
    }

    pub fn inUse(self: *Library) Error!?InUse {
        const s = try self.ask(.in_use, .{}) orelse return error.Unreadable;
        if (sqlite.columnIsNull(s, 0)) return null;
        return .{
            .store = try number(u32, s, 0),
            .store_bytes = try number(u64, s, 1),
            .store_hash = @bitCast(sqlite.columnInt(s, 2)),
        };
    }

    /// Names the store that was written with every change up to number `through` in it: from
    /// here on it is the one in use, and those are no longer pending. In one transaction of its own.
    pub fn use(self: *Library, written: InUse, through: u64) Error!void {
        try self.begin();
        errdefer self.rollback();
        try self.run(.name, .{ @as(i64, written.store), signed(written.store_bytes), signed(written.store_hash) });
        try self.run(.pending_done, .{signed(through)});
        try self.commit();
    }

    /// The number of the small waveforms' file, null while there is none.
    pub fn small(self: *Library) Error!?u32 {
        const s = try self.ask(.small, .{}) orelse return error.Unreadable;
        return if (sqlite.columnIsNull(s, 0)) null else try number(u32, s, 0);
    }

    /// Names the small waveforms' file.
    pub fn useSmall(self: *Library, its: u32) Error!void {
        try self.run(.small_name, .{@as(i64, its)});
    }

    // --- The statements

    fn failed(self: *const Library) Error {
        return connection.errorOf(sqlite.code(self.db));
    }

    /// Runs one that gives no row that is wanted.
    fn run(self: *Library, sql: Sql, values: anytype) Error!void {
        _ = try self.ask(sql, values);
        sqlite.reset(self.statements.get(sql));
    }

    /// Runs one to its first row, null where it has none. The row stays until the statement is
    /// run again.
    fn ask(self: *Library, sql: Sql, values: anytype) Error!?*sqlite.Statement {
        const s = self.statements.get(sql);
        sqlite.reset(s);
        sqlite.clear(s);
        inline for (values, 1..) |value, i| try self.bind(s, i, value);
        if (sqlite.step(s) catch {
            const is = self.failed();
            sqlite.reset(s);
            return is;
        }) return s;
        sqlite.reset(s);
        return null;
    }

    const Text = struct { bytes: []const u8 };
    const Blob = struct { bytes: []const u8 };

    fn bind(self: *const Library, s: *sqlite.Statement, i: u31, value: anytype) Error!void {
        (switch (@TypeOf(value)) {
            Text => sqlite.bindText(s, i, value.bytes),
            Blob => sqlite.bindBlob(s, i, value.bytes),
            ?i64 => if (value) |n| sqlite.bindInt(s, i, n) else {},
            else => sqlite.bindInt(s, i, value),
        }) catch return self.failed();
    }

    fn bindField(self: *const Library, s: *sqlite.Statement, i: u31, row: *const store.Row, field: Field) Error!void {
        const value: ?i64 = switch (field) {
            .path => return self.bind(s, i, Blob{ .bytes = row.path }),
            .refusal => return if (row.refusal) |word| self.bind(s, i, Text{ .bytes = word }),
            .format => return if (row.audio) |audio| self.bind(s, i, Text{ .bytes = audio.format }),
            .title, .artist, .album, .genre, .label, .remixer, .comment, .year, .key, .producer => {
                const text = row.texts.get(textOf(field));
                return if (text.len != 0) self.bind(s, i, Text{ .bytes = text });
            },
            .root => row.root,
            .file_bytes => signed(row.file_bytes),
            .stamp => row.stamp,
            .audio_key => if (row.audio) |audio| signed(audio.key.value()) else null,
            .rate_hz => if (row.audio) |audio| audio.rate_hz else null,
            .frames => if (row.audio) |audio| signed(audio.frames) else null,
            .skip => if (row.audio) |audio| audio.skip else null,
            .bits => if (row.audio) |audio| audio.bits orelse return else null,
            .tempo_micro_bpm => if (row.tempo) |tempo| tempo else null,
            .rating => if (row.rating) |stars| stars else null,
            .small => if (row.small) |place| place else null,
            .whole => if (row.whole) |place| signed(place.value()) else null,
            .rows => if (row.rows) |place| signed(place.value()) else null,
        };
        return self.bind(s, i, value);
    }
};

fn textOf(field: Field) tags.Field {
    return std.meta.stringToEnum(tags.Field, @tagName(field)).?;
}

/// A column's number, which a damaged file may have out of its bounds.
fn number(comptime T: type, s: *sqlite.Statement, column: u31) Error!T {
    const value = sqlite.columnInt(s, column);
    if (T == u64) return @bitCast(value);
    return std.math.cast(T, value) orelse error.Unreadable;
}

fn pendingAt(s: *sqlite.Statement) Error!Pending {
    return .{
        .number = try number(u64, s, 0),
        .track = .from(@bitCast(sqlite.columnInt(s, 1))),
        .row = if (sqlite.columnInt(s, 2) != 0) null else try rowAt(s),
    };
}

fn rowAt(s: *sqlite.Statement) Error!store.Row {
    const Of = struct {
        s: *sqlite.Statement,
        fn at(field: Field) u31 {
            return 3 + @as(u31, @backingInt(field));
        }
        fn get(of: @This(), comptime T: type, field: Field) Error!?T {
            return if (sqlite.columnIsNull(of.s, at(field))) null else try number(T, of.s, at(field));
        }
        fn place(of: @This(), field: Field) Error!?store.PackPlace {
            return store.PackPlace.from(try of.get(u64, field) orelse return null) orelse error.Unreadable;
        }
    };
    const of: Of = .{ .s = s };
    var row: store.Row = .{
        .uid = .from(@bitCast(sqlite.columnInt(s, 1))),
        .root = try of.get(u32, .root) orelse return error.Unreadable,
        .path = sqlite.columnBlob(s, Of.at(.path)),
        .file_bytes = try of.get(u64, .file_bytes) orelse return error.Unreadable,
        .stamp = try of.get(u32, .stamp) orelse return error.Unreadable,
        .refusal = if (sqlite.columnIsNull(s, Of.at(.refusal))) null else sqlite.columnText(s, Of.at(.refusal)),
        .audio = if (try of.get(u64, .audio_key)) |key| .{
            .key = .from(key),
            .rate_hz = try of.get(u32, .rate_hz) orelse return error.Unreadable,
            .frames = try of.get(u64, .frames) orelse return error.Unreadable,
            .skip = try of.get(u32, .skip) orelse return error.Unreadable,
            .format = sqlite.columnText(s, Of.at(.format)),
            .bits = try of.get(u8, .bits),
        } else null,
        .tempo = try of.get(u32, .tempo_micro_bpm),
        .rating = try of.get(u8, .rating),
        .small = try of.get(u32, .small),
        .whole = try of.place(.whole),
        .rows = try of.place(.rows),
    };
    for (std.enums.values(tags.Field)) |field|
        row.texts.set(field, sqlite.columnText(s, Of.at(std.meta.stringToEnum(Field, @tagName(field)).?)));
    if (row.path.len == 0 or !core.files.op.wellFormed(row.path)) return error.Unreadable;
    return row;
}

// ---------------------------------------------------------------------------------------

const testing = std.testing;
const settings: connection.Settings = .{ .cache_kib = 256, .chunk_bytes = 64 * 1024 };

/// A library in the test's own folder, for as long as the test.
const Held = struct {
    tmp: testing.TmpDir,
    over: connection.Connection,
    library: Library,

    fn make(kind: Library.Kind, uid: u64) !Held {
        try sqlite.startForTests();
        var tmp = testing.tmpDir(.{});
        errdefer tmp.cleanup();
        var buffer: [std.fs.max_path_bytes]u8 = undefined;
        const over = try connection.create(try pathIn(&tmp, &buffer), null, settings);
        errdefer over.close();
        try Library.found(over, .from(uid), kind);
        return .{ .tmp = tmp, .over = over, .library = try .open(over) };
    }

    fn end(self: *Held) void {
        self.library.close();
        self.over.close();
        self.tmp.cleanup();
    }

    /// As another program finds it.
    fn again(self: *Held) !void {
        self.library.close();
        self.over.close();
        var buffer: [std.fs.max_path_bytes]u8 = undefined;
        self.over = try connection.open(try pathIn(&self.tmp, &buffer), .{}, settings);
        self.library = try .open(self.over);
    }

    fn pathIn(tmp: *const testing.TmpDir, buffer: []u8) ![:0]const u8 {
        var folder: [std.fs.max_path_bytes]u8 = undefined;
        const len = try tmp.dir.realPath(testing.io, &folder);
        return std.mem.printSentinel(buffer, "{s}/library.db", .{folder[0..len]}, 0);
    }
};

fn rowOf(uid: u64, path: []const u8, title: []const u8) store.Row {
    var row: store.Row = .{
        .uid = .from(uid),
        .root = drive_root,
        .path = path,
        .file_bytes = 1 << 33,
        .stamp = std.math.maxInt(u32),
        .audio = .{ .key = .from(uid ^ 0xF0F0_0000_0000_0000), .rate_hz = 96_000, .frames = 1 << 33, .skip = 1105, .format = "flac", .bits = 24 },
        .tempo = 128_000_000,
        .rating = 4,
        .small = 7,
        .whole = .{ .pack = 9999, .at = (1 << 30) - 4096 },
        .rows = .{ .pack = 1, .at = 0 },
    };
    row.texts.set(.title, title);
    row.texts.set(.producer, "\u{97f3}");
    return row;
}

fn expectRow(wanted: store.Row, is: store.Row) !void {
    try testing.expectEqualStrings(wanted.path, is.path);
    for (std.enums.values(tags.Field)) |field| try testing.expectEqualStrings(wanted.texts.get(field), is.texts.get(field));
    if (wanted.refusal) |word| try testing.expectEqualStrings(word, is.refusal.?) else try testing.expectEqual(null, is.refusal);
    var a = wanted;
    var b = is;
    inline for (.{ &a, &b }) |row| {
        row.path = "";
        row.refusal = null;
        row.texts = .initFill("");
    }
    try testing.expectEqualDeep(a, b);
}

test "a file taken in is known by its place, and its track waits whole, after the library is opened again too" {
    var held: Held = try .make(.drive, std.math.maxInt(u64));
    defer held.end();
    const library = &held.library;
    const full = rowOf(1 << 63 | 5, "H\xffuse/one.mp3", "One");
    const bare: store.Row = .{ .uid = .from(3), .root = 0, .path = "two.wav", .file_bytes = 0, .stamp = 0, .refusal = "empty", .audio = null };
    try library.begin();
    try library.put(&full, 4);
    try library.put(&bare, 4);
    try library.commit();
    try held.again();
    try testing.expectEqual(std.math.maxInt(u64), (try library.uid()).value());
    try testing.expectEqual(File{ .file_bytes = 1 << 33, .stamp = std.math.maxInt(u32), .reader = 4, .audio_key = full.audio.?.key, .track = full.uid }, (try library.file(0, full.path)).?);
    try testing.expectEqual(null, (try library.file(0, bare.path)).?.audio_key);
    for ([_]struct { u32, []const u8 }{ .{ 1, "two.wav" }, .{ 0, "two.wa" }, .{ 0, "TWO.wav" }, .{ 0, "" } }) |is|
        try testing.expectEqual(null, try library.file(is[0], is[1]));
    const first = (try library.nextPending(0)).?;
    try testing.expectEqual(full.uid, first.track);
    try expectRow(full, first.row.?);
    const second = (try library.nextPending(first.number)).?;
    try expectRow(bare, second.row.?);
    try testing.expectEqual(null, try library.nextPending(second.number));
    try testing.expectEqual(second.number, try library.lastPending());
    try testing.expectEqual(null, try library.inUse());
}

test "a file read again, moved, replaced and gone: its track follows, and one that lost its file is gone" {
    var held: Held = try .make(.drive, 1);
    defer held.end();
    const library = &held.library;
    try library.begin();
    try library.put(&rowOf(1, "a.mp3", "A"), 1);
    try library.put(&rowOf(2, "b.mp3", "B"), 1);
    // read again: one change, with a number of its own, and nothing of the old one left
    const before = try library.lastPending();
    try library.put(&rowOf(1, "a.mp3", ""), 2);
    try testing.expectEqual(before + 1, try library.lastPending());
    try testing.expectEqualStrings("", (try library.pendingOf(.from(1))).?.row.?.texts.get(.title));
    // moved
    try library.put(&rowOf(1, "c.mp3", "A"), 2);
    try testing.expectEqual(null, try library.file(0, "a.mp3"));
    try testing.expectEqual(1, (try library.file(0, "c.mp3")).?.track.value());
    // another track's file at a path that one had
    try library.put(&rowOf(3, "b.mp3", "C"), 2);
    try testing.expectEqual(3, (try library.file(0, "b.mp3")).?.track.value());
    try testing.expectEqual(null, (try library.pendingOf(.from(2))).?.row);
    // gone
    try testing.expectEqual(3, (try library.remove(0, "b.mp3")).?.value());
    try testing.expectEqual(null, try library.remove(0, "b.mp3"));
    try testing.expectEqual(null, try library.file(0, "b.mp3"));
    try testing.expectEqual(null, (try library.pendingOf(.from(3))).?.row);
    try library.commit();
    var count: u32 = 0;
    var after: u64 = 0;
    while (try library.nextPending(after)) |is| : (count += 1) {
        try testing.expect(is.number > after);
        after = is.number;
    }
    try testing.expectEqual(3, count);
}

test "a store that is named takes the changes that were in it, and no later one" {
    var held: Held = try .make(.drive, 1);
    defer held.end();
    const library = &held.library;
    try library.begin();
    try library.put(&rowOf(1, "a.mp3", "A"), 1);
    try library.put(&rowOf(2, "b.mp3", "B"), 1);
    try library.commit();
    const through = try library.lastPending();
    // while the store is written: one of the two changes again, and a new one comes
    try library.begin();
    try library.put(&rowOf(1, "a.mp3", "A again"), 1);
    try library.put(&rowOf(3, "c.mp3", "C"), 1);
    try library.commit();
    const files: InUse = .{ .store = 4, .store_bytes = 1 << 40, .store_hash = std.math.maxInt(u64) };
    try library.useSmall(2);
    try library.use(files, through);
    try held.again();
    try testing.expectEqual(files, (try library.inUse()).?);
    try testing.expectEqualStrings("A again", (try library.pendingOf(.from(1))).?.row.?.texts.get(.title));
    try testing.expectEqual(null, try library.pendingOf(.from(2)));
    try testing.expect((try library.pendingOf(.from(3))) != null);
    try library.use(.{ .store = 5, .store_bytes = 1, .store_hash = 0 }, try library.lastPending());
    try testing.expectEqual(0, try library.lastPending());
    try testing.expectEqual(2, try library.small());
    // a number is never given twice, though none is left
    try library.begin();
    try library.put(&rowOf(4, "d.mp3", "D"), 1);
    try library.commit();
    try testing.expect(try library.lastPending() > through + 2);
}

test "folders: in order, one path once, and one taken out takes its files and their tracks" {
    var held: Held = try .make(.local, 1);
    defer held.end();
    const library = &held.library;
    try testing.expectEqual(null, try library.nextRoot(null));
    try library.addRoot(.{ .id = 2, .uid = .from(20), .path = "/Music", .name = "Music" });
    try library.addRoot(.{ .id = 1, .uid = .from(1 << 63), .path = "/H\xffuse", .name = "House" });
    const first = (try library.nextRoot(null)).?;
    try testing.expectEqual(1, first.id);
    try testing.expectEqual(1 << 63, first.uid.value());
    try testing.expectEqualStrings("/H\xffuse", first.path);
    try testing.expectEqualStrings("Music", (try library.nextRoot(1)).?.name);
    try testing.expectEqual(null, try library.nextRoot(2));
    try testing.expectError(error.Unreadable, library.addRoot(.{ .id = 3, .uid = .from(30), .path = "/Music", .name = "Again" }));
    // what no store could have
    try library.begin();
    var bad = rowOf(9, "a.mp3", "\xff");
    bad.root = 1;
    try testing.expectError(error.InvalidRow, library.put(&bad, 1));
    bad.texts.set(.title, "");
    for ([_][]const u8{ "", "a//b.mp3" }) |path| {
        bad.path = path;
        try testing.expectError(error.InvalidRow, library.change(&bad));
    }
    library.rollback();
    // a file in a folder that is not there is refused
    try library.begin();
    try testing.expectError(error.Unreadable, library.put(&rowOf(9, "a.mp3", "A"), 1));
    library.rollback();

    try library.begin();
    for ([_]u32{ 1, 1, 2 }, 1..) |root, n| {
        var row = rowOf(n, if (n == 2) "b.mp3" else "a.mp3", "A");
        row.root = root;
        try library.put(&row, 1);
    }
    try library.commit();
    try library.begin();
    try library.removeRoot(1);
    try library.commit();
    try testing.expectEqual(2, (try library.nextRoot(null)).?.id);
    try testing.expectEqual(null, try library.file(1, "a.mp3"));
    for ([_]u64{ 1, 2 }) |track| try testing.expectEqual(null, (try library.pendingOf(.from(track))).?.row);
    try testing.expectEqual(3, (try library.file(2, "a.mp3")).?.track.value());
}

test "what was not committed is not there, and a damaged row is an error" {
    var held: Held = try .make(.drive, 1);
    defer held.end();
    const library = &held.library;
    try library.begin();
    try library.put(&rowOf(1, "a.mp3", "A"), 1);
    library.rollback();
    try testing.expectEqual(null, try library.file(0, "a.mp3"));
    try testing.expectEqual(0, try library.lastPending());
    try library.begin();
    try library.put(&rowOf(1, "a.mp3", "A"), 1);
    try library.commit();
    for ([_][]const u8{ "whole = 1", "root = -1", "stamp = 4294967296", "path = x'2F61'", "path = x''", "rate_hz = NULL", "file_bytes = NULL" }) |change| {
        var sql: [200]u8 = undefined;
        try library.begin();
        try sqlite.exec(held.over.db, try std.fmt.bufPrint(&sql, "UPDATE pending SET {s}", .{change}));
        try testing.expectError(error.Unreadable, library.nextPending(0));
        library.rollback();
    }
    try testing.expect(try library.nextPending(0) != null);
}
