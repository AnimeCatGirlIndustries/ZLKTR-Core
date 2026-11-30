//! Making and opening a library's file: one way to make one, one way to open a drive and
//! one way to open a local library. docs/spec/schema.md, Threads and files, and What a
//! drive's file may hold.
//!
//! SQLite is configured and started by the caller; nothing here calls `sqlite3_config` or
//! `sqlite3_initialize`, holds global state or allocates through a Zig allocator. Every
//! failure is one of `Error`, and `refusal` names it for a device to say.
const std = @import("std");
const core = @import("zlktr_core");
const constants = core.constants;
const Refusal = core.Refusal;
const enums = core.model.enums;
const sortkey = core.sortkey;
const Uid = core.ids.Uid;
const sqlite = @import("sqlite.zig");
const schema = @import("schema.zig");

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
    /// SQLite's memory, the caller's to size, is spent.
    OutOfMemory,
    /// The journal mode could not be set: WAL is not compiled into this build, or the file
    /// is open elsewhere in a mode it cannot leave.
    JournalMode,
    /// A read or write failed, or the file is damaged, or SQLite refused otherwise.
    Unreadable,
    /// The library's sort keys were made by a fold this build does not have, or with
    /// articles it cannot hold: new text cannot be folded to match them. Sorting still works.
    UnknownFold,
    /// Text handed in to be folded is not valid UTF-8.
    InvalidText,
    /// A write batch of more rows than `constants.schema.transaction_rows`.
    BatchTooLarge,
    /// A write the schema's constraints refuse: a reference to a row the library does not
    /// hold, a value outside its column's range.
    Rejected,
};

/// The refusal a device says for an error. Static.
pub fn refusal(err: Error) Refusal {
    return switch (err) {
        error.CannotOpen, error.NotEmpty, error.JournalMode => .open_failed,
        error.NotALibrary => .not_a_library,
        error.UnknownSchema => .unknown_schema,
        error.ReadOnly => .read_only,
        error.Busy => .busy,
        error.OutOfMemory => .out_of_memory,
        error.Unreadable => .unreadable,
        error.UnknownFold => .unknown_fold,
        error.InvalidText => .malformed,
        error.BatchTooLarge => .batch_too_large,
        error.Rejected => .invalid_row,
    };
}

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

/// What a drive's connection takes from its caller: a machine's facts, not the format's.
pub const Drive = struct {
    /// SQLite's page cache for this connection, in KiB.
    cache_kib: u32,
    /// The step the file grows by (`SQLITE_FCNTL_CHUNK_SIZE`), in bytes; 0 for none. A
    /// write while a set plays then overwrites blocks already allocated.
    chunk_bytes: u32,
};

/// Which kind of library a file is opened as.
pub const Kind = union(enum) {
    drive: Drive,
    local,
};

/// Open a drive's library at `path` (exactly that file; the caller's, needed only for the
/// call): `journal_mode=PERSIST` with `constants.schema.drive_journal_limit_bytes`,
/// `synchronous=FULL`, `foreign_keys=ON`, never memory-mapped, the cache and growth step
/// the caller's. Its identity and version are checked first, and nothing is set on a file
/// that is not a library at this version.
///
/// Opening writes nothing but the rollback of a hot journal, which SQLite forces; on a
/// connection opened for reading that is `ReadOnly`.
pub fn openDrive(path: [*:0]const u8, options: Options, drive: Drive) Error!Connection {
    const db = try openFile(path, flagsOf(options.access), options.vfs);
    errdefer sqlite.close(db);
    try checkIdentity(db);
    try configureDrive(db, drive);
    return .{ .db = db };
}

/// Open a computer's local library at `path` (as `openDrive`): `journal_mode=WAL`,
/// `synchronous=NORMAL`, `foreign_keys=ON`. A build without WAL refuses it, `JournalMode`.
pub fn openLocal(path: [*:0]const u8, options: Options) Error!Connection {
    const db = try openFile(path, flagsOf(options.access), options.vfs);
    errdefer sqlite.close(db);
    try checkIdentity(db);
    try configureLocal(db);
    return .{ .db = db };
}

/// What a library is made with: its own `library` row and the fold's articles. Borrowed for
/// the call.
pub const Identity = struct {
    uid: Uid,
    name: []const u8,
    /// The articles the fold drops, as `meta` holds them (docs/spec/sort-key.md): checked
    /// with `sortkey.Articles.parse`, refused as `UnknownFold` over its caps.
    articles: []const u8 = "the",
};

/// Make a library at `path` (as `openDrive`), which must not exist or must be empty, and
/// return it open as `kind`: the page size, the text encoding and `auto_vacuum` fixed from
/// `constants.schema`, then, in one transaction, the schema's text, which sets
/// `application_id` and `user_version`, the library's own row (`is_self`, at rev 0, its
/// kind `kind`'s) and `meta`'s fold version (`constants.sort_key.version`) and articles. It
/// makes the version this build knows and no other.
pub fn create(path: [*:0]const u8, vfs: ?[*:0]const u8, kind: Kind, identity: Identity) Error!Connection {
    _ = sortkey.Articles.parse(identity.articles) catch |err| return switch (err) {
        error.InvalidUtf8 => error.InvalidText,
        error.UnknownFold => error.UnknownFold,
    };
    const db = try openFile(path, sqlite.open_readwrite | sqlite.open_create, vfs);
    errdefer sqlite.close(db);
    if (try queryInt(db, "PRAGMA page_count") != 0) return error.NotEmpty;
    try run(db, std.fmt.comptimePrint("PRAGMA page_size = {d}", .{constants.schema.page_bytes}));
    try run(db, std.fmt.comptimePrint("PRAGMA auto_vacuum = {d}", .{constants.schema.auto_vacuum}));
    try run(db, "PRAGMA encoding = 'UTF-8'");
    switch (kind) {
        .drive => |drive| try configureDrive(db, drive),
        .local => try configureLocal(db),
    }
    try run(db, "BEGIN IMMEDIATE");
    sqlite.execScript(db, schema.sql) catch {
        const err = errorOf(sqlite.code(db));
        sqlite.exec(db, "ROLLBACK") catch {};
        return err;
    };
    writeIdentity(db, kind, identity) catch |err| {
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

fn writeIdentity(db: *sqlite.Db, kind: Kind, identity: Identity) Error!void {
    const self_row = sqlite.prepare(db, "INSERT INTO library (uid, is_self, kind, name, rev) VALUES (?1, 1, ?2, ?3, 0)") catch return errorOf(sqlite.code(db));
    defer sqlite.finalize(self_row);
    const library_kind: enums.LibraryKind = switch (kind) {
        .drive => .drive,
        .local => .local,
    };
    sqlite.bindInt(self_row, 1, @bitCast(identity.uid.value())) catch return errorOf(sqlite.code(db));
    sqlite.bindInt(self_row, 2, @backingInt(library_kind)) catch return errorOf(sqlite.code(db));
    sqlite.bindText(self_row, 3, identity.name) catch return errorOf(sqlite.code(db));
    _ = sqlite.step(self_row) catch return errorOf(sqlite.code(db));
    const meta = sqlite.prepare(db, "INSERT INTO meta (key, value) VALUES (?1, ?2)") catch return errorOf(sqlite.code(db));
    defer sqlite.finalize(meta);
    sqlite.bindText(meta, 1, constants.schema.meta_fold_version) catch return errorOf(sqlite.code(db));
    sqlite.bindInt(meta, 2, constants.sort_key.version) catch return errorOf(sqlite.code(db));
    _ = sqlite.step(meta) catch return errorOf(sqlite.code(db));
    sqlite.reset(meta);
    sqlite.bindText(meta, 1, constants.schema.meta_fold_articles) catch return errorOf(sqlite.code(db));
    sqlite.bindText(meta, 2, identity.articles) catch return errorOf(sqlite.code(db));
    _ = sqlite.step(meta) catch return errorOf(sqlite.code(db));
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
        sqlite.constraint => error.Rejected,
        sqlite.nomem => error.OutOfMemory,
        sqlite.readonly => error.ReadOnly,
        sqlite.busy, sqlite.locked => error.Busy,
        sqlite.cantopen => error.CannotOpen,
        sqlite.notadb => error.NotALibrary,
        else => error.Unreadable,
    };
}

pub fn run(db: *sqlite.Db, sql: []const u8) Error!void {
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
/// The first read of the file: a hot journal is rolled back here.
fn checkIdentity(db: *sqlite.Db) Error!void {
    if (try queryInt(db, "PRAGMA application_id") != constants.schema.application_id) return error.NotALibrary;
    if (try queryInt(db, "PRAGMA user_version") != constants.schema.version) return error.UnknownSchema;
}

fn configureDrive(db: *sqlite.Db, drive: Drive) Error!void {
    try setJournal(db, "PERSIST");
    try run(db, std.fmt.comptimePrint("PRAGMA journal_size_limit = {d}", .{constants.schema.drive_journal_limit_bytes}));
    try run(db, "PRAGMA synchronous = FULL");
    try run(db, "PRAGMA foreign_keys = ON");
    // a page fault after a pulled drive is SIGBUS: a drive is never mapped, on any device
    try run(db, "PRAGMA mmap_size = 0");
    var text: [48]u8 = undefined;
    try run(db, std.fmt.bufPrint(&text, "PRAGMA cache_size = -{d}", .{drive.cache_kib}) catch unreachable);
    if (drive.chunk_bytes != 0) {
        var chunk: c_int = @intCast(drive.chunk_bytes);
        sqlite.fileControl(db, sqlite.fcntl_chunk_size, &chunk) catch return error.Unreadable;
    }
}

fn configureLocal(db: *sqlite.Db) Error!void {
    try setJournal(db, "WAL");
    try run(db, "PRAGMA synchronous = NORMAL");
    try run(db, "PRAGMA foreign_keys = ON");
}

const testing = std.testing;

/// A path under the test's own temporary directory, which `tmp` keeps until cleaned up.
pub fn testPath(tmp: *const testing.TmpDir, name: []const u8, buffer: []u8) ![:0]const u8 {
    return std.mem.printSentinel(buffer, ".zig-cache/tmp/{s}/{s}", .{ &tmp.sub_path, name }, 0);
}

pub const test_drive: Drive = .{ .cache_kib = 256, .chunk_bytes = 64 * 1024 };
pub const test_identity: Identity = .{ .uid = .from(0x1111), .name = "A Drive" };

fn pragmaInt(connection: Connection, comptime name: []const u8) !i64 {
    return queryInt(connection.db, "PRAGMA " ++ name);
}

test "a drive's library made: its page size, encoding, vacuum, identity and connection settings" {
    try sqlite.startForTests();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var buffer: [256]u8 = undefined;
    const path = try testPath(&tmp, "library.db", &buffer);
    const made = try create(path, null, .{ .drive = test_drive }, test_identity);
    defer made.close();
    try testing.expectEqual(@as(i64, constants.schema.page_bytes), try pragmaInt(made, "page_size"));
    try testing.expectEqual(@as(i64, constants.schema.auto_vacuum), try pragmaInt(made, "auto_vacuum"));
    try testing.expectEqual(@as(i64, constants.schema.application_id), try pragmaInt(made, "application_id"));
    try testing.expectEqual(@as(i64, constants.schema.version), try pragmaInt(made, "user_version"));
    try testing.expectEqual(@as(i64, constants.schema.drive_journal_limit_bytes), try pragmaInt(made, "journal_size_limit"));
    try testing.expectEqual(@as(i64, 2), try pragmaInt(made, "synchronous")); // FULL
    try testing.expectEqual(@as(i64, 1), try pragmaInt(made, "foreign_keys"));
    try testing.expectEqual(@as(i64, -256), try pragmaInt(made, "cache_size"));
    const encoding = try sqlite.prepare(made.db, "PRAGMA encoding");
    defer sqlite.finalize(encoding);
    try testing.expect(try sqlite.step(encoding));
    try testing.expectEqualStrings("UTF-8", sqlite.columnText(encoding, 0));
    // a row written and read back, its foreign key held to
    try run(made.db, "INSERT INTO root (id, uid, path) VALUES (1, 7, '')");
    try testing.expectError(error.Sqlite, sqlite.exec(made.db,
        \\INSERT INTO file (audio_key, root, path, size_bytes, mtime_ms, container, encoding,
        \\ rate_hz, channels, depth_bits, frames, region_offset, region_bytes, rev)
        \\ VALUES (1, 2, 'a.wav', 1, 0, 0, 0, 44100, 2, 16, 1, 44, 1, 1)
    ));
}

test "a library made is opened again, for writing and for reading; a second create is refused" {
    try sqlite.startForTests();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var buffer: [256]u8 = undefined;
    const path = try testPath(&tmp, "library.db", &buffer);
    {
        const made = try create(path, null, .{ .drive = test_drive }, test_identity);
        defer made.close();
        try run(made.db, "INSERT INTO meta (key, value) VALUES ('created_ms', 1)");
    }
    try testing.expectError(error.NotEmpty, create(path, null, .{ .drive = test_drive }, test_identity));
    {
        const opened = try openDrive(path, .{}, test_drive);
        defer opened.close();
        try testing.expectEqual(@as(i64, 1), try queryInt(opened.db, "SELECT value FROM meta WHERE key = 'created_ms'"));
        const mode = try sqlite.prepare(opened.db, "PRAGMA journal_mode");
        defer sqlite.finalize(mode);
        try testing.expect(try sqlite.step(mode));
        try testing.expectEqualStrings("persist", sqlite.columnText(mode, 0));
    }
    {
        const reading = try openDrive(path, .{ .access = .read_only }, test_drive);
        defer reading.close();
        try testing.expect(sqlite.readOnly(reading.db));
        try testing.expectEqual(error.ReadOnly, run(reading.db, "INSERT INTO meta (key, value) VALUES ('x', 2)"));
    }
}

test "a file that is no library, or another program's database, or another version, is refused by name" {
    try sqlite.startForTests();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var buffer: [256]u8 = undefined;

    // bytes that are not SQLite's
    const bytes: [8192]u8 = @splat('x');
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "noise.db", .data = &bytes });
    const noise = try testPath(&tmp, "noise.db", &buffer);
    try testing.expectError(error.NotALibrary, openDrive(noise, .{}, test_drive));

    // an empty file: no application_id at all
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "empty.db", .data = "" });
    const empty = try testPath(&tmp, "empty.db", &buffer);
    try testing.expectError(error.NotALibrary, openDrive(empty, .{}, test_drive));

    // another program's database
    const other = try testPath(&tmp, "other.db", &buffer);
    {
        const db = try sqlite.open(other, sqlite.open_readwrite | sqlite.open_create);
        defer sqlite.close(db);
        try sqlite.exec(db, "PRAGMA application_id = 1");
        try sqlite.exec(db, "CREATE TABLE t (x)");
    }
    try testing.expectError(error.NotALibrary, openDrive(other, .{}, test_drive));

    // a library of a version this build does not know, newer and older
    const later = try testPath(&tmp, "later.db", &buffer);
    (try create(later, null, .{ .drive = test_drive }, test_identity)).close();
    for ([_][]const u8{ "PRAGMA user_version = 2", "PRAGMA user_version = 0" }) |set| {
        {
            const db = try sqlite.open(later, sqlite.open_readwrite);
            defer sqlite.close(db);
            try sqlite.exec(db, set);
        }
        try testing.expectError(error.UnknownSchema, openDrive(later, .{}, test_drive));
        try testing.expectError(error.UnknownSchema, openDrive(later, .{ .access = .read_only }, test_drive));
    }

    // a file that is not there, opened for reading
    const missing = try testPath(&tmp, "missing.db", &buffer);
    try testing.expectError(error.CannotOpen, openDrive(missing, .{ .access = .read_only }, test_drive));

    try testing.expectEqual(Refusal.not_a_library, refusal(error.NotALibrary));
    try testing.expectEqual(Refusal.unknown_schema, refusal(error.UnknownSchema));
}

test "a local library needs WAL: a build without it refuses to open one as local" {
    try sqlite.startForTests();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var buffer: [256]u8 = undefined;
    const path = try testPath(&tmp, "library.db", &buffer);
    (try create(path, null, .{ .drive = test_drive }, test_identity)).close();
    // this repository's tests build SQLite without WAL, as the deck does
    try testing.expectError(error.JournalMode, openLocal(path, .{}));
    const fresh = try testPath(&tmp, "local.db", &buffer);
    try testing.expectError(error.JournalMode, create(fresh, null, .local, test_identity));
}

test "a VFS that does not exist is refused, not replaced by the default" {
    try sqlite.startForTests();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var buffer: [256]u8 = undefined;
    const path = try testPath(&tmp, "library.db", &buffer);
    try testing.expectError(error.Unreadable, create(path, "no-such-vfs", .{ .drive = test_drive }, test_identity));
}
