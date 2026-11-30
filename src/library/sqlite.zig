//! SQLite as the library's database calls it: the few of its functions needed, declared
//! here by hand so that nothing reads its header when a program is built
//! (third_party/sqlite/README.md; docs/spec/schema.md). Moved from xzii's
//! `deck/library/sqlite.zig` (its final commit, `bfd982e7`), the one set of declarations.
//!
//! A connection is used from one thread at a time. How SQLite is configured and started
//! is the program's: `start` gives it one buffer as its whole memory, as the deck does; a
//! program that configures SQLite otherwise calls neither `start` nor `stop`.
const std = @import("std");

/// The release compiled in: `libversion` says the same or the source and this file differ.
pub const version = "3.54.1";

pub const Db = opaque {};
pub const Statement = opaque {};

pub const ok = 0;
pub const row = 100;
pub const done = 101;

pub const open_readonly = 0x00000001;
pub const open_readwrite = 0x00000002;
pub const open_create = 0x00000004;

/// Result codes a caller tells apart (sqlite3.h, "Result Codes"); the extended ones carry
/// the primary code in their low byte.
pub const busy = 5;
pub const locked = 6;
pub const nomem = 7;
pub const readonly = 8;
pub const ioerr = 10;
pub const corrupt = 11;
pub const cantopen = 14;
pub const constraint = 19;
pub const notadb = 26;
/// A hot journal that cannot be rolled back because the file was opened read-only.
pub const readonly_rollback = readonly | (3 << 8);

/// `sqlite3_file_control` operations (sqlite3.h, "Standard File Control Opcodes").
pub const fcntl_chunk_size = 6;

const config_heap = 8;
/// `sqlite3_column_type`'s answer for NULL (sqlite3.h, "Fundamental Datatypes").
const null_type = 5;

extern fn sqlite3_libversion() [*:0]const u8;
extern fn sqlite3_config(option: c_int, ...) c_int;
extern fn sqlite3_initialize() c_int;
extern fn sqlite3_shutdown() c_int;
extern fn sqlite3_open_v2(filename: [*:0]const u8, db: *?*Db, flags: c_int, vfs: ?[*:0]const u8) c_int;
extern fn sqlite3_close(db: ?*Db) c_int;
extern fn sqlite3_exec(db: *Db, sql: [*:0]const u8, callback: ?*const anyopaque, argument: ?*anyopaque, message: ?*?[*:0]u8) c_int;
extern fn sqlite3_errmsg(db: ?*Db) [*:0]const u8;
extern fn sqlite3_prepare_v2(db: *Db, sql: [*]const u8, bytes: c_int, statement: *?*Statement, tail: ?*[*]const u8) c_int;
extern fn sqlite3_step(statement: *Statement) c_int;
extern fn sqlite3_reset(statement: *Statement) c_int;
extern fn sqlite3_finalize(statement: ?*Statement) c_int;
extern fn sqlite3_bind_int64(statement: *Statement, index: c_int, value: i64) c_int;
extern fn sqlite3_bind_text(statement: *Statement, index: c_int, text: [*]const u8, bytes: c_int, destructor: ?*const anyopaque) c_int;
extern fn sqlite3_column_int64(statement: *Statement, column: c_int) i64;
extern fn sqlite3_column_text(statement: *Statement, column: c_int) ?[*:0]const u8;
extern fn sqlite3_column_bytes(statement: *Statement, column: c_int) c_int;
extern fn sqlite3_column_blob(statement: *Statement, column: c_int) ?*const anyopaque;
extern fn sqlite3_bind_blob(statement: *Statement, index: c_int, bytes: ?*const anyopaque, len: c_int, destructor: ?*const anyopaque) c_int;
extern fn sqlite3_bind_null(statement: *Statement, index: c_int) c_int;
extern fn sqlite3_column_type(statement: *Statement, column: c_int) c_int;
extern fn sqlite3_changes(db: *Db) c_int;
extern fn sqlite3_memory_used() i64;
extern fn sqlite3_extended_errcode(db: ?*Db) c_int;
extern fn sqlite3_file_control(db: *Db, name: ?[*:0]const u8, op: c_int, arg: ?*anyopaque) c_int;
extern fn sqlite3_db_readonly(db: *Db, name: ?[*:0]const u8) c_int;

pub const Error = error{
    /// SQLite answered something other than what the call expects; `message` says what.
    Sqlite,
};

/// The release of SQLite that is linked in.
pub fn libversion() []const u8 {
    return std.mem.span(sqlite3_libversion());
}

/// Give SQLite its memory, all it will ever have, and start it: `heap` is its for as long
/// as the program runs, and no allocation of its smaller than `smallest` bytes is made
/// (a power of two). Once, before any other call, by the thread that will call it.
pub fn start(heap: []align(8) u8, smallest: u32) Error!void {
    if (sqlite3_config(config_heap, heap.ptr, @as(c_int, @intCast(heap.len)), @as(c_int, @intCast(smallest))) != ok) return error.Sqlite;
    if (sqlite3_initialize() != ok) return error.Sqlite;
}

/// Let go of everything `start` set up. After every database is closed.
pub fn stop() void {
    _ = sqlite3_shutdown();
}

pub fn open(path: [*:0]const u8, flags: c_int) Error!*Db {
    var db: ?*Db = null;
    if (sqlite3_open_v2(path, &db, flags, null) != ok) {
        _ = sqlite3_close(db);
        return error.Sqlite;
    }
    return db.?;
}

/// Open `path` exactly, through the VFS named (null for SQLite's default). On failure the
/// handle is closed and `failed` holds the extended result code SQLite gave.
pub fn openVfs(path: [*:0]const u8, flags: c_int, vfs: ?[*:0]const u8, failed: *c_int) Error!*Db {
    var db: ?*Db = null;
    const result = sqlite3_open_v2(path, &db, flags, vfs);
    if (result != ok) {
        failed.* = if (db) |opened| sqlite3_extended_errcode(opened) else result;
        _ = sqlite3_close(db);
        return error.Sqlite;
    }
    return db.?;
}

pub fn close(db: *Db) void {
    _ = sqlite3_close(db);
}

/// The extended result code of the last call on this database that failed.
pub fn code(db: *Db) c_int {
    return sqlite3_extended_errcode(db);
}

/// A file control on the main database file: `op` one of the `fcntl_` operations.
pub fn fileControl(db: *Db, op: c_int, arg: *c_int) Error!void {
    if (sqlite3_file_control(db, "main", op, arg) != ok) return error.Sqlite;
}

/// Whether the main database file is open for reading only: asked for so, or its file
/// could not be opened for writing.
pub fn readOnly(db: *Db) bool {
    return sqlite3_db_readonly(db, "main") == 1;
}

/// What SQLite last said went wrong on this database.
pub fn message(db: *Db) []const u8 {
    return std.mem.span(sqlite3_errmsg(db));
}

pub fn prepare(db: *Db, sql: []const u8) Error!*Statement {
    var statement: ?*Statement = null;
    if (sqlite3_prepare_v2(db, sql.ptr, @intCast(sql.len), &statement, null) != ok) return error.Sqlite;
    return statement orelse error.Sqlite;
}

pub fn finalize(statement: *Statement) void {
    _ = sqlite3_finalize(statement);
}

/// Take the statement one step: true when it has a row to read, false when it is done.
pub fn step(statement: *Statement) Error!bool {
    return switch (sqlite3_step(statement)) {
        row => true,
        done => false,
        else => error.Sqlite,
    };
}

pub fn reset(statement: *Statement) void {
    _ = sqlite3_reset(statement);
}

/// Parameters are counted from 1, as SQLite counts them. `text` must outlive the step.
pub fn bindInt(statement: *Statement, index: u31, value: i64) Error!void {
    if (sqlite3_bind_int64(statement, index, value) != ok) return error.Sqlite;
}

pub fn bindText(statement: *Statement, index: u31, text: []const u8) Error!void {
    if (sqlite3_bind_text(statement, index, text.ptr, @intCast(text.len), null) != ok) return error.Sqlite;
}

pub fn bindNull(statement: *Statement, index: u31) Error!void {
    if (sqlite3_bind_null(statement, index) != ok) return error.Sqlite;
}

/// `bytes` must outlive the step.
pub fn bindBlob(statement: *Statement, index: u31, bytes: []const u8) Error!void {
    if (sqlite3_bind_blob(statement, index, bytes.ptr, @intCast(bytes.len), null) != ok) return error.Sqlite;
}

/// Columns are counted from 0. A text's bytes are SQLite's until the next step.
pub fn columnInt(statement: *Statement, column: u31) i64 {
    return sqlite3_column_int64(statement, column);
}

/// Whether the column's value is NULL.
pub fn columnIsNull(statement: *Statement, column: u31) bool {
    return sqlite3_column_type(statement, column) == null_type;
}

pub fn columnText(statement: *Statement, column: u31) []const u8 {
    const text = sqlite3_column_text(statement, column) orelse return "";
    return text[0..@intCast(sqlite3_column_bytes(statement, column))];
}

/// A blob's bytes, SQLite's until the next step; empty for NULL.
pub fn columnBlob(statement: *Statement, column: u31) []const u8 {
    const bytes = sqlite3_column_blob(statement, column) orelse return "";
    const many: [*]const u8 = @ptrCast(bytes);
    return many[0..@intCast(sqlite3_column_bytes(statement, column))];
}

/// Rows the last INSERT, UPDATE or DELETE on this database changed, not counting what a
/// foreign key's action changed.
pub fn changes(db: *Db) u32 {
    return @intCast(sqlite3_changes(db));
}

/// Run a statement that gives no rows.
pub fn exec(db: *Db, sql: []const u8) Error!void {
    const statement = try prepare(db, sql);
    defer finalize(statement);
    while (try step(statement)) {}
}

/// Run every statement of `sql` in order, rows unread: a script such as the schema's.
pub fn execScript(db: *Db, sql: [*:0]const u8) Error!void {
    if (sqlite3_exec(db, sql, null, null, null) != ok) return error.Sqlite;
}

/// Bytes of its memory in use: 0 always, since it is compiled without that bookkeeping;
/// kept so a test can say so.
pub fn memoryUsed() i64 {
    return sqlite3_memory_used();
}

const testing = std.testing;

/// The tests' heap: SQLite is started once for the test program and keeps this.
var test_heap: [4 * 1024 * 1024]u8 align(8) = undefined;
var test_started = false;

/// Start SQLite for the test program, once, whichever file's tests come first.
pub fn startForTests() !void {
    if (test_started) return;
    try start(&test_heap, 64);
    test_started = true;
}

test "the SQLite linked in is the release this file and the source's own header name" {
    try testing.expectEqualStrings(version, libversion());
}

test "a database in memory, within the buffer it was given: made, written, read along an index" {
    try startForTests();
    const db = try open(":memory:", open_readwrite | open_create);
    defer close(db);
    try exec(db, "CREATE TABLE track (id INTEGER PRIMARY KEY, title TEXT NOT NULL COLLATE NOCASE, bpm_x100 INTEGER)");
    try exec(db, "CREATE INDEX track_title ON track (title, id)");
    const insert = try prepare(db, "INSERT INTO track (title, bpm_x100) VALUES (?1, ?2)");
    defer finalize(insert);
    const titles = [_][]const u8{ "sirens", "Blue Green Red", "fried", "Dum, Dumb, and Dumber" };
    for (titles, 0..) |title, i| {
        try bindText(insert, 1, title);
        try bindInt(insert, 2, @intCast(12_000 + 100 * i));
        try testing.expect(!try step(insert));
        reset(insert);
    }
    // a screen of rows along the index from a key, as the browser reads: after "d", two rows
    const page = try prepare(db, "SELECT title, bpm_x100 FROM track WHERE title > ?1 ORDER BY title, id LIMIT 2");
    defer finalize(page);
    try bindText(page, 1, "c");
    try testing.expect(try step(page));
    try testing.expectEqualStrings("Dum, Dumb, and Dumber", columnText(page, 0));
    try testing.expectEqual(@as(i64, 12_300), columnInt(page, 1));
    try testing.expect(try step(page));
    try testing.expectEqualStrings("fried", columnText(page, 0));
    try testing.expect(!try step(page));
}

test "what is wrong is said: a statement that does not parse, and its message" {
    try startForTests();
    const db = try open(":memory:", open_readwrite | open_create);
    defer close(db);
    try testing.expectError(error.Sqlite, prepare(db, "SELEKT 1"));
    try testing.expect(std.mem.indexOf(u8, message(db), "syntax error") != null);
    // a string in double quotes is an identifier, never a literal
    try testing.expectError(error.Sqlite, prepare(db, "SELECT \"no such column\""));
}

test "memory beyond the buffer is refused, not taken from elsewhere" {
    try startForTests();
    const db = try open(":memory:", open_readwrite | open_create);
    defer close(db);
    try exec(db, "CREATE TABLE blob (id INTEGER PRIMARY KEY, bytes BLOB)");
    // a value larger than the whole buffer cannot be made
    try testing.expectError(error.Sqlite, exec(db, "INSERT INTO blob (bytes) VALUES (zeroblob(8000000))"));
    // and the database goes on working within it
    try exec(db, "INSERT INTO blob (bytes) VALUES (zeroblob(1000))");
}
