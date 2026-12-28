//! A file written whole on a drive, by drive.md's rule (docs/spec/drive.md, "A file is written
//! whole"; docs/spec/files.md). Pure: a machine that names the next op and is told its
//! result; whoever performs files (the deck's ring, the desktop's I/O) asks the ops. A pull at
//! any moment leaves the file as it was or as it is to be, never half of either.
//!
//! The rule: the bytes written into a copy beside the file (`.new`) and synced; an empty file
//! (`.ready`) made to say that the copy is whole; the file removed, made again, written and
//! synced; `.ready` removed, then the copy. The directory is synced before all of it and
//! after each. Beside a `.ready` the copy is whole and the file may be gone or half written:
//! what reads the file back (`Read`) writes it again from the copy. Without one the file is
//! whole and the copy, if there is any, may be half written: it is removed.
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
    /// An op failed: why. Its files are let go first. The drive may hold a whole copy, which
    /// the next `Read` or `Write` of the file finishes with.
    failed: Fault,
};

/// A file written whole: `bytes` under `name` in the volume's root directory. The bytes are
/// borrowed until it ends.
pub const Write = struct {
    volume: Volume,
    name: Name,
    copy: Name,
    ready: Name,
    bytes: []const u8,
    step: Step = .look,
    /// The copy on the drive is whole, by its `.ready`: another write's that did not end. It
    /// stands behind the file while this one's bytes are written there.
    copied: bool = false,
    file: ?File = null,
    root: ?File = null,
    outcome: Outcome = .going,

    const Step = enum { look, looked, open_root, settle, open_copy, write_copy, sync_copy, close_copy, sync_copied, make_ready, close_ready, sync_ready, remove_file, sync_away, open_file, write_file, sync_file, close_file, sync_placed, remove_ready, sync_unready, remove_copy, sync_removed, close_root, let_go, ended };

    pub fn init(volume: Volume, name: []const u8, bytes: []const u8) Write {
        return .{ .volume = volume, .name = .of(name, ""), .copy = .of(name, ".new"), .ready = .of(name, ".ready"), .bytes = bytes };
    }

    /// The op to ask now; null when it has ended.
    pub fn next(self: *const Write) ?Op {
        return switch (self.step) {
            .look => .{ .open = .{ .volume = self.volume, .path = self.ready.path(), .access = .read } },
            .open_root => .{ .open = .{ .volume = self.volume, .path = files.op.root, .access = .directory } },
            .open_copy => .{ .open = .{ .volume = self.volume, .path = self.copy.path(), .access = .write_new } },
            .make_ready => .{ .open = .{ .volume = self.volume, .path = self.ready.path(), .access = .write_new } },
            .open_file => .{ .open = .{ .volume = self.volume, .path = self.name.path(), .access = .write_new } },
            .write_copy, .write_file => .{ .write = .{ .file = self.file.?, .offset = 0, .bytes = self.bytes } },
            .sync_copy, .sync_file => .{ .sync = self.file.? },
            .looked, .close_copy, .close_ready, .close_file => .{ .close = self.file.? },
            // what an earlier write that failed left unsynced is on the drive first
            .settle, .sync_copied, .sync_ready, .sync_away, .sync_placed, .sync_unready, .sync_removed => .{ .sync = self.root.? },
            // removed and synced before the file is made again: the space let go may be the new
            // one's, and a pull would leave two names for it. A drive written by a rename may hold
            // two files of the name: one goes here, and the other is the one emptied and written
            .remove_file => .{ .remove = .{ .volume = self.volume, .path = self.name.path() } },
            .remove_ready => .{ .remove = .{ .volume = self.volume, .path = self.ready.path() } },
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
            .looked, .close_copy, .close_ready, .close_file, .close_root, .let_go => true,
            else => false,
        };
        // a close lets the file go whatever its result
        if (closing) {
            if (self.file != null) self.file = null else self.root = null;
        } else if (result == .failed) {
            if (result.failed == .not_found) switch (step) {
                .look => {
                    self.step = .open_root;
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
            .look, .open_copy, .make_ready, .open_file => self.file = result.opened.file,
            .open_root => self.root = result.opened.file,
            .looked => self.copied = true,
            .close_root => self.outcome = .done,
            else => {},
        }
        self.step = switch (step) {
            .look => .looked,
            .looked => .open_root,
            .open_root => .settle,
            .settle => if (self.copied) .remove_file else .open_copy,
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

/// A file written whole, read back, what a pull or a failed write left finished with first: a
/// copy that is whole is read into `into` and written into the file (`Write`), one that is
/// not is removed. A file longer than `into` reads as `into`'s length, which the caller knows
/// for one too long.
pub const Read = struct {
    volume: Volume,
    name: Name,
    copy: Name,
    ready: Name,
    into: []u8,
    step: Step = .look,
    /// Reading the copy, not the file.
    copied: bool = false,
    root: ?File = null,
    file: ?File = null,
    long: bool = false,
    got: usize = 0,
    /// The file written again from the copy.
    write: Write = undefined,
    outcome: Got = .going,

    const Step = enum { look, looked, look_copy, looked_copy, open_root, settle, remove_copy, sync_root, close_root, open, read, close, write, let_go, ended };

    pub const Got = union(enum) {
        going,
        /// Read whole: its bytes, `into[0..n]`.
        read: usize,
        /// There is no file of that name.
        absent,
        failed: Fault,
    };

    pub fn init(volume: Volume, name: []const u8, into: []u8) Read {
        return .{ .volume = volume, .name = .of(name, ""), .copy = .of(name, ".new"), .ready = .of(name, ".ready"), .into = into };
    }

    /// The op to ask now; null when it has ended.
    pub fn next(self: *const Read) ?Op {
        return switch (self.step) {
            .look => .{ .open = .{ .volume = self.volume, .path = self.ready.path(), .access = .read } },
            .remove_copy => .{ .remove = .{ .volume = self.volume, .path = self.copy.path() } },
            .open_root => .{ .open = .{ .volume = self.volume, .path = files.op.root, .access = .directory } },
            // a write that failed may have left `.ready` taken away and that not synced
            .settle, .sync_root => .{ .sync = self.root.? },
            .close_root => .{ .close = self.root.? },
            .open => .{ .open = .{ .volume = self.volume, .path = if (self.copied) self.copy.path() else self.name.path(), .access = .read } },
            .read => .{ .read = .{ .file = self.file.?, .offset = 0, .into = self.into } },
            .look_copy => .{ .open = .{ .volume = self.volume, .path = self.copy.path(), .access = .read } },
            .looked, .looked_copy, .close => .{ .close = self.file.? },
            .write => self.write.next(),
            .let_go => .{ .close = self.file orelse self.root.? },
            .ended => null,
        };
    }

    /// The result of the op `next` named.
    pub fn done(self: *Read, result: Done) void {
        const step = self.step;
        if (step == .write) {
            self.write.done(result);
            switch (self.write.outcome) {
                .going => {},
                .done => {
                    self.outcome = .{ .read = self.got };
                    self.step = .ended;
                },
                .failed => |fault| {
                    self.outcome = .{ .failed = fault };
                    if (self.write.next() == null) self.step = .ended;
                },
            }
            return;
        }
        const closing = switch (step) {
            .looked, .looked_copy, .close_root, .close, .let_go => true,
            else => false,
        };
        // a close lets the file go whatever its result
        if (closing) {
            if (self.file != null) self.file = null else self.root = null;
        } else if (result == .failed) {
            if (result.failed == .not_found) switch (step) {
                // no copy that is whole; no copy at all
                .look => return self.go(.look_copy),
                .look_copy => return self.go(.open),
                .open => if (!self.copied) {
                    self.outcome = .absent;
                    return self.go(.ended);
                },
                else => {},
            };
            self.outcome = .{ .failed = result.failed };
            return self.go(if (self.file != null or self.root != null) .let_go else .ended);
        }
        switch (step) {
            .look => {
                self.file = result.opened.file;
                self.go(.looked);
            },
            .looked => {
                self.copied = true;
                self.go(.open);
            },
            .look_copy => {
                self.file = result.opened.file;
                self.go(.looked_copy);
            },
            .looked_copy => self.go(.open_root),
            .open_root => {
                self.root = result.opened.file;
                self.go(.settle);
            },
            .settle => self.go(.remove_copy),
            .remove_copy => self.go(.sync_root),
            .sync_root => self.go(.close_root),
            .close_root => self.go(.open),
            .open => {
                self.file = result.opened.file;
                self.long = result.opened.bytes > self.into.len;
                self.go(.read);
            },
            .read => {
                self.got = result.read;
                self.go(.close);
            },
            // a copy too long for `into` is not written over the file cut short
            .close => if (self.copied and !self.long) {
                self.write = .init(self.volume, self.name.path(), self.into[0..self.got]);
                self.go(.write);
            } else {
                self.outcome = .{ .read = self.got };
                self.go(.ended);
            },
            .let_go => self.go(if (self.file != null or self.root != null) .let_go else .ended),
            .write, .ended => unreachable,
        }
    }

    fn go(self: *Read, step: Step) void {
        self.step = step;
    }
};

const testing = std.testing;

const on_volume: Volume = .of(0);

/// A drive as these cases model it, its power cut after a number of ops. A name's entries
/// are a slot, and what an op changes in a slot waits in memory until the next sync of the
/// directory: a cut keeps any of the waiting slots and loses the others, in no order, as
/// exFAT's directory sectors are written. A rename changes its slot where it is; a name it
/// goes over keeps its own slot, which is then taken away, so a cut can leave two of one
/// name. Bytes not synced are lost with a cut, and what is left of them is no text. The
/// space of a file taken away is the next one's at once, so a cut can also leave two names
/// for the same bytes: `cut` fails then.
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
            .rename => |r| {
                const from = self.find(r.from) orelse return .{ .failed = .not_found };
                const over = self.find(r.to);
                self.seen[from].?.len = r.to.len;
                @memcpy(self.seen[from].?.name[0..r.to.len], r.to);
                if (over) |i| self.seen[i] = null;
                return .ok;
            },
            .remove => |r| {
                self.seen[self.find(r.path) orelse return .{ .failed = .not_found }] = null;
                return .ok;
            },
            .list => return .{ .failed = .refused },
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

/// What a mount reads back, its repair cut too at every op and in every order `depth` times
/// over: `old` or `new`, whole, or nothing where `may_be_none`; then no copy, no
/// `.ready` and one file of the name, and a write after it is what the next mount reads.
fn readsBack(from: *const Drive, depth: u8, may_be_none: bool, only_new: bool) !void {
    var into: [32]u8 = undefined;
    var at: usize = 0;
    while (true) : (at += 1) {
        var drive = from.*;
        drive.left = at;
        var r: Read = .init(on_volume, "deck.conf", &into);
        if (runOn(&drive, &r)) {
            switch (r.outcome) {
                .read => |n| if (!std.mem.eql(u8, into[0..n], new) and (only_new or !std.mem.eql(u8, into[0..n], old))) {
                    std.debug.print("read back: {s}\n", .{into[0..n]});
                    return error.TestUnexpectedResult;
                },
                .absent => try testing.expect(may_be_none),
                .going, .failed => return error.TestUnexpectedResult,
            }
            try testing.expectEqual(@as(usize, 0), drive.count("deck.conf.ready"));
            try testing.expectEqual(@as(usize, 0), drive.count("deck.conf.new"));
            try testing.expectEqual(@as(usize, if (r.outcome == .absent) 0 else 1), drive.count("deck.conf"));
            drive.left = null;
            var w: Write = .init(on_volume, "deck.conf", newer);
            try testing.expect(runOn(&drive, &w));
            try testing.expectEqual(Outcome.done, w.outcome);
            try drive.cut(0);
            var again: Read = .init(on_volume, "deck.conf", &into);
            try testing.expect(runOn(&drive, &again));
            try testing.expectEqualStrings(newer, into[0..again.outcome.read]);
            return;
        }
        if (depth == 0) continue;
        const bits = drive.waiting();
        var kept: u6 = 0;
        while (true) {
            var pulled = drive;
            try pulled.cut(kept);
            try readsBack(&pulled, depth - 1, may_be_none, only_new);
            if (kept == bits) break;
            kept = (kept -% bits) & bits; // the next of the waiting slots' subsets
        }
    }
}

/// An op performed, or failed: nothing done then, but a close, which lets its file go
/// whatever it says.
fn failingAt(drive: *Drive, op: Op, fails: bool, why: Fault) Done {
    if (!fails) return drive.perform(op).?;
    if (op == .close) _ = drive.perform(op);
    return .{ .failed = why };
}

/// What a mount reads back of a drive cut before op `at` of a write of `new`, whatever of
/// the directory reached it.
fn cutAt(before: *const Drive, at: usize, may_be_none: bool) !bool {
    var drive = before.*;
    drive.left = at;
    var w: Write = .init(on_volume, "deck.conf", new);
    const ended = runOn(&drive, &w);
    const bits = drive.waiting();
    if (ended) {
        try testing.expectEqual(Outcome.done, w.outcome);
        try testing.expectEqual(@as(u6, 0), bits);
    }
    var kept: u6 = 0;
    while (true) {
        var pulled = drive;
        try pulled.cut(kept);
        readsBack(&pulled, 1, may_be_none and !ended, ended) catch |e| {
            std.debug.print("cut before op {d}, slots {b} of {b}\n", .{ at, kept, bits });
            return e;
        };
        if (kept == bits) return ended;
        kept = (kept -% bits) & bits;
    }
}

test "a write cut at every op, and the repair after it, whatever of the directory reached the drive: the file as it was or as it is to be, whole, and one of it; with no file before, none or the new one" {
    for ([_]bool{ true, false }) |was_there| {
        var before: Drive = .{};
        if (was_there) before.put("deck.conf", old);
        var at: usize = 0;
        while (!try cutAt(&before, at, !was_there)) at += 1;
    }
}

test "two files of the name, as a rename cut on exFAT can leave: either is read, and a save cut at every op leaves one, whole" {
    var before: Drive = .{};
    before.put("deck.conf", old);
    before.put("deck.conf.new", old);
    before.seen[1].?.len = "deck.conf".len;
    before.held = before.seen;
    try testing.expectEqual(@as(usize, 2), before.count("deck.conf"));
    var into: [32]u8 = undefined;
    var r: Read = .init(on_volume, "deck.conf", &into);
    try testing.expect(runOn(&before, &r));
    try testing.expectEqualStrings(old, into[0..r.outcome.read]);
    var at: usize = 0;
    while (true) : (at += 1) {
        var drive = before;
        drive.left = at;
        var w: Write = .init(on_volume, "deck.conf", new);
        const ended = runOn(&drive, &w);
        const bits = drive.waiting();
        var kept: u6 = 0;
        while (true) {
            var pulled = drive;
            try pulled.cut(kept);
            var back: Read = .init(on_volume, "deck.conf", &into);
            try testing.expect(runOn(&pulled, &back));
            const got = into[0..back.outcome.read];
            try testing.expect(std.mem.eql(u8, got, new) or (!ended and std.mem.eql(u8, got, old)));
            var next: Write = .init(on_volume, "deck.conf", newer);
            try testing.expect(runOn(&pulled, &next));
            try testing.expectEqual(@as(usize, 1), pulled.count("deck.conf"));
            if (kept == bits) break;
            kept = (kept -% bits) & bits;
        }
        if (ended) return testing.expectEqual(@as(usize, 1), drive.count("deck.conf"));
    }
}

test "a write or a read after a write that failed at every op: the drive's whole copy stands behind the file until the new bytes are there" {
    var fail_at: usize = 0;
    while (true) : (fail_at += 1) {
        var before: Drive = .{};
        before.put("deck.conf", old);
        // the op at `fail_at` fails and what was open is let go, as on a drive that is full
        var first: Write = .init(on_volume, "deck.conf", new);
        var n: usize = 0;
        while (first.next()) |op| : (n += 1) first.done(failingAt(&before, op, n == fail_at, .no_space));
        if (n <= fail_at) break;
        for (before.open) |o| try testing.expectEqual(@as(?usize, null), o);
        try readsBack(&before, 1, false, false);
        var at: usize = 0;
        while (!try cutAt(&before, at, false)) at += 1;
    }
}

test "a read names what it asks: with nothing left beside the file, five ops; a copy that is not whole is removed and the directory synced; an unreadable drive says why and lets its file go" {
    var drive: Drive = .{};
    drive.put("deck.conf", old);
    var into: [32]u8 = undefined;
    var clean: Read = .init(on_volume, "deck.conf", &into);
    drive.left = 5;
    try testing.expect(runOn(&drive, &clean));
    try testing.expectEqual(@as(?usize, 0), drive.left);
    try testing.expectEqualStrings(old, into[0..clean.outcome.read]);

    drive.left = null;
    drive.put("deck.conf.new", "vinyl.br");
    var r: Read = .init(on_volume, "deck.conf", &into);
    try testing.expect(runOn(&drive, &r));
    try testing.expectEqualStrings(old, into[0..r.outcome.read]);
    try testing.expectEqual(@as(u6, 0), drive.waiting());
    try testing.expectEqual(@as(usize, 0), drive.count("deck.conf.new"));

    var none: Drive = .{};
    var absent: Read = .init(on_volume, "deck.conf", &into);
    try testing.expect(runOn(&none, &absent));
    try testing.expectEqual(Read.Got.absent, absent.outcome);

    // each op of a repair failing in turn
    var fail_at: usize = 0;
    while (true) : (fail_at += 1) {
        var left: Drive = .{};
        left.put("deck.conf", old);
        left.put("deck.conf.new", new);
        left.put("deck.conf.ready", "");
        var failing: Read = .init(on_volume, "deck.conf", &into);
        var n: usize = 0;
        while (failing.next()) |op| : (n += 1) failing.done(failingAt(&left, op, n == fail_at, .failing));
        if (n <= fail_at) break;
        switch (failing.outcome) {
            .going, .absent => return error.TestUnexpectedResult,
            .read => |got| try testing.expectEqualStrings(new, into[0..got]), // a close that failed
            .failed => |why| try testing.expectEqual(Fault.failing, why),
        }
        for (left.open) |o| try testing.expectEqual(@as(?usize, null), o);
        try readsBack(&left, 1, false, true);
    }
}

test "a copy longer than the reader's room is not written over the file" {
    var drive: Drive = .{};
    drive.put("deck.conf", old);
    drive.put("deck.conf.new", new);
    drive.put("deck.conf.ready", "");
    var into: [8]u8 = undefined;
    var r: Read = .init(on_volume, "deck.conf", &into);
    try testing.expect(runOn(&drive, &r));
    try testing.expectEqual(@as(usize, 8), r.outcome.read);
    try readsBack(&drive, 0, false, true);
}
