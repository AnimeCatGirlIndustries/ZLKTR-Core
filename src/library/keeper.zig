//! The files beside a library's database, and the one that writes them: the track store, the
//! packs and the small waveforms. docs/spec/schema.md, "The trial".
//!
//! A keeper is its program's one writer: it is used from one thread, the same as the library's
//! connection, and it holds a lock that keeps another program's out. `Rows` is a copy of its
//! own, which any thread may read.
const std = @import("std");
const builtin = @import("builtin");
const core = @import("zlktr_core");
const trial = @import("trial.zig");
const constants = core.constants.schema;
const ids = core.ids;
const pack = core.pack;
const small = core.small;
const store = core.store;
const tags = core.tags;
const Allocator = std.mem.Allocator;
const File = std.Io.File;
const Io = std.Io;
const Library = trial.Library;
const XxHash64 = std.hash.XxHash64;

pub const Error = error{
    /// Another program writes this library.
    Held,
    /// The store is not there, or its bytes are not those that were written.
    StoreDamaged,
    /// The store is of another form: the library is made anew.
    AnotherForm,
    /// A file could not be read, written or brought onto the disk. Nothing is named that was
    /// not.
    FilesFailed,
    /// The disk has no more room, and as `FilesFailed`.
    NoSpace,
    /// A table has no more room: 9,999 packs, 16 million tracks, or 2 GiB of one column's text.
    Full,
} || trial.Error || Allocator.Error || Io.Cancelable;

/// A library's tracks as they are: what the store has, and every change since in its place.
pub const Rows = struct {
    arena: std.heap.ArenaAllocator.State = .{},
    /// In the order of their uids.
    list: []const store.Row = &.{},
    /// What the store in use says of those that changed since.
    replaced: []const store.Row = &.{},
    /// The last change that is in them.
    through: u64 = 0,

    pub fn deinit(self: *Rows, gpa: Allocator) void {
        self.arena.promote(gpa).deinit();
        self.* = undefined;
    }

    /// Where the track is in `list`, null for one that is not there.
    pub fn find(self: *const Rows, uid: ids.Uid) ?u32 {
        const at = std.sort.lowerBound(store.Row, self.list, uid.value(), struct {
            fn order(wanted: u64, row: store.Row) std.math.Order {
                return std.math.order(wanted, row.uid.value());
            }
        }.order);
        return if (at < self.list.len and self.list[at].uid == uid) @intCast(at) else null;
    }
};

/// A track's entry for a pack, as its maker hands it over.
pub const Picture = struct {
    what: pack.What,
    body: []const u8,
};

/// What was made of one track's sound, each null for what was not.
pub const Pictures = struct {
    whole: ?Picture = null,
    rows: ?Picture = null,
    small: ?*const small.Waveform = null,
};

const Names = struct {
    const lock = "writer.lock";
    const Kind = enum { tracks, pack, waveforms };

    fn of(kind: Kind, n: u32, buffer: *[32]u8) []const u8 {
        return (switch (kind) {
            .tracks => std.fmt.bufPrint(buffer, "tracks-{d}.arrow", .{n}),
            .pack => std.fmt.bufPrint(buffer, "pack-{d:0>4}.zpk", .{n}),
            .waveforms => std.fmt.bufPrint(buffer, "waveforms-{d}.small", .{n}),
        }) catch unreachable;
    }

    /// The number in a name of that kind, null for every other name.
    fn number(kind: Kind, name: []const u8) ?u32 {
        const dash = std.mem.indexOfScalar(u8, name, '-') orelse return null;
        const dot = std.mem.indexOfScalarPos(u8, name, dash, '.') orelse return null;
        const is = std.fmt.parseUnsigned(u32, name[dash + 1 .. dot], 10) catch return null;
        var buffer: [32]u8 = undefined;
        return if (std.mem.eql(u8, name, of(kind, is, &buffer))) is else null;
    }
};

pub const Keeper = struct {
    gpa: Allocator,
    io: Io,
    dir: Io.Dir,
    library: *Library,
    uid: ids.Uid,
    lock: File,
    small_number: u32,
    small_file: File,
    /// A bit a place of the small waveforms' file that a track had when the store in use was
    /// written, or got since. So one is written over only once no store and no change names it.
    taken: std.DynamicBitSetUnmanaged = .{},
    /// The pack that is filled, and where its last entry that was named ends.
    filling: u16 = 1,
    filled: u64 = 0,
    pack_file: ?File = null,
    /// Where an entry's head is built.
    head: *[pack.head_room]u8,

    /// Takes the library's files into its care, and gives its tracks. `dir` is the folder that
    /// has the database, opened to be listed. `library` and `dir` stay the caller's and outlive
    /// the keeper. A file there with a name of these that the library does not name is removed.
    pub fn open(gpa: Allocator, io: Io, dir: Io.Dir, library: *Library) Error!struct { Keeper, Rows } {
        const lock = dir.createFile(io, Names.lock, .{ .truncate = false, .lock = .exclusive, .lock_nonblocking = true }) catch |e|
            return if (e == error.WouldBlock) error.Held else failure(e);
        errdefer lock.close(io);
        var rows = try load(gpa, io, dir, library);
        errdefer rows.deinit(gpa);
        const head = try gpa.create([pack.head_room]u8);
        errdefer gpa.destroy(head);
        var self: Keeper = .{
            .gpa = gpa,
            .io = io,
            .dir = dir,
            .library = library,
            .uid = try library.uid(),
            .lock = lock,
            .small_number = undefined,
            .small_file = undefined,
            .head = head,
        };
        errdefer self.taken.deinit(gpa);
        try self.openSmall();
        errdefer self.small_file.close(io);
        try self.survey(&.{ rows.list, rows.replaced });
        try self.sweep(&.{ rows.list, rows.replaced });
        return .{ self, rows };
    }

    pub fn close(self: *Keeper) void {
        if (self.pack_file) |file| file.close(self.io);
        self.small_file.close(self.io);
        self.lock.close(self.io);
        self.taken.deinit(self.gpa);
        self.gpa.destroy(self.head);
        self.* = undefined;
    }

    /// Writes what was made of a track's sound and then names it: in `row`, which is the track
    /// as it is, and in the library. What it had of the same kind is named no more. On an error
    /// the library and `row` are as they were. Not between the library's `begin` and `commit`.
    pub fn keep(self: *Keeper, row: *store.Row, made: Pictures) Error!void {
        const key = row.audio.?.key;
        var as = row.*;
        const before = .{ self.filling, self.filled };
        errdefer {
            // what was written is named by nothing, and is written over
            if (self.filling != before[0]) self.dropPack();
            self.filling, self.filled = before;
        }
        if (made.whole) |picture| as.whole = try self.putEntry(key, .whole, picture);
        if (made.rows) |picture| as.rows = try self.putEntry(key, .rows, picture);
        if (made.whole != null or made.rows != null) try fullSync(self.io, self.pack_file.?);
        if (made.small) |waveform| {
            const number = try self.freePlace();
            self.small_file.writePositionalAll(self.io, &small.seal(key, waveform), small.placeAt(number)) catch |e| return failure(e);
            try fullSync(self.io, self.small_file);
            self.taken.set(number);
            as.small = number;
        }
        errdefer if (made.small != null) self.taken.unset(as.small.?);
        try self.library.begin();
        {
            errdefer self.library.rollback();
            try self.library.change(&as);
            try self.library.commit();
        }
        row.* = as;
    }

    /// Writes the library's tracks as a new store, every change in it, and removes the one
    /// before. Nothing where no track changed since. `articles` are what the orders by text
    /// pass over. Not between the library's `begin` and `commit`.
    pub fn settle(self: *Keeper, articles: core.sortkey.Articles) Error!void {
        const was = try self.library.inUse();
        if (was != null and try self.library.lastPending() == 0) return;
        var rows = try load(self.gpa, self.io, self.dir, self.library);
        defer rows.deinit(self.gpa);
        const number = try self.next(.tracks, if (was) |is| is.store else 0);
        try self.library.use(try self.writeStore(number, rows.list, articles), rows.through);
        try self.survey(&.{rows.list});
        try self.sweep(&.{rows.list});
    }

    // --- Reading

    /// A small waveform, null where its place has not that sound's.
    pub fn readSmall(self: *Keeper, number: u32, key: ids.AudioKey) Error!?small.Waveform {
        var place: [small.place_bytes]u8 = undefined;
        if (try readUpTo(self.io, self.small_file, &place, small.placeAt(number)) != place.len) return null;
        return (small.open(key, &place) orelse return null).*;
    }

    pub const Entry = struct {
        head: pack.Head,
        /// The caller's to free.
        body: []u8,
    };

    /// An entry whole, null where the place has not that sound's of that kind and form, or it
    /// is damaged: it is made again.
    pub fn readEntry(self: *Keeper, gpa: Allocator, at: store.PackPlace, key: ids.AudioKey, kind: pack.Kind, form: u16) Error!?Entry {
        const head, const file = try self.headAt(at) orelse return null;
        defer file.close(self.io);
        if (!head.is(key, kind, form)) return null;
        const body = try gpa.alloc(u8, head.body_bytes);
        errdefer gpa.free(body);
        const whole = try readUpTo(self.io, file, body, at.at + head.layout().body_at) == body.len;
        for (0..if (whole) head.blocks() else 0) |i| {
            const from = i * pack.block_bytes;
            if (!head.passes(@intCast(i), body[from..][0..head.blockBytes(@intCast(i))])) break;
        } else if (whole) return .{ .head = head, .body = body };
        gpa.free(body);
        return null;
    }

    // --- Within

    /// The head of an entry and its pack, which the caller closes. Null where there is none.
    fn headAt(self: *Keeper, at: store.PackPlace) Error!?struct { pack.Head, File } {
        var buffer: [32]u8 = undefined;
        const file = self.dir.openFile(self.io, Names.of(.pack, at.pack, &buffer), .{}) catch |e|
            return if (e == error.FileNotFound) null else failure(e);
        errdefer file.close(self.io);
        const got = self.head[0..try readUpTo(self.io, file, self.head, at.at)];
        if (headOf(got)) |head| return .{ head, file };
        file.close(self.io);
        return null;
    }

    fn headOf(got: []const u8) ?pack.Head {
        const bytes = pack.Head.bytes(got) catch return null;
        return if (bytes <= got.len) pack.Head.read(got[0..bytes]) catch null else null;
    }

    /// Writes an entry behind the last one. It is not yet on the disk.
    fn putEntry(self: *Keeper, key: ids.AudioKey, kind: pack.Kind, picture: Picture) Error!store.PackPlace {
        std.debug.assert(picture.what.key == key and picture.what.kind == kind);
        const entry: pack.Entry = .of(picture.what, picture.body, self.head);
        while (true) {
            const file = self.pack_file orelse try self.openPack();
            const size = file.length(self.io) catch |e| return failure(e);
            const place = pack.place(self.filled, size, entry.len()) orelse {
                // an entry before this one in the same hand-over is in the full pack
                try fullSync(self.io, file);
                if (self.filling == core.constants.store.packs_most) return error.Full;
                self.dropPack();
                self.filling += 1;
                self.filled = 0;
                continue;
            };
            if (place.size != size) file.setLength(self.io, place.size) catch |e| return failure(e);
            var at: u64 = place.at;
            for ([_][]const u8{ entry.head, entry.body, entry.tail }) |part| {
                file.writePositionalAll(self.io, part, at) catch |e| return failure(e);
                at += part.len;
            }
            self.filled = at;
            return .{ .pack = self.filling, .at = place.at };
        }
    }

    fn openPack(self: *Keeper) Error!File {
        var buffer: [32]u8 = undefined;
        const file = self.dir.createFile(self.io, Names.of(.pack, self.filling, &buffer), .{ .truncate = false }) catch |e| return failure(e);
        errdefer file.close(self.io);
        try self.syncDir();
        self.pack_file = file;
        return file;
    }

    fn dropPack(self: *Keeper) void {
        if (self.pack_file) |file| file.close(self.io);
        self.pack_file = null;
    }

    /// The small waveforms' file as the library names it, or a new one where it names none or
    /// that one is not whole at its head.
    fn openSmall(self: *Keeper) Error!void {
        const named = try self.library.small();
        var buffer: [32]u8 = undefined;
        if (named) |number| {
            if (self.dir.openFile(self.io, Names.of(.waveforms, number, &buffer), .{ .mode = .read_write })) |file| {
                errdefer file.close(self.io);
                var head: [small.head_bytes]u8 = undefined;
                if (try readUpTo(self.io, file, &head, 0) == head.len and small.isHead(&head, self.uid)) {
                    self.small_number = number;
                    self.small_file = file;
                    return;
                }
                file.close(self.io);
            } else |e| if (e != error.FileNotFound) return failure(e);
        }
        const number = try self.next(.waveforms, named orelse 0);
        const file = self.dir.createFile(self.io, Names.of(.waveforms, number, &buffer), .{ .read = true, .exclusive = true }) catch |e| return failure(e);
        errdefer file.close(self.io);
        file.writePositionalAll(self.io, &small.head(self.uid), 0) catch |e| return failure(e);
        try fullSync(self.io, file);
        try self.syncDir();
        try self.library.useSmall(number);
        self.small_number = number;
        self.small_file = file;
    }

    /// The first place that no track has. The file is grown where there is none.
    fn freePlace(self: *Keeper) Error!u32 {
        var free = self.taken.iterator(.{ .kind = .unset });
        if (free.next()) |number| return @intCast(number);
        const size = self.small_file.length(self.io) catch |e| return failure(e);
        const number: u32 = @intCast(self.taken.bit_length);
        if (number >= core.constants.small.places_most) return error.Full;
        // the file may already be longer than the places that are counted
        const needed = small.placeAt(number + 1);
        const to = if (needed <= size) size else std.mem.alignForward(u64, needed, core.constants.small.grow_bytes);
        if (to != size) self.small_file.setLength(self.io, to) catch |e| return failure(e);
        try self.taken.resize(self.gpa, small.placesIn(to), false);
        return number;
    }

    /// Which places the tracks have, and where the pack that is filled ends.
    fn survey(self: *Keeper, all: []const []const store.Row) Error!void {
        var most: u32 = 0;
        var last: store.PackPlace = .{ .pack = 1, .at = 0 };
        var any = false;
        for (all) |rows| for (rows) |*row| {
            if (row.small) |number| most = @max(most, number + 1);
            inline for (.{ row.whole, row.rows }) |place| if (place) |is| {
                if (!any or is.value() > last.value()) last = is;
                any = true;
            };
        };
        if (most > core.constants.small.places_most) return error.StoreDamaged;
        self.taken.unsetAll();
        try self.taken.resize(self.gpa, most, false);
        for (all) |rows| for (rows) |*row| if (row.small) |number| self.taken.set(number);

        var filled: u64 = 0;
        if (any) {
            if (try self.headAt(last)) |is| {
                is[1].close(self.io);
                filled = last.at + is[0].layout().entry_bytes;
            } else {
                // where that one ends cannot be told, so nothing goes behind it
                if (last.pack == core.constants.store.packs_most) return error.Full;
                last = .{ .pack = last.pack + 1, .at = 0 };
            }
        }
        if (self.filling != last.pack) self.dropPack();
        self.filling = last.pack;
        self.filled = filled;
    }

    /// Removes the files of a name of these that the library names no more.
    fn sweep(self: *Keeper, all: []const []const store.Row) Error!void {
        const in_use = try self.library.inUse();
        var packs: std.StaticBitSet(core.constants.store.packs_most + 1) = .empty;
        packs.set(self.filling);
        for (all) |rows| for (rows) |*row| inline for (.{ row.whole, row.rows }) |place| if (place) |is| packs.set(is.pack);
        // a listing may pass over a name once another was removed, so it begins again then
        again: while (true) {
            var names = self.dir.iterate();
            while (names.next(self.io) catch |e| return failure(e)) |is| {
                if (is.kind != .file) continue;
                const old = if (Names.number(.tracks, is.name)) |number|
                    in_use == null or in_use.?.store != number
                else if (Names.number(.waveforms, is.name)) |number|
                    self.small_number != number
                else if (Names.number(.pack, is.name)) |number|
                    number >= 1 and number <= core.constants.store.packs_most and !packs.isSet(number)
                else
                    false;
                if (!old) continue;
                self.dir.deleteFile(self.io, is.name) catch |e| return failure(e);
                continue :again;
            }
            return;
        }
    }

    /// A number greater than `named` and than that of any file there.
    fn next(self: *Keeper, kind: Names.Kind, named: u32) Error!u32 {
        var most = named;
        var names = self.dir.iterate();
        while (names.next(self.io) catch |e| return failure(e)) |is| most = @max(most, Names.number(kind, is.name) orelse 0);
        return std.math.add(u32, most, 1) catch error.Full;
    }

    fn writeStore(self: *Keeper, number: u32, rows: []const store.Row, articles: core.sortkey.Articles) Error!trial.InUse {
        if (rows.len > core.constants.arrow.rows_most) return error.Full;
        const work = try self.gpa.alloc(store.Work, rows.len);
        defer self.gpa.free(work);
        const scratch = try self.gpa.create([store.metadata_bytes]u8);
        defer self.gpa.destroy(scratch);
        const buffer = try self.gpa.alloc(u8, constants.write_bytes);
        defer self.gpa.free(buffer);
        var name: [32]u8 = undefined;
        const file = self.dir.createFile(self.io, Names.of(.tracks, number, &name), .{ .exclusive = true }) catch |e| return failure(e);
        defer file.close(self.io);
        errdefer self.dir.deleteFile(self.io, Names.of(.tracks, number, &name)) catch {};
        var sink: Sink = .{ .io = self.io, .file = file, .buffer = buffer };
        const bytes = store.write(&sink, rows, work, articles, scratch) catch |e| return switch (e) {
            error.TooLong => error.Full,
            // none came in so
            error.InvalidUtf8 => error.Unreadable,
            else => |is| failure(is),
        };
        try sink.flush();
        std.debug.assert(bytes == sink.at);
        try fullSync(self.io, file);
        try self.syncDir();
        return .{ .store = number, .store_bytes = bytes, .store_hash = sink.hash.final() };
    }

    fn syncDir(self: *Keeper) Error!void {
        try fullSync(self.io, .{ .handle = self.dir.handle, .flags = .{ .nonblocking = false } });
    }
};

const Sink = struct {
    io: Io,
    file: File,
    buffer: []u8,
    held: usize = 0,
    at: u64 = 0,
    hash: XxHash64 = .init(constants.store_seed),

    pub fn writeAll(self: *Sink, bytes: []const u8) Error!void {
        var rest = bytes;
        while (rest.len != 0) {
            const n = @min(rest.len, self.buffer.len - self.held);
            @memcpy(self.buffer[self.held..][0..n], rest[0..n]);
            self.held += n;
            rest = rest[n..];
            if (self.held == self.buffer.len) try self.flush();
        }
    }

    fn flush(self: *Sink) Error!void {
        const run = self.buffer[0..self.held];
        self.hash.update(run);
        self.file.writePositionalAll(self.io, run, self.at) catch |e| return failure(e);
        self.at += run.len;
        self.held = 0;
    }
};

/// The library's tracks, from its store and its changes. Writes nothing.
fn load(gpa: Allocator, io: Io, dir: Io.Dir, library: *Library) Error!Rows {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    errdefer arena.deinit();
    const a = arena.allocator();
    var changes: std.ArrayList(trial.Pending) = .empty;
    defer changes.deinit(gpa);
    var through: u64 = 0;
    while (try library.nextPending(through)) |is| {
        var change = is;
        if (change.row) |*row| try own(a, row);
        try changes.append(gpa, change);
        through = is.number;
    }
    std.mem.sortUnstable(trial.Pending, changes.items, {}, struct {
        fn lessThan(_: void, x: trial.Pending, y: trial.Pending) bool {
            return x.track.value() < y.track.value();
        }
    }.lessThan);

    const old: []const store.Row = if (try library.inUse()) |is| try readStore(a, gpa, io, dir, is) else &.{};
    var list: std.ArrayList(store.Row) = try .initCapacity(a, old.len + changes.items.len);
    var replaced: std.ArrayList(store.Row) = .empty;
    var n: usize = 0;
    for (changes.items) |change| {
        while (n < old.len and old[n].uid.value() < change.track.value()) : (n += 1) list.appendAssumeCapacity(old[n]);
        if (n < old.len and old[n].uid == change.track) {
            try replaced.append(a, old[n]);
            n += 1;
        }
        if (change.row) |row| list.appendAssumeCapacity(row);
    }
    list.appendSliceAssumeCapacity(old[n..]);
    return .{ .arena = arena.state, .list = list.items, .replaced = replaced.items, .through = through };
}

fn own(a: Allocator, row: *store.Row) Allocator.Error!void {
    row.path = try a.dupe(u8, row.path);
    if (row.refusal) |word| row.refusal = try a.dupe(u8, word);
    if (row.audio) |*audio| audio.format = try a.dupe(u8, audio.format);
    for (&row.texts.values) |*text| text.* = try a.dupe(u8, text.*);
}

/// Every row of the store, its texts in the file's own bytes, which `a` has.
fn readStore(a: Allocator, gpa: Allocator, io: Io, dir: Io.Dir, is: trial.InUse) Error![]const store.Row {
    var name: [32]u8 = undefined;
    const file = dir.openFile(io, Names.of(.tracks, is.store, &name), .{}) catch |e|
        return if (e == error.FileNotFound) error.StoreDamaged else failure(e);
    defer file.close(io);
    if (is.store_bytes != file.length(io) catch |e| return failure(e)) return error.StoreDamaged;
    const bytes = try a.alloc(u8, std.math.cast(usize, is.store_bytes) orelse return error.StoreDamaged);
    if (try readUpTo(io, file, bytes, 0) != bytes.len) return error.StoreDamaged;
    if (XxHash64.hash(constants.store_seed, bytes) != is.store_hash) return error.StoreDamaged;

    const scratch = try gpa.create([store.metadata_bytes]u8);
    defer gpa.destroy(scratch);
    const memory: Memory = .{ .bytes = bytes };
    const table = (store.Store.open(memory, .{ .offset = 0, .len = bytes.len }, scratch) catch |e|
        return if (e == error.AnotherForm) error.AnotherForm else error.StoreDamaged).table;
    const rows = try a.alloc(store.Row, table.rows);
    for (rows, 0..) |*row, n| {
        row.* = rowOf(&table, memory, @intCast(n)) catch return error.StoreDamaged;
        if (row.path.len == 0 or !core.files.op.wellFormed(row.path)) return error.StoreDamaged;
        if (n != 0 and rows[n - 1].uid.value() >= row.uid.value()) return error.StoreDamaged;
    }
    return rows;
}

const Memory = struct {
    bytes: []const u8,
    pub fn readAt(self: Memory, offset: u64, buffer: []u8) error{ReadFailed}!usize {
        if (offset >= self.bytes.len) return 0;
        const from = self.bytes[@intCast(offset)..];
        const n = @min(from.len, buffer.len);
        @memcpy(buffer[0..n], from[0..n]);
        return n;
    }
};

fn rowOf(table: *const store.Table, memory: Memory, n: u32) store.Table.ReadError!store.Row {
    const Of = struct {
        table: *const store.Table,
        memory: Memory,
        n: u32,
        fn number(of: @This(), comptime T: type, column: store.Column) !?T {
            return std.math.cast(T, try of.table.number(of.memory, column, of.n) orelse return null) orelse error.Malformed;
        }
        fn needed(of: @This(), comptime T: type, column: store.Column) !T {
            return try of.number(T, column) orelse error.Malformed;
        }
        fn text(of: @This(), column: store.Column) !?[]const u8 {
            const lies = try of.table.textAt(of.memory, column, of.n) orelse return null;
            return of.memory.bytes[@intCast(lies.offset)..][0..@intCast(lies.len)];
        }
        fn place(of: @This(), column: store.Column) !?store.PackPlace {
            return store.PackPlace.from(try of.number(u64, column) orelse return null) orelse error.Malformed;
        }
    };
    const of: Of = .{ .table = table, .memory = memory, .n = n };
    var row: store.Row = .{
        .uid = .from(try of.needed(u64, .uid)),
        .root = try of.needed(u32, .root),
        .path = try of.text(.path) orelse return error.Malformed,
        .file_bytes = try of.needed(u64, .file_bytes),
        .stamp = try of.needed(u32, .stamp),
        .refusal = try of.text(.refusal),
        .audio = if (try of.number(u64, .audio_key)) |key| .{
            .key = .from(key),
            .rate_hz = try of.needed(u32, .rate_hz),
            .frames = try of.needed(u64, .frames),
            .skip = try of.needed(u32, .skip),
            .format = try of.text(.format) orelse return error.Malformed,
            .bits = try of.number(u8, .bits),
        } else null,
        .tempo = try of.number(u32, .tempo_micro_bpm),
        .rating = try of.number(u8, .rating),
        .small = try of.number(u32, .small),
        .whole = try of.place(.whole),
        .rows = try of.place(.rows),
    };
    for (std.enums.values(tags.Field)) |field| row.texts.set(field, try of.text(.of(field)) orelse "");
    return row;
}

/// What a file has from `offset` on, as much as `buffer` holds.
fn readUpTo(io: Io, file: File, buffer: []u8, offset: u64) Error!usize {
    return file.readPositionalAll(io, buffer, offset) catch |e| failure(e);
}

/// Onto the disk itself. macOS leaves the bytes in the drive's own memory on a plain sync.
fn fullSync(io: Io, file: File) Error!void {
    if (builtin.os.tag.isDarwin()) {
        while (true) {
            const is = std.c.fcntl(file.handle, std.c.F.FULLFSYNC, @as(c_int, 0));
            switch (std.c.errno(is)) {
                .SUCCESS => return,
                .INTR => continue,
                // a file system that has none gets the plain one, as SQLite does it
                .OPNOTSUPP, .NOTTY, .INVAL => break,
                else => return error.FilesFailed,
            }
        }
    }
    file.sync(io) catch |e| return failure(e);
}

fn failure(e: anyerror) Error {
    return switch (e) {
        error.NoSpaceLeft, error.DiskQuota => error.NoSpace,
        error.Canceled => error.Canceled,
        error.OutOfMemory => error.OutOfMemory,
        else => error.FilesFailed,
    };
}

// ---------------------------------------------------------------------------------------

const testing = std.testing;
const connection = @import("connection.zig");
const sqlite = @import("sqlite.zig");

/// A library in a folder of the test's own.
const Held = struct {
    tmp: testing.TmpDir,
    over: connection.Connection,
    library: Library,

    fn make(self: *Held) !void {
        try sqlite.startForTests();
        self.tmp = testing.tmpDir(.{ .iterate = true });
        errdefer self.tmp.cleanup();
        var buffer: [std.fs.max_path_bytes]u8 = undefined;
        self.over = try connection.create(try self.path(&buffer), null, .{ .cache_kib = 256, .chunk_bytes = 0 });
        errdefer self.over.close();
        try Library.found(self.over, .from(77), .drive);
        self.library = try .open(self.over);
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
        self.over = try connection.open(try self.path(&buffer), .{}, .{ .cache_kib = 256, .chunk_bytes = 0 });
        self.library = try .open(self.over);
    }

    fn path(self: *const Held, buffer: []u8) ![:0]const u8 {
        var folder: [std.fs.max_path_bytes]u8 = undefined;
        const len = try self.tmp.dir.realPath(testing.io, &folder);
        return std.mem.printSentinel(buffer, "{s}/library.db", .{folder[0..len]}, 0);
    }

    fn put(self: *Held, row: store.Row) !void {
        try self.library.begin();
        try self.library.put(&row, 1);
        try self.library.commit();
    }

    fn open(self: *Held) !struct { Keeper, Rows } {
        const is = try Keeper.open(testing.allocator, testing.io, self.tmp.dir, &self.library);
        return .{ is[0], is[1] };
    }

    /// The names there, but for the database's own and the lock.
    fn expectFiles(self: *Held, wanted: []const []const u8) !void {
        var count: usize = 0;
        var names = self.tmp.dir.iterate();
        while (try names.next(testing.io)) |is| {
            if (std.mem.startsWith(u8, is.name, "library.db") or std.mem.eql(u8, is.name, Names.lock)) continue;
            for (wanted) |name| {
                if (std.mem.eql(u8, name, is.name)) break;
            } else {
                std.debug.print("{s} is there\n", .{is.name});
                return error.TestUnexpectedResult;
            }
            count += 1;
        }
        try testing.expectEqual(wanted.len, count);
    }

    fn write(self: *Held, name: []const u8, bytes: []const u8, at: u64) !void {
        const file = try self.tmp.dir.createFile(testing.io, name, .{ .truncate = false });
        defer file.close(testing.io);
        try file.writePositionalAll(testing.io, bytes, at);
    }
};

fn trackOf(n: u64, path: []const u8) store.Row {
    var row: store.Row = .{
        .uid = .from(n),
        .root = trial.drive_root,
        .path = path,
        .file_bytes = 1000 + n % 1000,
        .stamp = 5,
        .audio = .{ .key = .from(n ^ 0xABCD_0000_0000_0000), .rate_hz = 44_100, .frames = 1_000_000, .skip = 3, .format = "mp3", .bits = null },
        .rating = 2,
        .tempo = 120_000_000,
    };
    if (std.unicode.utf8ValidateSlice(path)) row.texts.set(.title, path);
    return row;
}

/// Pictures that are told apart by `mark`.
const Made = struct {
    whole: [2048]u8,
    rows: [9000]u8,
    small: small.Waveform,

    fn of(mark: u8) Made {
        return .{ .whole = @splat(mark), .rows = @splat(mark +% 1), .small = @splat(.{ .peak = mark +% 2, .value = mark +% 3 }) };
    }

    fn pictures(self: *const Made, row: *const store.Row) Pictures {
        var what: pack.What = .{ .kind = .whole, .form = 1, .method = 1, .rate_hz = 44_100, .key = row.audio.?.key, .frames = row.audio.?.frames, .skip = 3 };
        const whole = what;
        what.kind = .rows;
        return .{ .whole = .{ .what = whole, .body = &self.whole }, .rows = .{ .what = what, .body = &self.rows }, .small = &self.small };
    }

    fn expect(self: *const Made, keeper: *Keeper, row: *const store.Row) !void {
        const key = row.audio.?.key;
        try testing.expectEqual(self.small, (try keeper.readSmall(row.small.?, key)).?);
        const whole = (try keeper.readEntry(testing.allocator, row.whole.?, key, .whole, 1)).?;
        defer testing.allocator.free(whole.body);
        try testing.expectEqualSlices(u8, &self.whole, whole.body);
        const rows = (try keeper.readEntry(testing.allocator, row.rows.?, key, .rows, 1)).?;
        defer testing.allocator.free(rows.body);
        try testing.expectEqualSlices(u8, &self.rows, rows.body);
    }
};

fn expectRows(wanted: []const store.Row, is: []const store.Row) !void {
    try testing.expectEqual(wanted.len, is.len);
    for (wanted, is) |a, b| try testing.expectEqualDeep(a, b);
}

test "what is kept of tracks is there after the library is opened again, from its changes, its store and both" {
    var held: Held = undefined;
    try held.make();
    defer held.end();
    var tracks = [_]store.Row{ trackOf(2, "a.mp3"), trackOf(1 << 63, "H\xffuse/b.mp3"), .{ .uid = .from(3), .root = 0, .path = "c.wav", .file_bytes = 1, .stamp = 0, .refusal = "empty", .audio = null } };
    for (tracks) |row| try held.put(row);
    std.mem.swap(store.Row, &tracks[1], &tracks[2]);
    const made = [_]Made{ .of(10), .of(20), .of(30) };
    for (0..3) |time| {
        var keeper, var rows = try held.open();
        defer rows.deinit(testing.allocator);
        defer keeper.close();
        try expectRows(&tracks, rows.list);
        try testing.expectEqual(1, rows.find(.from(3)));
        try testing.expectEqual(null, rows.find(.from(4)));
        try testing.expectEqual(null, rows.find(.from(std.math.maxInt(u64))));
        switch (time) {
            0 => {
                try keeper.keep(&tracks[0], made[0].pictures(&tracks[0]));
                try keeper.keep(&tracks[2], .{ .small = &made[2].small });
                try testing.expectEqual(0, tracks[0].small);
                try testing.expectEqual(1, tracks[2].small);
                try testing.expectEqual(null, tracks[2].rows);
                try held.expectFiles(&.{ "waveforms-1.small", "pack-0001.zpk" });
            },
            1 => {
                try keeper.settle(.none);
                try held.expectFiles(&.{ "waveforms-1.small", "pack-0001.zpk", "tracks-1.arrow" });
                // nothing changed since, so none is written
                try keeper.settle(.none);
                try held.expectFiles(&.{ "waveforms-1.small", "pack-0001.zpk", "tracks-1.arrow" });
                // one in the store changes, and a new one comes
                tracks[0].texts.set(.title, "another");
                try held.put(tracks[0]);
            },
            else => {
                try testing.expectEqual(1, rows.replaced.len);
                try testing.expectEqualStrings("a.mp3", rows.replaced[0].texts.get(.title));
                try keeper.settle(.none);
                try held.expectFiles(&.{ "waveforms-1.small", "pack-0001.zpk", "tracks-2.arrow" });
            },
        }
        try made[0].expect(&keeper, &tracks[0]);
        // another sound's, and another form's
        try testing.expectEqual(null, try keeper.readSmall(0, tracks[2].audio.?.key));
        try testing.expectEqual(null, try keeper.readEntry(testing.allocator, tracks[0].whole.?, tracks[2].audio.?.key, .whole, 1));
        try testing.expectEqual(null, try keeper.readEntry(testing.allocator, tracks[0].whole.?, tracks[0].audio.?.key, .whole, 2));
        try held.again();
    }
}

test "what the store in use or a change names is never written over, and is once neither does" {
    var held: Held = undefined;
    try held.make();
    defer held.end();
    var row = trackOf(1, "a.mp3");
    try held.put(row);
    const made = [_]Made{ .of(10), .of(20), .of(30), .of(40) };
    {
        var keeper, var rows = try held.open();
        defer rows.deinit(testing.allocator);
        defer keeper.close();
        try keeper.keep(&row, made[0].pictures(&row));
        try keeper.settle(.none);
    }
    const in_store = row;
    {
        var keeper, var rows = try held.open();
        defer rows.deinit(testing.allocator);
        defer keeper.close();
        try keeper.keep(&row, made[1].pictures(&row));
    }
    const second = row;
    {
        // the store has the first, a change the second
        var keeper, var rows = try held.open();
        defer rows.deinit(testing.allocator);
        defer keeper.close();
        try keeper.keep(&row, made[2].pictures(&row));
        try made[0].expect(&keeper, &in_store);
        try made[1].expect(&keeper, &second);
        try made[2].expect(&keeper, &row);
        try testing.expectEqual(2, row.small);
        try keeper.settle(.none);
        try keeper.keep(&row, made[3].pictures(&row));
        // the lowest free place. An entry goes behind the last that is named all the same
        try testing.expectEqual(0, row.small);
        try testing.expect(row.whole.?.at > second.rows.?.at);
        try made[3].expect(&keeper, &row);
    }
}

test "a sound that is gone from the library's last entries leaves its room, and not while the store names it" {
    var held: Held = undefined;
    try held.make();
    defer held.end();
    var tracks = [_]store.Row{ trackOf(1, "a.mp3"), trackOf(2, "b.mp3") };
    for (tracks) |row| try held.put(row);
    const made = [_]Made{ .of(10), .of(20), .of(30) };
    {
        var keeper, var rows = try held.open();
        defer rows.deinit(testing.allocator);
        defer keeper.close();
        for (&tracks, made[0..2]) |*row, *is| try keeper.keep(row, is.pictures(row));
        try keeper.settle(.none);
    }
    try held.library.begin();
    _ = try held.library.remove(0, "b.mp3");
    try held.library.commit();
    var keeper, var rows = try held.open();
    defer rows.deinit(testing.allocator);
    defer keeper.close();
    var other = trackOf(3, "c.mp3");
    try held.put(other);
    try keeper.keep(&other, made[2].pictures(&other));
    try made[1].expect(&keeper, &tracks[1]);
    try testing.expectEqual(2, other.small);
    // once a store without it is in use its last entries' room is the next one's
    _ = blk: {
        try held.library.begin();
        defer held.library.commit() catch unreachable;
        break :blk try held.library.remove(0, "c.mp3");
    };
    try keeper.settle(.none);
    other = trackOf(4, "d.mp3");
    try held.put(other);
    try keeper.keep(&other, made[2].pictures(&other));
    try testing.expectEqual(1, other.small);
    try testing.expectEqual(tracks[1].whole, other.whole);
    try made[0].expect(&keeper, &tracks[0]);
}

test "a full pack is followed by the next, in one hand-over too, and the last one is the end" {
    var held: Held = undefined;
    try held.make();
    defer held.end();
    var row = trackOf(1, "a.mp3");
    try held.put(row);
    const made: Made = .of(10);
    {
        var keeper, var rows = try held.open();
        defer rows.deinit(testing.allocator);
        defer keeper.close();
        keeper.filled = core.constants.pack.pack_bytes - 2 * pack.block_bytes;
        try keeper.keep(&row, made.pictures(&row));
        try testing.expectEqual(1, row.whole.?.pack);
        try testing.expectEqual(store.PackPlace{ .pack = 2, .at = 0 }, row.rows.?);
        try made.expect(&keeper, &row);
        // the first one is named no more
        try keeper.keep(&row, .{ .whole = made.pictures(&row).whole });
        try testing.expectEqual(2, row.whole.?.pack);
        try keeper.settle(.none);
        try held.expectFiles(&.{ "waveforms-1.small", "pack-0002.zpk", "tracks-1.arrow" });
        keeper.filling = core.constants.store.packs_most;
        keeper.filled = core.constants.pack.pack_bytes;
        keeper.dropPack();
        const before = row;
        try testing.expectError(error.Full, keeper.keep(&row, made.pictures(&row)));
        try testing.expectEqualDeep(before, row);
    }
    var keeper, var rows = try held.open();
    defer rows.deinit(testing.allocator);
    defer keeper.close();
    try testing.expectEqual(2, keeper.filling);
    try made.expect(&keeper, &rows.list[0]);
}

test "a hand-over that fails on its way into the next pack leaves the keeper where it was" {
    // told apart, as the first's bytes may lie there already
    const made = [_]Made{ .of(10), .of(20) };
    var at: usize = 0;
    while (true) : (at += 1) {
        var held: Held = undefined;
        try held.make();
        defer held.end();
        var row = trackOf(1, "a.mp3");
        try held.put(row);
        var keeper, var rows = try held.open();
        defer rows.deinit(testing.allocator);
        defer keeper.close();
        const begun = core.constants.pack.pack_bytes - 2 * pack.block_bytes;
        keeper.filled = begun;
        keeper.io = Failing.io(at);
        const went = if (keeper.keep(&row, made[0].pictures(&row))) true else |_| false;
        keeper.io = testing.io;
        if (!went) {
            try testing.expectEqual(1, keeper.filling);
            try testing.expectEqual(begun, keeper.filled);
            try keeper.keep(&row, made[1].pictures(&row));
        }
        try testing.expectEqual(store.PackPlace{ .pack = 1, .at = begun }, row.whole.?);
        try testing.expectEqual(store.PackPlace{ .pack = 2, .at = 0 }, row.rows.?);
        try made[if (went) 0 else 1].expect(&keeper, &row);
        if (went) break;
    }
    try testing.expect(at > 6);
}

test "a pack stays while the store in use names it, and the one that is filled stays though nothing does" {
    var held: Held = undefined;
    try held.make();
    defer held.end();
    var row = trackOf(1, "a.mp3");
    try held.put(row);
    const made = [_]Made{ .of(10), .of(20) };
    {
        var keeper, var rows = try held.open();
        defer rows.deinit(testing.allocator);
        defer keeper.close();
        try keeper.keep(&row, made[0].pictures(&row));
        try keeper.settle(.none);
        const in_store = row;
        keeper.filled = core.constants.pack.pack_bytes;
        try keeper.keep(&row, made[1].pictures(&row));
        try testing.expectEqual(2, row.whole.?.pack);
        try made[0].expect(&keeper, &in_store);
    }
    {
        var keeper, var rows = try held.open();
        defer rows.deinit(testing.allocator);
        defer keeper.close();
        try held.expectFiles(&.{ "waveforms-1.small", "pack-0001.zpk", "pack-0002.zpk", "tracks-1.arrow" });
        // the one track goes, and with it all that names a pack
        try held.library.begin();
        _ = try held.library.remove(0, "a.mp3");
        try held.library.commit();
        try keeper.settle(.none);
        row = trackOf(2, "b.mp3");
        try held.put(row);
        try keeper.keep(&row, made[0].pictures(&row));
        try made[0].expect(&keeper, &row);
        // nothing names a track of the pack that is open, which is filled from its start
        try held.library.begin();
        _ = try held.library.remove(0, "b.mp3");
        try held.library.commit();
        try keeper.settle(.none);
        row = trackOf(3, "c.mp3");
        try held.put(row);
        try keeper.keep(&row, made[1].pictures(&row));
        try testing.expectEqual(store.PackPlace{ .pack = 1, .at = 0 }, row.whole.?);
    }
    var keeper, var rows = try held.open();
    defer rows.deinit(testing.allocator);
    defer keeper.close();
    try made[1].expect(&keeper, &rows.list[0]);
}

test "a track that no store can have is refused with its pictures, and the next one is kept" {
    var held: Held = undefined;
    try held.make();
    defer held.end();
    var row = trackOf(1, "a.mp3");
    try held.put(row);
    const made: Made = .of(10);
    var keeper, var rows = try held.open();
    defer rows.deinit(testing.allocator);
    defer keeper.close();
    var bad = row;
    bad.texts.set(.title, "\xff");
    try testing.expectError(error.InvalidRow, keeper.keep(&bad, made.pictures(&bad)));
    try testing.expectEqual(null, bad.small);
    try keeper.keep(&row, made.pictures(&row));
    try testing.expectEqual(0, row.small);
    try testing.expectEqual(store.PackPlace{ .pack = 1, .at = 0 }, row.whole.?);
    try made.expect(&keeper, &row);
}

test "an entry whose end cannot be told is followed by nothing: the next pack is begun" {
    var held: Held = undefined;
    try held.make();
    defer held.end();
    var row = trackOf(1, "a.mp3");
    try held.put(row);
    const made: Made = .of(10);
    {
        var keeper, var rows = try held.open();
        defer rows.deinit(testing.allocator);
        defer keeper.close();
        try keeper.keep(&row, made.pictures(&row));
    }
    try held.write("pack-0001.zpk", "\xff", row.rows.?.at + 20);
    var keeper, var rows = try held.open();
    defer rows.deinit(testing.allocator);
    defer keeper.close();
    try testing.expectEqual(null, try keeper.readEntry(testing.allocator, row.rows.?, row.audio.?.key, .rows, 1));
    try keeper.keep(&row, .{ .rows = made.pictures(&row).rows });
    try testing.expectEqual(store.PackPlace{ .pack = 2, .at = 0 }, row.rows.?);
    try made.expect(&keeper, &row);
}

test "the small waveforms' file grows by its step, is begun again where its head does not hold, and one cut short loses only its own" {
    var held: Held = undefined;
    try held.make();
    defer held.end();
    var row = trackOf(1, "a.mp3");
    try held.put(row);
    const made: Made = .of(10);
    const step = core.constants.small.grow_bytes;
    {
        var keeper, var rows = try held.open();
        defer rows.deinit(testing.allocator);
        defer keeper.close();
        try testing.expectEqual(small.head_bytes, try keeper.small_file.length(testing.io));
        try keeper.keep(&row, made.pictures(&row));
        try testing.expectEqual(step, try keeper.small_file.length(testing.io));
        // the last place of the step, and the first behind it
        const in_step = small.placesIn(step);
        for (0..in_step) |n| keeper.taken.set(n);
        keeper.taken.unset(in_step - 1);
        try keeper.keep(&row, made.pictures(&row));
        try testing.expectEqual(in_step - 1, row.small);
        try testing.expectEqual(step, try keeper.small_file.length(testing.io));
        try keeper.keep(&row, made.pictures(&row));
        try testing.expectEqual(in_step, row.small);
        try testing.expectEqual(2 * step, try keeper.small_file.length(testing.io));
        try made.expect(&keeper, &row);
        try keeper.small_file.setLength(testing.io, 100);
        try testing.expectEqual(null, try keeper.readSmall(row.small.?, row.audio.?.key));
    }
    {
        // the place that was lost is still a track's, and the next is another
        var keeper, var rows = try held.open();
        defer rows.deinit(testing.allocator);
        defer keeper.close();
        for (0..row.small.?) |n| keeper.taken.set(n);
        try keeper.keep(&row, made.pictures(&row));
        try testing.expectEqual(small.placesIn(step) + 1, row.small);
        try made.expect(&keeper, &row);
    }
    try held.write("waveforms-1.small", "\x02", 4);
    var keeper, var rows = try held.open();
    defer rows.deinit(testing.allocator);
    defer keeper.close();
    try held.expectFiles(&.{ "waveforms-2.small", "pack-0001.zpk" });
    try testing.expectEqual(2, try held.library.small());
    try testing.expectEqual(null, try keeper.readSmall(row.small.?, row.audio.?.key));
    try keeper.keep(&row, .{ .small = &made.small });
    try made.expect(&keeper, &row);
}

test "one program at a time, and a store that is not as it was written is refused" {
    var held: Held = undefined;
    try held.make();
    defer held.end();
    var row = trackOf(1, "a.mp3");
    try held.put(row);
    {
        var keeper, var rows = try held.open();
        defer rows.deinit(testing.allocator);
        defer keeper.close();
        try testing.expectError(error.Held, held.open());
        try keeper.settle(.none);
    }
    const bytes = try held.tmp.dir.readFileAlloc(testing.io, "tracks-1.arrow", testing.allocator, .unlimited);
    defer testing.allocator.free(bytes);
    try held.write("tracks-1.arrow", &.{bytes[2000] ^ 1}, 2000);
    try testing.expectError(error.StoreDamaged, held.open());
    try held.write("tracks-1.arrow", bytes[2000..2001], 2000);
    try held.write("tracks-1.arrow", "\x00", bytes.len);
    try testing.expectError(error.StoreDamaged, held.open());
    try held.tmp.dir.deleteFile(testing.io, "tracks-1.arrow");
    try testing.expectError(error.StoreDamaged, held.open());

    // one of another form, as it was written
    var used = (try held.library.inUse()).?;
    const at = std.mem.indexOf(u8, bytes, core.constants.store.form).?;
    const last = std.mem.lastIndexOf(u8, bytes, core.constants.store.form).?;
    for ([_]usize{ at, last }) |from| bytes[from] ^= 1;
    try held.write("tracks-1.arrow", bytes, 0);
    used.store_hash = XxHash64.hash(constants.store_seed, bytes);
    try held.library.use(used, 0);
    try testing.expectError(error.AnotherForm, held.open());
    row = undefined;
}

test "a file of a name of these that nothing names is removed, and no other" {
    var held: Held = undefined;
    try held.make();
    defer held.end();
    try held.put(trackOf(1, "a.mp3"));
    const others = [_][]const u8{ "tracks-01.arrow", "tracks-.arrow", "tracks-1.arrow.copy", "pack-1.zpk", "pack-0000.zpk", "my pack-0003.zpk", "waveforms-2.smaller", "notes.txt" };
    for (others ++ .{ "tracks-4.arrow", "tracks-900.arrow", "pack-0003.zpk", "pack-9999.zpk", "waveforms-5.small" }) |name| try held.write(name, "x", 0);
    var keeper, var rows = try held.open();
    defer rows.deinit(testing.allocator);
    defer keeper.close();
    try held.expectFiles(&(others ++ .{"waveforms-6.small"}));
    // greater than any that is there, though nothing names it
    try held.write("tracks-7.arrow", "x", 0);
    try keeper.settle(.none);
    try held.expectFiles(&(others ++ .{ "waveforms-6.small", "tracks-8.arrow" }));
}

/// The test's file system, which refuses everything from one write on.
const Failing = struct {
    var left: usize = undefined;
    var with: Io.VTable = undefined;

    fn io(after: usize) Io {
        left = after;
        with = testing.io.vtable.*;
        with.dirCreateFile = create;
        with.dirDeleteFile = delete;
        with.fileWritePositional = write;
        with.fileSetLength = setLength;
        return .{ .userdata = testing.io.userdata, .vtable = &with };
    }
    fn spent() bool {
        if (left == 0) return true;
        left -= 1;
        return false;
    }
    fn create(u: ?*anyopaque, dir: Io.Dir, path: []const u8, options: Io.Dir.CreateFileOptions) File.OpenError!File {
        return if (spent()) error.NoSpaceLeft else testing.io.vtable.dirCreateFile(u, dir, path, options);
    }
    fn delete(u: ?*anyopaque, dir: Io.Dir, path: []const u8) Io.Dir.DeleteFileError!void {
        return if (spent()) error.AccessDenied else testing.io.vtable.dirDeleteFile(u, dir, path);
    }
    fn write(u: ?*anyopaque, file: File, head: []const u8, data: []const []const u8, splat: usize, offset: u64) File.WritePositionalError!usize {
        return if (spent()) error.NoSpaceLeft else testing.io.vtable.fileWritePositional(u, file, head, data, splat, offset);
    }
    fn setLength(u: ?*anyopaque, file: File, to: u64) File.SetLengthError!void {
        return if (spent()) error.InputOutput else testing.io.vtable.fileSetLength(u, file, to);
    }
};

test "stopped at any write, the library has each track with its old pictures or its new, and goes on" {
    var at: usize = 0;
    while (true) : (at += 1) {
        var held: Held = undefined;
        try held.make();
        defer held.end();
        var tracks = [_]store.Row{ trackOf(1, "a.mp3"), trackOf(2, "b.mp3") };
        for (tracks) |row| try held.put(row);
        const made = [_]Made{ .of(10), .of(20), .of(30) };
        {
            var keeper, var rows = try held.open();
            defer rows.deinit(testing.allocator);
            defer keeper.close();
            for (&tracks, made[0..2]) |*row, *is| try keeper.keep(row, is.pictures(row));
            try keeper.settle(.none);
        }
        try held.again();
        const old = tracks[0];
        const finished = run: {
            var keeper, var rows = Keeper.open(testing.allocator, Failing.io(at), held.tmp.dir, &held.library) catch break :run false;
            defer rows.deinit(testing.allocator);
            defer keeper.close();
            keeper.keep(&tracks[0], made[2].pictures(&tracks[0])) catch {
                try testing.expectEqualDeep(old, tracks[0]);
                break :run false;
            };
            keeper.settle(.none) catch break :run false;
            break :run true;
        };
        try held.again();
        var keeper, var rows = try held.open();
        defer rows.deinit(testing.allocator);
        defer keeper.close();
        try expectRows(&tracks, rows.list);
        const new = !std.meta.eql(old.small, tracks[0].small);
        try made[if (new) 2 else 0].expect(&keeper, &tracks[0]);
        try made[1].expect(&keeper, &tracks[1]);
        try testing.expect(new or !finished);
        try keeper.settle(.none);
        try held.expectFiles(&.{ "waveforms-1.small", "pack-0001.zpk", if (new) "tracks-2.arrow" else "tracks-1.arrow" });
        if (finished) break;
    }
    try testing.expect(at > 10);
}
