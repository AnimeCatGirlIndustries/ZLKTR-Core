//! A library open for use: its connection, the fold its keys were made by, and the fixed
//! set of statements, prepared once. docs/spec/schema.md, The fixed statements.
//!
//! PLACED: a `Library` is opened in storage the caller gives (about a kilobyte: the articles
//! and the handles), and is not moved or copied while open, since a browse and a write
//! batch hold a pointer to it. Used from one thread at a time.
const std = @import("std");
const core = @import("zlktr_core");
const constants = core.constants;
const sortkey = core.sortkey;
const sqlite = @import("sqlite.zig");
const connection = @import("connection.zig");
const statements = @import("statements.zig");

const Connection = connection.Connection;
const Error = connection.Error;

/// What the library's `meta` says of the fold that made its keys.
pub const Fold = union(enum) {
    /// This build's fold, with the articles the library's keys dropped: a typed prefix and
    /// a track's new text are folded with them.
    known: sortkey.Articles,
    /// Another version, none written, or articles over `Articles`' caps: the library sorts
    /// by the keys it holds, and what needs new text folded is refused as `UnknownFold`.
    unknown,
};

pub const Library = struct {
    connection: Connection,
    fold: Fold,
    statements: statements.Statements,

    /// Open a library on `opened`, a connection `create`, `openDrive` or `openLocal` made:
    /// read the fold's version and articles from `meta` and prepare every statement. On
    /// success `self` owns the connection and closes it at `close`; on failure the
    /// connection is still the caller's, open.
    pub fn open(self: *Library, opened: Connection) Error!void {
        self.connection = opened;
        self.fold = try readFold(opened.db);
        self.statements.prepare(opened.db) catch return connection.errorOf(sqlite.code(opened.db));
    }

    /// Finalize every statement and close the connection. Nothing of `self` is used after.
    pub fn close(self: *Library) void {
        self.statements.finalize();
        self.connection.close();
    }

    /// The articles to fold new text with, or `UnknownFold`.
    pub fn articles(self: *const Library) Error!*const sortkey.Articles {
        return switch (self.fold) {
            .known => |*a| a,
            .unknown => error.UnknownFold,
        };
    }
};

/// The fold `meta` names: known when its version is this build's and its articles, absent
/// or present, are within `Articles`' caps. Two searches of `meta`'s key.
fn readFold(db: *sqlite.Db) Error!Fold {
    const read = sqlite.prepare(db, "SELECT value FROM meta WHERE key = ?1") catch return connection.errorOf(sqlite.code(db));
    defer sqlite.finalize(read);
    sqlite.bindText(read, 1, constants.schema.meta_fold_version) catch return connection.errorOf(sqlite.code(db));
    if (!(sqlite.step(read) catch return connection.errorOf(sqlite.code(db)))) return .unknown;
    if (sqlite.columnIsNull(read, 0) or sqlite.columnInt(read, 0) != constants.sort_key.version) return .unknown;
    sqlite.reset(read);
    sqlite.bindText(read, 1, constants.schema.meta_fold_articles) catch return connection.errorOf(sqlite.code(db));
    if (!(sqlite.step(read) catch return connection.errorOf(sqlite.code(db)))) return .{ .known = sortkey.Articles.english };
    const parsed = sortkey.Articles.parse(sqlite.columnText(read, 0)) catch return .unknown;
    return .{ .known = parsed };
}

const testing = std.testing;

test "a library made is opened with the fold it was made with; another version or a list too long is an unknown fold, and still opens" {
    try sqlite.startForTests();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var buffer: [256]u8 = undefined;
    const path = try connection.testPath(&tmp, "library.db", &buffer);
    {
        var identity = connection.test_identity;
        identity.articles = "the die";
        const made = try connection.create(path, null, .{ .drive = connection.test_drive }, identity);
        var library: Library = undefined;
        library.open(made) catch |err| {
            made.close();
            return err;
        };
        defer library.close();
        const a = try library.articles();
        try testing.expectEqual(@as(u8, 2), a.count);
        try testing.expectEqualStrings("die", a.get(1));
        // the self row
        const self_row = try sqlite.prepare(library.connection.db, "SELECT uid, kind, name, rev FROM library WHERE is_self = 1");
        defer sqlite.finalize(self_row);
        try testing.expect(try sqlite.step(self_row));
        try testing.expectEqual(@as(i64, 0x1111), sqlite.columnInt(self_row, 0));
        try testing.expectEqual(@as(i64, 1), sqlite.columnInt(self_row, 1));
        try testing.expectEqualStrings("A Drive", sqlite.columnText(self_row, 2));
        try testing.expectEqual(@as(i64, 0), sqlite.columnInt(self_row, 3));
    }
    const cases = [_][]const u8{
        "UPDATE meta SET value = 2 WHERE key = 'fold_version'",
        "DELETE FROM meta WHERE key = 'fold_version'",
        "INSERT INTO meta (key, value) VALUES ('fold_version', 1) ON CONFLICT (key) DO UPDATE SET value = 1; UPDATE meta SET value = 'a b c d e f g h i j k l m n o p q' WHERE key = 'fold_articles'",
    };
    for (cases) |change| {
        {
            const db = try sqlite.open(path, sqlite.open_readwrite);
            defer sqlite.close(db);
            var text: [256]u8 = undefined;
            try sqlite.execScript(db, try std.mem.printSentinel(&text, "{s}", .{change}, 0));
        }
        const opened = try connection.openDrive(path, .{}, connection.test_drive);
        var library: Library = undefined;
        library.open(opened) catch |err| {
            opened.close();
            return err;
        };
        defer library.close();
        try testing.expectEqual(Fold.unknown, std.meta.activeTag(library.fold));
        try testing.expectError(error.UnknownFold, library.articles());
    }
    // no articles row at all: English "the"
    {
        const db = try sqlite.open(path, sqlite.open_readwrite);
        defer sqlite.close(db);
        try sqlite.exec(db, "DELETE FROM meta WHERE key = 'fold_articles'");
    }
    const opened = try connection.openDrive(path, .{}, connection.test_drive);
    var library: Library = undefined;
    library.open(opened) catch |err| {
        opened.close();
        return err;
    };
    defer library.close();
    try testing.expectEqualStrings("the", (try library.articles()).get(0));
}

test "articles over their caps, or not UTF-8, are refused when a library is made" {
    try sqlite.startForTests();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var buffer: [256]u8 = undefined;
    const path = try connection.testPath(&tmp, "library.db", &buffer);
    var identity = connection.test_identity;
    identity.articles = "a b c d e f g h i j k l m n o p q";
    try testing.expectError(error.UnknownFold, connection.create(path, null, .{ .drive = connection.test_drive }, identity));
    identity.articles = "\xff";
    try testing.expectError(error.InvalidText, connection.create(path, null, .{ .drive = connection.test_drive }, identity));
}
