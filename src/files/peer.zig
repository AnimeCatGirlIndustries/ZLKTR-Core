//! Another device's files as a volume: this library's file ops asked of a 9P session, and
//! its answers as the ops' own results, so what reads a file does not know which it is on.
//! docs/spec/ninep.md, A session as a volume.
//!
//! No I/O, no clock, no log, no allocation. The caller owns the socket and moves its bytes
//! through `link`; it keeps the table of files, whose entries hold a `Held`, and each op's
//! deadline. After each `late`, `overdue`, and `link.closed`, `sent` and `arrived` it takes
//! `next` until `none`, before it submits anything else.
const std = @import("std");
const op = @import("op.zig");
const client = @import("../ninep/client.zig");
const ninep_link = @import("../ninep/link.zig");
const opening = @import("../ninep/opening.zig");
const ids = @import("../ids.zig");
const units = @import("../units.zig");
const Refusal = @import("../refusal.zig").Refusal;

const MonoNs = units.MonoNs;

pub const Shape = struct {
    /// Files held open at once, and requests outstanding.
    files: u16,
    requests: u16,
    /// The most asked for as a message size, and the size of the link's buffers.
    msize: u32,
    /// How long the flush of an op given up may take: past it the far end has stopped
    /// answering, and the session ends.
    flush_within_ns: u64,
};

/// A file as its session names it. Of no use to another session, whose names begin again: the
/// caller lets every one go before it begins the next.
pub const Held = struct {
    file: client.File,
    directory: bool,
    /// A directory's: where its next list begins, as the last list's result gave it.
    next: u64 = 0,
};

pub const Submit = union(enum) {
    /// Its result comes by `next`.
    flying,
    /// Not now: the session is not open yet, there is no room, or the file asked closed has
    /// an op in flight. Nothing is kept: ask again.
    full,
    /// Its result, now: nothing was asked of the far end.
    refused: op.Fault,
};

pub const Result = union(enum) {
    opened: struct { held: Held, bytes: u64, version: u32 },
    read: u32,
    /// Bytes of entries, none at the end; and where the next list begins, for the `Held`.
    listed: struct { bytes: u32, next: u64 },
    wrote,
    ok,
    failed: op.Fault,
};

/// A session whose ops are named by the caller's `Id`, a value compared by its fields.
pub fn Peer(comptime Id: type, comptime shape: Shape) type {
    return struct {
        const Self = @This();
        pub const Link = ninep_link.Client(.{ .files = shape.files, .requests = shape.requests }, shape.msize);

        pub const Event = union(enum) {
            none,
            /// The session is open: ops are taken.
            opened,
            done: struct { id: Id, result: Result },
            /// The session is over, and every op has had its result. Said once, last.
            ended: ninep_link.Ended,
        };

        const Asked = union(enum) {
            open: struct { directory: bool },
            read,
            /// From this offset.
            list: u64,
            /// So many bytes.
            write: usize,
            close,
        };
        const Flight = struct {
            id: Id,
            token: client.Token,
            /// The file it is of; an open's has no name yet.
            file: ?client.File,
            asked: Asked,
            /// Given up: `late` is its result, still to be taken.
            late: bool = false,
        };
        const Flush = struct { token: client.Token, by: MonoNs };

        link: Link = .{},
        flights: [shape.requests]?Flight = @splat(null),
        /// The flushes awaited, each at its request's slot: a later one there means that the
        /// slot was free again, so the one before was answered.
        flushes: [shape.requests]?Flush = @splat(null),
        /// The session's end, not said yet while an op waits for its result.
        over: ?ninep_link.Ended = null,

        /// The socket is connected: the session's opening begins with `theirs`, the device
        /// that must answer (`link.Client.begin`). The `ended` of the session before has been
        /// taken.
        pub fn begin(self: *Self, ours: ids.Uid, theirs: ids.Uid, proof: opening.Proof, random: [32]u8, asked: u32) void {
            std.debug.assert(self.over == null);
            for (self.flights) |f| std.debug.assert(f == null);
            self.link.begin(ours, theirs, "", proof, random, asked);
        }

        /// An op asked of the far end. `held` is the file it is of, as the caller's table has
        /// it; null for an op that names a path. What the op borrows is the caller's to keep
        /// until its result.
        pub fn submit(self: *Self, id: Id, asked: op.Op, held: ?Held) Submit {
            if (self.link.phase == .ended) return .{ .refused = .gone };
            const what: Asked, const request: client.Request = switch (asked) {
                .open => |o| open: {
                    if (!op.wellFormed(o.path)) return .{ .refused = .refused };
                    break :open .{
                        .{ .open = .{ .directory = o.access == .directory } },
                        .{
                            .open = .{
                                .path = o.path,
                                .access = switch (o.access) {
                                    .read, .directory => .read,
                                    // a file that is there, a device's `ctl`
                                    .write => .write,
                                    // nothing is made or emptied on another device
                                    .write_new, .device => return .{ .refused = .read_only },
                                },
                            },
                        },
                    };
                },
                .read => |r| read: {
                    if (held.?.directory) return .{ .refused = .not_a_file };
                    if (r.into.len == 0 or r.into.len > std.math.maxInt(u32)) return .{ .refused = .refused };
                    break :read .{ .read, .{ .read = .{ .file = held.?.file, .offset = r.offset, .into = r.into } } };
                },
                .list => |l| list: {
                    if (!held.?.directory) return .{ .refused = .not_a_file };
                    if (l.into.len < op.list_least or l.into.len > std.math.maxInt(u32)) return .{ .refused = .refused };
                    // a directory's read is its entries, whole
                    break :list .{ .{ .list = held.?.next }, .{ .read = .{ .file = held.?.file, .offset = held.?.next, .into = l.into } } };
                },
                .write => |w| write: {
                    if (held.?.directory) return .{ .refused = .not_a_file };
                    if (w.bytes.len == 0 or w.bytes.len > std.math.maxInt(u32)) return .{ .refused = .refused };
                    break :write .{ .{ .write = w.bytes.len }, .{ .write = .{ .file = held.?.file, .offset = w.offset, .bytes = w.bytes } } };
                },
                .close => close: {
                    // the client would give up what is in flight on it, with no result
                    for (self.flights) |f| if (f != null and f.?.file != null and std.meta.eql(f.?.file.?, held.?.file)) return .full;
                    break :close .{ .close, .{ .close = held.?.file } };
                },
                .sync, .remove => return .{ .refused = .read_only },
            };
            const flight = for (&self.flights) |*f| {
                if (f.* == null) break f;
            } else return .full;
            const token = switch (self.link.submit(request)) {
                .token => |token| token,
                .full => return .full,
                .refused => return .{ .refused = .refused },
                .ended => return .{ .refused = .gone },
            };
            flight.* = .{ .id = id, .token = token, .file = if (held) |h| h.file else null, .asked = what };
            return .flying;
        }

        /// An op past its deadline, or wanted no more. It fails `late` at the next `next`, and
        /// from this call on nothing it borrowed is read or written. Its request is flushed
        /// after, and the session goes on. Nothing for an id not in flight.
        pub fn late(self: *Self, id: Id, now: MonoNs) void {
            for (&self.flights) |*f| if (f.*) |*flight| if (!flight.late and std.meta.eql(flight.id, id)) {
                flight.late = true;
                // the session is over, its end still being taken: there is no flush to await, and
                // the next session's tokens begin again
                if (self.link.phase == .ended) return;
                self.link.late(flight.token);
                self.flushes[flight.token.slot] = .{ .token = flight.token, .by = now.after(shape.flush_within_ns) };
                return;
            };
        }

        /// The time has moved: a flush not answered within its time ends the session.
        pub fn overdue(self: *Self, now: MonoNs) void {
            for (&self.flushes) |*f| if (f.*) |flush| if (now.value() >= flush.by.value()) {
                f.* = null;
                // late again: the end, unless the flush was answered
                self.link.late(flush.token);
            };
        }

        /// When `overdue` is next worth asking: the soonest flush's time, or null. One whose
        /// flush was answered is counted until its time is past.
        pub fn wake(self: *const Self) ?MonoNs {
            var soon: ?MonoNs = null;
            for (self.flushes) |f| if (f) |flush| {
                if (soon == null or flush.by.value() < soon.?.value()) soon = flush.by;
            };
            return soon;
        }

        /// What happened next: taken until `none`.
        pub fn next(self: *Self) Event {
            for (&self.flights) |*f| if (f.*) |flight| if (flight.late) return finish(f, .{ .failed = .late });
            while (self.over == null) switch (self.link.next()) {
                .none => return .none,
                .opened => return .opened,
                .done => |d| for (&self.flights) |*f| {
                    if (f.*) |flight| if (std.meta.eql(flight.token, d.token)) return finish(f, self.resultOf(flight.asked, d.done));
                },
                .ended => |why| {
                    // the flushes go with the session: the next one's tokens begin again
                    self.flushes = @splat(null);
                    self.over = why;
                },
            };
            for (&self.flights) |*f| if (f.* != null) return finish(f, .{ .failed = .gone });
            defer self.over = null;
            return .{ .ended = self.over.? };
        }

        fn finish(f: *?Flight, result: Result) Event {
            defer f.* = null;
            return .{ .done = .{ .id = f.*.?.id, .result = result } };
        }

        fn resultOf(self: *Self, asked: Asked, done: client.Done) Result {
            if (done == .refused) return .{ .failed = faultOf(done.refused) };
            switch (asked) {
                .open => |o| {
                    const file = done.opened;
                    if (file.directory != o.directory) {
                        // let go; its result is nobody's
                        _ = self.link.submit(.{ .close = file.file });
                        return .{ .failed = .not_a_file };
                    }
                    return .{ .opened = .{ .held = .{ .file = file.file, .directory = file.directory }, .bytes = file.bytes, .version = file.version } };
                },
                .read => return .{ .read = done.read },
                .list => |from| return .{ .listed = .{ .bytes = done.read, .next = from + done.read } },
                // short of what was asked: the far end did not take the whole of it
                .write => |bytes| return if (done.wrote == bytes) .wrote else .{ .failed = .failing },
                .close => return .ok,
            }
        }
    };
}

/// A far end's refusal as a fault; null is a word this build does not know.
pub fn faultOf(refusal: ?Refusal) op.Fault {
    return switch (refusal orelse return .refused) {
        .no_such_file => .not_found,
        .not_a_directory => .not_a_file,
        .read_only => .read_only,
        // not now: the act failed, and may be asked again
        .busy => .failing,
        else => .refused,
    };
}

// ---- tests: this piece and the server's link, joined by a socket that carries all it is given

const testing = std.testing;
const listing = @import("../listing.zig");
const codec = @import("../ninep/codec.zig");
const p = @import("../ninep/protocol.zig");
const server = @import("../ninep/server.zig");

const our_uid: ids.Uid = .from(0x5555_6666_7777_8888);
const their_uid: ids.Uid = .from(0x1111_2222_3333_4444);
const key: @import("../ninep/pairing.zig").Key = @splat(0x6B);
const small = 64 * 1024;
const flush_ns = 100;

/// The far end's tree: a root holding a file, a folder, and `ctl`, written alone.
const Far = struct {
    pub const Node = enum(u8) { root, tone, folder, ctl };
    const names = [_][]const u8{ "one", "two", "three", "four" };
    const length = 100_000;

    clunks: u32 = 0,
    writes: u32 = 0,
    /// What a write is answered: so many bytes taken at most, or a refusal.
    takes: u32 = std.math.maxInt(u32),
    refuses: ?Refusal = null,

    fn byteAt(at: u64) u8 {
        return @truncate(at *% 7 +% at / 251);
    }

    fn qid(node: Node) p.Qid {
        return .{ .type = if (node == .root or node == .folder) p.qid_type.dir else p.qid_type.file, .version = 3, .path = @backingInt(node) };
    }

    pub fn attach(_: *Far, _: []const u8, _: server.Peer, _: server.Token) server.Answer(server.Attached(Node)) {
        return .{ .done = .{ .node = .root, .qid = qid(.root) } };
    }

    pub fn walk(_: *Far, _: Node, from: Node, path: []const []const u8, qids: *[p.max_walk_names]p.Qid, _: server.Token) server.Answer(server.Walked(Node)) {
        if (path.len == 0) return .{ .done = .{ .count = 0, .node = from } };
        const node = std.meta.stringToEnum(Node, path[0]) orelse return .{ .refused = .no_such_file };
        if (path.len != 1) return .{ .refused = .not_a_directory };
        qids[0] = qid(node);
        return .{ .done = .{ .count = 1, .node = node } };
    }

    pub fn stat(_: *Far, node: Node, _: []u8, _: server.Token) server.Answer(p.Stat) {
        return .{ .done = .{ .type = 0, .dev = 0, .qid = qid(node), .mode = 0o444, .atime = 0, .mtime = 0, .length = if (node == .tone) length else 0, .name = "", .uid = "", .gid = "", .muid = "" } };
    }

    pub fn open(_: *Far, node: Node, _: u8, _: server.Token) server.Answer(server.Opened(Node)) {
        return .{ .done = .{ .node = node, .qid = qid(node), .iounit = 0 } };
    }

    pub fn create(_: *Far, _: Node, _: []const u8, _: u32, _: u8, _: server.Token) server.Answer(server.Opened(Node)) {
        return .{ .refused = .read_only };
    }

    pub fn read(self: *Far, node: Node, offset: u64, into: []u8, _: server.Token) server.Answer(u32) {
        if (self.refuses) |why| return .{ .refused = why };
        if (node == .folder) {
            var bytes: [1024]u8 = undefined;
            var len: usize = 0;
            for (names) |name| len += (codec.encodeStat(bytes[len..], listing.stat(.{ .name = name, .directory = false, .bytes = 1, .version = 1 }, 9)) catch unreachable).len;
            // two entries a read, however much is asked, so that a list goes on
            const entries = codec.wholeStats(bytes[0..len], offset, 120) catch return .{ .refused = .malformed };
            @memcpy(into[0..entries.len], entries);
            return .{ .done = @intCast(entries.len) };
        }
        if (offset >= length) return .{ .done = 0 };
        const n: usize = @intCast(@min(into.len, length - offset));
        for (into[0..n], 0..) |*b, i| b.* = byteAt(offset + i);
        return .{ .done = @intCast(n) };
    }

    pub fn write(self: *Far, _: Node, _: u64, bytes: []const u8, _: server.Token) server.Answer(u32) {
        if (self.refuses) |why| return .{ .refused = why };
        self.writes += 1;
        const n = @min(bytes.len, self.takes);
        self.takes -= @intCast(n);
        return .{ .done = @intCast(n) };
    }

    pub fn remove(_: *Far, _: Node, _: server.Token) server.Answer(void) {
        return .{ .refused = .read_only };
    }

    pub fn wstat(_: *Far, _: Node, _: p.Stat, _: server.Token) server.Answer(void) {
        return .{ .refused = .read_only };
    }

    pub fn clunk(self: *Far, _: Node) void {
        self.clunks += 1;
    }

    pub fn forget(_: *Far, _: server.Token) void {}

    pub fn pairing(_: *Far, _: ids.Uid) server.Pairing {
        return .{ .server = their_uid, .shown = null, .session = key, .now = .from(1), .random = @splat(0x5A) };
    }

    pub fn judged(_: *Far, _: server.Judged) bool {
        return false;
    }
};

const TestPeer = Peer(u32, .{ .files = 3, .requests = 4, .msize = small, .flush_within_ns = flush_ns });
const TestServer = ninep_link.Server(Far, .{ .fids = 8, .pending = 4 }, small);
const volume: op.Volume = .of(0);
const any_file: op.File = .{ .slot = 0, .generation = 0 };

const Rig = struct {
    tree: Far = .{},
    far: TestServer = undefined,
    near: TestPeer = .{},
    events: [16]TestPeer.Event = undefined,
    count: usize = 0,
    /// Bytes the far end was sent.
    crossed: usize = 0,

    /// A session open. Both ends are large: they are placed.
    fn make() !*Rig {
        const rig = try testing.allocator.create(Rig);
        errdefer testing.allocator.destroy(rig);
        rig.* = .{};
        try rig.begin();
        return rig;
    }

    fn begin(self: *Rig) !void {
        self.far.init();
        self.near.begin(our_uid, their_uid, .{ .session = &key }, @splat(0x22), small);
        self.run();
        try testing.expect((try self.said()) == .opened);
    }

    /// The next session's reads all come, though any flush of the one before is past its time.
    /// They fill the slots, so the token of one left over would be a live request's.
    fn nextSessionKeepsNothing(self: *Rig) !void {
        try self.begin();
        const tone = try self.open("tone", .read);
        var into: [4][8]u8 = undefined;
        for (&into, 0..) |*b, i| try testing.expectEqual(Submit.flying, self.near.submit(@intCast(i), readOf(0, b), tone));
        self.near.overdue(.from(1_000_000));
        self.run();
        try testing.expectEqual(into.len, self.count);
        for (self.events[0..into.len]) |e| try testing.expectEqual(Result{ .read = 8 }, e.done.result);
        self.count = 0;
    }

    fn destroy(self: *Rig) void {
        testing.allocator.destroy(self);
    }

    fn take(self: *Rig) void {
        while (true) {
            const event = self.near.next();
            if (event == .none) return;
            self.events[self.count] = event;
            self.count += 1;
        }
    }

    /// Bytes go each way until neither end has more to do.
    fn run(self: *Rig) void {
        while (true) {
            var moved = false;
            if (self.near.link.pending()) |bytes| {
                @memcpy(self.far.space()[0..bytes.len], bytes);
                self.far.arrived(bytes.len);
                self.near.link.sent(bytes.len);
                self.crossed += bytes.len;
                moved = true;
            }
            _ = self.far.step(&self.tree);
            if (self.far.pending()) |bytes| {
                @memcpy(self.near.link.space()[0..bytes.len], bytes);
                self.near.link.arrived(bytes.len);
                self.far.sent(bytes.len);
                moved = true;
            }
            self.take();
            if (!moved) return;
        }
    }

    /// What is due goes, and the far end never has it: nothing will be answered.
    fn lose(self: *Rig) void {
        while (self.near.link.pending()) |bytes| self.near.link.sent(bytes.len);
    }

    /// The one thing said since the last look.
    fn said(self: *Rig) !TestPeer.Event {
        try testing.expectEqual(@as(usize, 1), self.count);
        self.count = 0;
        return self.events[0];
    }

    fn do(self: *Rig, asked: op.Op, held: ?Held) !Result {
        try testing.expectEqual(Submit.flying, self.near.submit(77, asked, held));
        self.run();
        const done = (try self.said()).done;
        try testing.expectEqual(@as(u32, 77), done.id);
        return done.result;
    }

    fn open(self: *Rig, path: op.Path, access: op.Access) !Held {
        return (try self.do(.{ .open = .{ .volume = volume, .path = path, .access = access } }, null)).opened.held;
    }
};

fn readOf(offset: u64, into: []u8) op.Op {
    return .{ .read = .{ .file = any_file, .offset = offset, .into = into } };
}

fn listOf(into: []u8) op.Op {
    return .{ .list = .{ .file = any_file, .into = into } };
}

fn writeOf(bytes: []const u8) op.Op {
    return .{ .write = .{ .file = any_file, .offset = 0, .bytes = bytes } };
}

const close: op.Op = .{ .close = any_file };

test "a file of a peer is opened with its length and version, read, and closed" {
    const rig = try Rig.make();
    defer rig.destroy();
    const opened = (try rig.do(.{ .open = .{ .volume = volume, .path = "tone", .access = .read } }, null)).opened;
    try testing.expectEqual(@as(u64, Far.length), opened.bytes);
    try testing.expectEqual(@as(u32, 3), opened.version);
    try testing.expect(!opened.held.directory);
    var into: [512]u8 = undefined;
    try testing.expectEqual(Result{ .read = 512 }, try rig.do(readOf(1000, &into), opened.held));
    for (into, 0..) |b, i| try testing.expectEqual(Far.byteAt(1000 + i), b);
    try testing.expectEqual(Result{ .read = 0 }, try rig.do(readOf(Far.length, &into), opened.held));
    try testing.expectEqual(Result.ok, try rig.do(close, opened.held));
    try testing.expectEqual(@as(u32, 1), rig.tree.clunks);
    // its name is stale from there
    try testing.expectEqual(Submit{ .refused = .refused }, rig.near.submit(1, readOf(0, &into), opened.held));
}

test "what a peer is never asked, and what is wrong before it is asked, is refused with nothing sent" {
    const rig = try Rig.make();
    defer rig.destroy();
    const tone = try rig.open("tone", .read);
    const folder = try rig.open("folder", .directory);
    const crossed = rig.crossed;
    var into: [op.list_least]u8 = undefined;
    const Case = struct { op.Op, ?Held, op.Fault };
    for ([_]Case{
        .{ .{ .open = .{ .volume = volume, .path = "new", .access = .write_new } }, null, .read_only },
        .{ .{ .open = .{ .volume = volume, .path = "sda", .access = .device } }, null, .read_only },
        .{ .{ .sync = any_file }, tone, .read_only },
        .{ .{ .remove = .{ .volume = volume, .path = "tone" } }, null, .read_only },
        .{ .{ .open = .{ .volume = volume, .path = "../tone", .access = .read } }, null, .refused },
        .{ readOf(0, into[0..0]), tone, .refused },
        .{ writeOf(""), tone, .refused },
        .{ listOf(into[0 .. op.list_least - 1]), folder, .refused },
        .{ readOf(0, &into), folder, .not_a_file },
        .{ writeOf("x"), folder, .not_a_file },
        .{ listOf(&into), tone, .not_a_file },
    }) |case| {
        const asked, const held, const why = case;
        try testing.expectEqual(Submit{ .refused = why }, rig.near.submit(1, asked, held));
    }
    rig.run();
    try testing.expectEqual(crossed, rig.crossed);
    try testing.expectEqual(@as(usize, 0), rig.count);
}

test "a folder opened as a file, and a file as a folder, is not one, and the far end lets it go" {
    const rig = try Rig.make();
    defer rig.destroy();
    for ([_]struct { op.Path, op.Access }{ .{ "folder", .read }, .{ "folder", .write }, .{ "tone", .directory } }, 1..) |case, n| {
        const path, const access = case;
        try testing.expectEqual(Result{ .failed = .not_a_file }, try rig.do(.{ .open = .{ .volume = volume, .path = path, .access = access } }, null));
        try testing.expectEqual(@as(u32, @intCast(n)), rig.tree.clunks);
    }
}

/// The names of a folder's entries as listed.
fn expectNames(entries: []const u8, want: []const []const u8) !void {
    var at: usize = 0;
    for (want) |name| try testing.expectEqualStrings(name, (try listing.next(entries, &at)).?.name);
    try testing.expectEqual(@as(?listing.Entry, null), try listing.next(entries, &at));
}

test "a folder is listed from where its last list ended, to its end" {
    const rig = try Rig.make();
    defer rig.destroy();
    var folder = try rig.open("folder", .directory);
    var into: [op.list_least]u8 = undefined;
    for ([_][]const []const u8{ &.{ "one", "two" }, &.{ "three", "four" }, &.{} }) |want| {
        const listed = (try rig.do(listOf(&into), folder)).listed;
        try testing.expectEqual(folder.next + listed.bytes, listed.next);
        try expectNames(into[0..listed.bytes], want);
        folder.next = listed.next;
    }
}

test "a list given up: at the folder's start it is asked again; past it, refused until the folder is opened again" {
    const rig = try Rig.make();
    defer rig.destroy();
    var folder = try rig.open("folder", .directory);
    var into: [op.list_least]u8 = undefined;
    for ([_]bool{ true, false }) |at_start| {
        try testing.expectEqual(Submit.flying, rig.near.submit(5, listOf(&into), folder));
        rig.near.late(5, .from(0));
        rig.run();
        try testing.expectEqual(Result{ .failed = .late }, (try rig.said()).done.result);
        if (!at_start) break;
        folder.next = (try rig.do(listOf(&into), folder)).listed.next;
        try expectNames(into[0..@intCast(folder.next)], &.{ "one", "two" });
    }
    // never the first entries a second time
    try testing.expectEqual(Submit{ .refused = .refused }, rig.near.submit(6, listOf(&into), folder));
    try testing.expectEqual(Result.ok, try rig.do(close, folder));
    const again = try rig.open("folder", .directory);
    try expectNames(into[0..(try rig.do(listOf(&into), again)).listed.bytes], &.{ "one", "two" });
}

test "a write is whole or failed; each refusal is one fault" {
    const rig = try Rig.make();
    defer rig.destroy();
    const ctl = try rig.open("ctl", .write);
    try testing.expectEqual(Result.wrote, try rig.do(writeOf("a line\n"), ctl));
    rig.tree.takes = 3;
    try testing.expectEqual(Result{ .failed = .failing }, try rig.do(writeOf("a line\n"), ctl));
    rig.tree.takes = 0;
    try testing.expectEqual(Result{ .failed = .failing }, try rig.do(writeOf("a line\n"), ctl));
    for ([_]struct { Refusal, op.Fault }{
        .{ .no_such_file, .not_found },
        .{ .not_a_directory, .not_a_file },
        .{ .read_only, .read_only },
        .{ .busy, .failing },
        .{ .unknown_item, .refused },
    }) |case| {
        rig.tree.refuses = case[0];
        try testing.expectEqual(Result{ .failed = case[1] }, try rig.do(writeOf("a line\n"), ctl));
    }
    try testing.expectEqual(op.Fault.refused, faultOf(null));
    try testing.expectEqual(Result{ .failed = .not_found }, try rig.do(.{ .open = .{ .volume = volume, .path = "nope", .access = .read } }, null));
}

test "an op given up fails late at once, once, and its buffer is let go; its flush answered, the session goes on past the flush's time" {
    const rig = try Rig.make();
    defer rig.destroy();
    const tone = try rig.open("tone", .read);
    var into: [64]u8 = @splat('.');
    try testing.expectEqual(Submit.flying, rig.near.submit(5, readOf(0, &into), tone));
    // the far end has it, and its answer is on the way
    const asked = rig.near.link.pending().?;
    @memcpy(rig.far.space()[0..asked.len], asked);
    rig.far.arrived(asked.len);
    rig.near.link.sent(asked.len);
    // no such op: nothing
    rig.near.late(6, .from(1000));
    try testing.expectEqual(TestPeer.Event.none, rig.near.next());
    try testing.expectEqual(@as(?MonoNs, null), rig.near.wake());

    rig.near.late(5, .from(1000));
    rig.near.late(5, .from(5000));
    try testing.expectEqual(MonoNs.from(1000 + flush_ns), rig.near.wake().?);
    // before a byte has moved
    try testing.expectEqual(TestPeer.Event{ .done = .{ .id = 5, .result = .{ .failed = .late } } }, rig.near.next());
    try testing.expectEqual(TestPeer.Event.none, rig.near.next());
    rig.run();
    try testing.expectEqual(@as(usize, 0), rig.count);
    try testing.expectEqualStrings(&@as([64]u8, @splat('.')), &into);

    rig.near.overdue(.from(1000 + flush_ns));
    try testing.expectEqual(@as(?MonoNs, null), rig.near.wake());
    try testing.expectEqual(Result{ .read = 64 }, try rig.do(readOf(0, &into), tone));
}

test "a flush not answered within its time ends the session, however many were answered before it" {
    const rig = try Rig.make();
    defer rig.destroy();
    const tone = try rig.open("tone", .read);
    var into: [64]u8 = undefined;
    // more than there are requests, each answered, none's time past
    for (0..9) |i| {
        try testing.expectEqual(Submit.flying, rig.near.submit(@intCast(i), readOf(0, &into), tone));
        rig.near.late(@intCast(i), .from(1000));
        rig.run();
        try testing.expectEqual(Result{ .failed = .late }, (try rig.said()).done.result);
    }
    try testing.expectEqual(Submit.flying, rig.near.submit(9, readOf(0, &into), tone));
    rig.lose();
    rig.near.late(9, .from(2000));
    rig.take();
    _ = try rig.said();
    rig.lose();
    rig.near.overdue(.from(2000 + flush_ns - 1));
    rig.take();
    try testing.expectEqual(@as(usize, 0), rig.count);
    rig.near.overdue(.from(2000 + flush_ns));
    rig.take();
    try testing.expectEqual(ninep_link.Ended{ .session = .late }, (try rig.said()).ended);
}

test "the session's end: each op in flight fails gone, one given up stays late, then the end once; the next session keeps nothing of it" {
    const rig = try Rig.make();
    defer rig.destroy();
    const tone = try rig.open("tone", .read);
    var into: [3][8]u8 = undefined;
    for (&into, 0..) |*b, i| try testing.expectEqual(Submit.flying, rig.near.submit(@intCast(i), readOf(0, b), tone));
    rig.lose();
    rig.near.late(1, .from(1000));
    rig.near.link.closed();
    // from the end on, taken or not, and whatever is in flight
    try testing.expectEqual(Submit{ .refused = .gone }, rig.near.submit(9, close, tone));
    rig.take();
    try testing.expectEqual(@as(usize, 4), rig.count);
    rig.count = 0;
    var results: [3]?op.Fault = @splat(null);
    for (rig.events[0..3]) |e| {
        try testing.expectEqual(@as(?op.Fault, null), results[e.done.id]);
        results[e.done.id] = e.done.result.failed;
    }
    try testing.expectEqual([3]?op.Fault{ .gone, .late, .gone }, results);
    try testing.expectEqual(ninep_link.Ended{ .session = .closed }, rig.events[3].ended);
    try testing.expectEqual(TestPeer.Event.none, rig.near.next());
    try testing.expectEqual(Submit{ .refused = .gone }, rig.near.submit(9, close, tone));
    try testing.expectEqual(@as(?MonoNs, null), rig.near.wake());

    try rig.nextSessionKeepsNothing();
}

test "an op given up while the session's end is being taken fails late, and leaves the next session no flush" {
    const rig = try Rig.make();
    defer rig.destroy();
    const tone = try rig.open("tone", .read);
    var into: [2][8]u8 = undefined;
    for (&into, 0..) |*b, i| try testing.expectEqual(Submit.flying, rig.near.submit(@intCast(i), readOf(0, b), tone));
    rig.lose();
    rig.near.link.closed();
    try testing.expectEqual(TestPeer.Event{ .done = .{ .id = 0, .result = .{ .failed = .gone } } }, rig.near.next());
    // whoever asked for the first wants the other no more
    rig.near.late(1, .from(1000));
    try testing.expectEqual(TestPeer.Event{ .done = .{ .id = 1, .result = .{ .failed = .late } } }, rig.near.next());
    try testing.expectEqual(TestPeer.Event{ .ended = .{ .session = .closed } }, rig.near.next());
    try testing.expectEqual(@as(?MonoNs, null), rig.near.wake());

    try rig.nextSessionKeepsNothing();
}

test "full keeps nothing: before the session is open, with every request in flight, and a close while an op of its file is" {
    const early = try testing.allocator.create(TestPeer);
    defer testing.allocator.destroy(early);
    early.* = .{};
    early.begin(our_uid, their_uid, .{ .session = &key }, @splat(0x22), small);
    const open: op.Op = .{ .open = .{ .volume = volume, .path = "tone", .access = .read } };
    try testing.expectEqual(Submit.full, early.submit(1, open, null));
    // what would never be asked is said so, open or not
    for ([_]op.Op{
        .{ .open = .{ .volume = volume, .path = "../tone", .access = .read } },
        .{ .open = .{ .volume = volume, .path = "../tone", .access = .write_new } },
    }) |never| try testing.expectEqual(Submit{ .refused = .refused }, early.submit(1, never, null));
    try testing.expectEqual(Submit{ .refused = .read_only }, early.submit(1, .{ .open = .{ .volume = volume, .path = "tone", .access = .write_new } }, null));
    // the opening given up: its end alone
    early.link.closed();
    try testing.expect(early.next() == .ended);

    const rig = try Rig.make();
    defer rig.destroy();
    const tone = try rig.open("tone", .read);
    const other = try rig.open("tone", .read);
    var into: [4][8]u8 = undefined;
    try testing.expectEqual(Submit.flying, rig.near.submit(0, readOf(0, &into[0]), tone));
    try testing.expectEqual(Submit.full, rig.near.submit(1, close, tone));
    // another file's close is not held by it
    try testing.expectEqual(Submit.flying, rig.near.submit(2, close, other));
    for (1..3) |i| try testing.expectEqual(Submit.flying, rig.near.submit(@intCast(2 + i), readOf(0, &into[i]), tone));
    try testing.expectEqual(Submit.full, rig.near.submit(5, readOf(0, &into[3]), tone));
    rig.run();
    try testing.expectEqual(@as(usize, 4), rig.count);
    rig.count = 0;
    try testing.expectEqual(Result.ok, try rig.do(close, tone));
}
