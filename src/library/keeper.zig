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
    /// A file could not be read, written or brought onto the disk.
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

/// What was made of a sound, each null for what was not.
pub const Pictures = struct {
    whole: ?Picture = null,
    rows: ?Picture = null,
    small: ?*const small.Waveform = null,
};

/// Where the pictures of a sound are, each null for one that there is not.
pub const Places = struct {
    whole: ?store.PackPlace = null,
    rows: ?store.PackPlace = null,
    small: ?u32 = null,

    pub fn of(row: *const store.Row) Places {
        return .{ .whole = row.whole, .rows = row.rows, .small = row.small };
    }

    pub fn into(self: Places, row: *store.Row) void {
        row.whole, row.rows, row.small = .{ self.whole, self.rows, self.small };
    }

    /// With those of `other` where this has none.
    fn orThoseOf(self: Places, other: *const store.Row) Places {
        return .{ .whole = self.whole orelse other.whole, .rows = self.rows orelse other.rows, .small = self.small orelse other.small };
    }

    fn all(self: Places) bool {
        return self.whole != null and self.rows != null and self.small != null;
    }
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

/// Brings what was written to a file, or the names of a folder, onto the disk.
const Sync = *const fn (Io, File) Error!void;

pub const Keeper = struct {
    gpa: Allocator,
    io: Io,
    sync: Sync,
    dir: Io.Dir,
    library: *Library,
    uid: ids.Uid,
    lock: File,
    /// The store in use, open once it was asked for.
    store: ?Open = null,
    small_number: u32,
    small_file: File,
    /// A bit a place of the small waveforms' file that a track had when the store in use was
    /// written, or got since. So one is written over only once no store and no change names it.
    taken: std.DynamicBitSetUnmanaged = .{},
    /// The pack that is filled, and where its last entry that was named ends. One above the
    /// greatest number when there is no more room.
    filling: u32 = 1,
    filled: u64 = 0,
    pack_file: ?File = null,
    /// Where an entry's head is built.
    head: *[pack.head_room]u8,
    /// A commit failed, and whether it was made is known only to the disk.
    unsure: bool = false,

    /// Takes the library's files into its care, and gives its tracks. `dir` is the folder that
    /// has the database, opened to be listed. `library` and `dir` stay the caller's and outlive
    /// the keeper. A file there with a name of these that the library does not name is removed.
    pub fn open(gpa: Allocator, io: Io, dir: Io.Dir, library: *Library) Error!struct { Keeper, Rows } {
        return openWith(gpa, io, fullSync, dir, library);
    }

    fn openWith(gpa: Allocator, io: Io, sync: Sync, dir: Io.Dir, library: *Library) Error!struct { Keeper, Rows } {
        const lock = dir.createFile(io, Names.lock, .{ .truncate = false, .lock = .exclusive, .lock_nonblocking = true }) catch |e|
            return if (e == error.WouldBlock) error.Held else failure(e);
        errdefer lock.close(io);
        var its_rows = try load(gpa, io, dir, library);
        errdefer its_rows.deinit(gpa);
        const head = try gpa.create([pack.head_room]u8);
        errdefer gpa.destroy(head);
        var self: Keeper = .{
            .gpa = gpa,
            .io = io,
            .sync = sync,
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
        try self.tidy(&its_rows);
        return .{ self, its_rows };
    }

    pub fn close(self: *Keeper) void {
        self.dropStore();
        self.dropPack();
        self.small_file.close(self.io);
        self.lock.close(self.io);
        self.taken.deinit(self.gpa);
        self.gpa.destroy(self.head);
        self.* = undefined;
    }

    /// The library's tracks as they now are. After an error a program has what it has from here.
    pub fn rows(self: *Keeper, gpa: Allocator) Error!Rows {
        return load(gpa, self.io, self.dir, self.library);
    }

    /// Takes in what was read of a file, as `Library.put`, and gives the track the pictures that
    /// the library has of its sound: those that `row` names count for nothing. Gives where they
    /// are, all null for a sound that there are none of. A place may have lost what it had: what
    /// reads as null is to be made again. Inside the library's `begin` and `commit`.
    pub fn put(self: *Keeper, row: *const store.Row, reader: u32) Error!Places {
        const places: Places = if (row.audio) |audio| try self.placesOf(audio.key) else .{};
        var as = row.*;
        places.into(&as);
        try self.library.put(&as, reader);
        return places;
    }

    /// Writes what was made of a sound, and then names it in every track that has the sound, as
    /// each now is in the library. What they had of the same kind is named no more. Gives where
    /// its pictures are; `Gone` where no track has the sound any more, and nothing is written.
    /// After another error each track has what it had or what it was to have, whole: `rows`
    /// says which. Not between the library's `begin` and `commit`.
    pub fn keep(self: *Keeper, key: ids.AudioKey, made: Pictures) Error!Places {
        var arena: std.heap.ArenaAllocator = .init(self.gpa);
        defer arena.deinit();
        defer self.library.letGo();
        const tracks = try self.tracksOf(arena.allocator(), key);
        if (tracks.len == 0) return error.Gone;
        var places: Places = .{};
        for (tracks) |*row| places = places.orThoseOf(row);
        {
            const before = .{ self.filling, self.filled };
            var got: ?u32 = null;
            // up to the commit what was written is named by nothing, and is written over
            errdefer {
                if (self.filling != before[0]) self.dropPack();
                self.filling, self.filled = before;
                if (got) |number| self.taken.unset(number);
            }
            if (made.whole) |picture| places.whole = try self.putEntry(key, .whole, picture);
            if (made.rows) |picture| places.rows = try self.putEntry(key, .rows, picture);
            if (made.whole != null or made.rows != null) try self.sync(self.io, self.pack_file.?);
            if (made.small) |waveform| {
                const number = try self.freePlace();
                self.small_file.writePositionalAll(self.io, &small.seal(key, waveform), small.placeAt(number)) catch |e| return failure(e);
                try self.sync(self.io, self.small_file);
                self.taken.set(number);
                got = number;
                places.small = number;
            }
            try self.library.begin();
            errdefer self.library.rollback();
            for (tracks) |*row| {
                places.into(row);
                try self.library.change(row);
            }
        }
        try self.commit();
        return places;
    }

    /// Writes the library's tracks as a new store, every change in it, and removes the one
    /// before. Nothing where no track changed since. `articles` are what the orders by text
    /// pass over. Not between the library's `begin` and `commit`.
    pub fn settle(self: *Keeper, articles: core.sortkey.Articles) Error!void {
        const was = try self.library.inUse();
        if (was != null and try self.library.lastPending() == 0) return;
        var its_rows = try self.rows(self.gpa);
        defer its_rows.deinit(self.gpa);
        // what a failed one before this has left is not to fill the disk
        if (self.unsure) try self.tidy(&its_rows);
        const written = try self.writeStore(if (was) |is| is.store else 0, its_rows.list, articles);
        {
            errdefer self.remove(.tracks, written.store);
            try self.library.begin();
            errdefer self.library.rollback();
            try self.library.use(written, its_rows.through);
        }
        try self.commit();
        self.unsure = false;
        self.dropStore();
        try self.survey(&.{its_rows.list});
        try self.sweep(&.{its_rows.list}, written.store);
    }

    // --- Reading

    /// A small waveform, null where its place has not that sound's.
    pub fn readSmall(self: *Keeper, number: u32, key: ids.AudioKey) Error!?small.Waveform {
        var place: [small.place_bytes]u8 = undefined;
        if (try readUpTo(self.io, self.small_file, &place, small.placeAt(number)) != place.len) return null;
        return (small.open(key, &place) orelse return null).*;
    }

    pub const Entry = struct {
        what: pack.What,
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
        } else if (whole) return .{ .what = head.what, .body = body };
        gpa.free(body);
        return null;
    }

    // --- Within

    /// Where a commit fails it may have been made all the same, and a power cut may turn it
    /// back. So nothing that either state names is let go until another has gone well.
    fn commit(self: *Keeper) Error!void {
        self.library.commit() catch |e| {
            self.library.rollback();
            self.unsure = true;
            return e;
        };
    }

    /// Lets go of what the library, whose rows these are, names no more.
    fn tidy(self: *Keeper, its: *const Rows) Error!void {
        try self.library.affirm();
        self.unsure = false;
        try self.survey(&.{ its.list, its.replaced });
        try self.sweep(&.{ its.list, its.replaced }, if (try self.library.inUse()) |is| is.store else null);
    }

    /// The store in use, null while there is none.
    fn inUse(self: *Keeper) Error!?*const Open {
        const is = try self.library.inUse();
        if (self.store) |*has| if (is != null and std.meta.eql(has.is, is.?)) return has;
        self.dropStore();
        self.store = try .of(self.gpa, self.io, self.dir, is orelse return null);
        return &self.store.?;
    }

    fn dropStore(self: *Keeper) void {
        if (self.store) |is| is.file.close(self.io);
        self.store = null;
    }

    /// Where the pictures of a sound are, from whatever still names them.
    fn placesOf(self: *Keeper, key: ids.AudioKey) Error!Places {
        var places: Places = .{};
        var after: ?u64 = null;
        while (try self.library.nextPendingOfSound(key, after)) |is| : (after = is.number) {
            if (is.row) |*row| places = places.orThoseOf(row);
            if (places.all()) return places;
        }
        const of = try self.inUse() orelse return places;
        const source: Source = .{ .io = self.io, .file = of.file };
        var found = of.store.byAudio(source, key) catch |e| return Source.failed(e);
        while (found.next(&of.store, source) catch |e| return Source.failed(e)) |n| {
            var arena: std.heap.ArenaAllocator = .init(self.gpa);
            defer arena.deinit();
            const row = rowOf(&of.store.table, source, arena.allocator(), n) catch |e| return Source.failed(e);
            places = places.orThoseOf(&row);
            if (places.all()) break;
        }
        return places;
    }

    /// The tracks of a sound as they now are.
    fn tracksOf(self: *Keeper, a: Allocator, key: ids.AudioKey) Error![]store.Row {
        var tracks: std.ArrayList(store.Row) = .empty;
        var after: ?u64 = null;
        while (try self.library.nextPendingOfSound(key, after)) |is| : (after = is.number) {
            var row = is.row orelse continue;
            try own(a, &row);
            try tracks.append(a, row);
        }
        const of = try self.inUse() orelse return tracks.items;
        const source: Source = .{ .io = self.io, .file = of.file };
        var found = of.store.byAudio(source, key) catch |e| return Source.failed(e);
        while (found.next(&of.store, source) catch |e| return Source.failed(e)) |n| {
            // all of them, and not the `matches_most` of a player that looks one up
            found.seen = 1;
            const row = rowOf(&of.store.table, source, a, n) catch |e| return Source.failed(e);
            if (try self.library.pendingOf(row.uid) == null) try tracks.append(a, row);
        }
        return tracks.items;
    }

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
            if (self.filling > core.constants.store.packs_most) return error.Full;
            const file = self.pack_file orelse try self.openPack();
            const size = file.length(self.io) catch |e| return failure(e);
            const place = pack.place(self.filled, size, entry.len()) orelse {
                // an entry before this one in the same hand-over is in the full pack
                try self.sync(self.io, file);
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
            return .{ .pack = @intCast(self.filling), .at = place.at };
        }
    }

    fn openPack(self: *Keeper) Error!File {
        var buffer: [32]u8 = undefined;
        const name = Names.of(.pack, self.filling, &buffer);
        // one that nothing is named in: its own name may not be on the disk, and is made again
        if (self.filled == 0) self.dir.deleteFile(self.io, name) catch |e| if (e != error.FileNotFound) return failure(e);
        const file = self.dir.createFile(self.io, name, .{ .truncate = false }) catch |e| return failure(e);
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
        const number, const file = try self.createNext(.waveforms, named orelse 0);
        errdefer file.close(self.io);
        file.writePositionalAll(self.io, &small.head(self.uid), 0) catch |e| return failure(e);
        // the head before the name: a file without one is begun again, with all that it has
        try self.sync(self.io, file);
        try self.syncDir();
        {
            try self.library.begin();
            errdefer self.library.rollback();
            try self.library.useSmall(number);
            try self.library.commit();
        }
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
        var last: ?store.PackPlace = null;
        for (all) |tracks| for (tracks) |*row| {
            if (row.small) |number| most = @max(most, number + 1);
            inline for (.{ row.whole, row.rows }) |place| if (place) |is| {
                if (last == null or is.value() > last.?.value()) last = is;
            };
        };
        self.taken.unsetAll();
        try self.taken.resize(self.gpa, most, false);
        for (all) |tracks| for (tracks) |*row| if (row.small) |number| self.taken.set(number);

        var filling: u32 = 1;
        var filled: u64 = 0;
        if (last) |place| {
            if (try self.headAt(place)) |is| {
                is[1].close(self.io);
                filling = place.pack;
                filled = place.at + is[0].layout().entry_bytes;
            } else {
                // where that one ends cannot be told, so nothing goes behind it
                filling = @as(u32, place.pack) + 1;
            }
        }
        if (self.filling != filling) self.dropPack();
        self.filling = filling;
        self.filled = filled;
    }

    /// Removes the files of a name of these that the library names no more. One that cannot be
    /// removed, as a folder cannot, stays until the next time, and is no error.
    fn sweep(self: *Keeper, all: []const []const store.Row, in_use: ?u32) Io.Cancelable!void {
        var packs: std.StaticBitSet(core.constants.store.packs_most + 2) = .empty;
        packs.set(self.filling);
        for (all) |tracks| for (tracks) |*row| inline for (.{ row.whole, row.rows }) |place| if (place) |is| packs.set(is.pack);
        // a listing may pass over a name once another was removed, so it begins again then
        again: while (true) {
            var names = self.dir.iterate();
            while (names.next(self.io) catch |e| return if (e == error.Canceled) error.Canceled else {}) |is| {
                const old = if (Names.number(.tracks, is.name)) |number|
                    in_use != number
                else if (Names.number(.waveforms, is.name)) |number|
                    self.small_number != number
                else if (Names.number(.pack, is.name)) |number|
                    number >= 1 and number <= core.constants.store.packs_most and !packs.isSet(number)
                else
                    false;
                if (!old) continue;
                self.dir.deleteFile(self.io, is.name) catch |e| if (e == error.Canceled) return error.Canceled else continue;
                continue :again;
            }
            return;
        }
    }

    fn remove(self: *Keeper, kind: Names.Kind, number: u32) void {
        var buffer: [32]u8 = undefined;
        self.dir.deleteFile(self.io, Names.of(kind, number, &buffer)) catch {};
    }

    /// A new file, whose number is greater than `named` and is no other's.
    fn createNext(self: *Keeper, kind: Names.Kind, named: u32) Error!struct { u32, File } {
        var number = named;
        while (true) {
            number = std.math.add(u32, number, 1) catch return error.Full;
            var buffer: [32]u8 = undefined;
            const file = self.dir.createFile(self.io, Names.of(kind, number, &buffer), .{ .read = true, .exclusive = true }) catch |e|
                if (e == error.PathAlreadyExists) continue else return failure(e);
            return .{ number, file };
        }
    }

    fn writeStore(self: *Keeper, named: u32, tracks: []const store.Row, articles: core.sortkey.Articles) Error!trial.InUse {
        if (tracks.len > core.constants.arrow.rows_most) return error.Full;
        const work = try self.gpa.alloc(store.Work, tracks.len);
        defer self.gpa.free(work);
        const scratch = try self.gpa.create([store.metadata_bytes]u8);
        defer self.gpa.destroy(scratch);
        const buffer = try self.gpa.alloc(u8, constants.write_bytes);
        defer self.gpa.free(buffer);
        const number, const file = try self.createNext(.tracks, named);
        errdefer self.remove(.tracks, number);
        defer file.close(self.io);
        var sink: Sink = .{ .io = self.io, .file = file, .buffer = buffer };
        const bytes = store.write(&sink, tracks, work, articles, scratch) catch |e| return switch (e) {
            error.TooLong => error.Full,
            // none came in so
            error.InvalidUtf8 => error.Unreadable,
            else => |is| failure(is),
        };
        try sink.flush();
        std.debug.assert(bytes == sink.at);
        try self.sync(self.io, file);
        try self.syncDir();
        return .{ .store = number, .store_bytes = bytes, .store_hash = sink.hash.final() };
    }

    fn syncDir(self: *Keeper) Error!void {
        try self.sync(self.io, .{ .handle = self.dir.handle, .flags = .{ .nonblocking = false } });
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
    defer library.letGo();
    var arena: std.heap.ArenaAllocator = .init(gpa);
    errdefer arena.deinit();
    const a = arena.allocator();
    var changes: std.ArrayList(trial.Pending) = .empty;
    defer changes.deinit(gpa);
    var through: ?u64 = null;
    while (try library.nextPending(through)) |is| : (through = is.number) {
        var change = is;
        if (change.row) |*row| try own(a, row);
        try changes.append(gpa, change);
    }
    std.mem.sortUnstable(trial.Pending, changes.items, {}, struct {
        fn lessThan(_: void, x: trial.Pending, y: trial.Pending) bool {
            return x.track.value() < y.track.value();
        }
    }.lessThan);
    // a damaged file may have a track twice
    if (changes.items.len > 1) for (changes.items[1..], changes.items[0 .. changes.items.len - 1]) |is, before| if (is.track == before.track) return error.Unreadable;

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
    return .{ .arena = arena.state, .list = list.items, .replaced = replaced.items, .through = through orelse 0 };
}

fn own(a: Allocator, row: *store.Row) Allocator.Error!void {
    row.path = try a.dupe(u8, row.path);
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
    const table = (store.Store.open(memory, .{ .offset = 0, .len = bytes.len }, scratch) catch |e| return Source.failed(e)).table;
    const rows = try a.alloc(store.Row, table.rows);
    for (rows, 0..) |*row, n| {
        row.* = rowOf(&table, memory, a, @intCast(n)) catch |e| return Source.failed(e);
        if (!trial.holds(row)) return error.StoreDamaged;
        if (n != 0 and rows[n - 1].uid.value() >= row.uid.value()) return error.StoreDamaged;
    }
    return rows;
}

/// A store that is asked for a row now and then, and not read whole.
const Open = struct {
    is: trial.InUse,
    file: File,
    store: store.Store,

    fn of(gpa: Allocator, io: Io, dir: Io.Dir, is: trial.InUse) Error!Open {
        var name: [32]u8 = undefined;
        const file = dir.openFile(io, Names.of(.tracks, is.store, &name), .{}) catch |e|
            return if (e == error.FileNotFound) error.StoreDamaged else failure(e);
        errdefer file.close(io);
        const scratch = try gpa.create([store.metadata_bytes]u8);
        defer gpa.destroy(scratch);
        const source: Source = .{ .io = io, .file = file };
        return .{
            .is = is,
            .file = file,
            .store = store.Store.open(source, .{ .offset = 0, .len = is.store_bytes }, scratch) catch |e| return Source.failed(e),
        };
    }
};

/// The bytes of a store in its file.
const Source = struct {
    io: Io,
    file: File,

    pub fn readAt(self: Source, offset: u64, buffer: []u8) error{ReadFailed}!usize {
        return self.file.readPositionalAll(self.io, buffer, offset) catch |e| {
            // said by the next call that can say it
            if (e == error.Canceled) self.io.recancel();
            return error.ReadFailed;
        };
    }

    fn slice(self: Source, a: Allocator, lies: core.units.Span) (store.Table.ReadError || Allocator.Error)![]const u8 {
        const into = try a.alloc(u8, @intCast(lies.len));
        return if (try self.readAt(lies.offset, into) == into.len) into else error.Malformed;
    }

    /// What is wrong with a store.
    fn failed(e: (store.Table.OpenError || store.Table.ReadError || Allocator.Error)) Error {
        return switch (e) {
            error.AnotherForm => error.AnotherForm,
            error.ReadFailed => error.FilesFailed,
            error.OutOfMemory => error.OutOfMemory,
            else => error.StoreDamaged,
        };
    }
};

/// The same in memory.
const Memory = struct {
    bytes: []const u8,

    pub fn readAt(self: Memory, offset: u64, buffer: []u8) error{ReadFailed}!usize {
        if (offset >= self.bytes.len) return 0;
        const from = self.bytes[@intCast(offset)..];
        const n = @min(from.len, buffer.len);
        @memcpy(buffer[0..n], from[0..n]);
        return n;
    }

    fn slice(self: Memory, _: Allocator, lies: core.units.Span) Allocator.Error![]const u8 {
        return self.bytes[@intCast(lies.offset)..][0..@intCast(lies.len)];
    }
};

/// A row of a store, its texts from `source`, in `a` where they are not in memory.
fn rowOf(table: *const store.Table, source: anytype, a: Allocator, n: u32) (store.Table.ReadError || Allocator.Error)!store.Row {
    const Of = struct {
        table: *const store.Table,
        source: @TypeOf(source),
        a: Allocator,
        n: u32,
        fn number(of: @This(), comptime T: type, column: store.Column) !?T {
            return std.math.cast(T, try of.table.number(of.source, column, of.n) orelse return null) orelse error.Malformed;
        }
        fn needed(of: @This(), comptime T: type, column: store.Column) !T {
            return try of.number(T, column) orelse error.Malformed;
        }
        fn text(of: @This(), column: store.Column) !?[]const u8 {
            return try of.source.slice(of.a, try of.table.textAt(of.source, column, of.n) orelse return null);
        }
        fn place(of: @This(), column: store.Column) !?store.PackPlace {
            return store.PackPlace.from(try of.number(u64, column) orelse return null) orelse error.Malformed;
        }
    };
    const of: Of = .{ .table = table, .source = source, .a = a, .n = n };
    var row: store.Row = .{
        .uid = .from(try of.needed(u64, .uid)),
        .root = try of.needed(u32, .root),
        .path = try of.text(.path) orelse return error.Malformed,
        .file_bytes = try of.needed(u64, .file_bytes),
        .stamp = try of.needed(u32, .stamp),
        .refusal = if (try of.text(.refusal)) |word| core.refusal.Refusal.fromWord(word) orelse return error.Malformed else null,
        .audio = if (try of.number(u64, .audio_key)) |key| .{
            .key = .from(key),
            .rate_hz = try of.needed(u32, .rate_hz),
            .frames = try of.needed(u64, .frames),
            .skip = try of.needed(u32, .skip),
            .format = std.meta.stringToEnum(core.import.Container, try of.text(.format) orelse return error.Malformed) orelse return error.Malformed,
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
        error.NoSpaceLeft, error.DiskQuota, error.NoSpace => error.NoSpace,
        error.Canceled => error.Canceled,
        error.OutOfMemory => error.OutOfMemory,
        else => error.FilesFailed,
    };
}

// ---------------------------------------------------------------------------------------

const testing = std.testing;
const connection = @import("connection.zig");
const faults = @import("faults.zig");
const sqlite = @import("sqlite.zig");

/// A library in a folder of the test's own.
const Held = struct {
    tmp: testing.TmpDir,
    over: connection.Connection,
    library: Library,
    /// What SQLite reads and writes through, null for its own.
    vfs: ?[*:0]const u8,

    fn make(self: *Held) !void {
        try self.makeIn(null);
    }

    /// The database alone in the memory of `faults`, the files beside it in the folder.
    fn makeInMemory(self: *Held) !void {
        try sqlite.startForTests();
        try faults.clear();
        try self.makeIn(faults.name);
    }

    fn makeIn(self: *Held, vfs: ?[*:0]const u8) !void {
        self.vfs = vfs;
        try sqlite.startForTests();
        self.tmp = testing.tmpDir(.{ .iterate = true });
        errdefer self.tmp.cleanup();
        var buffer: [std.fs.max_path_bytes]u8 = undefined;
        self.over = try connection.create(try self.path(&buffer), self.vfs, .{ .cache_kib = 256, .chunk_bytes = 0 }, .from(77), .drive);
        errdefer self.over.close();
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
        try self.reopen();
    }

    /// As it is found after the power went. Nothing more is written first.
    fn afterPowerLoss(self: *Held, left: faults.Left) !void {
        faults.begin(.{ .from = 0 });
        self.library.close();
        self.over.close();
        faults.stop();
        faults.losePower(left);
        try Disk.losePower(left);
        try self.reopen();
        const check = try sqlite.prepare(self.over.db, "PRAGMA integrity_check");
        defer sqlite.finalize(check);
        try testing.expect(try sqlite.step(check));
        try testing.expectEqualStrings("ok", sqlite.columnText(check, 0));
    }

    fn reopen(self: *Held) !void {
        var buffer: [std.fs.max_path_bytes]u8 = undefined;
        self.over = try connection.open(try self.path(&buffer), .{ .vfs = self.vfs }, .{ .cache_kib = 256, .chunk_bytes = 0 });
        self.library = try .open(self.over);
    }

    fn path(self: *const Held, buffer: []u8) ![:0]const u8 {
        if (self.vfs != null) return "library.db";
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

    /// Keeps them, and `row` is the track as it then is.
    fn keep(_: *Held, keeper: *Keeper, row: *store.Row, made: Pictures) !void {
        (try keeper.keep(row.audio.?.key, made)).into(row);
    }

    fn take(self: *Held, root: u32, path_: []const u8) !void {
        try self.library.begin();
        _ = try self.library.remove(root, path_);
        try self.library.commit();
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
        .audio = .{ .key = .from(n ^ 0xABCD_0000_0000_0000), .rate_hz = 44_100, .frames = 1_000_000, .skip = 3, .format = .mp3, .bits = null },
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
    var tracks = [_]store.Row{ trackOf(2, "a.mp3"), trackOf(1 << 63, "H\xffuse/b.mp3"), .{ .uid = .from(3), .root = 0, .path = "c.wav", .file_bytes = 1, .stamp = 0, .refusal = .empty, .audio = null } };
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
                try held.keep(&keeper, &tracks[0], made[0].pictures(&tracks[0]));
                try held.keep(&keeper, &tracks[2], .{ .small = &made[2].small });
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
        try held.keep(&keeper, &row, made[0].pictures(&row));
        try keeper.settle(.none);
    }
    const in_store = row;
    {
        var keeper, var rows = try held.open();
        defer rows.deinit(testing.allocator);
        defer keeper.close();
        try held.keep(&keeper, &row, made[1].pictures(&row));
    }
    const second = row;
    {
        // the store has the first, a change the second
        var keeper, var rows = try held.open();
        defer rows.deinit(testing.allocator);
        defer keeper.close();
        try held.keep(&keeper, &row, made[2].pictures(&row));
        try made[0].expect(&keeper, &in_store);
        try made[1].expect(&keeper, &second);
        try made[2].expect(&keeper, &row);
        try testing.expectEqual(2, row.small);
        try keeper.settle(.none);
        try held.keep(&keeper, &row, made[3].pictures(&row));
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
        for (&tracks, made[0..2]) |*row, *is| try held.keep(&keeper, row, is.pictures(row));
        try keeper.settle(.none);
    }
    try held.take(0, "b.mp3");
    var keeper, var rows = try held.open();
    defer rows.deinit(testing.allocator);
    defer keeper.close();
    var other = trackOf(3, "c.mp3");
    try held.put(other);
    try held.keep(&keeper, &other, made[2].pictures(&other));
    try made[1].expect(&keeper, &tracks[1]);
    try testing.expectEqual(2, other.small);
    // once a store without it is in use its last entries' room is the next one's
    try held.take(0, "c.mp3");
    try keeper.settle(.none);
    other = trackOf(4, "d.mp3");
    try held.put(other);
    try held.keep(&keeper, &other, made[2].pictures(&other));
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
        try held.keep(&keeper, &row, made.pictures(&row));
        try testing.expectEqual(1, row.whole.?.pack);
        try testing.expectEqual(store.PackPlace{ .pack = 2, .at = 0 }, row.rows.?);
        try made.expect(&keeper, &row);
        // the first one is named no more
        try held.keep(&keeper, &row, .{ .whole = made.pictures(&row).whole });
        try testing.expectEqual(2, row.whole.?.pack);
        try keeper.settle(.none);
        try held.expectFiles(&.{ "waveforms-1.small", "pack-0002.zpk", "tracks-1.arrow" });
        keeper.filling = core.constants.store.packs_most;
        keeper.filled = core.constants.pack.pack_bytes;
        keeper.dropPack();
        const before = row;
        try testing.expectError(error.Full, held.keep(&keeper, &row, made.pictures(&row)));
        try testing.expectEqualDeep(before, row);
    }
    var keeper, var rows = try held.open();
    defer rows.deinit(testing.allocator);
    defer keeper.close();
    try testing.expectEqual(2, keeper.filling);
    try made.expect(&keeper, &rows.list[0]);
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
        try held.keep(&keeper, &row, made[0].pictures(&row));
        try keeper.settle(.none);
        const in_store = row;
        keeper.filled = core.constants.pack.pack_bytes;
        try held.keep(&keeper, &row, made[1].pictures(&row));
        try testing.expectEqual(2, row.whole.?.pack);
        try made[0].expect(&keeper, &in_store);
    }
    {
        var keeper, var rows = try held.open();
        defer rows.deinit(testing.allocator);
        defer keeper.close();
        try held.expectFiles(&.{ "waveforms-1.small", "pack-0001.zpk", "pack-0002.zpk", "tracks-1.arrow" });
        // the one track goes, and with it all that names a pack
        try held.take(0, "a.mp3");
        try keeper.settle(.none);
        row = trackOf(2, "b.mp3");
        try held.put(row);
        try held.keep(&keeper, &row, made[0].pictures(&row));
        try made[0].expect(&keeper, &row);
        // nothing names a track of the pack that is open, which is filled from its start
        try held.take(0, "b.mp3");
        try keeper.settle(.none);
        row = trackOf(3, "c.mp3");
        try held.put(row);
        try held.keep(&keeper, &row, made[1].pictures(&row));
        try testing.expectEqual(store.PackPlace{ .pack = 1, .at = 0 }, row.whole.?);
    }
    var keeper, var rows = try held.open();
    defer rows.deinit(testing.allocator);
    defer keeper.close();
    try made[1].expect(&keeper, &rows.list[0]);
}

test "pictures are a sound's: each track that has it gets them as it now is, one taken in later too, and a sound that is gone none" {
    var held: Held = undefined;
    try held.make();
    defer held.end();
    const made = [_]Made{ .of(10), .of(20) };
    const sound: ids.AudioKey = .from(99);
    var tracks = [_]store.Row{ trackOf(1, "a.mp3"), trackOf(2, "b.mp3"), trackOf(3, "c.mp3"), trackOf(4, "d.mp3") };
    for (&tracks) |*row| row.audio.?.key = sound;
    for (tracks[0..3]) |row| try held.put(row);
    var keeper, var first = try held.open();
    defer first.deinit(testing.allocator);
    defer keeper.close();
    (try keeper.keep(sound, made[0].pictures(&tracks[0]))).into(&tracks[0]);
    for (tracks[1..3]) |*row| Places.of(&tracks[0]).into(row);
    for (0..2) |time| {
        // from the changes, and then from the store
        {
            var rows = try keeper.rows(testing.allocator);
            defer rows.deinit(testing.allocator);
            try expectRows(tracks[0..3], rows.list);
        }
        if (time == 0) try keeper.settle(.none);
    }

    // read again in between, renamed, gone, and come: what a caller had of them counts for nothing
    tracks[1].texts.set(.title, "another");
    try held.put(tracks[1]);
    try held.take(0, "c.mp3");
    tracks[3].small = 1234;
    try held.library.begin();
    (try keeper.put(&tracks[3], 1)).into(&tracks[3]);
    try held.library.commit();
    try testing.expectEqualDeep(Places.of(&tracks[0]), Places.of(&tracks[3]));
    const places = try keeper.keep(sound, .{ .small = &made[1].small, .rows = made[1].pictures(&tracks[0]).rows });
    try testing.expectEqual(tracks[0].whole, places.whole);
    try testing.expect(!std.meta.eql(tracks[0].small, places.small));
    for ([_]usize{ 0, 1, 3 }) |i| places.into(&tracks[i]);
    tracks[2] = tracks[3];
    for (0..2) |time| {
        var rows = try keeper.rows(testing.allocator);
        defer rows.deinit(testing.allocator);
        try expectRows(tracks[0..3], rows.list);
        if (time == 0) try keeper.settle(.none);
    }

    // a sound that only the store in use still names gives its pictures to a file that has it
    for ([_][]const u8{ "a.mp3", "b.mp3", "d.mp3" }) |path| try held.take(0, path);
    const before = .{ keeper.filled, keeper.taken.count() };
    try testing.expectError(error.Gone, keeper.keep(sound, made[0].pictures(&tracks[0])));
    try testing.expectEqual(before, .{ keeper.filled, keeper.taken.count() });
    try held.library.begin();
    try testing.expectEqualDeep(places, try keeper.put(&tracks[0], 1));
    var other = trackOf(9, "other.mp3");
    try testing.expectEqualDeep(Places{}, try keeper.put(&other, 1));
    other.audio = null;
    other.small = 3;
    try testing.expectEqualDeep(Places{}, try keeper.put(&other, 1));
    // and one that no store can have is refused, the batch goes on
    other.texts.set(.title, "\xff");
    try testing.expectError(error.InvalidRow, keeper.put(&other, 1));
    try held.library.commit();
    var rows = try keeper.rows(testing.allocator);
    defer rows.deinit(testing.allocator);
    try testing.expectEqual(2, rows.list.len);
    try testing.expectEqual(null, rows.list[1].small);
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
        try held.keep(&keeper, &row, made.pictures(&row));
    }
    try held.write("pack-0001.zpk", "\xff", row.rows.?.at + 20);
    var keeper, var rows = try held.open();
    defer rows.deinit(testing.allocator);
    defer keeper.close();
    try testing.expectEqual(null, try keeper.readEntry(testing.allocator, row.rows.?, row.audio.?.key, .rows, 1));
    try held.keep(&keeper, &row, .{ .rows = made.pictures(&row).rows });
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
        try held.keep(&keeper, &row, made.pictures(&row));
        try testing.expectEqual(step, try keeper.small_file.length(testing.io));
        // the last place of the step, and the first behind it
        const in_step = small.placesIn(step);
        for (0..in_step) |n| keeper.taken.set(n);
        keeper.taken.unset(in_step - 1);
        try held.keep(&keeper, &row, made.pictures(&row));
        try testing.expectEqual(in_step - 1, row.small);
        try testing.expectEqual(step, try keeper.small_file.length(testing.io));
        try held.keep(&keeper, &row, made.pictures(&row));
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
        try held.keep(&keeper, &row, made.pictures(&row));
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
    try held.keep(&keeper, &row, .{ .small = &made.small });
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
    try held.library.begin();
    try held.library.use(used, 0);
    try held.library.commit();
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
    try held.expectFiles(&(others ++ .{"waveforms-1.small"}));
    // one that came meanwhile is not written over. What is no file stays
    try held.write("tracks-1.arrow", "x", 0);
    try held.tmp.dir.createDir(testing.io, "tracks-9.arrow", .default_dir);
    for (20..40) |n| {
        var buffer: [32]u8 = undefined;
        try held.write(Names.of(.tracks, @intCast(n), &buffer), "x", 0);
    }
    try keeper.settle(.none);
    try testing.expectEqual(2, (try held.library.inUse()).?.store);
    try held.tmp.dir.deleteDir(testing.io, "tracks-9.arrow");
    try held.expectFiles(&(others ++ .{ "waveforms-1.small", "tracks-2.arrow" }));
}

/// The test's disk, for the files beside the database. It fails as the plan of `faults` has it,
/// and it can lose its power, and with it what was not synced.
const Disk = struct {
    var arena: std.heap.ArenaAllocator = .init(std.heap.page_allocator);
    var dir: Io.Dir = undefined;
    var with: Io.VTable = undefined;
    /// What is to be undone, the last one first.
    var log: std.ArrayList(Undo) = .empty;

    const Undo = struct {
        name: []const u8,
        /// A sync failed and lost it. A later one does not bring it onto the disk.
        lost: bool = false,
        was: union(enum) {
            not_there,
            removed: []const u8,
            bytes: struct {
                at: u64,
                /// As many as were written. Zeros where the file had none.
                old: []u8,
                size: u64,
            },
        },
    };

    fn io(of: Io.Dir) Io {
        log = .empty;
        _ = arena.reset(.retain_capacity);
        dir = of;
        with = testing.io.vtable.*;
        with.dirCreateFile = create;
        with.dirDeleteFile = delete;
        with.fileWritePositional = write;
        with.fileSetLength = setLength;
        return .{ .userdata = testing.io.userdata, .vtable = &with };
    }

    fn note(name: []const u8, was: @FieldType(Undo, "was")) void {
        const a = arena.allocator();
        log.append(a, .{ .name = a.dupe(u8, name) catch unreachable, .was = was }) catch unreachable;
    }

    fn all(name: []const u8) ?[]const u8 {
        return dir.readFileAlloc(testing.io, name, arena.allocator(), .unlimited) catch null;
    }

    fn nameOf(file: File, buffer: *[std.fs.max_path_bytes]u8) []const u8 {
        return std.fs.path.basename(buffer[0 .. file.realPath(testing.io, buffer) catch unreachable]);
    }

    fn create(u: ?*anyopaque, in: Io.Dir, path: []const u8, options: Io.Dir.CreateFileOptions) File.OpenError!File {
        if (faults.spent()) return error.NoSpaceLeft;
        const was = all(path) != null;
        const file = try testing.io.vtable.dirCreateFile(u, in, path, options);
        if (!was) note(path, .not_there);
        return file;
    }
    fn delete(u: ?*anyopaque, in: Io.Dir, path: []const u8) Io.Dir.DeleteFileError!void {
        if (faults.spent()) return error.AccessDenied;
        const was = all(path);
        try testing.io.vtable.dirDeleteFile(u, in, path);
        note(path, .{ .removed = was.? });
    }
    fn write(u: ?*anyopaque, file: File, head: []const u8, data: []const []const u8, splat: usize, offset: u64) File.WritePositionalError!usize {
        if (faults.spent()) return error.NoSpaceLeft;
        var len = head.len;
        for (data, 1..) |part, n| len += part.len * if (n == data.len) splat else 1;
        keepOld(file, offset, len);
        return testing.io.vtable.fileWritePositional(u, file, head, data, splat, offset);
    }
    fn setLength(u: ?*anyopaque, file: File, to: u64) File.SetLengthError!void {
        if (faults.spent()) return error.InputOutput;
        keepOld(file, 0, 0);
        return testing.io.vtable.fileSetLength(u, file, to);
    }
    fn keepOld(file: File, at: u64, len: usize) void {
        var buffer: [std.fs.max_path_bytes]u8 = undefined;
        const name = nameOf(file, &buffer);
        const old = arena.allocator().alloc(u8, len) catch unreachable;
        const reading = dir.openFile(testing.io, name, .{}) catch unreachable;
        defer reading.close(testing.io);
        const got = reading.readPositionalAll(testing.io, old, at) catch unreachable;
        @memset(old[got..], 0);
        note(name, .{ .bytes = .{ .at = at, .old = old, .size = reading.length(testing.io) catch unreachable } });
    }

    fn sync(_: Io, file: File) Error!void {
        const fails = faults.spent();
        if (file.handle == dir.handle) {
            if (!fails) return syncNames();
            if (faults.loses()) for (log.items) |*is| if (is.was != .bytes) {
                is.lost = true;
            };
            return error.FilesFailed;
        }
        var buffer: [std.fs.max_path_bytes]u8 = undefined;
        const name = nameOf(file, &buffer);
        // those of a file that had the name before stay
        var from = log.items.len;
        while (from != 0 and !(log.items[from - 1].was == .removed and std.mem.eql(u8, log.items[from - 1].name, name))) from -= 1;
        if (fails) {
            if (faults.loses()) for (log.items[from..]) |*is| if (is.was == .bytes and std.mem.eql(u8, is.name, name)) {
                is.lost = true;
            };
            return error.FilesFailed;
        }
        const reading = dir.openFile(testing.io, name, .{}) catch unreachable;
        defer reading.close(testing.io);
        // of what was lost, that which was written again is on the disk now
        for (log.items[from..], from..) |*is, n| if (is.was == .bytes and is.lost and std.mem.eql(u8, is.name, name)) {
            const lost = &is.was.bytes;
            for (log.items[n + 1 ..]) |later| if (later.was == .bytes and !later.lost and std.mem.eql(u8, later.name, name)) {
                const first = @max(lost.at, later.was.bytes.at);
                const end = @min(lost.at + lost.old.len, later.was.bytes.at + later.was.bytes.old.len);
                if (first < end) _ = reading.readPositionalAll(testing.io, lost.old[@intCast(first - lost.at)..@intCast(end - lost.at)], first) catch unreachable;
            };
        };
        var left = from;
        for (log.items[from..]) |is| {
            if (is.was == .bytes and !is.lost and std.mem.eql(u8, is.name, name)) continue;
            log.items[left] = is;
            left += 1;
        }
        log.items.len = left;
    }

    fn syncNames() void {
        var n: usize = 0;
        while (n < log.items.len) if (log.items[n].lost) {
            n += 1;
        } else switch (log.items[n].was) {
            .bytes => n += 1,
            .not_there => _ = log.orderedRemove(n),
            .removed => n = forget(n),
        };
    }

    /// Takes out the one at `n`, and all of its file before it. Gives where the next one then is.
    fn forget(n: usize) usize {
        const name = log.orderedRemove(n).name;
        var at = n;
        var i = n;
        while (i != 0) {
            i -= 1;
            if (!std.mem.eql(u8, log.items[i].name, name)) continue;
            _ = log.orderedRemove(i);
            at -= 1;
        }
        return at;
    }

    fn losePower(left: faults.Left) !void {
        while (log.items.len != 0) {
            const n = log.items.len - 1;
            const is = log.items[n];
            const reaches = !is.lost and switch (left) {
                .nothing => false,
                .all_but_first => true,
                .some => |random| random.boolean(),
            };
            switch (is.was) {
                .not_there => if (!reaches) try dir.deleteFile(testing.io, is.name),
                .removed => |bytes| {
                    // a file that has the name now keeps it
                    if (reaches or all(is.name) != null) {
                        _ = forget(n);
                        continue;
                    }
                    try dir.writeFile(testing.io, .{ .sub_path = is.name, .data = bytes });
                },
                .bytes => |was| if (!reaches) {
                    const file = try dir.openFile(testing.io, is.name, .{ .mode = .read_write });
                    defer file.close(testing.io);
                    const size = if (is.lost) try file.length(testing.io) else was.size;
                    try file.writePositionalAll(testing.io, was.old, was.at);
                    try file.setLength(testing.io, size);
                },
            }
            log.items.len = n;
        }
    }
};

/// Two tracks, whose pictures are in a store where the library is not `fresh`. Then the first
/// one's are made, a new store, and both once more, while the disk and the database fail as
/// `plan` has it. Then the power goes. Gives whether all went well.
fn failing(fresh: bool, plan: faults.Plan, left: faults.Left) !bool {
    var held: Held = undefined;
    try held.makeInMemory();
    defer held.end();
    var tracks = [_]store.Row{ trackOf(1, "a.mp3"), trackOf(2, "b.mp3") };
    for (tracks) |row| try held.put(row);
    const marks = [_]u8{ 10, 20, 30, 40 };
    if (!fresh) {
        var keeper, var rows = try Keeper.openWith(testing.allocator, testing.io, noSync, held.tmp.dir, &held.library);
        defer rows.deinit(testing.allocator);
        defer keeper.close();
        for (&tracks, marks[0..2]) |*row, mark| {
            const made: Made = .of(mark);
            try held.keep(&keeper, row, made.pictures(row));
        }
        try keeper.settle(.none);
    }
    try held.again();
    const io = Disk.io(held.tmp.dir);
    faults.begin(plan);
    // what the first track may have, none last
    var may: [5]bool = .{ !fresh, false, false, false, fresh };
    var well = true;
    // a program that could not open it tries again
    for (0..2) |_| {
        var keeper, var rows = Keeper.openWith(testing.allocator, io, Disk.sync, held.tmp.dir, &held.library) catch {
            well = false;
            continue;
        };
        defer rows.deinit(testing.allocator);
        defer keeper.close();
        for (2..4) |n| {
            const made: Made = .of(marks[n]);
            if (keeper.keep(tracks[0].audio.?.key, made.pictures(&tracks[0]))) |_| {
                may = @splat(false);
            } else |_| well = false;
            may[n] = true;
            keeper.settle(.none) catch {
                well = false;
            };
            // whatever failed, it says what it has
            if (keeper.rows(testing.allocator)) |is| {
                var now = is;
                defer now.deinit(testing.allocator);
                try expectOneOf(&keeper, &now, &marks, &may);
            } else |_| {}
        }
        break;
    }
    const count = faults.count;
    try held.afterPowerLoss(left);
    faults.count = count;
    var keeper, var rows = try Keeper.openWith(testing.allocator, testing.io, noSync, held.tmp.dir, &held.library);
    defer rows.deinit(testing.allocator);
    defer keeper.close();
    try expectOneOf(&keeper, &rows, &marks, &may);
    if (!fresh) try Made.of(marks[1]).expect(&keeper, &rows.list[1]);
    // and goes on, with nothing left behind
    const made: Made = .of(50);
    try held.keep(&keeper, &tracks[0], made.pictures(&tracks[0]));
    try keeper.settle(.none);
    try made.expect(&keeper, &tracks[0]);
    var buffers: [3][32]u8 = undefined;
    try held.expectFiles(&.{
        Names.of(.waveforms, (try held.library.small()).?, &buffers[0]),
        Names.of(.pack, tracks[0].whole.?.pack, &buffers[1]),
        Names.of(.tracks, (try held.library.inUse()).?.store, &buffers[2]),
    });
    return well;
}

fn expectOneOf(keeper: *Keeper, rows: *const Rows, marks: *const [4]u8, may: *const [5]bool) !void {
    try testing.expectEqual(2, rows.list.len);
    const row = &rows.list[0];
    if (row.small == null) {
        try testing.expect(may[4]);
        return testing.expectEqualDeep(Places{}, Places.of(row));
    }
    const is = (try keeper.readSmall(row.small.?, row.audio.?.key)).?[0].peak -% 2;
    try testing.expect(may[std.mem.indexOfScalar(u8, marks, is).?]);
    try Made.of(is).expect(keeper, row);
}

test "the disk fails at any write, name or sync, once or for good, and the power goes: each track has its old pictures or its new, whole" {
    for ([_]bool{ false, true }) |fresh| {
        for ([_]enum { once, lost, for_good }{ .once, .lost, .for_good }) |how| {
            for ([_]faults.Left{ .nothing, .all_but_first }) |left| {
                // at the first one, the second, and so on, to where a run has no more of them.
                // That one goes well; some before it do too, as what cannot be removed is no error
                var at: usize = 0;
                while (true) : (at += 1) {
                    errdefer std.debug.print("fresh {}, {t} at {d}, {t}\n", .{ fresh, how, at, left });
                    const well = try failing(fresh, switch (how) {
                        .once => .{ .once = at },
                        .lost => .{ .once = at, .loses = true },
                        .for_good => .{ .from = at },
                    }, left);
                    if (at < faults.count) continue;
                    try testing.expect(well);
                    break;
                }
                try testing.expect(at > 60);
            }
        }
    }
}

test "it fails at one and is gone from another on, and any part of what was not synced is there: the same" {
    var random: std.Random.DefaultPrng = .init(5);
    const r = random.random();
    for (0..1500) |time| {
        const once = r.uintLessThan(usize, 120);
        const plan: faults.Plan = .{ .once = once, .from = once + 1 + r.uintLessThan(usize, 40), .loses = r.boolean() };
        const fresh = r.boolean();
        const left: faults.Left = switch (r.uintLessThan(u8, 4)) {
            0 => .nothing,
            1 => .all_but_first,
            else => .{ .some = r },
        };
        errdefer std.debug.print("{d}: fresh {}, {any}, {t}\n", .{ time, fresh, plan, left });
        _ = try failing(fresh, plan, left);
    }
}

test "a library damaged anywhere ends each thing that is asked of it, with an error or a track's whole row" {
    var held: Held = undefined;
    try held.make();
    defer held.end();
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const made: Made = .of(10);
    // rows enough for a table of several pages
    try held.library.begin();
    for (1..120) |n| {
        var row = trackOf(n * 7, try std.fmt.allocPrint(arena.allocator(), "music/{d}.mp3", .{n}));
        row.audio.?.key = .from(n / 2 + 1);
        try held.library.put(&row, 1);
    }
    try held.library.commit();
    const dir = held.tmp.dir;
    {
        var keeper, var rows = try held.open();
        defer rows.deinit(testing.allocator);
        defer keeper.close();
        _ = try keeper.keep(.from(5), made.pictures(&rows.list[8]));
        try keeper.settle(.none);
        try held.library.begin();
        for (rows.list[20..100]) |*row| _ = try keeper.put(row, 2);
        try held.library.commit();
    }
    held.library.close();
    held.over.close();
    const whole = try dir.readFileAlloc(testing.io, "library.db", arena.allocator(), .unlimited);
    const its_store = try dir.readFileAlloc(testing.io, "tracks-1.arrow", arena.allocator(), .unlimited);
    var random: std.Random.DefaultPrng = .init(11);
    const bytes = try arena.allocator().dupe(u8, whole);
    var read: u32 = 0;
    for (0..1500) |_| {
        @memcpy(bytes, whole);
        for (0..random.random().intRangeAtMost(u32, 1, 4)) |_|
            bytes[random.random().intRangeLessThan(usize, 100, bytes.len)] ^= @as(u8, 1) << random.random().int(u3);
        try dir.writeFile(testing.io, .{ .sub_path = "library.db", .data = bytes });
        try dir.writeFile(testing.io, .{ .sub_path = "tracks-1.arrow", .data = its_store });
        dir.deleteFile(testing.io, "library.db-journal") catch {};
        var buffer: [std.fs.max_path_bytes]u8 = undefined;
        const over = connection.open(try held.path(&buffer), .{}, .{ .cache_kib = 256, .chunk_bytes = 0 }) catch continue;
        defer over.close();
        // a commit's wait for the disk is not what is asked here
        sqlite.exec(over.db, "PRAGMA synchronous = OFF") catch continue;
        var library = Library.open(over) catch continue;
        defer library.close();
        var after: ?u64 = null;
        while (library.nextPending(after) catch null) |is| : (after = is.number) try testing.expect(is.number > after orelse 0);
        library.letGo();
        var keeper, var rows = Keeper.openWith(testing.allocator, testing.io, noSync, dir, &library) catch continue;
        defer rows.deinit(testing.allocator);
        defer keeper.close();
        for (rows.list, 0..) |*row, n| {
            try testing.expect(trial.holds(row));
            try testing.expect(n == 0 or rows.list[n - 1].uid.value() < row.uid.value());
        }
        read += 1;
        _ = keeper.keep(.from(20), .{ .small = &made.small }) catch {};
        keeper.settle(.none) catch {};
        library.begin() catch continue;
        library.removeRoot(0) catch {};
        library.rollback();
    }
    try testing.expect(read > 100 and read < 1500);
    try dir.writeFile(testing.io, .{ .sub_path = "library.db", .data = whole });
    try dir.writeFile(testing.io, .{ .sub_path = "tracks-1.arrow", .data = its_store });
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    held.over = try connection.open(try held.path(&buffer), .{}, .{ .cache_kib = 256, .chunk_bytes = 0 });
    held.library = try .open(held.over);
}

fn noSync(_: Io, _: File) Error!void {}

test "a store that holds together and has a row that no library can have is refused" {
    const good = trackOf(5, "a.mp3");
    const Spoil = struct {
        fn place(row: *store.Row) void {
            row.small = core.constants.small.places_most;
        }
        fn size(row: *store.Row) void {
            row.file_bytes = 1 << 63;
        }
    };
    for ([_]*const fn (*store.Row) void{ Spoil.place, Spoil.size }) |spoil| {
        var held: Held = undefined;
        try held.make();
        defer held.end();
        var bad = good;
        spoil(&bad);
        var out: std.Io.Writer.Allocating = .init(testing.allocator);
        defer out.deinit();
        const scratch = try testing.allocator.create([store.metadata_bytes]u8);
        defer testing.allocator.destroy(scratch);
        var work: [1]store.Work = undefined;
        const len = try store.write(&out.writer, &.{bad}, &work, .none, scratch);
        try held.write("tracks-1.arrow", out.written(), 0);
        try held.library.begin();
        try held.library.use(.{ .store = 1, .store_bytes = len, .store_hash = XxHash64.hash(constants.store_seed, out.written()) }, 0);
        try held.library.commit();
        try testing.expectError(error.StoreDamaged, held.open());
    }
}

test "a store whose rows are in another order, or that has a path of another form, is refused" {
    var held: Held = undefined;
    try held.make();
    defer held.end();
    try held.put(trackOf(5, "a/b.mp3"));
    try held.put(trackOf(6, "c.mp3"));
    {
        var keeper, var rows = try held.open();
        defer rows.deinit(testing.allocator);
        defer keeper.close();
        try keeper.settle(.none);
    }
    var is = (try held.library.inUse()).?;
    const bytes = try held.tmp.dir.readFileAlloc(testing.io, "tracks-1.arrow", testing.allocator, .unlimited);
    defer testing.allocator.free(bytes);
    const uids = std.mem.indexOf(u8, bytes, &.{ 5, 0, 0, 0, 0, 0, 0, 0, 6, 0, 0, 0, 0, 0, 0, 0 }).?;
    const path = std.mem.indexOf(u8, bytes, "a/b.mp3c.mp3").?;
    for ([_]struct { usize, u8 }{ .{ uids, 6 }, .{ uids, 7 }, .{ path, '/' } }) |change| {
        const was = bytes[change[0]];
        defer bytes[change[0]] = was;
        bytes[change[0]] = change[1];
        try held.write("tracks-1.arrow", bytes, 0);
        is.store_hash = XxHash64.hash(constants.store_seed, bytes);
        try held.library.begin();
        try held.library.use(is, 0);
        try held.library.commit();
        try testing.expectError(error.StoreDamaged, held.open());
    }
}

test "a full disk says so and leaves no part of a store, and the last small place is the end" {
    var held: Held = undefined;
    try held.make();
    defer held.end();
    var row = trackOf(1, "a.mp3");
    // more than is gathered for one write, so that the first comes from inside the writer
    const long = try testing.allocator.alloc(u8, constants.write_bytes + 1000);
    defer testing.allocator.free(long);
    @memset(long, 'x');
    row.texts.set(.comment, long);
    try held.put(row);
    const made: Made = .of(10);
    var keeper, var rows = try held.open();
    defer rows.deinit(testing.allocator);
    defer keeper.close();
    try held.keep(&keeper, &row, made.pictures(&row));
    // its file is made, and the first write fails
    keeper.io = Disk.io(held.tmp.dir);
    faults.begin(.{ .once = 1 });
    try testing.expectError(error.NoSpace, keeper.settle(.none));
    faults.stop();
    keeper.io = testing.io;
    try held.expectFiles(&.{ "waveforms-1.small", "pack-0001.zpk" });
    try keeper.settle(.none);
    try held.expectFiles(&.{ "waveforms-1.small", "pack-0001.zpk", "tracks-1.arrow" });

    try keeper.taken.resize(testing.allocator, core.constants.small.places_most, true);
    keeper.taken.setAll();
    const before = .{ keeper.filling, keeper.filled };
    try testing.expectError(error.Full, keeper.keep(row.audio.?.key, made.pictures(&row)));
    try testing.expectEqual(before, .{ keeper.filling, keeper.filled });
    try made.expect(&keeper, &row);
}

test "what went into a full pack is on the disk too, as the next one is begun in one hand-over" {
    var held: Held = undefined;
    try held.makeInMemory();
    defer held.end();
    var row = trackOf(1, "a.mp3");
    try held.put(row);
    const made: Made = .of(10);
    {
        var keeper, var rows = try Keeper.openWith(testing.allocator, Disk.io(held.tmp.dir), Disk.sync, held.tmp.dir, &held.library);
        defer rows.deinit(testing.allocator);
        defer keeper.close();
        keeper.filled = core.constants.pack.pack_bytes - 2 * pack.block_bytes;
        try held.keep(&keeper, &row, made.pictures(&row));
        try testing.expectEqual(1, row.whole.?.pack);
        try testing.expectEqual(2, row.rows.?.pack);
    }
    try held.afterPowerLoss(.nothing);
    var keeper, var rows = try held.open();
    defer rows.deinit(testing.allocator);
    defer keeper.close();
    try expectRows(&.{row}, rows.list);
    try made.expect(&keeper, &row);
}

test "another program in the library's way: what was written is let go, or left until it is sure which state stands" {
    var held: Held = undefined;
    try held.make();
    defer held.end();
    var row = trackOf(1, "a.mp3");
    try held.put(row);
    const made: Made = .of(10);
    var keeper, var rows = try held.open();
    defer rows.deinit(testing.allocator);
    defer keeper.close();
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    const other = try connection.open(try held.path(&buffer), .{}, .{ .cache_kib = 256, .chunk_bytes = 0 });
    defer other.close();

    // it writes: nothing is begun, so nothing was named
    try sqlite.exec(other.db, "BEGIN IMMEDIATE");
    try testing.expectError(error.Busy, keeper.keep(row.audio.?.key, made.pictures(&row)));
    try testing.expectEqual(0, keeper.taken.count());
    try testing.expectEqual(0, keeper.filled);
    try testing.expectError(error.Busy, keeper.settle(.none));
    try held.expectFiles(&.{ "waveforms-1.small", "pack-0001.zpk" });
    try sqlite.exec(other.db, "ROLLBACK");

    // it reads: the commit fails, and whether it was made is not asked
    const reading = try sqlite.prepare(other.db, "SELECT turn FROM library");
    defer sqlite.finalize(reading);
    try testing.expect(try sqlite.step(reading));
    try testing.expectError(error.Busy, keeper.settle(.none));
    try held.expectFiles(&.{ "waveforms-1.small", "pack-0001.zpk", "tracks-1.arrow" });
    try testing.expectError(error.Busy, keeper.keep(row.audio.?.key, made.pictures(&row)));
    try testing.expectEqual(1, keeper.taken.count());
    try testing.expect(keeper.filled != 0);
    const turn = sqlite.columnInt(reading, 0);
    sqlite.reset(reading);

    // then it is made sure, and the first store is gone before the next takes room
    keeper.io = Disk.io(held.tmp.dir);
    faults.begin(.{ .once = 2 });
    try testing.expectError(error.NoSpace, keeper.settle(.none));
    faults.stop();
    keeper.io = testing.io;
    try held.expectFiles(&.{ "waveforms-1.small", "pack-0001.zpk" });
    try testing.expect(try sqlite.step(reading));
    try testing.expectEqual(turn + 1, sqlite.columnInt(reading, 0));
    sqlite.reset(reading);
    try held.keep(&keeper, &row, made.pictures(&row));
    try testing.expectEqual(0, row.small);
    try keeper.settle(.none);
    try made.expect(&keeper, &row);
}

test "an opening makes sure of what it read, before it lets anything go" {
    var held: Held = undefined;
    try held.makeInMemory();
    defer held.end();
    for (0..3) |time| {
        faults.begin(.{});
        var keeper, var rows = try held.open();
        defer rows.deinit(testing.allocator);
        defer keeper.close();
        try testing.expect(faults.count > 0);
        faults.stop();
        const turn = try sqlite.prepare(held.over.db, "SELECT turn FROM library");
        defer sqlite.finalize(turn);
        try testing.expect(try sqlite.step(turn));
        try testing.expectEqual(@as(i64, @intCast(time + 1)), sqlite.columnInt(turn, 0));
    }
}

test "a commit that failed and was made all the same: the store it named is the one that is read" {
    var held: Held = undefined;
    try held.make();
    defer held.end();
    var row = trackOf(1, "a.mp3");
    try held.put(row);
    const made: Made = .of(10);
    var keeper, var first = try held.open();
    defer first.deinit(testing.allocator);
    defer keeper.close();
    try held.keep(&keeper, &row, made.pictures(&row));
    try keeper.settle(.none);
    // the store is open from here on
    try testing.expectEqualDeep(Places.of(&row), try keeper.placesOf(row.audio.?.key));
    row.texts.set(.title, "another");
    try held.put(row);
    {
        var now = try keeper.rows(testing.allocator);
        defer now.deinit(testing.allocator);
        const written = try keeper.writeStore(1, now.list, .none);
        try held.library.begin();
        try held.library.use(written, now.through);
        try held.library.commit();
    }
    try held.keep(&keeper, &row, made.pictures(&row));
    var rows = try keeper.rows(testing.allocator);
    defer rows.deinit(testing.allocator);
    try expectRows(&.{row}, rows.list);
}

test "a sound's pictures are found one by one, wherever one of its tracks has them" {
    var held: Held = undefined;
    try held.make();
    defer held.end();
    var keeper, var first = try held.open();
    defer first.deinit(testing.allocator);
    defer keeper.close();
    const key: ids.AudioKey = .from(99);
    // one in the store, and of the changes the first has none
    for ([_]?u32{ 5, null, null }, [_]?store.PackPlace{ null, null, .{ .pack = 1, .at = 0 } }, 1..) |its_small, its_rows, n| {
        var name: [8]u8 = undefined;
        var row = trackOf(n, try std.fmt.bufPrint(&name, "{d}.mp3", .{n}));
        row.audio.?.key = key;
        row.small = its_small;
        row.rows = its_rows;
        try held.put(row);
        if (n == 1) try keeper.settle(.none);
    }
    try testing.expectEqualDeep(Places{ .small = 5, .rows = .{ .pack = 1, .at = 0 } }, try keeper.placesOf(key));
}

test "a pack that was filled and is let go by a settling is not written to any more" {
    var held: Held = undefined;
    try held.make();
    defer held.end();
    var row = trackOf(1, "a.mp3");
    try held.put(row);
    const made: Made = .of(10);
    var keeper, var first = try held.open();
    defer first.deinit(testing.allocator);
    defer keeper.close();
    keeper.filling = 2;
    try held.keep(&keeper, &row, made.pictures(&row));
    try testing.expectEqual(2, row.whole.?.pack);
    try held.take(0, "a.mp3");
    try keeper.settle(.none);
    row = trackOf(2, "b.mp3");
    try held.put(row);
    try held.keep(&keeper, &row, made.pictures(&row));
    try testing.expectEqual(1, row.whole.?.pack);
    try made.expect(&keeper, &row);
}

test "a database that has a track twice among its changes is refused" {
    var held: Held = undefined;
    try held.make();
    defer held.end();
    try held.put(trackOf(1, "a.mp3"));
    for ([_][]const u8{ "CREATE TABLE other AS SELECT * FROM pending", "DROP TABLE pending", "ALTER TABLE other RENAME TO pending", "INSERT INTO pending SELECT * FROM pending", "UPDATE pending SET number = rowid" }) |sql|
        try sqlite.exec(held.over.db, sql);
    try testing.expectError(error.Unreadable, held.open());
}

test "every track of a sound in the store gets its pictures, however many of it have changed" {
    var held: Held = undefined;
    try held.make();
    defer held.end();
    const sound: ids.AudioKey = .from(99);
    const many = core.constants.store.matches_most + 6;
    var names: [many][8]u8 = undefined;
    try held.library.begin();
    for (&names, 1..) |*name, n| {
        var row = trackOf(n, try std.fmt.bufPrint(name, "{d}.mp3", .{n}));
        row.audio.?.key = sound;
        try held.library.put(&row, 1);
    }
    try held.library.commit();
    var keeper, var first = try held.open();
    defer first.deinit(testing.allocator);
    defer keeper.close();
    try keeper.settle(.none);
    try held.library.begin();
    for (first.list[0 .. many - 4]) |was| {
        var row = was;
        row.audio.?.key = .from(7);
        try held.library.put(&row, 1);
    }
    try held.library.commit();
    const made: Made = .of(10);
    _ = try keeper.keep(sound, .{ .small = &made.small });
    var rows = try keeper.rows(testing.allocator);
    defer rows.deinit(testing.allocator);
    for (rows.list, 0..) |*row, n| try testing.expectEqual(n >= many - 4, row.small != null);
}

test "after each thing that is asked of a keeper another program can write, one that is refused too" {
    var held: Held = undefined;
    try held.make();
    defer held.end();
    var row = trackOf(1, "a.mp3");
    try held.put(row);
    const made: Made = .of(10);
    var keeper, var first = try held.open();
    defer first.deinit(testing.allocator);
    defer keeper.close();
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    const other = try connection.open(try held.path(&buffer), .{}, .{ .cache_kib = 256, .chunk_bytes = 0 });
    defer other.close();
    const writes = "UPDATE library SET turn = turn + 1";
    try held.keep(&keeper, &row, made.pictures(&row));
    try sqlite.exec(other.db, writes);
    // the first of its changes has all its pictures, so the rest are not asked for
    var bad = trackOf(2, "b.mp3");
    bad.audio = row.audio;
    try held.put(bad);
    bad.texts.set(.title, "\xff");
    try held.library.begin();
    try testing.expectError(error.InvalidRow, keeper.put(&bad, 1));
    try held.library.commit();
    try sqlite.exec(other.db, writes);
    try keeper.settle(.none);
    try sqlite.exec(other.db, writes);

    // the store's two tracks of the sound have another now
    const sound = row.audio.?.key;
    for ([_]store.Row{ trackOf(1, "a.mp3"), trackOf(2, "b.mp3") }) |now| {
        var with = now;
        with.audio.?.key = .from(5);
        try held.put(with);
    }
    try testing.expectError(error.Gone, keeper.keep(sound, made.pictures(&row)));
    try sqlite.exec(other.db, writes);

    // memory that ends anywhere in the reading of them
    var n: usize = 0;
    while (true) : (n += 1) {
        var little: testing.FailingAllocator = .init(testing.allocator, .{ .fail_index = n });
        var rows = keeper.rows(little.allocator()) catch |e| {
            try testing.expectEqual(error.OutOfMemory, e);
            try sqlite.exec(other.db, writes);
            continue;
        };
        rows.deinit(little.allocator());
        break;
    }
    try testing.expect(n > 2);
    try sqlite.exec(other.db, writes);
}

test "a small waveform that is a library's first picture, and its only one, is there after the power went" {
    var held: Held = undefined;
    try held.makeInMemory();
    defer held.end();
    var row = trackOf(1, "a.mp3");
    try held.put(row);
    const made: Made = .of(10);
    {
        var keeper, var rows = try Keeper.openWith(testing.allocator, Disk.io(held.tmp.dir), Disk.sync, held.tmp.dir, &held.library);
        defer rows.deinit(testing.allocator);
        defer keeper.close();
        try held.keep(&keeper, &row, .{ .small = &made.small });
    }
    try held.afterPowerLoss(.nothing);
    var keeper, var rows = try held.open();
    defer rows.deinit(testing.allocator);
    defer keeper.close();
    try testing.expectEqual(made.small, (try keeper.readSmall(rows.list[0].small.?, row.audio.?.key)).?);
}
