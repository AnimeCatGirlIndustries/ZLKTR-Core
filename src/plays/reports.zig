//! Plays to report: a play of a file read from another device is counted by the device
//! that holds the file, so the player tells it. The plays not yet answered, and the ask of
//! one: the holder's `ctl` opened for writing, the line written in one message, the file
//! closed.
//!
//! The caller gives it the time, the device reached and each op's result, and asks the ops it
//! gives. In memory only: a restart of the program loses what was not answered.
const std = @import("std");
const ctl = @import("../ctl.zig");
const op = @import("../files/op.zig");
const Uid = @import("../ids.zig").Uid;

const line_most = ctl.played_bytes_most;

/// A play that counted, of a file read from `holder`. A view: `path` is the caller's.
pub const Play = struct {
    /// The device the file was read from: the play is asked of it and of no other.
    holder: Uid,
    /// The library the file is in.
    library: Uid,
    /// The play's own uid: asked again, the holder counts it once.
    uid: u64,
    /// The file's version as its open gave it.
    version: u32,
    /// The file's path under the library's `audio/`.
    path: []const u8,

    /// The line the holder's `ctl` is written, into `out`. Its path is one `ctl.reportable`
    /// takes.
    fn line(play: Play, out: *[line_most]u8) []const u8 {
        // `line_most` holds the longest
        return ctl.writePlayed(out, .{ .library = play.library, .play = .from(play.uid), .what = .{ .file = .{ .version = play.version, .path = play.path } } }) catch unreachable;
    }
};

/// A play with its path held.
const Kept = struct {
    holder: Uid,
    library: Uid,
    uid: u64,
    version: u32,
    path: [op.path_bytes]u8,
    path_len: u16,

    fn view(kept: *const Kept) Play {
        return .{ .holder = kept.holder, .library = kept.library, .uid = kept.uid, .version = kept.version, .path = kept.path[0..kept.path_len] };
    }
};

/// What became of an ask, for the thread's log.
pub const Outcome = union(enum) {
    /// Nothing to say yet: the ask goes on.
    none,
    /// The holder took the line: the play is counted there and forgotten here.
    counted,
    /// The holder would not, and asking again changes nothing: forgotten.
    forgotten: op.Fault,
    /// Not now: kept, and asked again.
    again: op.Fault,
};

/// `most` plays are kept, and one that is to be asked again waits `retry_ms`. Placed: an op it
/// gives borrows its storage until the op's result, so it is never moved or copied. One thread's.
pub fn Reports(comptime shape: struct { most: u8, retry_ms: u32 }) type {
    const most = shape.most;
    if (most == 0) @compileError("at least one play is kept");
    return struct {
        const Self = @This();

        /// The plays not yet answered, in the order they are asked: as they came, but one
        /// whose holder said not now goes behind the rest.
        list: [most]Kept = undefined,
        count: u8 = 0,
        /// Plays that gave way to newer ones in a full list.
        dropped: u32 = 0,
        /// The device reached now, if one is.
        holder: ?Uid = null,
        /// The ask in hand.
        stage: enum { idle, open, write, close } = .idle,
        flying: bool = false,
        /// The play being asked, by its uid: it may have given way meanwhile.
        asking: u64 = 0,
        file: ?op.File = null,
        /// What the write came to, said once the file is closed.
        wrote: Outcome = .none,
        /// No ask begins before this, whichever device is reached: the wait after one said not now.
        after_ns: u64 = 0,
        /// The line being written: the write borrows it until its result.
        text: [line_most]u8 = undefined,
        text_len: usize = 0,

        /// A play that counted, its path copied. One whose path the grammar would refuse is
        /// not kept: false. With every place held the first in line gives way.
        pub fn add(self: *Self, play: Play) bool {
            if (!ctl.reportable(play.path)) return false;
            if (self.count == most) {
                std.mem.copyForwards(Kept, self.list[0 .. most - 1], self.list[1..most]);
                self.count -= 1;
                self.dropped += 1;
            }
            const kept = &self.list[self.count];
            kept.holder = play.holder;
            kept.library = play.library;
            kept.uid = play.uid;
            kept.version = play.version;
            @memcpy(kept.path[0..play.path.len], play.path);
            kept.path_len = @intCast(play.path.len);
            self.count += 1;
            return true;
        }

        /// The device reached now, or none. An ask in hand is ended by its ops' own
        /// results, which a session's end fails.
        pub fn reached(self: *Self, holder: ?Uid) void {
            self.holder = holder;
        }

        /// Whether a turn may bring an op: an ask is in hand, or a play of the device
        /// reached waits. The wait after "not now" is `due`'s.
        pub fn waiting(self: *const Self) bool {
            if (self.stage != .idle) return !self.flying;
            return self.first() != null;
        }

        /// When the next ask may begin, while one waits on the wait after "not now"; null
        /// when nothing waits on time.
        pub fn due(self: *const Self) ?u64 {
            if (self.stage != .idle or self.first() == null) return null;
            return self.after_ns;
        }

        /// The op to ask next of `volume`, the holder's files, if one is: the caller says
        /// `asked` when it is in flight, and asks again when there was no room.
        pub fn next(self: *Self, volume: op.Volume, now_ns: u64) ?op.Op {
            if (self.flying) return null;
            if (self.stage == .idle) {
                if (now_ns < self.after_ns) return null;
                const i = self.first() orelse return null;
                const play = self.list[i].view();
                self.asking = play.uid;
                self.text_len = play.line(&self.text).len;
                self.wrote = .none;
                self.file = null;
                self.stage = .open;
            }
            return switch (self.stage) {
                .idle => unreachable,
                .open => .{ .open = .{ .volume = volume, .path = "ctl", .access = .write } },
                .write => .{ .write = .{ .file = self.file.?, .offset = 0, .bytes = self.text[0..self.text_len] } },
                .close => .{ .close = self.file.? },
            };
        }

        pub fn asked(self: *Self) void {
            self.flying = true;
        }

        /// The result of the op last given, at `now_ns`: what became of the ask, once it
        /// is over.
        pub fn done(self: *Self, result: op.Done, now_ns: u64) Outcome {
            self.flying = false;
            switch (self.stage) {
                .idle => return .none,
                .open => {
                    if (result == .opened) {
                        self.file = result.opened.file;
                        self.stage = .write;
                        return .none;
                    }
                    return self.end(judged(if (result == .failed) result.failed else .failing), now_ns);
                },
                .write => {
                    self.wrote = if (result == .wrote) .counted else judged(if (result == .failed) result.failed else .failing);
                    self.stage = .close;
                    return .none;
                },
                // however the close went, the write said what the holder did
                .close => return self.end(self.wrote, now_ns),
            }
        }

        fn end(self: *Self, outcome: Outcome, now_ns: u64) Outcome {
            self.stage = .idle;
            self.file = null;
            switch (outcome) {
                .none => unreachable,
                .counted, .forgotten => _ = self.take(self.asking),
                .again => |why| if (why != .gone) {
                    // behind the others, or a play never taken would hold them up for ever
                    if (self.take(self.asking)) |play| {
                        self.list[self.count] = play;
                        self.count += 1;
                    }
                    self.after_ns = now_ns + shape.retry_ms * @as(u64, std.time.ns_per_ms);
                },
            }
            return outcome;
        }

        /// What a fault means for a play. The holder saying no (it keeps no plays, it has
        /// no such library or file, it takes no writes, it has no `ctl`) is not changed by
        /// asking again. Not now, the session gone, an op late or failing: asked again.
        fn judged(why: op.Fault) Outcome {
            return switch (why) {
                .gone, .late, .failing => .{ .again = why },
                .not_found, .not_a_file, .no_space, .read_only, .refused => .{ .forgotten = why },
            };
        }

        /// The first play in line of the device reached.
        fn first(self: *const Self) ?usize {
            const holder = self.holder orelse return null;
            for (self.list[0..self.count], 0..) |*play, i| if (play.holder == holder) return i;
            return null;
        }

        /// Takes a play out of the line; null for one that gave way meanwhile.
        fn take(self: *Self, uid: u64) ?Kept {
            for (self.list[0..self.count], 0..) |*play, i| if (play.uid == uid) {
                const taken = play.*;
                std.mem.copyForwards(Kept, self.list[i .. self.count - 1], self.list[i + 1 .. self.count]);
                self.count -= 1;
                return taken;
            };
            return null;
        }
    };
}

const testing = std.testing;
const sec = std.time.ns_per_s;
const P = Reports(.{ .most = 3, .retry_ms = 5000 });
const desktop: Uid = .from(0x0FED_CBA9_8765_4321);
const other: Uid = .from(0x1111_2222_3333_4444);
const its_library: Uid = .from(0xaaaa_bbbb_cccc_dddd);
const peer_files: op.Volume = .of(3);
const ctl_file: op.File = .{ .slot = 2, .generation = 7 };
const retry_ns = 5 * sec;

fn heard(holder: Uid, uid: u64, path: []const u8) Play {
    return .{ .holder = holder, .library = its_library, .uid = uid, .version = 7, .path = path };
}

/// One whole ask, the holder answering the write with `write`: what became of it.
fn ask(p: *P, now_ns: u64, write: op.Done) !Outcome {
    try testing.expectEqualStrings("ctl", p.next(peer_files, now_ns).?.open.path);
    p.asked();
    try testing.expectEqual(Outcome.none, p.done(.{ .opened = .{ .file = ctl_file, .bytes = 0, .version = 0 } }, now_ns));
    try testing.expectEqual(ctl_file, p.next(peer_files, now_ns).?.write.file);
    p.asked();
    try testing.expectEqual(Outcome.none, p.done(write, now_ns));
    try testing.expectEqual(ctl_file, p.next(peer_files, now_ns).?.close);
    p.asked();
    return p.done(.ok, now_ns);
}

test "a play's line is the one `ctl` reads back: the library, the play, the file's version and its path" {
    var out: [line_most]u8 = undefined;
    const text = heard(desktop, 0x0123_4567_89AB_CDEF, "House/a tone.wav").line(&out);
    try testing.expectEqualStrings("played aaaabbbbccccdddd 0123456789abcdef file 7 House/a tone.wav\n", text);
    const read = try ctl.parsePlayed(text);
    try testing.expectEqual(its_library, read.library);
    try testing.expectEqual(Uid.from(0x0123_4567_89AB_CDEF), read.play);
    try testing.expectEqual(@as(u32, 7), read.what.file.version);
    try testing.expectEqualStrings("House/a tone.wav", read.what.file.path);
    // the longest path fits the line: names of four bytes, since one name is at most 765
    var long: [op.path_bytes]u8 = undefined;
    for (&long, 0..) |*c, i| c.* = if (i % 5 == 4 and i != long.len - 1) '/' else 'a';
    try testing.expectEqual(line_most - (10 - 1), heard(desktop, 1, &long).line(&out).len);
}

test "a play is asked of its holder when that device is reached: ctl opened for writing, the line written whole at offset 0, the file closed; counted, it is forgotten" {
    var p: P = .{};
    try testing.expect(p.add(heard(desktop, 0xA, "a.wav")));
    // nobody reached, or another device: nothing is asked
    try testing.expect(!p.waiting());
    try testing.expectEqual(@as(?op.Op, null), p.next(peer_files, 0));
    p.reached(other);
    try testing.expectEqual(@as(?op.Op, null), p.next(peer_files, 0));
    p.reached(desktop);
    try testing.expect(p.waiting());
    const open = p.next(peer_files, 0).?.open;
    try testing.expectEqual(peer_files, open.volume);
    try testing.expectEqualStrings("ctl", open.path);
    try testing.expectEqual(op.Access.write, open.access);
    // no room for the op: the same one is given again
    try testing.expectEqualStrings("ctl", p.next(peer_files, 0).?.open.path);
    p.asked();
    try testing.expectEqual(@as(?op.Op, null), p.next(peer_files, 0));
    try testing.expect(!p.waiting());
    _ = p.done(.{ .opened = .{ .file = ctl_file, .bytes = 0, .version = 0 } }, 0);
    const write = p.next(peer_files, 0).?.write;
    try testing.expectEqual(@as(u64, 0), write.offset);
    try testing.expectEqualStrings("played aaaabbbbccccdddd 000000000000000a file 7 a.wav\n", write.bytes);
    p.asked();
    _ = p.done(.wrote, 0);
    p.asked();
    try testing.expectEqual(Outcome.counted, p.done(.ok, 0));
    try testing.expectEqual(@as(u8, 0), p.count);
    try testing.expect(!p.waiting());
}

test "plays are asked one at a time, the first in line of the device reached; another device's wait for it" {
    var p: P = .{};
    try testing.expect(p.add(heard(other, 1, "x.wav")));
    try testing.expect(p.add(heard(desktop, 2, "a.wav")));
    try testing.expect(p.add(heard(desktop, 3, "b.wav")));
    p.reached(desktop);
    try testing.expectEqual(Outcome.counted, try ask(&p, 0, .wrote));
    try testing.expectEqual(@as(u64, 3), blk: {
        _ = p.next(peer_files, 0);
        break :blk p.asking;
    });
    p.asked();
    _ = p.done(.{ .failed = .gone }, 0);
    // the other device's play is still kept, and asked when that device is reached
    p.reached(other);
    try testing.expectEqual(Outcome.counted, try ask(&p, 0, .wrote));
    try testing.expectEqual(@as(u8, 1), p.count);
    try testing.expectEqual(@as(u64, 3), p.list[0].uid);
}

test "a holder that says no is not asked again; one that says not now is, after the wait, with the same play" {
    var p: P = .{};
    p.reached(desktop);
    for ([_]op.Fault{ .refused, .read_only, .not_found, .no_space }) |no| {
        try testing.expect(p.add(heard(desktop, 5, "a.wav")));
        try testing.expectEqual(Outcome{ .forgotten = no }, try ask(&p, 0, .{ .failed = no }));
        try testing.expectEqual(@as(u8, 0), p.count);
    }
    try testing.expect(p.add(heard(desktop, 6, "a.wav")));
    try testing.expectEqual(Outcome{ .again = .failing }, try ask(&p, 10 * sec, .{ .failed = .failing }));
    try testing.expectEqual(@as(u8, 1), p.count);
    try testing.expectEqual(@as(?op.Op, null), p.next(peer_files, 10 * sec + retry_ns - 1));
    try testing.expectEqual(@as(?u64, 10 * sec + retry_ns), p.due());
    try testing.expectEqual(Outcome.counted, try ask(&p, 10 * sec + retry_ns, .wrote));
    try testing.expectEqual(@as(u64, 6), p.asking);
    // a holder with no ctl at all: its open is refused, and that is a no
    try testing.expect(p.add(heard(desktop, 7, "a.wav")));
    _ = p.next(peer_files, 60 * sec);
    p.asked();
    try testing.expectEqual(Outcome{ .forgotten = .not_found }, p.done(.{ .failed = .not_found }, 60 * sec));
    try testing.expectEqual(@as(u8, 0), p.count);
}

test "a play the holder keeps saying not now to holds up no other: it goes whole behind the plays waiting, and every one of them has its turn" {
    for ([_]op.Fault{ .failing, .late }) |not_now| {
        var p: P = .{};
        p.reached(desktop);
        // another device's play is first in line, and neither asked nor moved
        try testing.expect(p.add(heard(other, 1, "x.wav")));
        try testing.expect(p.add(heard(desktop, 2, "House/never.wav")));
        try testing.expect(p.add(heard(desktop, 3, "b.wav")));
        try testing.expectEqual(Outcome{ .again = not_now }, try ask(&p, 0, .{ .failed = not_now }));
        try testing.expectEqual(@as(u64, 2), p.asking);
        try testing.expectEqual(Outcome.counted, try ask(&p, retry_ns, .wrote));
        try testing.expectEqual(@as(u64, 3), p.asking);
        // alone of its device again, it is still asked, by the same line
        try testing.expectEqual(Outcome{ .again = not_now }, try ask(&p, retry_ns, .{ .failed = not_now }));
        try testing.expectEqualStrings("played aaaabbbbccccdddd 0000000000000002 file 7 House/never.wav\n", p.text[0..p.text_len]);
        try testing.expectEqual(@as(u64, 1), p.list[0].uid);
        // a session's end is no answer: the same play is first when the device is next reached
        try testing.expect(p.add(heard(desktop, 4, "a.wav")));
        try testing.expectEqual(Outcome{ .again = .gone }, try ask(&p, 2 * retry_ns, .{ .failed = .gone }));
        _ = p.next(peer_files, 2 * retry_ns);
        try testing.expectEqual(@as(u64, 2), p.asking);
        try testing.expectEqual(@as(u32, 0), p.dropped);
        // one that gave way while it was asked does not come back for a not now, which is
        // the holder's word all the same: the next waits
        p.asked();
        for (5..7) |i| try testing.expect(p.add(heard(desktop, i, "a.wav")));
        try testing.expectEqual(Outcome{ .again = not_now }, p.done(.{ .failed = not_now }, 2 * retry_ns));
        try testing.expectEqual(@as(u8, 3), p.count);
        for (p.list[0..p.count], 4..) |*play, uid| try testing.expectEqual(@as(u64, uid), play.uid);
        try testing.expectEqual(@as(u32, 2), p.dropped);
        try testing.expectEqual(@as(?u64, 3 * retry_ns), p.due());
        // behind them all, not the next alone: two never taken would change places for ever
        try testing.expectEqual(Outcome{ .again = not_now }, try ask(&p, 3 * retry_ns, .{ .failed = not_now }));
        for (p.list[0..p.count], [_]u64{ 5, 6, 4 }) |*play, uid| try testing.expectEqual(uid, play.uid);
    }
}

test "a session that ends before the answer keeps the play: asked again of the same device with the same uid, with no wait" {
    var p: P = .{};
    p.reached(desktop);
    try testing.expect(p.add(heard(desktop, 9, "a.wav")));
    // the session ends with the write in flight: the write fails, and so does the close
    _ = p.next(peer_files, 0);
    p.asked();
    _ = p.done(.{ .opened = .{ .file = ctl_file, .bytes = 0, .version = 0 } }, 0);
    _ = p.next(peer_files, 0);
    p.asked();
    try testing.expectEqual(Outcome.none, p.done(.{ .failed = .gone }, 0));
    try testing.expectEqual(ctl_file, p.next(peer_files, 0).?.close);
    p.asked();
    try testing.expectEqual(Outcome{ .again = .gone }, p.done(.{ .failed = .gone }, 0));
    p.reached(null);
    try testing.expectEqual(@as(?op.Op, null), p.next(peer_files, 1));
    p.reached(desktop);
    try testing.expectEqual(Outcome.counted, try ask(&p, 1, .wrote));
    try testing.expectEqual(@as(u64, 9), p.asking);
    // an op late is asked again after the wait
    try testing.expect(p.add(heard(desktop, 10, "a.wav")));
    try testing.expectEqual(Outcome{ .again = .late }, try ask(&p, 2 * sec, .{ .failed = .late }));
    try testing.expectEqual(@as(?u64, 2 * sec + retry_ns), p.due());
}

test "an open that came to nothing in time is asked again; a session that ends at the close, the line taken, has counted the play" {
    var p: P = .{};
    p.reached(desktop);
    try testing.expect(p.add(heard(desktop, 11, "a.wav")));
    for ([_]op.Fault{ .late, .failing, .gone }, 0..) |why, i| {
        const now = @as(u64, i) * 10 * sec;
        _ = p.next(peer_files, now).?.open;
        p.asked();
        try testing.expectEqual(Outcome{ .again = why }, p.done(.{ .failed = why }, now));
        try testing.expectEqual(@as(u8, 1), p.count);
    }
    _ = p.next(peer_files, 30 * sec).?.open;
    p.asked();
    _ = p.done(.{ .opened = .{ .file = ctl_file, .bytes = 0, .version = 0 } }, 30 * sec);
    _ = p.next(peer_files, 30 * sec).?.write;
    p.asked();
    _ = p.done(.wrote, 30 * sec);
    _ = p.next(peer_files, 30 * sec).?.close;
    p.asked();
    try testing.expectEqual(Outcome.counted, p.done(.{ .failed = .gone }, 30 * sec));
    try testing.expectEqual(@as(u8, 0), p.count);
}

test "a full list gives up its first play in line and counts it; a play given up while it was asked is not missed; a line the grammar refuses is not kept" {
    var p: P = .{};
    p.reached(desktop);
    for (1..4) |i| try testing.expect(p.add(heard(desktop, i, "a.wav")));
    // the oldest is being asked when a fourth arrives
    _ = p.next(peer_files, 0);
    p.asked();
    try testing.expect(p.add(heard(desktop, 4, "a.wav")));
    try testing.expectEqual(@as(u32, 1), p.dropped);
    try testing.expectEqual(@as(u64, 2), p.list[0].uid);
    _ = p.done(.{ .opened = .{ .file = ctl_file, .bytes = 0, .version = 0 } }, 0);
    _ = p.next(peer_files, 0);
    p.asked();
    _ = p.done(.wrote, 0);
    _ = p.next(peer_files, 0);
    p.asked();
    try testing.expectEqual(Outcome.counted, p.done(.ok, 0));
    try testing.expectEqual(@as(u8, 3), p.count);
    // a hidden file's name makes no line
    try testing.expect(!p.add(heard(desktop, 5, ".hidden.wav")));
    // nor does a name longer than a drive holds
    const name: [op.name_bytes + 1]u8 = @splat('n');
    try testing.expect(!p.add(heard(desktop, 7, &name)));
    try testing.expect(p.add(heard(desktop, 7, name[0..op.name_bytes])));
    try testing.expectEqual(@as(u8, 3), p.count);
    // nor a path longer than one asked for
    const long: [op.path_bytes + 1]u8 = @splat('n');
    try testing.expect(!p.add(heard(desktop, 8, &long)));
    // the one that gave way is counted with the first
    try testing.expectEqual(@as(u32, 2), p.dropped);
}
