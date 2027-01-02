//! For tests: a file system for SQLite that is held in memory and knows what of it is on the
//! disk, and a plan of what fails, for this one and for a test's own files.
//!
//! What was written is on the disk once it was synced, a page of 4 KiB at a time. A sync that
//! fails may lose what it was to bring there, as Linux then takes the pages for written. A
//! new or a removed name is on the disk with the first sync of a new file, as SQLite's own file
//! systems sync the folder then.
const std = @import("std");
const sqlite = @import("sqlite.zig");
const testing = std.testing;

pub const name = "zlktr-faults";

/// What fails, counted from 0 over every write, cut, sync, new file and removal.
pub const Plan = struct {
    /// This one alone.
    once: ?usize = null,
    /// This one and all that follow: a program that is stopped there, or a disk that is gone.
    from: ?usize = null,
    /// A sync that fails loses what it was for.
    loses: bool = false,
};

pub var count: usize = 0;
var plan: ?Plan = null;

/// Begins the plan, and counts from 0.
pub fn begin(the: Plan) void {
    plan = the;
    count = 0;
}

/// None fails from here on, and none is counted.
pub fn stop() void {
    plan = null;
}

/// Whether the next one fails.
pub fn spent() bool {
    const is = plan orelse return false;
    defer count += 1;
    return count == is.once or count >= is.from orelse std.math.maxInt(usize);
}

pub fn loses() bool {
    return plan != null and plan.?.loses;
}

const page_bytes = 4096;

/// A file's bytes, now and on the disk, whatever names it has.
const Bytes = struct {
    now: std.ArrayList(u8) = .empty,
    disk: std.ArrayList(u8) = .empty,
    /// The pages that were written since they were on the disk.
    dirty: std.AutoArrayHashMapUnmanaged(usize, void) = .empty,

    fn resize(list: *std.ArrayList(u8), to: usize) void {
        const from = list.items.len;
        list.resize(arena.allocator(), to) catch unreachable;
        if (to > from) @memset(list.items[from..], 0);
    }
    fn write(self: *Bytes, bytes: []const u8, at: usize) void {
        if (bytes.len == 0) return;
        if (self.now.items.len < at + bytes.len) resize(&self.now, at + bytes.len);
        @memcpy(self.now.items[at..][0..bytes.len], bytes);
        for (at / page_bytes..(at + bytes.len - 1) / page_bytes + 1) |page| self.dirty.put(arena.allocator(), page, {}) catch unreachable;
    }
    fn toDisk(self: *Bytes, page: usize) void {
        const from = page * page_bytes;
        const to = @min(from + page_bytes, self.now.items.len);
        if (to <= from) return;
        if (self.disk.items.len < to) resize(&self.disk, to);
        @memcpy(self.disk.items[from..to], self.now.items[from..to]);
    }
    fn sync(self: *Bytes) void {
        for (self.dirty.keys()) |page| self.toDisk(page);
        resize(&self.disk, self.now.items.len);
        self.dirty.clearRetainingCapacity();
    }
};

const Name = struct { path: []const u8, now: ?*Bytes, disk: ?*Bytes };

var arena: std.heap.ArenaAllocator = .init(std.heap.page_allocator);
var names: std.ArrayList(Name) = .empty;

/// What reaches the disk of what was not synced as the power goes.
pub const Left = union(enum) {
    nothing,
    /// All but each file's first page.
    all_but_first,
    /// Each page and each name by chance.
    some: std.Random,
};

/// Every file is as the disk has it. None is open.
pub fn losePower(left: Left) void {
    for (names.items) |*is| {
        for ([_]?*Bytes{ is.now, if (is.now == is.disk) null else is.disk }) |of| if (of) |bytes| {
            for (bytes.dirty.keys()) |page| if (switch (left) {
                .nothing => false,
                .all_but_first => page != 0,
                .some => |by| by.boolean(),
            }) bytes.toDisk(page);
            bytes.dirty.clearRetainingCapacity();
            bytes.now.clearRetainingCapacity();
            bytes.now.appendSlice(arena.allocator(), bytes.disk.items) catch unreachable;
        };
        const reaches = switch (left) {
            .nothing => false,
            .all_but_first => true,
            .some => |by| by.boolean(),
        };
        if (reaches) is.disk = is.now else is.now = is.disk;
    }
}

/// No file there is. SQLite is started, and has none of them open.
pub fn clear() !void {
    if (!registered) {
        if (sqlite3_vfs_register(&vfs, 0) != sqlite.ok) return error.Sqlite;
        registered = true;
    }
    stop();
    names = .empty;
    _ = arena.reset(.retain_capacity);
}

fn named(path: []const u8) ?*Name {
    for (names.items) |*is| if (std.mem.eql(u8, is.path, path)) return is;
    return null;
}

// --- As SQLite calls it

extern fn sqlite3_vfs_register(vfs: *sqlite.Vfs, default: c_int) c_int;
var registered = false;

const io_read_short = 10 | 2 << 8;
const io_write = 10 | 3 << 8;
const io_sync = 10 | 4 << 8;
const io_truncate = 10 | 6 << 8;
const io_delete = 10 | 10 << 8;
const not_found = 12;

const File = extern struct { base: sqlite.File, path: [*:0]const u8, bytes: *Bytes };

var vfs: sqlite.Vfs = .{
    .version = 1,
    .file_bytes = @sizeOf(File),
    .path_most = 512,
    .next = null,
    .name = name,
    .data = null,
    .open = open,
    .delete = delete,
    .access = access,
    .full_path = fullPath,
    .libraries = @splat(null),
    .random = random,
    .sleep = sleep,
    .time = time,
    .last_error = null,
};

const methods: sqlite.Methods = .{
    .version = 1,
    .close = close,
    .read = read,
    .write = write,
    .truncate = truncate,
    .sync = sync,
    .size = size,
    .lock = lock,
    .unlock = lock,
    .reserved = reserved,
    .control = control,
    .sector = sector,
    .device = device,
};

fn ours(file: *sqlite.File) *File {
    return @fieldParentPtr("base", file);
}

fn open(_: *sqlite.Vfs, path: ?[*:0]const u8, file: *sqlite.File, flags: c_int, out: ?*c_int) callconv(.c) c_int {
    file.methods = null;
    const its = std.mem.span(path orelse return sqlite.cantopen);
    const is = named(its) orelse new: {
        const a = arena.allocator();
        names.append(a, .{ .path = a.dupe(u8, its) catch unreachable, .now = null, .disk = null }) catch unreachable;
        break :new &names.items[names.items.len - 1];
    };
    if (is.now == null) {
        if (flags & sqlite.open_create == 0 or spent()) return sqlite.cantopen;
        is.now = arena.allocator().create(Bytes) catch unreachable;
        is.now.?.* = .{};
    }
    ours(file).* = .{ .base = .{ .methods = &methods }, .path = path.?, .bytes = is.now.? };
    if (out) |gives| gives.* = flags;
    return sqlite.ok;
}

fn delete(_: *sqlite.Vfs, path: [*:0]const u8, sync_folder: c_int) callconv(.c) c_int {
    if (spent()) return io_delete;
    const is = named(std.mem.span(path)) orelse return sqlite.ok;
    is.now = null;
    if (sync_folder != 0) is.disk = null;
    return sqlite.ok;
}

fn access(_: *sqlite.Vfs, path: [*:0]const u8, _: c_int, out: *c_int) callconv(.c) c_int {
    out.* = @intFromBool(if (named(std.mem.span(path))) |is| is.now != null else false);
    return sqlite.ok;
}

fn fullPath(_: *sqlite.Vfs, path: [*:0]const u8, room: c_int, out: [*]u8) callconv(.c) c_int {
    const its = std.mem.span(path);
    if (its.len >= room) return sqlite.cantopen;
    @memcpy(out[0 .. its.len + 1], path[0 .. its.len + 1]);
    return sqlite.ok;
}

fn random(_: *sqlite.Vfs, len: c_int, out: [*]u8) callconv(.c) c_int {
    @memset(out[0..@intCast(len)], 7);
    return len;
}

fn sleep(_: *sqlite.Vfs, _: c_int) callconv(.c) c_int {
    return 0;
}

fn time(_: *sqlite.Vfs, out: *f64) callconv(.c) c_int {
    out.* = 2_461_000;
    return sqlite.ok;
}

fn close(file: *sqlite.File) callconv(.c) c_int {
    file.methods = null;
    return sqlite.ok;
}

fn read(file: *sqlite.File, out: [*]u8, len: c_int, from: i64) callconv(.c) c_int {
    const into = out[0..@intCast(len)];
    const has = ours(file).bytes.now.items;
    const rest = has[@min(has.len, @as(usize, @intCast(from)))..];
    const n = @min(rest.len, into.len);
    @memcpy(into[0..n], rest[0..n]);
    @memset(into[n..], 0);
    return if (n == into.len) sqlite.ok else io_read_short;
}

fn write(file: *sqlite.File, bytes: [*]const u8, len: c_int, from: i64) callconv(.c) c_int {
    const all = bytes[0..@intCast(len)];
    const fails = spent();
    ours(file).bytes.write(all[0..if (fails) all.len / 2 else all.len], @intCast(from));
    // a full disk and a broken one by turns
    return if (!fails) sqlite.ok else if (count % 2 == 0) sqlite.full else io_write;
}

fn truncate(file: *sqlite.File, to: i64) callconv(.c) c_int {
    if (spent()) return io_truncate;
    Bytes.resize(&ours(file).bytes.now, @intCast(to));
    return sqlite.ok;
}

fn sync(file: *sqlite.File, _: c_int) callconv(.c) c_int {
    const bytes = ours(file).bytes;
    if (spent()) {
        if (loses()) bytes.dirty.clearRetainingCapacity();
        return io_sync;
    }
    bytes.sync();
    if (named(std.mem.span(ours(file).path))) |is| if (is.now == bytes) {
        is.disk = bytes;
    };
    return sqlite.ok;
}

fn size(file: *sqlite.File, out: *i64) callconv(.c) c_int {
    out.* = @intCast(ours(file).bytes.now.items.len);
    return sqlite.ok;
}

// one program alone has it
fn lock(_: *sqlite.File, _: c_int) callconv(.c) c_int {
    return sqlite.ok;
}

fn reserved(_: *sqlite.File, out: *c_int) callconv(.c) c_int {
    out.* = 0;
    return sqlite.ok;
}

fn control(_: *sqlite.File, _: c_int, _: ?*anyopaque) callconv(.c) c_int {
    return not_found;
}

fn sector(_: *sqlite.File) callconv(.c) c_int {
    return page_bytes;
}

/// As SQLite's own say it: a write that the power cuts changes no byte beside its own.
fn device(_: *sqlite.File) callconv(.c) c_int {
    return 0x1000;
}

test "what was synced is there after the power went, and what was not is not" {
    try sqlite.startForTests();
    try clear();
    const flags = sqlite.open_readwrite | sqlite.open_create;
    var file: File = undefined;
    try testing.expectEqual(sqlite.ok, open(&vfs, "a", &file.base, flags, null));
    _ = write(&file.base, "first", 5, 0);
    _ = sync(&file.base, 0);
    _ = write(&file.base, "other", 5, 0);
    _ = write(&file.base, "more", 4, 2 * page_bytes);
    losePower(.nothing);
    try testing.expectEqualStrings("first", named("a").?.now.?.now.items);
    begin(.{ .once = 1, .loses = true });
    _ = write(&file.base, "other", 5, 0);
    try testing.expectEqual(io_sync, sync(&file.base, 0));
    try testing.expectEqual(sqlite.ok, sync(&file.base, 0));
    losePower(.nothing);
    try testing.expectEqualStrings("first", named("a").?.now.?.now.items);
    stop();
    // a name that is removed is back, with the bytes it had, where a new one was not synced
    _ = delete(&vfs, "a", 0);
    try testing.expectEqual(sqlite.ok, open(&vfs, "a", &file.base, flags, null));
    _ = write(&file.base, "new", 3, 0);
    losePower(.nothing);
    try testing.expectEqualStrings("first", named("a").?.now.?.now.items);
}
