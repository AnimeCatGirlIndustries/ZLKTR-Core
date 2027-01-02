//! What a trial library's database holds and how it is asked: folders, files, the tracks that
//! changed since the store in use was written, and which store that is. docs/spec/schema.md,
//! "The trial".
//!
//! Used from one thread at a time, as its connection is. A text or a path that is given back is
//! SQLite's, until the next call on the library. What is asked for one row after another is
//! asked to its end, or `letGo` is called: a row that is held keeps another program from writing.
const std = @import("std");
const core = @import("zlktr_core");
const connection = @import("connection.zig");
const sqlite = @import("sqlite.zig");
const ids = core.ids;
const store = core.store;
const tags = core.tags;

pub const Error = connection.Error || error{
    /// A track that no store can have (`holds`): a text that is not UTF-8, a path that is not
    /// `files.wellFormed` or is the folder itself, stars that are not 1 to 5, or a number past
    /// its column.
    InvalidRow,
    /// The track has no file in the library, or not the one that its row says.
    Gone,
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
    uid,
    begin,
    commit,
    rollback,
    roots,
    root_add,
    root_remove,
    file,
    file_move,
    file_put,
    file_is,
    file_remove,
    root_tracks,
    root_files_remove,
    pending_put,
    pending_gone,
    pending_next,
    pending_of,
    pending_sound,
    pending_last,
    pending_done,
    in_use,
    name,
    small,
    small_name,
    affirm,

    fn text(self: Sql) []const u8 {
        return switch (self) {
            .uid => "SELECT uid FROM library",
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
            .file_is => "SELECT 1 FROM file WHERE track = ?1 AND root = ?2 AND path = ?3",
            .file_remove => "DELETE FROM file WHERE root = ?1 AND path = ?2 RETURNING track",
            .root_tracks => "SELECT id, track FROM file WHERE root = ?1 AND id > ?2 ORDER BY id LIMIT 1",
            .root_files_remove => "DELETE FROM file WHERE root = ?1",
            // a track's older change goes, and the new one gets a number of its own, so a
            // store that was begun between the two does not take it for written
            .pending_put => "INSERT OR REPLACE INTO pending (track, gone, " ++ columns ++ ") VALUES (?1, 0" ++ holes ++ ")",
            .pending_gone => "INSERT OR REPLACE INTO pending (track, gone) VALUES (?1, 1)",
            .pending_next => "SELECT number, track, gone, " ++ columns ++ " FROM pending WHERE number > ?1 ORDER BY number LIMIT 1",
            .pending_of => "SELECT number, track, gone, " ++ columns ++ " FROM pending WHERE track = ?1",
            .pending_sound => "SELECT number, track, gone, " ++ columns ++ " FROM pending WHERE audio_key = ?1 AND number > ?2 ORDER BY number LIMIT 1",
            .pending_last => "SELECT max(number) FROM pending",
            .pending_done => "DELETE FROM pending WHERE number <= ?1",
            .in_use => "SELECT store, store_bytes, store_hash FROM library",
            .name => "UPDATE library SET store = ?1, store_bytes = ?2, store_hash = ?3",
            .small => "SELECT small FROM library",
            .small_name => "UPDATE library SET small = ?1",
            .affirm => "UPDATE library SET turn = turn + 1",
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

/// Before every number there is.
const before_all = std.math.minInt(i64);

/// Whether a store can have the row, and this database: each thing in it is what it is to be.
/// That its root is a folder of the library's is asked where its file is put in.
pub fn holds(row: *const store.Row) bool {
    if (row.path.len == 0 or !core.files.op.wellFormed(row.path)) return false;
    if (row.file_bytes > std.math.maxInt(i64)) return false;
    for (row.texts.values) |text| if (!std.unicode.utf8ValidateSlice(text)) return false;
    if (row.audio) |audio| if (audio.frames > std.math.maxInt(i64)) return false;
    if (row.rating) |stars| if (stars < 1 or stars > 5) return false;
    if (row.small) |place| if (place >= core.constants.small.places_most) return false;
    return true;
}

pub const Library = struct {
    db: *sqlite.Db,
    statements: std.enums.EnumArray(Sql, *sqlite.Statement),
    /// The one that stands on a row, and has the file locked for reading as long.
    held: ?*sqlite.Statement = null,
    /// Something failed, here or maybe in the program before this, and the journal on the disk
    /// may not be as the one that is read.
    journal_doubted: bool = true,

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

    pub fn uid(self: *Library) Error!ids.Uid {
        defer self.letGo();
        return .from(try bits(try self.ask(.uid, .{}) orelse return error.Unreadable, 0));
    }

    /// Lets go of what was given back last, if it is not yet.
    pub fn letGo(self: *Library) void {
        if (self.held) |statement| sqlite.reset(statement);
        self.held = null;
    }

    /// What follows is kept together or not at all, and is on the disk once `commit` is back.
    /// A commit that fails may have been made all the same: after the `rollback` what is asked
    /// says which, but a power cut may yet turn it. Until a later commit has gone well, `affirm`
    /// for one, what either of the two names is left as it is. One that changes nothing writes
    /// nothing, and makes nothing sure.
    pub fn begin(self: *Library) Error!void {
        try self.run(.begin, .{});
        if (!self.journal_doubted) return;
        // The disk may have the journal of a commit that failed as it was, with its mark that it
        // is to be rolled back, though the mark was taken off. What comes now is written into
        // the same file, and would be taken for its own. So the mark is taken off once more: a
        // page that is written again is one that the next sync brings there
        const is = sqlite.clearJournal(self.db);
        if (is != sqlite.ok) {
            self.rollback();
            return connection.errorOf(is);
        }
        self.journal_doubted = false;
    }
    pub fn commit(self: *Library) Error!void {
        try self.run(.commit, .{});
    }
    pub fn rollback(self: *Library) void {
        self.run(.rollback, .{}) catch {};
    }

    // --- Folders

    /// Inside `begin` and `commit`.
    pub fn addRoot(self: *Library, root: Root) Error!void {
        try self.run(.root_add, .{ @as(i64, root.id), signed(root.uid.value()), Blob{ .bytes = root.path }, Text{ .bytes = root.name } });
    }

    /// The folder after number `after`, null behind the last. Give null for the first.
    pub fn nextRoot(self: *Library, after: ?u32) Error!?Root {
        const s = try self.ask(.roots, .{if (after) |id| @as(i64, id) else -1}) orelse return null;
        return .{
            .id = try count(u32, s, 0),
            .uid = .from(try bits(s, 1)),
            .path = try bytesOf(s, 2, .blob),
            .name = try bytesOf(s, 3, .text),
        };
    }

    /// Takes a folder out, its files and their tracks with it. Inside `begin` and `commit`.
    pub fn removeRoot(self: *Library, id: u32) Error!void {
        var after: i64 = before_all;
        while (try self.ask(.root_tracks, .{ @as(i64, id), after })) |s| {
            const is = try int(s, 0);
            // a damaged file may have them in no order, and then there is no end to them
            if (is <= after) return error.Unreadable;
            after = is;
            try self.run(.pending_gone, .{try int(s, 1)});
        }
        try self.run(.root_files_remove, .{@as(i64, id)});
        try self.run(.root_remove, .{@as(i64, id)});
    }

    // --- Files

    /// What is known of the file there, null for one that is not in the library.
    pub fn file(self: *Library, root: u32, path: []const u8) Error!?File {
        defer self.letGo();
        const s = try self.ask(.file, .{ @as(i64, root), Blob{ .bytes = path } }) orelse return null;
        return .{
            .file_bytes = try count(u64, s, 0),
            .stamp = try count(u32, s, 1),
            .reader = try count(u32, s, 2),
            .audio_key = if (isNull(s, 3)) null else .from(try bits(s, 3)),
            .track = .from(try bits(s, 4)),
        };
    }

    /// Takes in what was read of a file, as `row` says it and as the number `reader` read it.
    /// A track that was at another path has moved. Another track that was at this path is gone.
    /// Of a row that is refused nothing is written, so a batch goes on. Inside `begin` and
    /// `commit`.
    ///
    /// The places of its pictures are taken as they are given, here and in `change`. A program
    /// that has a `Keeper` calls that one's `put`.
    pub fn put(self: *Library, row: *const store.Row, reader: u32) Error!void {
        if (!holds(row)) return error.InvalidRow;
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
        if (!holds(row)) return error.InvalidRow;
        if (try self.ask(.file_is, .{ signed(row.uid.value()), @as(i64, row.root), Blob{ .bytes = row.path } }) == null) return error.Gone;
        self.letGo();
        const s = self.statements.get(.pending_put);
        sqlite.clear(s);
        defer sqlite.reset(s);
        try self.bind(s, 1, signed(row.uid.value()));
        for (fields, 2..) |field, i| try self.bindField(s, @intCast(i), row, field);
        if (sqlite.step(s) catch return self.failed()) return error.Unreadable;
    }

    /// The file is not there any more, nor its track. Whose it was, null where there was none.
    /// Inside `begin` and `commit`.
    pub fn remove(self: *Library, root: u32, path: []const u8) Error!?ids.Uid {
        const s = try self.ask(.file_remove, .{ @as(i64, root), Blob{ .bytes = path } }) orelse return null;
        const track = try int(s, 0);
        try self.run(.pending_gone, .{track});
        return .from(@bitCast(track));
    }

    // --- What the store in use has not

    /// The change after number `after`, null behind the last. Give null for the first.
    pub fn nextPending(self: *Library, after: ?u64) Error!?Pending {
        return pendingAfter(after, try self.ask(.pending_next, .{if (after) |is| signed(is) else before_all}));
    }

    /// The same, of the tracks of one sound alone.
    pub fn nextPendingOfSound(self: *Library, key: ids.AudioKey, after: ?u64) Error!?Pending {
        return pendingAfter(after, try self.ask(.pending_sound, .{ signed(key.value()), if (after) |is| signed(is) else before_all }));
    }

    /// What changed of one track, null where the store in use has it as it is.
    pub fn pendingOf(self: *Library, track: ids.Uid) Error!?Pending {
        return pendingAfter(null, try self.ask(.pending_of, .{signed(track.value())}));
    }

    /// The number of the last change, 0 where there is none.
    pub fn lastPending(self: *Library) Error!u64 {
        defer self.letGo();
        const s = try self.ask(.pending_last, .{}) orelse return 0;
        return if (isNull(s, 0)) 0 else count(u64, s, 0);
    }

    pub fn inUse(self: *Library) Error!?InUse {
        defer self.letGo();
        const s = try self.ask(.in_use, .{}) orelse return error.Unreadable;
        if (isNull(s, 0)) return null;
        return .{
            .store = try count(u32, s, 0),
            .store_bytes = try count(u64, s, 1),
            .store_hash = try bits(s, 2),
        };
    }

    /// Names the store that was written with every change up to number `through` in it: from
    /// here on it is the one in use, and those are no longer pending. Inside `begin` and `commit`.
    pub fn use(self: *Library, written: InUse, through: u64) Error!void {
        try self.run(.name, .{ @as(i64, written.store), signed(written.store_bytes), signed(written.store_hash) });
        try self.run(.pending_done, .{signed(through)});
    }

    /// The number of the small waveforms' file, null while there is none.
    pub fn small(self: *Library) Error!?u32 {
        defer self.letGo();
        const s = try self.ask(.small, .{}) orelse return error.Unreadable;
        return if (isNull(s, 0)) null else try count(u32, s, 0);
    }

    /// Names the small waveforms' file. Inside `begin` and `commit`.
    pub fn useSmall(self: *Library, its: u32) Error!void {
        try self.run(.small_name, .{@as(i64, its)});
    }

    /// What the library says now is on the disk once this is back, whatever a commit that failed
    /// has left: a commit of its own, which writes, as one that changes nothing would not.
    pub fn affirm(self: *Library) Error!void {
        try self.begin();
        errdefer self.rollback();
        try self.run(.affirm, .{});
        try self.commit();
    }

    // --- The statements

    fn failed(self: *Library) Error {
        self.journal_doubted = true;
        return connection.errorOf(sqlite.code(self.db));
    }

    /// Runs one that gives no row that is wanted.
    fn run(self: *Library, sql: Sql, values: anytype) Error!void {
        _ = try self.ask(sql, values);
        self.letGo();
    }

    /// Runs one to its first row, null where it has none. The row stays until `letGo`, which
    /// the next one calls.
    fn ask(self: *Library, sql: Sql, values: anytype) Error!?*sqlite.Statement {
        self.letGo();
        const s = self.statements.get(sql);
        sqlite.clear(s);
        inline for (values, 1..) |value, i| try self.bind(s, i, value);
        if (sqlite.step(s) catch {
            const is = self.failed();
            sqlite.reset(s);
            return is;
        }) {
            self.held = s;
            return s;
        }
        sqlite.reset(s);
        return null;
    }

    const Text = struct { bytes: []const u8 };
    const Blob = struct { bytes: []const u8 };

    fn bind(self: *Library, s: *sqlite.Statement, i: u31, value: anytype) Error!void {
        (switch (@TypeOf(value)) {
            Text => sqlite.bindText(s, i, value.bytes),
            Blob => sqlite.bindBlob(s, i, value.bytes),
            ?i64 => if (value) |n| sqlite.bindInt(s, i, n) else {},
            else => sqlite.bindInt(s, i, value),
        }) catch return self.failed();
    }

    fn bindField(self: *Library, s: *sqlite.Statement, i: u31, row: *const store.Row, field: Field) Error!void {
        const value: ?i64 = switch (field) {
            .path => return self.bind(s, i, Blob{ .bytes = row.path }),
            .refusal => return if (row.refusal) |is| self.bind(s, i, Text{ .bytes = is.word() }),
            .format => return if (row.audio) |audio| self.bind(s, i, Text{ .bytes = @tagName(audio.format) }),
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

// A damaged file may have anything in a column: of another kind, or out of its bounds.

fn isNull(s: *sqlite.Statement, column: u31) bool {
    return sqlite.columnType(s, column) == .null;
}

fn int(s: *sqlite.Statement, column: u31) Error!i64 {
    return if (sqlite.columnType(s, column) == .integer) sqlite.columnInt(s, column) else error.Unreadable;
}

/// Sixty-four bits that count nothing.
fn bits(s: *sqlite.Statement, column: u31) Error!u64 {
    return @bitCast(try int(s, column));
}

fn count(comptime T: type, s: *sqlite.Statement, column: u31) Error!T {
    return std.math.cast(T, try int(s, column)) orelse error.Unreadable;
}

fn bytesOf(s: *sqlite.Statement, column: u31, kind: sqlite.Type) Error![]const u8 {
    if (sqlite.columnType(s, column) != kind) return error.Unreadable;
    return if (kind == .text) sqlite.columnText(s, column) else sqlite.columnBlob(s, column);
}

/// A change that was asked for as one after number `after`. One that is not would have a loop
/// over them go on for ever.
fn pendingAfter(after: ?u64, found: ?*sqlite.Statement) Error!?Pending {
    const s = found orelse return null;
    const number = try count(u64, s, 0);
    if (number <= after orelse 0) return error.Unreadable;
    return .{
        .number = number,
        .track = .from(try bits(s, 1)),
        .row = switch (try int(s, 2)) {
            0 => try rowAt(s),
            1 => null,
            else => return error.Unreadable,
        },
    };
}

fn rowAt(s: *sqlite.Statement) Error!store.Row {
    const Of = struct {
        s: *sqlite.Statement,
        fn at(field: Field) u31 {
            return 3 + @as(u31, @backingInt(field));
        }
        fn get(of: @This(), comptime T: type, field: Field) Error!?T {
            return if (isNull(of.s, at(field))) null else try count(T, of.s, at(field));
        }
        fn text(of: @This(), field: Field) Error!?[]const u8 {
            return if (isNull(of.s, at(field))) null else try bytesOf(of.s, at(field), .text);
        }
        fn place(of: @This(), field: Field) Error!?store.PackPlace {
            return store.PackPlace.from(try of.get(u64, field) orelse return null) orelse error.Unreadable;
        }
    };
    const of: Of = .{ .s = s };
    var row: store.Row = .{
        .uid = .from(try bits(s, 1)),
        .root = try of.get(u32, .root) orelse return error.Unreadable,
        .path = try bytesOf(s, Of.at(.path), .blob),
        .file_bytes = try of.get(u64, .file_bytes) orelse return error.Unreadable,
        .stamp = try of.get(u32, .stamp) orelse return error.Unreadable,
        .refusal = if (try of.text(.refusal)) |word| core.refusal.Refusal.fromWord(word) orelse return error.Unreadable else null,
        .audio = if (isNull(s, Of.at(.audio_key))) null else .{
            .key = .from(try bits(s, Of.at(.audio_key))),
            .rate_hz = try of.get(u32, .rate_hz) orelse return error.Unreadable,
            .frames = try of.get(u64, .frames) orelse return error.Unreadable,
            .skip = try of.get(u32, .skip) orelse return error.Unreadable,
            .format = std.meta.stringToEnum(core.import.Container, try of.text(.format) orelse return error.Unreadable) orelse return error.Unreadable,
            .bits = try of.get(u8, .bits),
        },
        .tempo = try of.get(u32, .tempo_micro_bpm),
        .rating = try of.get(u8, .rating),
        .small = try of.get(u32, .small),
        .whole = try of.place(.whole),
        .rows = try of.place(.rows),
    };
    for (std.enums.values(tags.Field)) |field|
        row.texts.set(field, try of.text(std.meta.stringToEnum(Field, @tagName(field)).?) orelse "");
    return if (holds(&row)) row else error.Unreadable;
}

// ---------------------------------------------------------------------------------------

const testing = std.testing;
const faults = @import("faults.zig");
const settings: connection.Settings = .{ .cache_kib = 256, .chunk_bytes = 64 * 1024 };

/// A library in the test's own folder, for as long as the test.
const Held = struct {
    tmp: testing.TmpDir,
    over: connection.Connection,
    library: Library,

    fn make(on: connection.On, uid: u64) !Held {
        try sqlite.startForTests();
        var tmp = testing.tmpDir(.{});
        errdefer tmp.cleanup();
        var buffer: [std.fs.max_path_bytes]u8 = undefined;
        const over = try connection.create(try pathIn(&tmp, &buffer), null, settings, .from(uid), on);
        errdefer over.close();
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
        .audio = .{ .key = .from(uid ^ 0xF0F0_0000_0000_0000), .rate_hz = 96_000, .frames = 1 << 33, .skip = 1105, .format = .flac, .bits = 24 },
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
    var a = wanted;
    var b = is;
    inline for (.{ &a, &b }) |row| {
        row.path = "";
        row.texts = .initFill("");
    }
    try testing.expectEqualDeep(a, b);
}

test "a file taken in is known by its place, and its track waits whole, after the library is opened again too" {
    var held: Held = try .make(.drive, std.math.maxInt(u64));
    defer held.end();
    const library = &held.library;
    const full = rowOf(1 << 63 | 5, "H\xffuse/one.mp3", "One");
    const bare: store.Row = .{ .uid = .from(3), .root = 0, .path = "two.wav", .file_bytes = 0, .stamp = 0, .refusal = .empty, .audio = null };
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
    const first = (try library.nextPending(null)).?;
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
    var seen: u32 = 0;
    var after: ?u64 = null;
    while (try library.nextPending(after)) |is| : (seen += 1) {
        try testing.expect(is.number > after orelse 0);
        after = is.number;
    }
    try testing.expectEqual(3, seen);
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
    try library.begin();
    try library.useSmall(2);
    try library.use(files, through);
    try library.commit();
    try held.again();
    try testing.expectEqual(files, (try library.inUse()).?);
    try testing.expectEqualStrings("A again", (try library.pendingOf(.from(1))).?.row.?.texts.get(.title));
    try testing.expectEqual(null, try library.pendingOf(.from(2)));
    try testing.expect((try library.pendingOf(.from(3))) != null);
    try library.begin();
    try library.use(.{ .store = 5, .store_bytes = 1, .store_hash = 0 }, try library.lastPending());
    try library.commit();
    try testing.expectEqual(0, try library.lastPending());
    try testing.expectEqual(2, try library.small());
    // a number is never given twice, though none is left
    try library.begin();
    try library.put(&rowOf(4, "d.mp3", "D"), 1);
    try library.commit();
    try testing.expect(try library.lastPending() > through + 2);
}

test "folders: in order, one path once, and one taken out takes its files and their tracks" {
    var held: Held = try .make(.computer, 1);
    defer held.end();
    const library = &held.library;
    try testing.expectEqual(null, try library.nextRoot(null));
    try library.begin();
    try library.addRoot(.{ .id = 2, .uid = .from(20), .path = "/Music", .name = "Music" });
    try library.addRoot(.{ .id = 1, .uid = .from(1 << 63), .path = "/H\xffuse", .name = "House" });
    try library.commit();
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
    const damages = [_][]const u8{
        "whole = 1",         "root = -1",      "root = NULL",                 "stamp = 4294967296", "path = x'2F61'",
        "path = x''",        "path = 'a.mp3'", "rate_hz = NULL",              "frames = -1",        "file_bytes = NULL",
        "file_bytes = 1.5",  "title = x'FF'",  "title = CAST(x'FF' AS TEXT)", "format = 'ogg'",     "format = NULL",
        "refusal = 'vexed'", "rating = 0",     "rating = 6",                  "small = 16777216",   "audio_key = 'x'",
        "bits = 256",        "number = 0",     "number = -5",
    };
    for (damages) |change| {
        var sql: [200]u8 = undefined;
        try library.begin();
        defer library.rollback();
        try sqlite.exec(held.over.db, try std.fmt.bufPrint(&sql, "UPDATE pending SET {s}", .{change}));
        testing.expectError(error.Unreadable, library.nextPending(null)) catch |e| {
            std.debug.print("{s}\n", .{change});
            return e;
        };
    }
    try testing.expect(try library.nextPending(null) != null);
    for ([_][]const u8{ "store = -1", "store = 'x'", "store_bytes = -1", "store_hash = 'x'" }) |change| {
        var sql: [200]u8 = undefined;
        try library.begin();
        defer library.rollback();
        try sqlite.exec(held.over.db, try std.fmt.bufPrint(&sql, "UPDATE library SET store = 1, store_bytes = 1, store_hash = 1", .{}));
        try testing.expect(try library.inUse() != null);
        try sqlite.exec(held.over.db, try std.fmt.bufPrint(&sql, "UPDATE library SET {s}", .{change}));
        try testing.expectError(error.Unreadable, library.inUse());
    }
}

test "a track that no store can have is refused with nothing of it written, and the batch goes on" {
    var held: Held = try .make(.drive, 1);
    defer held.end();
    const library = &held.library;
    try library.begin();
    try library.put(&rowOf(1, "a.mp3", "A"), 1);
    // each at the place of the first one, which would be gone if any of it were written
    var bad: store.Row = undefined;
    const Spoil = struct {
        fn text(row: *store.Row) void {
            row.texts.set(.comment, "\xff");
        }
        fn size(row: *store.Row) void {
            row.file_bytes = 1 << 63;
        }
        fn frames(row: *store.Row) void {
            row.audio.?.frames = 1 << 63;
        }
        fn none(row: *store.Row) void {
            row.rating = 0;
        }
        fn six(row: *store.Row) void {
            row.rating = 6;
        }
        fn place(row: *store.Row) void {
            row.small = core.constants.small.places_most;
        }
    };
    for ([_]*const fn (*store.Row) void{ Spoil.text, Spoil.size, Spoil.frames, Spoil.none, Spoil.six, Spoil.place }) |spoil| {
        bad = rowOf(2, "a.mp3", "B");
        spoil(&bad);
        try testing.expectError(error.InvalidRow, library.put(&bad, 1));
    }
    // and one that is not the file's any more brings none back
    try testing.expectError(error.Gone, library.change(&rowOf(1, "b.mp3", "A")));
    try testing.expectError(error.Gone, library.change(&rowOf(2, "a.mp3", "A")));
    try library.put(&rowOf(3, "c.mp3", "C"), 1);
    try library.commit();
    try testing.expectEqual(1, (try library.file(0, "a.mp3")).?.track.value());
    try expectRow(rowOf(1, "a.mp3", "A"), (try library.pendingOf(.from(1))).?.row.?);
    try testing.expectEqual(null, try library.pendingOf(.from(2)));
    try testing.expect(try library.pendingOf(.from(3)) != null);
}

test "nothing that was asked keeps another program from writing, nor a commit that it stopped once" {
    var held: Held = try .make(.drive, 1);
    defer held.end();
    const library = &held.library;
    try library.begin();
    try library.put(&rowOf(1, "a.mp3", "A"), 1);
    try library.commit();
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    const other = try connection.open(try Held.pathIn(&held.tmp, &buffer), .{}, settings);
    defer other.close();
    const write = "UPDATE library SET turn = turn + 1";
    _ = try library.uid();
    try sqlite.exec(other.db, write);
    _ = try library.inUse();
    try sqlite.exec(other.db, write);
    _ = try library.small();
    try sqlite.exec(other.db, write);
    _ = try library.lastPending();
    try sqlite.exec(other.db, write);
    _ = try library.file(0, "a.mp3");
    try sqlite.exec(other.db, write);
    // a row that is given back holds it, until it is let go
    _ = try library.nextPending(null);
    try testing.expectError(error.Sqlite, sqlite.exec(other.db, write));
    library.letGo();
    try sqlite.exec(other.db, write);
    // another program reads as this one commits
    const reading = try sqlite.prepare(other.db, "SELECT uid FROM library");
    defer sqlite.finalize(reading);
    try testing.expect(try sqlite.step(reading));
    try library.begin();
    try library.put(&rowOf(2, "b.mp3", "B"), 1);
    try testing.expectError(error.Busy, library.commit());
    library.rollback();
    sqlite.reset(reading);
    try testing.expectEqual(null, try library.file(0, "b.mp3"));
    try library.begin();
    try library.put(&rowOf(2, "b.mp3", "B"), 1);
    try library.commit();
    try testing.expect(try library.file(0, "b.mp3") != null);
}

const in_memory: connection.Settings = .{ .cache_kib = 256, .chunk_bytes = 0 };

/// A library in the memory of `faults`, whose tracks have one title, changed in one commit.
const Titled = struct {
    over: connection.Connection,
    library: Library,
    /// The titles that they may have, a bit each.
    may: u16 = 1,

    const tracks = 30;

    fn make(self: *Titled) !void {
        try sqlite.startForTests();
        try faults.clear();
        self.over = try connection.create("library.db", faults.name, in_memory, .from(1), .drive);
        self.library = try .open(self.over);
        self.may = 0;
        try testing.expect(self.title(0));
    }

    fn close(self: *Titled) void {
        self.library.close();
        self.over.close();
    }

    fn open(self: *Titled) !void {
        self.over = try connection.open("library.db", .{ .vfs = faults.name }, in_memory);
        errdefer self.over.close();
        self.library = try .open(self.over);
    }

    fn losePower(self: *Titled, left: faults.Left) void {
        faults.begin(.{ .from = 0 });
        self.close();
        faults.stop();
        faults.losePower(left);
    }

    /// Gives whether it went well.
    fn title(self: *Titled, n: u4) bool {
        const went = if (self.tryTitle(n)) |_| true else |_| false;
        if (went) self.may = 0;
        self.may |= @as(u16, 1) << n;
        return went;
    }

    fn tryTitle(self: *Titled, n: u4) !void {
        try self.library.begin();
        errdefer self.library.rollback();
        const text: [300]u8 = @splat(@as(u8, 'a') + n);
        var path: [8]u8 = undefined;
        for (1..tracks + 1) |uid| try self.library.put(&rowOf(uid, try std.fmt.bufPrint(&path, "{d}.mp3", .{uid}), &text), 1);
        try self.library.commit();
    }

    fn expectWhole(self: *Titled) !void {
        const check = try sqlite.prepare(self.over.db, "PRAGMA integrity_check");
        defer sqlite.finalize(check);
        try testing.expect(try sqlite.step(check));
        try testing.expectEqualStrings("ok", sqlite.columnText(check, 0));
        var is: ?u8 = null;
        for (1..tracks + 1) |uid| {
            const text = (try self.library.pendingOf(.from(uid))).?.row.?.texts.get(.title);
            try testing.expect(std.mem.allEqual(u8, text, is orelse text[0]));
            is = text[0];
        }
        self.library.letGo();
        try testing.expect(self.may >> @intCast(is.? - 'a') & 1 != 0);
    }
};

test "a commit that loses a sync, and the power gone within the next: the library is as one of them left it, whole" {
    var random: std.Random.DefaultPrng = .init(3);
    var once: usize = 0;
    while (true) : (once += 1) {
        // how many of the next it gets to, from none to more than it has
        var reached = false;
        for (1..20) |later| for (0..12) |way| {
            var is: Titled = undefined;
            try is.make();
            faults.begin(.{ .once = once, .loses = true });
            _ = is.title(1);
            reached = faults.count > once;
            faults.stop();
            // by the same program or the next one, whose first write or sync may fail too
            if (way & 1 != 0) {
                is.close();
                try is.open();
            }
            if (way & 2 != 0) {
                faults.begin(.{ .once = way >> 2, .loses = true });
                _ = is.title(2);
            }
            if (reached) faults.begin(.{ .from = later });
            _ = is.title(3);
            is.losePower(.{ .some = random.random() });
            try is.open();
            defer is.close();
            try is.expectWhole();
        };
        if (!reached) break;
    }
    try testing.expect(once > 20);
}

test "a begin that fails has begun nothing: the next one goes well" {
    var is: Titled = undefined;
    try is.make();
    defer is.close();
    for (0..2) |at| {
        is.library.journal_doubted = true;
        faults.begin(.{ .once = at });
        defer faults.stop();
        try testing.expect(!is.title(1));
        try testing.expect(is.title(2));
        try is.expectWhole();
    }
}

test "commits, openings and power cuts in any order, each of which may fail: the same" {
    var prng: std.Random.DefaultPrng = .init(9);
    const r = prng.random();
    for (0..4000) |time| {
        errdefer std.debug.print("history {d}\n", .{time});
        var is: Titled = undefined;
        try is.make();
        for (1..10) |n| {
            const what = r.uintLessThan(u8, 8);
            if (what == 6) is.close();
            if (what == 7) is.losePower(switch (r.uintLessThan(u8, 4)) {
                0 => .nothing,
                1 => .all_but_first,
                else => .{ .some = r },
            });
            const at = r.uintLessThan(usize, 30);
            faults.begin(if (r.boolean()) .{ .once = at, .loses = r.boolean() } else .{ .from = at });
            defer faults.stop();
            if (what < 6) {
                _ = is.title(@intCast(n));
            } else is.open() catch {
                // and then another program
                faults.stop();
                try is.open();
            };
        }
        is.losePower(.{ .some = r });
        try is.open();
        defer is.close();
        try is.expectWhole();
    }
}
