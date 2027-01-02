//! The points of one track that every deck with that track has: its hot cues and its stored
//! loops. docs/spec/marks.md, "One track on two decks".
//!
//! A deck changes its own marks at a press, at once, and says what it did (`Edit`). The
//! program holds one `Set` for each track that a deck has, gives it each press as it comes in
//! (`act`), and sends every deck of the track the slots that came of it alone (`change`). A
//! deck takes of it what its own last press does not stand over (`model.TrackMarks.take`). All
//! pure: where the set is held and how a change reaches a deck are the program's.
const std = @import("std");
const points = @import("../model/points.zig");

const Points = points.Points;
const Mask = Points.Mask;

/// How many points of the set there are: a slot each.
pub const slots = points.hot_cues + points.loops;

/// What a press does to the track's points, in the deck's frames.
pub const Edit = union(enum) {
    /// A hot cue put on a frame, or cleared: whatever its slot held.
    hot_cue: struct { index: u8, frame: ?u32 },
    /// A loop stored, in the slot that the one who stored it saw free.
    store: Named,
    /// A stored loop cleared: that loop, by the slot it was seen in and its two ends.
    clear: Named,

    pub const Named = struct {
        index: u8,
        in: u32,
        out: u32,

        fn is(self: Named, loop: points.Loop) bool {
            return loop.in == self.in and loop.out == self.out;
        }
    };

    /// The slot it names.
    pub fn slot(self: Edit) u8 {
        return switch (self) {
            .hot_cue => |h| hotSlot(h.index),
            .store, .clear => |l| loopSlot(l.index),
        };
    }
};

/// Who a change is by. At one time the later here stands over the earlier.
pub const By = enum(u3) {
    /// The track's file: what nobody has changed.
    file,
    screen,
    right,
    left,
    /// The program, settling loops that cross.
    program,
};

/// When a slot was changed and by whom, as one number: of two, the greater stands.
pub const Stamp = packed struct(u64) {
    by: By = .file,
    ns: u61 = 0,

    pub fn of(by: By, ns: u64) Stamp {
        return .{ .by = by, .ns = @intCast(ns) };
    }

    pub fn over(self: Stamp, other: Stamp) bool {
        return @as(u64, @bitCast(self)) > @as(u64, @bitCast(other));
    }
};

/// What a deck is sent: some slots of its track's set, what each then holds, and when it came
/// to hold it. What `points` has of any other slot is none of it.
pub const Change = struct {
    slots: Mask = 0,
    points: Points = .{},
    stamps: [slots]Stamp = @splat(.{}),
};

/// A slot's place among the stamps: the hot cues, then the loops.
pub fn hotSlot(index: u8) u8 {
    return index;
}
pub fn loopSlot(index: u8) u8 {
    return points.hot_cues + index;
}

/// The point a slot is.
pub fn which(slot: u8) points.Which {
    return if (slot < points.hot_cues) .{ .hot_cue = slot } else .{ .loop = slot - points.hot_cues };
}

/// One track's points, while a deck has it.
pub const Set = struct {
    /// The track's length in the deck's frames.
    frames: u32,
    points: Points = .{},
    /// The slots changed since the track was first loaded: the file's marks leave them.
    touched: Mask = 0,
    /// When each slot came to hold what it does: a hot cue's press, and for a loop the time
    /// that the program did it.
    stamps: [slots]Stamp = @splat(.{}),
    /// The press that put each loop there: of two that come to one slot the later has it.
    pressed: [points.loops]Stamp = @splat(.{}),

    /// What came of a press.
    pub const Came = struct {
        /// The slots to send every deck that has the track, the one pressed always among them.
        slots: Mask = 0,
        /// A loop that no slot was free for, by the one who stored it, or the file's own.
        lost: ?By = null,
    };

    /// The file's points taken, where nothing was changed yet.
    pub fn fill(self: *Set, file: *const Points) void {
        self.points.fill(file, self.touched);
    }

    /// A press, as the program does it at `now_ns`: read after the press, of the one clock the
    /// presses have.
    pub fn act(self: *Set, edit: Edit, press: Stamp, now_ns: u64) Came {
        const done: Stamp = .of(.program, now_ns);
        switch (edit) {
            .hot_cue => |h| {
                const slot = hotSlot(h.index);
                // the one that stands is sent again: whoever pressed may have heard of it before
                // its press, at the same time by the clock
                if (self.stamps[slot].over(press)) return .{ .slots = bit(slot) };
                if (h.frame) |frame| {
                    self.points.set(.{ .hot_cue = h.index }, frame, self.frames) catch unreachable;
                } else self.points.clear(.{ .hot_cue = h.index }) catch unreachable;
                return .{ .slots = self.changed(bit(slot), press) };
            },
            .store => |l| {
                // the slot named is always said, as whoever pressed has the loop there
                var says = bit(loopSlot(l.index));
                if (self.find(l) != null) return .{ .slots = self.changed(says, done) };
                var put = l;
                var by = press;
                if (self.points.loopAt(l.index)) |there| {
                    if (press.over(self.pressed[l.index])) {
                        const other = self.pressed[l.index];
                        self.place(l, press);
                        put = .{ .index = undefined, .in = @intCast(there.in), .out = @intCast(there.out) };
                        by = other;
                    }
                    put.index = self.free() orelse return .{ .slots = self.changed(says, done), .lost = by.by };
                    says |= bit(loopSlot(put.index));
                }
                self.place(put, by);
                return .{ .slots = self.changed(says, done) };
            },
            .clear => |l| {
                var says = bit(loopSlot(l.index));
                if (self.find(l)) |index| {
                    self.points.clear(.{ .loop = index }) catch unreachable;
                    says |= bit(loopSlot(index));
                }
                return .{ .slots = self.changed(says, done) };
            },
        }
    }

    /// What a deck that loads the track is sent: each point that there is, the file's too, as
    /// the file's marks may never reach that deck; and each that was cleared.
    pub fn standing(self: *const Set) Mask {
        return self.touched | self.points.defined;
    }

    /// What a deck is sent of some slots: what each holds now.
    pub fn change(self: *const Set, mask: Mask) Change {
        return .{ .slots = mask, .points = self.points, .stamps = self.stamps };
    }

    fn place(self: *Set, l: Edit.Named, press: Stamp) void {
        self.points.setLoop(l.index, l.in, l.out, self.frames) catch unreachable;
        self.pressed[l.index] = press;
    }

    /// The slot a loop is in: the one it is named by, before any other.
    fn find(self: *const Set, l: Edit.Named) ?u8 {
        if (self.points.loopAt(l.index)) |there| if (l.is(there)) return l.index;
        for (0..points.loops) |i| if (self.points.loopAt(i)) |there| if (l.is(there)) return @intCast(i);
        return null;
    }

    fn free(self: *const Set) ?u8 {
        return for (0..points.loops) |i| {
            if (self.points.loopAt(i) == null) break @intCast(i);
        } else null;
    }

    fn changed(self: *Set, mask: Mask, stamp: Stamp) Mask {
        self.touched |= mask;
        for (&self.stamps, 0..) |*at, slot| if (mask & bit(@intCast(slot)) != 0) {
            at.* = stamp;
        };
        return mask;
    }
};

fn bit(slot: u8) Mask {
    return Points.bit(which(slot));
}

const testing = std.testing;
const TrackMarks = @import("model.zig").TrackMarks;

const length = 1_000_000;

fn hot(index: u8, frame: ?u32) Edit {
    return .{ .hot_cue = .{ .index = index, .frame = frame } };
}
fn named(index: u8, in: u32) Edit.Named {
    return .{ .index = index, .in = in, .out = in + 100 };
}

/// Two decks with one track and the program between them: a press is done on its deck at once,
/// and comes to the program, and what came of it to each deck, in order and any time after.
const Player = struct {
    set: Set = .{ .frames = length },
    decks: [2]TrackMarks = .{ .{ .by = .left }, .{ .by = .right } },
    presses: [2]Queue(struct { edit: Edit, press: Stamp }) = @splat(.{}),
    told: [2]Queue(Change) = @splat(.{}),
    lost: u32 = 0,

    fn Queue(T: type) type {
        return struct {
            items: [64]T = undefined,
            first: u8 = 0,
            count: u8 = 0,

            fn push(self: *@This(), item: T) void {
                self.items[(self.first + self.count) % 64] = item;
                self.count += 1;
            }
            fn pop(self: *@This()) ?T {
                if (self.count == 0) return null;
                defer {
                    self.first = (self.first + 1) % 64;
                    self.count -= 1;
                }
                return self.items[self.first];
            }
        };
    }

    fn does(p: *Player, deck: u1, edit: Edit, ns: u64) void {
        p.decks[deck].edit(edit, length, ns);
        p.presses[deck].push(.{ .edit = edit, .press = .of(p.decks[deck].by, ns) });
    }

    /// The loops that the set has or is still to be given: no more than it has slots for.
    fn loops(p: *const Player) u32 {
        var n: u32 = 0;
        for (0..points.loops) |i| n += @intFromBool(p.set.points.loopAt(i) != null);
        for (&p.presses) |*queue| for (0..queue.count) |i| {
            n += @intFromBool(queue.items[(queue.first + i) % 64].edit == .store);
        };
        return n;
    }

    /// The next press of a deck's, done by the program.
    fn settles(p: *Player, deck: u1, ns: u64) void {
        const it = p.presses[deck].pop() orelse return;
        const came = p.set.act(it.edit, it.press, ns);
        if (came.lost != null) p.lost += 1;
        for (&p.told) |*queue| queue.push(p.set.change(came.slots));
    }

    fn hears(p: *Player, deck: u1) void {
        if (p.told[deck].pop()) |change| p.decks[deck].take(&change);
    }

    fn settled(p: *Player, ns: u64) !void {
        for (0..2) |deck| while (p.presses[deck].count != 0) p.settles(@intCast(deck), ns);
        for (0..2) |deck| while (p.told[deck].count != 0) p.hears(@intCast(deck));
        for (p.decks) |deck| try testing.expectEqual(p.set.points, deck.marks.points);
    }
};

test "a hot cue pressed on both decks: the later press stands, at one time the left deck's, whichever comes to the program first" {
    const Case = struct { left: u64, right: u64, stands: u32 };
    for ([_]Case{ .{ .left = 10, .right = 20, .stands = 2 }, .{ .left = 20, .right = 10, .stands = 1 }, .{ .left = 10, .right = 10, .stands = 1 } }) |case| {
        for ([_]u1{ 0, 1 }) |first| {
            var p: Player = .{};
            p.does(0, hot(3, 1), case.left);
            p.does(1, hot(3, 2), case.right);
            p.settles(first, 30);
            p.settles(first +% 1, 31);
            try p.settled(32);
            try testing.expectEqual(@as(?u64, case.stands), p.set.points.hotCue(3));
        }
    }
    // a clearing stands as a setting does, and a screen's act at a deck's time does not
    var p: Player = .{};
    p.does(0, hot(0, 5), 10);
    p.does(1, hot(0, null), 11);
    try p.settled(12);
    try testing.expectEqual(@as(?u64, null), p.set.points.hotCue(0));
    try testing.expectEqual(Points.bit(.{ .hot_cue = 0 }), p.set.act(hot(0, 9), .of(.screen, 11), 12).slots);
    try testing.expectEqual(@as(?u64, null), p.set.points.hotCue(0));
    // and only what it changed is said
    try testing.expectEqual(Points.bit(.{ .hot_cue = 1 }), p.set.act(hot(1, 9), .of(.left, 13), 13).slots);
}

test "loops stored by both decks in one slot: both are kept, the later in it; with none free the earlier is not, and that is said" {
    for ([_]u1{ 0, 1 }) |first| {
        var p: Player = .{};
        p.does(0, .{ .store = named(0, 1000) }, 20);
        p.does(1, .{ .store = named(0, 2000) }, 10);
        p.settles(first, 30);
        p.settles(first +% 1, 31);
        try p.settled(32);
        try testing.expectEqual(@as(?points.Loop, .{ .in = 1000, .out = 1100 }), p.set.points.loopAt(0));
        try testing.expectEqual(@as(?points.Loop, .{ .in = 2000, .out = 2100 }), p.set.points.loopAt(1));

        var full: Player = .{};
        for (0..points.loops - 1) |i| full.does(0, .{ .store = named(@intCast(i), @intCast(5000 + 200 * i)) }, 1);
        try full.settled(2);
        const last = points.loops - 1;
        full.does(0, .{ .store = named(last, 1000) }, 10);
        full.does(1, .{ .store = named(last, 2000) }, 20);
        const queued = full.presses;
        full.settles(first, 30);
        full.settles(first +% 1, 31);
        try full.settled(32);
        try testing.expectEqual(1, full.lost);
        try testing.expectEqual(@as(?points.Loop, .{ .in = 2000, .out = 2100 }), full.set.points.loopAt(last));
        // by the one whose loop it was
        var set = full.set;
        set.points.clear(.{ .loop = last }) catch unreachable;
        var lost: ?By = null;
        for (0..2) |n| {
            var of = queued[first +% @as(u1, @intCast(n))];
            const it = of.pop().?;
            if (set.act(it.edit, it.press, 40).lost) |by| lost = by;
        }
        try testing.expectEqual(@as(?By, .left), lost);
    }
}

test "a press at the very time of one that its deck has heard of, and that stands over it, is answered" {
    var p: Player = .{};
    p.does(0, hot(0, 111), 5);
    p.settles(0, 6);
    p.hears(1);
    p.does(1, hot(0, null), 5);
    try p.settled(7);
    try testing.expectEqual(@as(?u64, 111), p.set.points.hotCue(0));
}

test "a deck whose track's file is never read to its marks has them from the set, and a loop of the file's that finds no slot is said to be the file's" {
    var file: @import("model.zig").Marks = .{};
    try file.points.set(.{ .hot_cue = 0 }, 100, length);
    for (0..points.loops) |i| try file.points.setLoop(@intCast(i), 1000 * i, 1000 * i + 100, length);
    var set: Set = .{ .frames = length };
    set.fill(&file.points);
    var deck: TrackMarks = .{ .by = .right };
    deck.take(&set.change(set.standing()));
    try testing.expectEqual(file.points, deck.marks.points);
    // stored by a deck that had not heard of them yet
    const came = set.act(.{ .store = named(0, 500_000) }, .of(.left, 1), 2);
    try testing.expectEqual(@as(?By, .file), came.lost);
}

test "the same loop stored by both decks is there once, and one cleared is cleared where it lies" {
    var p: Player = .{};
    p.does(0, .{ .store = named(0, 1000) }, 10);
    p.does(1, .{ .store = named(0, 1000) }, 11);
    try p.settled(12);
    try testing.expectEqual(1, @popCount(p.set.points.defined));

    // the left deck's goes to slot 1 under the right's later one, and the left clears it by the
    // slot it stored it in, which is the right's by then
    p = .{};
    p.does(0, .{ .store = named(0, 1000) }, 10);
    p.does(1, .{ .store = named(0, 2000) }, 11);
    p.does(0, .{ .clear = named(0, 1000) }, 12);
    try p.settled(13);
    try testing.expectEqual(@as(?points.Loop, .{ .in = 2000, .out = 2100 }), p.set.points.loopAt(0));
    try testing.expectEqual(1, @popCount(p.set.points.defined));
    // one that is gone is cleared from nowhere, and the deck that cleared it is answered
    const came = p.set.act(.{ .clear = named(0, 1000) }, .of(.left, 14), 14);
    try testing.expectEqual(Points.bit(.{ .loop = 0 }), came.slots);
    try testing.expectEqual(@as(?points.Loop, .{ .in = 2000, .out = 2100 }), p.set.points.loopAt(0));

    // a file may state one loop twice: the one cleared is the one that was named
    var file: @import("model.zig").Marks = .{};
    for ([_]u8{ 1, 4 }) |index| try file.points.setLoop(index, 1000, 1100, length);
    p = .{};
    p.set.fill(&file.points);
    for (&p.decks) |*deck| deck.fill(&file);
    p.does(0, .{ .clear = named(4, 1000) }, 15);
    try p.settled(16);
    try testing.expectEqual(Points.bit(.{ .loop = 1 }), p.set.points.defined);
}

test "a deck that loads the track later has what was changed before, over its file's marks whichever come first" {
    var file: @import("model.zig").Marks = .{};
    for (0..3) |i| try file.points.set(.{ .hot_cue = @intCast(i) }, 10 * i, length);
    try file.points.setLoop(0, 100, 200, length);
    var p: Player = .{};
    p.set.fill(&file.points);
    for (&p.decks) |*deck| deck.fill(&file);
    p.does(0, hot(1, 77), 5);
    p.does(0, hot(2, null), 6);
    p.does(0, .{ .clear = .{ .index = 0, .in = 100, .out = 200 } }, 7);
    try p.settled(8);
    const standing = p.set.change(p.set.standing());
    for ([_]bool{ true, false }) |marks_first| {
        var deck: TrackMarks = .{ .by = .right };
        // its own press since it loaded is later than all of it
        deck.edit(hot(1, 88), length, 9);
        if (marks_first) deck.fill(&file);
        deck.take(&standing);
        deck.fill(&file);
        try testing.expectEqual(@as(?u64, 0), deck.marks.points.hotCue(0));
        try testing.expectEqual(@as(?u64, 88), deck.marks.points.hotCue(1));
        try testing.expectEqual(@as(?u64, null), deck.marks.points.hotCue(2));
        try testing.expectEqual(@as(?points.Loop, null), deck.marks.points.loopAt(0));
    }
    // the file's marks that come to the program last take no slot that was changed
    var late: Set = .{ .frames = length };
    _ = late.act(hot(1, null), .of(.left, 1), 1);
    late.fill(&file.points);
    try testing.expectEqual(@as(?u64, 0), late.points.hotCue(0));
    try testing.expectEqual(@as(?u64, null), late.points.hotCue(1));
}

test "presses on both decks in any order, heard of at any time: the decks and the program end with one set, and no loop is lost or there twice" {
    for (0..2_000) |seed| {
        var prng: std.Random.DefaultPrng = .init(seed);
        const r = prng.random();
        var p: Player = .{};
        var kept: std.AutoArrayHashMapUnmanaged(u32, void) = .empty;
        defer kept.deinit(testing.allocator);
        var next: u32 = 0;
        var ns: u64 = 1;
        // a short run ends before a later press puts right what an earlier one left wrong
        for (0..r.intRangeAtMost(u32, 2, 40)) |_| {
            ns += r.uintLessThan(u64, 2);
            const deck = r.int(u1);
            const mine = &p.decks[deck].marks.points;
            switch (r.uintLessThan(u8, 6)) {
                0 => p.does(deck, hot(r.uintLessThan(u8, 2), if (r.boolean()) r.uintLessThan(u32, length) else null), ns),
                // as MEMORY does: the first slot this deck sees free. Few enough that each has one
                1 => if (p.loops() < points.loops) for (0..points.loops) |i| if (mine.loopAt(i) == null) {
                    next += 1000;
                    try kept.put(testing.allocator, next, {});
                    p.does(deck, .{ .store = named(@intCast(i), next) }, ns);
                    break;
                },
                2 => {
                    const i = r.uintLessThan(u8, 3);
                    if (mine.loopAt(i)) |there| {
                        _ = kept.swapRemove(@intCast(there.in));
                        p.does(deck, .{ .clear = named(i, @intCast(there.in)) }, ns);
                    }
                },
                3, 4 => p.settles(deck, ns),
                else => p.hears(deck),
            }
        }
        try p.settled(ns + 1);
        errdefer std.debug.print("seed {d}\n", .{seed});
        for (0..points.loops) |i| if (p.set.points.loopAt(i)) |there| try testing.expect(kept.contains(@intCast(there.in)));
        try testing.expectEqual(kept.count(), p.loops());
        try testing.expectEqual(0, p.lost);
    }
}
