//! For tests: a file system for SQLite that is the default one, until a write, a cut or a sync
//! that was chosen fails, once or from there on.
const std = @import("std");
const sqlite = @import("sqlite.zig");

pub const name = "zlktr-faults";

/// How many writes, cuts, syncs and removals there were since `from`.
pub var count: usize = 0;
var counts = false;
var fails_at: ?usize = null;
var for_good = false;

/// Counts from here on, and fails at number `at`, null for never.
pub fn from(at: ?usize, good: bool) void {
    count = 0;
    counts = true;
    fails_at = at;
    for_good = good;
}

/// None fails from here on, and none is counted.
pub fn stop() void {
    counts = false;
}

/// Whether the next one fails.
fn spent() bool {
    if (!counts) return false;
    defer count += 1;
    const at = fails_at orelse return false;
    return count == at or for_good and count > at;
}

const full = sqlite.full;
const io_write = 10 | 3 << 8;
const io_sync = 10 | 4 << 8;
const io_truncate = 10 | 6 << 8;
const io_delete = 10 | 10 << 8;

/// `sqlite3_vfs` and `sqlite3_io_methods` (sqlite3.h, "OS Interface Object"), to what is used.
const Vfs = extern struct {
    version: c_int,
    file_bytes: c_int,
    path_most: c_int,
    next: ?*Vfs,
    name: [*:0]const u8,
    data: ?*anyopaque,
    open: *const fn (*Vfs, ?[*:0]const u8, *File, c_int, ?*c_int) callconv(.c) c_int,
    delete: *const fn (*Vfs, [*:0]const u8, c_int) callconv(.c) c_int,
    // the other ones are given on as they are: access, full path, four of libraries, randomness,
    // sleep, time, last error, and time as a number
    others: [11]?*const anyopaque,
};

const Methods = extern struct {
    version: c_int,
    close: *const fn (*File) callconv(.c) c_int,
    read: *const fn (*File, *anyopaque, c_int, i64) callconv(.c) c_int,
    write: *const fn (*File, *const anyopaque, c_int, i64) callconv(.c) c_int,
    truncate: *const fn (*File, i64) callconv(.c) c_int,
    sync: *const fn (*File, c_int) callconv(.c) c_int,
    size: *const fn (*File, *i64) callconv(.c) c_int,
    lock: *const fn (*File, c_int) callconv(.c) c_int,
    unlock: *const fn (*File, c_int) callconv(.c) c_int,
    reserved: *const fn (*File, *c_int) callconv(.c) c_int,
    control: *const fn (*File, c_int, ?*anyopaque) callconv(.c) c_int,
    sector: *const fn (*File) callconv(.c) c_int,
    device: *const fn (*File) callconv(.c) c_int,
};

const File = extern struct { methods: ?*const Methods };

extern fn sqlite3_vfs_find(name: ?[*:0]const u8) ?*Vfs;
extern fn sqlite3_vfs_register(vfs: *Vfs, default: c_int) c_int;

var under: *Vfs = undefined;
var ours: Vfs = undefined;
var registered = false;

/// Registers it, once. SQLite is started.
pub fn register() !void {
    if (registered) return;
    under = sqlite3_vfs_find(null) orelse return error.Sqlite;
    ours = under.*;
    ours.version = 2;
    ours.file_bytes = ahead + under.file_bytes;
    ours.next = null;
    ours.name = name;
    ours.open = open;
    ours.delete = delete;
    if (sqlite3_vfs_register(&ours, 0) != sqlite.ok) return error.Sqlite;
    registered = true;
}

/// Our file lies ahead of the one of the file system under it.
const ahead = 16;

fn its(file: *File) *File {
    const bytes: [*]align(8) u8 = @ptrCast(@alignCast(file));
    return @ptrCast(@alignCast(bytes + ahead));
}

fn open(_: *Vfs, path: ?[*:0]const u8, file: *File, flags: c_int, out: ?*c_int) callconv(.c) c_int {
    const is = under.open(under, path, its(file), flags, out);
    file.methods = if (its(file).methods != null) &methods else null;
    return is;
}

fn delete(_: *Vfs, path: [*:0]const u8, sync_folder: c_int) callconv(.c) c_int {
    return if (spent()) io_delete else under.delete(under, path, sync_folder);
}

const methods: Methods = .{
    .version = 1,
    .close = given("close"),
    .read = given("read"),
    .write = write,
    .truncate = truncate,
    .sync = sync,
    .size = given("size"),
    .lock = given("lock"),
    .unlock = given("unlock"),
    .reserved = given("reserved"),
    .control = given("control"),
    .sector = given("sector"),
    .device = given("device"),
};

/// The method of the file under it, as it is.
fn given(comptime method: []const u8) @FieldType(Methods, method) {
    return switch (@typeInfo(@typeInfo(@FieldType(Methods, method)).pointer.child).@"fn".param_types.len) {
        1 => struct {
            fn call(file: *File) callconv(.c) c_int {
                return @field(its(file).methods.?, method)(its(file));
            }
        }.call,
        2 => struct {
            fn call(file: *File, a: Param(method, 1)) callconv(.c) c_int {
                return @field(its(file).methods.?, method)(its(file), a);
            }
        }.call,
        3 => struct {
            fn call(file: *File, a: Param(method, 1), b: Param(method, 2)) callconv(.c) c_int {
                return @field(its(file).methods.?, method)(its(file), a, b);
            }
        }.call,
        else => struct {
            fn call(file: *File, a: Param(method, 1), b: Param(method, 2), c: Param(method, 3)) callconv(.c) c_int {
                return @field(its(file).methods.?, method)(its(file), a, b, c);
            }
        }.call,
    };
}

fn Param(comptime method: []const u8, comptime i: usize) type {
    return @typeInfo(@typeInfo(@FieldType(Methods, method)).pointer.child).@"fn".param_types[i].?;
}

fn write(file: *File, bytes: *const anyopaque, len: c_int, at: i64) callconv(.c) c_int {
    // a full disk and a broken one by turns
    return if (spent()) (if (count % 2 == 0) full else io_write) else its(file).methods.?.write(its(file), bytes, len, at);
}

fn truncate(file: *File, to: i64) callconv(.c) c_int {
    return if (spent()) io_truncate else its(file).methods.?.truncate(its(file), to);
}

fn sync(file: *File, flags: c_int) callconv(.c) c_int {
    return if (spent()) io_sync else its(file).methods.?.sync(its(file), flags);
}
