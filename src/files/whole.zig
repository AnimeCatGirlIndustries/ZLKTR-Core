//! A file written whole on a drive, by drive.md's rule (docs/spec/drive.md, "A file is written
//! whole"; docs/spec/files.md). Pure: a machine that names the next op and is told its
//! result; whoever performs files (the deck's ring, the desktop's I/O) asks the ops. A pull at
//! any moment leaves the bytes as they were or as they are to be, never half of either.
//!
//! The rule: the bytes written into a copy beside the file (`.copy`) and synced; an empty file
//! (`.ready`) made to say that the copy is whole; the file removed, made again, written and
//! synced; `.ready` removed, then the copy. The directory is synced before all of it and
//! after each. While `.ready` and a copy are there the copy is what is read, and the file may
//! be gone or half written; else the file is whole and is read. Reading writes nothing: what a
//! pull left, a write of the same bytes or of others finishes with.
//!
//! Nothing is renamed. exFAT gives a renamed file a new entry, or changes the one it has, and
//! takes the old one away in another write: a pull between them can leave two names for the
//! same bytes on the drive, and removing either lets go of both's, or two files of one name.
const std = @import("std");
const files = @import("../files.zig");

const Op = files.Op;
const Done = files.Done;
const Fault = files.Fault;
const File = files.File;
const Volume = files.Volume;

/// The longest name of a file written whole, its suffix apart.
pub const name_most = 64;

/// A file's name with a suffix, for an op's path.
const Name = struct {
    buf: [name_most + 8:0]u8 = undefined,
    len: usize = 0,

    fn of(name: []const u8, suffix: []const u8) Name {
        std.debug.assert(name.len <= name_most and suffix.len <= 8);
        var n: Name = .{ .len = name.len + suffix.len };
        @memcpy(n.buf[0..name.len], name);
        @memcpy(n.buf[name.len..][0..suffix.len], suffix);
        n.buf[n.len] = 0;
        return n;
    }

    fn path(n: *const Name) files.Path {
        return n.buf[0..n.len :0];
    }
};

/// How a machine ended.
pub const Outcome = union(enum) {
    /// Ops are still to be asked.
    going,
    /// Done: the file is in place.
    done,
    /// An op failed: why. Its files are let go first. What a `Read` gives is still whole.
    /// After a sync that failed the drive is not to be written again until it is mounted
    /// anew: a later sync may say ok of what never reached it.
    failed: Fault,
};

/// A file written whole: `bytes` under `name` in the volume's root directory, the one it
/// syncs. The bytes are borrowed until it ends.
pub const Write = struct {
    volume: Volume,
    name: Name,
    copy: Name,
    ready: Name,
    bytes: []const u8,
    step: Step = .look,
    /// A `.ready` is on the drive, of a write that did not end; and a copy with it, which
    /// stands behind the file while this write's bytes are written there.
    readied: bool = false,
    copied: bool = false,
    file: ?File = null,
    root: ?File = null,
    outcome: Outcome = .going,

    const Step = enum { look, looked, look_copy, looked_copy, open_root, settle, remove_stale, sync_stale, open_copy, write_copy, sync_copy, close_copy, sync_copied, make_ready, close_ready, sync_ready, remove_file, sync_away, open_file, write_file, sync_file, close_file, sync_placed, remove_ready, sync_unready, remove_copy, sync_removed, close_root, let_go, ended };

    pub fn init(volume: Volume, name: []const u8, bytes: []const u8) Write {
        std.debug.assert(std.mem.indexOfScalar(u8, name, '/') == null);
        return .{ .volume = volume, .name = .of(name, ""), .copy = .of(name, ".copy"), .ready = .of(name, ".ready"), .bytes = bytes };
    }

    /// The op to ask now; null when it has ended.
    pub fn next(self: *const Write) ?Op {
        return switch (self.step) {
            .look => .{ .open = .{ .volume = self.volume, .path = self.ready.path(), .access = .read } },
            .look_copy => .{ .open = .{ .volume = self.volume, .path = self.copy.path(), .access = .read } },
            .open_root => .{ .open = .{ .volume = self.volume, .path = files.op.root, .access = .directory } },
            .open_copy => .{ .open = .{ .volume = self.volume, .path = self.copy.path(), .access = .write_new } },
            .make_ready => .{ .open = .{ .volume = self.volume, .path = self.ready.path(), .access = .write_new } },
            .open_file => .{ .open = .{ .volume = self.volume, .path = self.name.path(), .access = .write_new } },
            .write_copy, .write_file => .{ .write = .{ .file = self.file.?, .offset = 0, .bytes = self.bytes } },
            .sync_copy, .sync_file => .{ .sync = self.file.? },
            .looked, .looked_copy, .close_copy, .close_ready, .close_file => .{ .close = self.file.? },
            // `settle`: what an earlier write left unsynced when an op between its syncs failed
            .settle, .sync_stale, .sync_copied, .sync_ready, .sync_away, .sync_placed, .sync_unready, .sync_removed => .{ .sync = self.root.? },
            // removed and synced before the file is made again: the space let go may be the new
            // one's, and a pull would leave two names for it. A drive written by a rename may hold
            // two files of the name: one goes here, and the other is the one emptied and written
            .remove_file => .{ .remove = .{ .volume = self.volume, .path = self.name.path() } },
            .remove_stale, .remove_ready => .{ .remove = .{ .volume = self.volume, .path = self.ready.path() } },
            .remove_copy => .{ .remove = .{ .volume = self.volume, .path = self.copy.path() } },
            .close_root => .{ .close = self.root.? },
            // after a failure: what is open let go, the file first
            .let_go => .{ .close = self.file orelse self.root.? },
            .ended => null,
        };
    }

    /// The result of the op `next` named.
    pub fn done(self: *Write, result: Done) void {
        const step = self.step;
        const closing = switch (step) {
            .looked, .looked_copy, .close_copy, .close_ready, .close_file, .close_root, .let_go => true,
            else => false,
        };
        // a close lets the file go whatever its result
        if (closing) {
            if (self.file != null) self.file = null else self.root = null;
        } else if (result == .failed) {
            if (result.failed == .not_found) switch (step) {
                .look, .look_copy => {
                    self.step = .open_root;
                    return;
                },
                // each `.ready` there was is gone
                .remove_stale => {
                    self.step = .sync_stale;
                    return;
                },
                // the first write of the file, or one cut before it was written again
                .remove_file => {
                    self.step = .open_file;
                    return;
                },
                else => {},
            };
            self.outcome = .{ .failed = result.failed };
            self.step = if (self.file != null or self.root != null) .let_go else .ended;
            return;
        }
        switch (step) {
            .look, .look_copy, .open_copy, .make_ready, .open_file => self.file = result.opened.file,
            .open_root => self.root = result.opened.file,
            .looked => self.readied = true,
            .looked_copy => self.copied = true,
            .close_root => self.outcome = .done,
            else => {},
        }
        self.step = switch (step) {
            .look => .looked,
            .looked => .look_copy,
            .look_copy => .looked_copy,
            .looked_copy => .open_root,
            .open_root => .settle,
            // a `.ready` with no copy says nothing, and is gone before there is half a copy
            .settle => if (self.copied) .remove_file else if (self.readied) .remove_stale else .open_copy,
            .remove_stale => .remove_stale,
            .sync_stale => .open_copy,
            .open_copy => .write_copy,
            .write_copy => .sync_copy,
            .sync_copy => .close_copy,
            .close_copy => .sync_copied,
            .sync_copied => .make_ready,
            .make_ready => .close_ready,
            .close_ready => .sync_ready,
            .sync_ready => .remove_file,
            .remove_file => .sync_away,
            .sync_away => .open_file,
            .open_file => .write_file,
            .write_file => .sync_file,
            .sync_file => .close_file,
            .close_file => .sync_placed,
            .sync_placed => .remove_ready,
            .remove_ready => .sync_unready,
            .sync_unready => .remove_copy,
            .remove_copy => .sync_removed,
            .sync_removed => .close_root,
            .close_root => .ended,
            .let_go => if (self.file != null or self.root != null) .let_go else .ended,
            .ended => .ended,
        };
    }
};

/// A file written whole, read back into `into`: the copy where it and its `.ready` are there,
/// else the file. Nothing is written, so a full drive and a read-only one are read as any. A
/// file longer than `into` reads as `into`'s length, which the caller knows for one too long.
pub const Read = struct {
    volume: Volume,
    name: Name,
    copy: Name,
    ready: Name,
    into: []u8,
    step: Step = .look,
    /// Reading the copy, not the file: once read, that a write did not end. The caller writes
    /// the same bytes again, which finishes it.
    copied: bool = false,
    file: ?File = null,
    got: usize = 0,
    outcome: Got = .going,

    const Step = enum { look, looked, open, read, close, let_go, ended };

    pub const Got = union(enum) {
        going,
        /// Read whole: its bytes, `into[0..n]`.
        read: usize,
        /// There is no file of that name.
        absent,
        failed: Fault,
    };

    pub fn init(volume: Volume, name: []const u8, into: []u8) Read {
        return .{ .volume = volume, .name = .of(name, ""), .copy = .of(name, ".copy"), .ready = .of(name, ".ready"), .into = into };
    }

    /// The op to ask now; null when it has ended.
    pub fn next(self: *const Read) ?Op {
        return switch (self.step) {
            .look => .{ .open = .{ .volume = self.volume, .path = self.ready.path(), .access = .read } },
            .open => .{ .open = .{ .volume = self.volume, .path = if (self.copied) self.copy.path() else self.name.path(), .access = .read } },
            .read => .{ .read = .{ .file = self.file.?, .offset = 0, .into = self.into } },
            .looked, .close, .let_go => .{ .close = self.file.? },
            .ended => null,
        };
    }

    /// The result of the op `next` named.
    pub fn done(self: *Read, result: Done) void {
        switch (self.step) {
            // a close lets the file go whatever its result
            .looked => {
                self.file = null;
                self.copied = true;
                self.step = .open;
            },
            .close => {
                self.file = null;
                self.outcome = .{ .read = self.got };
                self.step = .ended;
            },
            .let_go => {
                self.file = null;
                self.step = .ended;
            },
            .look, .open, .read => if (result == .failed) self.fault(result.failed) else switch (self.step) {
                .look, .open => {
                    self.file = result.opened.file;
                    self.step = if (self.step == .look) .looked else .read;
                },
                else => {
                    self.got = result.read;
                    self.step = .close;
                },
            },
            .ended => unreachable,
        }
    }

    fn fault(self: *Read, why: Fault) void {
        if (why == .not_found) switch (self.step) {
            .look => {
                self.step = .open;
                return;
            },
            // a `.ready` with no copy says nothing: the file is read
            .open => if (self.copied) {
                self.copied = false;
                return;
            } else {
                self.outcome = .absent;
                self.step = .ended;
                return;
            },
            else => {},
        };
        self.outcome = .{ .failed = why };
        self.step = if (self.file != null) .let_go else .ended;
    }
};

const testing = std.testing;

const on_volume: Volume = .of(0);

/// A drive as these cases model it, its power cut after a number of ops. A name's entries are a
/// slot, and what an op changes in a slot waits in memory until the next sync of the directory:
/// a cut keeps any of the waiting slots and loses the others, in no order, as exFAT's directory
/// sectors are written. Bytes not synced are lost with a cut, and what is left of them is no
/// text. The space of a file taken away is anyone's at once: a name a cut leaves it has lost
/// its bytes, and where the next file took them there are two names for the same, and `cut`
/// fails.
const Drive = struct {
    const Entry = struct { name: [24]u8 = undefined, len: usize = 0, data: usize = 0 };
    const Data = struct { bytes: [32]u8 = undefined, n: usize = 0, synced: bool = true };
    const lost = "half of a wr";

    /// The slots as the programs see them, and as they are on the drive.
    seen: [6]?Entry = @splat(null),
    held: [6]?Entry = @splat(null),
    data: [7]Data = @splat(.{}),
    /// Which data each open file is; a directory's slot holds none.
    open: [4]?usize = @splat(null),
    /// Ops left before the power is cut; null for none.
    left: ?usize = null,

    const a_directory = std.math.maxInt(usize);

    fn named(e: ?Entry, name: []const u8) bool {
        return if (e) |has| std.mem.eql(u8, has.name[0..has.len], name) else false;
    }

    fn find(self: *const Drive, name: []const u8) ?usize {
        for (self.seen, 0..) |e, i| if (named(e, name)) return i;
        return null;
    }

    fn count(self: *const Drive, name: []const u8) usize {
        var n: usize = 0;
        for (self.seen) |e| n += @intFromBool(named(e, name));
        return n;
    }

    /// A file on the drive before a case: synced.
    fn put(self: *Drive, name: []const u8, bytes: []const u8) void {
        const i = self.make(name);
        const d = &self.data[self.seen[i].?.data];
        d.* = .{ .n = bytes.len };
        @memcpy(d.bytes[0..bytes.len], bytes);
        self.held = self.seen;
    }

    /// The name's slot with new data, made where there is none. A file emptied keeps its slot,
    /// which names its new bytes once the directory is synced: the old ones are let go.
    fn make(self: *Drive, name: []const u8) usize {
        const i = self.find(name) orelse for (self.seen, self.held, 0..) |s, h, i| {
            if (s == null and h == null) break i;
        } else unreachable;
        if (self.seen[i]) |was| self.data[was.data].synced = false;
        self.seen[i] = null;
        self.seen[i] = .{ .len = name.len, .data = self.space() };
        @memcpy(self.seen[i].?.name[0..name.len], name);
        return i;
    }

    /// The first data no file seen has: what was let go is taken again.
    fn space(self: *const Drive) usize {
        for (0..self.data.len) |d| {
            for (self.seen) |e| {
                if (e != null and e.?.data == d) break;
            } else return d;
        }
        unreachable;
    }

    fn opened(self: *Drive, which: usize) File {
        const slot = for (self.open, 0..) |o, s| {
            if (o == null) break s;
        } else unreachable;
        self.open[slot] = which;
        return .{ .slot = @intCast(slot), .generation = 1 };
    }

    /// An op performed, or null when the power was cut before it.
    fn perform(self: *Drive, op: Op) ?Done {
        if (self.left) |*left| {
            if (left.* == 0) return null;
            left.* -= 1;
        }
        switch (op) {
            .open => |o| switch (o.access) {
                .write_new => {
                    const which = self.seen[self.make(o.path)].?.data;
                    self.data[which].n = 0;
                    self.data[which].synced = false;
                    return .{ .opened = .{ .file = self.opened(which), .bytes = 0, .version = 0 } };
                },
                .read, .write => {
                    const which = self.seen[self.find(o.path) orelse return .{ .failed = .not_found }].?.data;
                    return .{ .opened = .{ .file = self.opened(which), .bytes = self.data[which].n, .version = 0 } };
                },
                .directory, .device => return .{ .opened = .{ .file = self.opened(a_directory), .bytes = 0, .version = 0 } },
            },
            .write => |w| {
                const d = &self.data[self.open[w.file.slot].?];
                @memcpy(d.bytes[0..w.bytes.len], w.bytes);
                d.n = w.bytes.len;
                d.synced = false;
                return .wrote;
            },
            .read => |r| {
                const d = &self.data[self.open[r.file.slot].?];
                const n = @min(d.n, r.into.len);
                @memcpy(r.into[0..n], d.bytes[0..n]);
                return .{ .read = @intCast(n) };
            },
            .sync => |f| {
                const which = self.open[f.slot].?;
                if (which == a_directory) self.held = self.seen else self.data[which].synced = true;
                return .ok;
            },
            .close => |f| {
                self.open[f.slot] = null;
                return .ok;
            },
            .remove => |r| {
                const i = self.find(r.path) orelse return .{ .failed = .not_found };
                self.data[self.seen[i].?.data].synced = false;
                self.seen[i] = null;
                return .ok;
            },
            .rename, .list => return .{ .failed = .refused },
        }
    }

    /// The slots waiting for a sync, a bit each.
    fn waiting(self: *const Drive) u6 {
        var bits: u6 = 0;
        for (self.seen, self.held, 0..) |s, h, i| {
            if (!std.meta.eql(s, h)) bits |= @as(u6, 1) << @intCast(i);
        }
        return bits;
    }

    /// The power cut, the waiting slots in `kept` on the drive and the others not.
    fn cut(self: *Drive, kept: u6) !void {
        for (&self.held, self.seen, 0..) |*h, s, i| {
            if (kept & @as(u6, 1) << @intCast(i) != 0) h.* = s;
        }
        self.seen = self.held;
        for (self.held, 0..) |a, i| for (self.held[i + 1 ..]) |b| {
            if (a != null and b != null) try testing.expect(a.?.data != b.?.data);
        };
        for (&self.data) |*d| if (!d.synced) {
            d.* = .{ .n = lost.len };
            @memcpy(d.bytes[0..lost.len], lost);
        };
        self.open = @splat(null);
        self.left = null;
    }
};

/// Run a machine on a drive until it ends or the power is cut: whether it ended.
fn runOn(drive: *Drive, machine: anytype) bool {
    while (machine.next()) |op| machine.done(drive.perform(op) orelse return false);
    return true;
}

const old = "vinyl.brake_ms = 700\n";
const new = "vinyl.brake_ms = 1500\n";
const newer = "vinyl.brake_ms = 90\n";

/// The file as a mount reads it: its bytes, or null for none.
fn readBack(drive: *Drive, into: []u8) !?[]const u8 {
    var r: Read = .init(on_volume, "deck.conf", into);
    try testing.expect(runOn(drive, &r));
    return switch (r.outcome) {
        .read => |n| into[0..n],
        .absent => null,
        .going, .failed => error.TestUnexpectedResult,
    };
}

fn isOne(got: ?[]const u8, of: []const ?[]const u8) bool {
    for (of) |one| {
        if (got == null or one == null) {
            if (got == null and one == null) return true;
        } else if (std.mem.eql(u8, got.?, one.?)) return true;
    }
    return false;
}

/// Saves on a drive that reads as one of `had`: the first of `texts` saved, cut before every op
/// with any part of the directory's waiting slots kept, and read back as it was or as it is to
/// be; one that ends leaves one file of the name, nothing beside it and nothing waiting. On
/// each drive a cut leaves, the rest of `texts` saved so in turn, with no more than a read
/// between.
fn saves(before: *const Drive, had: []const ?[]const u8, texts: []const []const u8) !void {
    var at: usize = 0;
    while (true) : (at += 1) {
        var drive = before.*;
        drive.left = at;
        var w: Write = .init(on_volume, "deck.conf", texts[0]);
        const ended = runOn(&drive, &w);
        const bits = drive.waiting();
        if (ended) {
            try testing.expectEqual(Outcome.done, w.outcome);
            try testing.expectEqual(@as(u6, 0), bits);
            try testing.expectEqual(@as(usize, 1), drive.count("deck.conf"));
            try testing.expectEqual(@as(usize, 0), drive.count("deck.conf.copy"));
            try testing.expectEqual(@as(usize, 0), drive.count("deck.conf.ready"));
        }
        var kept: u6 = 0;
        while (true) {
            var pulled = drive;
            try pulled.cut(kept);
            var into: [32]u8 = undefined;
            const got = try readBack(&pulled, &into);
            if (!isOne(got, &.{texts[0]}) and (ended or !isOne(got, had))) {
                std.debug.print("cut before op {d}, slots {b} of {b}: read back {?s}\n", .{ at, kept, bits, got });
                return error.TestUnexpectedResult;
            }
            if (texts.len > 1) try saves(&pulled, &.{got}, texts[1..]);
            if (kept == bits) break;
            kept = (kept -% bits) & bits; // the next of the waiting slots' subsets
        }
        if (ended) return;
    }
}

/// An op performed, or failed: nothing done then, but a close, which lets its file go
/// whatever it says.
fn failingAt(drive: *Drive, op: Op, fails: bool, why: Fault) Done {
    if (!fails) return drive.perform(op).?;
    if (op == .close) _ = drive.perform(op);
    return .{ .failed = why };
}

test "a save cut at every op, whatever of the directory reached the drive, and saves cut after it: the bytes as they were or as they are to be, whole; with no file before, none or the new one" {
    var none: Drive = .{};
    try saves(&none, &.{null}, &.{ new, newer, old });
    none.put("deck.conf", old);
    try saves(&none, &.{old}, &.{ new, newer, old });
}

test "saves on a drive that holds what this rule never leaves: two files of the name, a ready with no copy, half a copy, the files of the renaming rule before it" {
    var two: Drive = .{};
    two.put("deck.conf", old);
    two.put("other", old);
    two.seen[1].?.len = "deck.conf".len;
    two.seen[1].?.name = two.seen[0].?.name;
    two.held = two.seen;
    try testing.expectEqual(@as(usize, 2), two.count("deck.conf"));
    try saves(&two, &.{old}, &.{ new, newer });

    var no_copy: Drive = .{};
    no_copy.put("deck.conf", old);
    no_copy.put("deck.conf.ready", "");
    try saves(&no_copy, &.{old}, &.{ new, newer });

    // and two of them: neither may stand beside half a copy
    no_copy.put("other", "");
    no_copy.seen[2].?.len = "deck.conf.ready".len;
    no_copy.seen[2].?.name = no_copy.seen[1].?.name;
    no_copy.held = no_copy.seen;
    try testing.expectEqual(@as(usize, 2), no_copy.count("deck.conf.ready"));
    try saves(&no_copy, &.{old}, &.{ new, newer });

    var half: Drive = .{};
    half.put("deck.conf", old);
    half.put("deck.conf.copy", "vinyl.br");
    try saves(&half, &.{old}, &.{ new, newer });

    var renamed: Drive = .{};
    renamed.put("deck.conf", old);
    renamed.put("deck.conf.new", new);
    try saves(&renamed, &.{old}, &.{newer});
    try testing.expectEqual(@as(usize, 1), renamed.count("deck.conf.new"));
}

test "a save after one that failed at any op: what was open is let go, and the bytes are those before, the failed save's or the new" {
    var fail_at: usize = 0;
    while (true) : (fail_at += 1) {
        var drive: Drive = .{};
        drive.put("deck.conf", old);
        // the op at `fail_at` fails, as on a drive that is full
        var w: Write = .init(on_volume, "deck.conf", new);
        var n: usize = 0;
        while (w.next()) |op| : (n += 1) w.done(failingAt(&drive, op, n == fail_at, .no_space));
        if (n <= fail_at) return;
        for (drive.open) |o| try testing.expectEqual(@as(?usize, null), o);
        var into: [32]u8 = undefined;
        try testing.expect(isOne(try readBack(&drive, &into), &.{ old, new }));
        try saves(&drive, &.{ old, new }, &.{ newer, old });
    }
}

test "a read writes nothing: the copy's bytes where it is whole, else the file's; an op that fails says why and lets its file go" {
    const Case = struct { copy: ?[]const u8, ready: bool, ops: usize, want: []const u8 };
    for ([_]Case{
        .{ .copy = null, .ready = false, .ops = 4, .want = old },
        .{ .copy = "vinyl.br", .ready = false, .ops = 4, .want = old },
        .{ .copy = new, .ready = true, .ops = 5, .want = new },
        .{ .copy = null, .ready = true, .ops = 6, .want = old },
    }) |case| {
        var drive: Drive = .{};
        drive.put("deck.conf", old);
        if (case.copy) |bytes| drive.put("deck.conf.copy", bytes);
        if (case.ready) drive.put("deck.conf.ready", "");
        for (0..case.ops + 1) |fail_at| {
            var into: [32]u8 = undefined;
            var r: Read = .init(on_volume, "deck.conf", &into);
            var n: usize = 0;
            var closing = false;
            while (r.next()) |op| : (n += 1) {
                switch (op) {
                    .open => |o| try testing.expectEqual(files.op.Access.read, o.access),
                    .read, .close => {},
                    else => return error.TestUnexpectedResult,
                }
                if (n == fail_at) closing = op == .close;
                r.done(failingAt(&drive, op, n == fail_at, .failing));
            }
            for (drive.open) |o| try testing.expectEqual(@as(?usize, null), o);
            if (fail_at == case.ops) try testing.expectEqual(case.ops, n);
            if (fail_at == case.ops or closing) {
                try testing.expectEqualStrings(case.want, into[0..r.outcome.read]);
            } else try testing.expectEqual(Read.Got{ .failed = .failing }, r.outcome);
        }
    }
    var none: Drive = .{};
    var into: [8]u8 = undefined;
    try testing.expectEqual(@as(?[]const u8, null), try readBack(&none, &into));
    // longer than the room: as much as it takes
    none.put("deck.conf", old);
    try testing.expectEqualStrings(old[0..8], (try readBack(&none, &into)).?);
}
