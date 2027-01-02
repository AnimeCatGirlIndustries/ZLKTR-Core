//! Making and opening a library's file: one way to make one and one way to open one, a
//! drive's and a computer's own alike. docs/spec/schema.md, Threads and files, and What a
//! drive's file may hold.
//!
//! SQLite is configured and started by the caller; nothing here calls `sqlite3_config` or
//! `sqlite3_initialize`, holds global state or allocates through a Zig allocator. Every
//! failure is one of `Error`.
const std = @import("std");
const core = @import("zlktr_core");
const constants = core.constants;
const ids = core.ids;
const sqlite = @import("sqlite.zig");

pub const Error = error{
    /// The file could not be opened: missing where it must exist, a directory, no right
    /// to it.
    CannotOpen,
    /// The file is not a library's: not an SQLite database, or its `application_id` is
    /// another's.
    NotALibrary,
    /// The library's `user_version` is not the one this build knows, newer or older. The
    /// deck never migrates.
    UnknownSchema,
    /// `create` was given a file that already holds a database.
    NotEmpty,
    /// A write was needed and the file or its medium is read-only: among them the rollback
    /// of a hot journal on a connection opened for reading.
    ReadOnly,
    /// Another connection holds the file.
    Busy,
    /// The disk has no more room.
    NoSpace,
    /// SQLite's memory, the caller's to size, is spent.
    OutOfMemory,
    /// The file could not be set to the journal that a library keeps.
    JournalMode,
    /// A read or write failed, or the file is damaged, or SQLite refused otherwise.
    Unreadable,
};

/// A library's file, open. A handle: it owns one SQLite connection from the call that
/// made it until `close`. Used from one thread at a time; it may be copied, but exactly
/// one copy is closed, and none is used after.
pub const Connection = struct {
    db: *sqlite.Db,

    /// Close the connection. No statement made here outlives its call, so none is left
    /// to finalize.
    pub fn close(self: Connection) void {
        sqlite.close(self.db);
    }
};

pub const Access = enum { read_write, read_only };

/// What every open takes.
pub const Options = struct {
    access: Access = .read_write,
    /// A VFS the caller registered with SQLite, by name; null for SQLite's default. The
    /// name is the caller's and must outlive the connection.
    vfs: ?[*:0]const u8 = null,
};

/// What a connection takes from its caller: a machine's facts, not the format's.
pub const Settings = struct {
    /// SQLite's page cache for this connection, in KiB.
    cache_kib: u32,
    /// The step the file grows by (`SQLITE_FCNTL_CHUNK_SIZE`), in bytes; 0 for none. A
    /// write while a set plays then overwrites blocks already allocated.
    chunk_bytes: u32,
};

/// Open a library at `path` (exactly that file; the caller's, needed only for the
/// call): `journal_mode=PERSIST` with `constants.schema.journal_limit_bytes`,
/// `synchronous=FULL`, `fullfsync=ON`, `foreign_keys=ON`, never memory-mapped, the cache and
/// growth step the caller's. Its identity and version are checked before any
/// setting that writes to the file.
///
/// Opening writes nothing but the rollback of a hot journal, which SQLite forces; on a
/// connection opened for reading that is `ReadOnly`.
pub fn open(path: [*:0]const u8, options: Options, settings: Settings) Error!Connection {
    const db = try openFile(path, flagsOf(options.access), options.vfs);
    errdefer sqlite.close(db);
    try syncFully(db);
    // the first read of the file rolls a hot journal back, here. It is to be kept then too, and
    // SQLite removes it before it knows the mode, but where the file is its own alone
    try run(db, "PRAGMA locking_mode = EXCLUSIVE");
    try setJournal(db, "PERSIST");
    try run(db, "PRAGMA locking_mode = NORMAL");
    // and the next read lets go of the lock
    try checkIdentity(db);
    try configure(db, settings);
    return .{ .db = db };
}

/// Make a library at `path` (as `open`), which must not exist or must be empty, and
/// return it open: the page size, the text encoding and `auto_vacuum` fixed from
/// `constants.schema`, then the schema's text in one transaction, which sets
/// `application_id` and `user_version`, and its first rows: the library's own, with the uid
/// `its`, and for a drive's its one folder. So a file has all of it or is no library. It makes
/// the version this build knows and no other.
pub fn create(path: [*:0]const u8, vfs: ?[*:0]const u8, settings: Settings, its: ids.Uid, on: On) Error!Connection {
    const db = try openFile(path, sqlite.open_readwrite | sqlite.open_create, vfs);
    errdefer sqlite.close(db);
    try syncFully(db);
    if (try queryInt(db, "PRAGMA page_count") != 0) return error.NotEmpty;
    try run(db, std.fmt.comptimePrint("PRAGMA page_size = {d}", .{constants.schema.page_bytes}));
    try run(db, std.fmt.comptimePrint("PRAGMA auto_vacuum = {d}", .{constants.schema.auto_vacuum}));
    try run(db, "PRAGMA encoding = 'UTF-8'");
    try configure(db, settings);
    try run(db, "BEGIN IMMEDIATE");
    var first: [200]u8 = undefined;
    inline for (.{ @embedFile("trial.sql"), firstRows(&first, its, on) }) |script| sqlite.execScript(db, script) catch {
        const err = errorOf(sqlite.code(db));
        sqlite.exec(db, "ROLLBACK") catch {};
        return err;
    };
    run(db, "COMMIT") catch |err| {
        sqlite.exec(db, "ROLLBACK") catch {};
        return err;
    };
    try checkIdentity(db);
    return .{ .db = db };
}

/// What a library is on: a drive, which is its one folder, or a computer, which has none yet.
pub const On = enum { drive, computer };

fn firstRows(buffer: *[200]u8, its: ids.Uid, on: On) [:0]const u8 {
    return std.mem.printSentinel(buffer, "INSERT INTO library (id, uid) VALUES (1, {d});{s}", .{
        @as(i64, @bitCast(its.value())),
        if (on == .drive) "INSERT INTO root (id, uid, path, name) SELECT 0, uid, x'', '' FROM library;" else "",
    }, 0) catch unreachable;
}

fn flagsOf(access: Access) c_int {
    return switch (access) {
        .read_write => sqlite.open_readwrite,
        .read_only => sqlite.open_readonly,
    };
}

fn openFile(path: [*:0]const u8, flags: c_int, vfs: ?[*:0]const u8) Error!*sqlite.Db {
    var failed: c_int = sqlite.ok;
    return sqlite.openVfs(path, flags, vfs, &failed) catch errorOf(failed);
}

/// The error an SQLite result code is, by its primary code.
pub fn errorOf(code: c_int) Error {
    return switch (code & 0xff) {
        sqlite.nomem => error.OutOfMemory,
        sqlite.readonly => error.ReadOnly,
        sqlite.full => error.NoSpace,
        sqlite.busy, sqlite.locked => error.Busy,
        sqlite.cantopen => error.CannotOpen,
        sqlite.notadb => error.NotALibrary,
        else => error.Unreadable,
    };
}

fn run(db: *sqlite.Db, sql: []const u8) Error!void {
    sqlite.exec(db, sql) catch return errorOf(sqlite.code(db));
}

/// The first column of the first row of `sql`, a pragma that answers one integer.
fn queryInt(db: *sqlite.Db, sql: []const u8) Error!i64 {
    const statement = sqlite.prepare(db, sql) catch return errorOf(sqlite.code(db));
    defer sqlite.finalize(statement);
    const has_row = sqlite.step(statement) catch return errorOf(sqlite.code(db));
    return if (has_row) sqlite.columnInt(statement, 0) else error.Unreadable;
}

/// Set the journal mode and check that it took: SQLite answers the mode in force, and
/// says nothing when it cannot change it.
fn setJournal(db: *sqlite.Db, comptime mode: []const u8) Error!void {
    const statement = sqlite.prepare(db, "PRAGMA journal_mode = " ++ mode) catch return errorOf(sqlite.code(db));
    defer sqlite.finalize(statement);
    const has_row = sqlite.step(statement) catch return errorOf(sqlite.code(db));
    if (!has_row or !std.ascii.eqlIgnoreCase(sqlite.columnText(statement, 0), mode)) return error.JournalMode;
}

/// A library is a file whose `application_id` is ours, at the version this build knows.
fn checkIdentity(db: *sqlite.Db) Error!void {
    if (try queryInt(db, "PRAGMA application_id") != constants.schema.application_id) return error.NotALibrary;
    if (try queryInt(db, "PRAGMA user_version") != constants.schema.version) return error.UnknownSchema;
}

/// Have a commit's syncs, of the journal and of the database, reach the drive. On macOS a
/// plain fsync leaves the bytes in the drive's own cache, in no promised order; SQLite asks
/// for more (`F_FULLFSYNC`) only when told to. A system without that call ignores the
/// setting. Called before the first read, which may roll a hot journal back into the
/// database and sync it. The syncs SQLite makes plain whatever is set: docs/spec/schema.md.
fn syncFully(db: *sqlite.Db) Error!void {
    try run(db, "PRAGMA fullfsync = ON");
}

fn configure(db: *sqlite.Db, settings: Settings) Error!void {
    try setJournal(db, "PERSIST");
    try run(db, std.fmt.comptimePrint("PRAGMA journal_size_limit = {d}", .{constants.schema.journal_limit_bytes}));
    try run(db, "PRAGMA synchronous = FULL");
    try run(db, "PRAGMA foreign_keys = ON");
    // a page fault after a pulled drive is SIGBUS: a drive is never mapped, on any device
    try run(db, "PRAGMA mmap_size = 0");
    var text: [48]u8 = undefined;
    try run(db, std.fmt.bufPrint(&text, "PRAGMA cache_size = -{d}", .{settings.cache_kib}) catch unreachable);
    if (settings.chunk_bytes != 0) {
        var chunk: c_int = @intCast(settings.chunk_bytes);
        sqlite.fileControl(db, sqlite.fcntl_chunk_size, &chunk) catch return error.Unreadable;
    }
}

const testing = std.testing;

/// A path under the test's own temporary directory, which `tmp` keeps until cleaned up: the
/// directory's real, absolute path, so the test does not depend on where it is run from.
fn testPath(tmp: *const testing.TmpDir, name: []const u8, buffer: []u8) ![:0]const u8 {
    var dir_path: [std.fs.max_path_bytes]u8 = undefined;
    const len = try tmp.dir.realPath(testing.io, &dir_path);
    return std.mem.printSentinel(buffer, "{s}/{s}", .{ dir_path[0..len], name }, 0);
}

const test_settings: Settings = .{ .cache_kib = 256, .chunk_bytes = 64 * 1024 };

fn pragmaInt(connection: Connection, comptime name: []const u8) !i64 {
    return queryInt(connection.db, "PRAGMA " ++ name);
}

test "a library made: its page size, encoding, vacuum, identity and connection settings" {
    try sqlite.startForTests();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    const path = try testPath(&tmp, "library.db", &buffer);
    const made = try create(path, null, test_settings, .from(9), .computer);
    defer made.close();
    try testing.expectEqual(@as(i64, constants.schema.page_bytes), try pragmaInt(made, "page_size"));
    try testing.expectEqual(@as(i64, constants.schema.auto_vacuum), try pragmaInt(made, "auto_vacuum"));
    try testing.expectEqual(@as(i64, constants.schema.application_id), try pragmaInt(made, "application_id"));
    try testing.expectEqual(@as(i64, constants.schema.version), try pragmaInt(made, "user_version"));
    try testing.expectEqual(@as(i64, constants.schema.journal_limit_bytes), try pragmaInt(made, "journal_size_limit"));
    try testing.expectEqual(@as(i64, 2), try pragmaInt(made, "synchronous")); // FULL
    try testing.expectEqual(@as(i64, 1), try pragmaInt(made, "fullfsync"));
    try testing.expectEqual(@as(i64, 1), try pragmaInt(made, "foreign_keys"));
    try testing.expectEqual(@as(i64, -256), try pragmaInt(made, "cache_size"));
    const encoding = try sqlite.prepare(made.db, "PRAGMA encoding");
    defer sqlite.finalize(encoding);
    try testing.expect(try sqlite.step(encoding));
    try testing.expectEqualStrings("UTF-8", sqlite.columnText(encoding, 0));
    // a row written and read back, its foreign key held to
    try run(made.db, "INSERT INTO root (id, uid, path, name) VALUES (1, 7, x'', '')");
    try testing.expectError(error.Sqlite, sqlite.exec(made.db,
        \\INSERT INTO file (root, path, file_bytes, stamp, reader, track) VALUES (2, x'61', 1, 0, 1, 1)
    ));
}

test "a library made is opened again, for writing and for reading; a second create is refused" {
    try sqlite.startForTests();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    const path = try testPath(&tmp, "library.db", &buffer);
    {
        const made = try create(path, null, test_settings, .from(9), .computer);
        defer made.close();
    }
    try testing.expectError(error.NotEmpty, create(path, null, test_settings, .from(9), .computer));
    {
        const opened = try open(path, .{}, test_settings);
        defer opened.close();
        try testing.expectEqual(@as(i64, 9), try queryInt(opened.db, "SELECT uid FROM library"));
        try testing.expectEqual(@as(i64, 1), try pragmaInt(opened, "fullfsync"));
        const mode = try sqlite.prepare(opened.db, "PRAGMA journal_mode");
        defer sqlite.finalize(mode);
        try testing.expect(try sqlite.step(mode));
        try testing.expectEqualStrings("persist", sqlite.columnText(mode, 0));
    }
    {
        const reading = try open(path, .{ .access = .read_only }, test_settings);
        defer reading.close();
        try testing.expect(sqlite.readOnly(reading.db));
        try testing.expectEqual(@as(i64, 1), try pragmaInt(reading, "fullfsync"));
        try testing.expectEqual(error.ReadOnly, run(reading.db, "UPDATE library SET uid = 2"));
    }
}

test "a file that is no library, or another program's database, or another version, is refused by name" {
    try sqlite.startForTests();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var buffer: [std.fs.max_path_bytes]u8 = undefined;

    // bytes that are not SQLite's
    const bytes: [8192]u8 = @splat('x');
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "noise.db", .data = &bytes });
    const noise = try testPath(&tmp, "noise.db", &buffer);
    try testing.expectError(error.NotALibrary, open(noise, .{}, test_settings));

    // an empty file: no application_id at all
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "empty.db", .data = "" });
    const empty = try testPath(&tmp, "empty.db", &buffer);
    try testing.expectError(error.NotALibrary, open(empty, .{}, test_settings));

    // another program's database
    const other = try testPath(&tmp, "other.db", &buffer);
    {
        const db = try sqlite.open(other, sqlite.open_readwrite | sqlite.open_create);
        defer sqlite.close(db);
        try sqlite.exec(db, "PRAGMA application_id = 1");
        try sqlite.exec(db, "CREATE TABLE t (x)");
    }
    try testing.expectError(error.NotALibrary, open(other, .{}, test_settings));

    // a library of a version this build does not know, newer and older
    const later = try testPath(&tmp, "later.db", &buffer);
    (try create(later, null, test_settings, .from(9), .computer)).close();
    for ([_][]const u8{ "PRAGMA user_version = 2", "PRAGMA user_version = 0" }) |set| {
        {
            const db = try sqlite.open(later, sqlite.open_readwrite);
            defer sqlite.close(db);
            try sqlite.exec(db, set);
        }
        try testing.expectError(error.UnknownSchema, open(later, .{}, test_settings));
        try testing.expectError(error.UnknownSchema, open(later, .{ .access = .read_only }, test_settings));
    }

    // a file that is not there, opened for reading
    const missing = try testPath(&tmp, "missing.db", &buffer);
    try testing.expectError(error.CannotOpen, open(missing, .{ .access = .read_only }, test_settings));
}

test "a VFS that does not exist is refused, not replaced by the default" {
    try sqlite.startForTests();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    const path = try testPath(&tmp, "library.db", &buffer);
    try testing.expectError(error.Unreadable, create(path, "no-such-vfs", test_settings, .from(9), .computer));
}
