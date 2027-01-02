//! A list that two machines change: what it had when it was last taken from its primary, so
//! that what was changed here since is known, put on top of the primary's, and sent to it.
//! docs/spec/profiles.md, "A tied profile".
const std = @import("std");
const Uid = @import("../ids.zig").Uid;
const value = @import("value.zig");
const edits = @import("edit.zig");
const Edit = edits.Edit;
const Entry = value.Entry;
const List = value.List;
const Revision = value.Revision;

/// An entry, and the id of where it stood.
pub const Mark = struct { uid: Uid, place: Uid };

/// Marks of a list's entries, no uid twice.
pub const Marks = struct {
    count: u16 = 0,
    of: [value.entries_most]Mark = undefined,

    pub fn slice(self: *const Marks) []const Mark {
        return self.of[0..self.count];
    }

    fn find(self: *const Marks, uid: Uid) ?usize {
        for (self.slice(), 0..) |mark, i| if (mark.uid == uid) return i;
        return null;
    }

    /// The id of where the entry stood, when it is among them.
    pub fn place(self: *const Marks, uid: Uid) ?Uid {
        return if (self.find(uid)) |i| self.of[i].place else null;
    }

    /// Adds the mark, or puts it in place of the entry's one. False when there is no room.
    pub fn set(self: *Marks, mark: Mark) bool {
        if (self.find(mark.uid)) |i| {
            self.of[i] = mark;
            return true;
        }
        if (self.count == self.of.len) return false;
        self.of[self.count] = mark;
        self.count += 1;
        return true;
    }

    fn remove(self: *Marks, uid: Uid) void {
        const i = self.find(uid) orelse return;
        self.count -= 1;
        self.of[i] = self.of[self.count];
    }
};

/// What is kept beside a list that has a primary elsewhere. About 16 KiB. One thread has it.
pub const Tie = struct {
    /// The primary's revision that the list was last taken at.
    revision: Revision = .{},
    /// The primary's entries then, and what it has answered for since.
    taken: Marks = .{},
    /// Of the edit that was sent and is not answered: what it added, moved or removed.
    sent: Marks = .{},
    sent_is: enum { put, removed } = .put,

    /// As the primary's list stands, with nothing changed here and nothing sent.
    pub fn take(self: *Tie, primary: *const List) void {
        self.sent.count = 0;
        self.takeMarks(primary);
    }

    fn takeMarks(self: *Tie, primary: *const List) void {
        self.revision = primary.revision;
        self.taken.count = primary.count;
        for (self.taken.of[0..primary.count], 0..) |*mark, i| mark.* = .{ .uid = primary.uidAt(i), .place = primary.placeAt(i) };
    }

    /// The next edit the primary is owed for what `mine` has changed, or null when it is owed
    /// none. What is removed goes first, for the room it gives; then the list in its order, so
    /// that what an entry goes behind is there and in its place. Its slices are views of
    /// `mine` and of `room`.
    ///
    /// Not to be asked while an edit is on its way, not even to see whether anything waits.
    /// After an answer that was lost, or a refusal, the list is read and `putOnTop` comes first.
    pub fn owed(self: *const Tie, mine: *const List, room: *Room) ?Edit {
        std.debug.assert(self.sent.count == 0);
        var n: usize = 0;
        for (self.taken.slice()) |mark| {
            if (mine.find(mark.uid) != null) continue;
            room.uids[n] = mark.uid;
            n += 1;
        }
        if (n != 0) return .{ .remove = room.uids[0..n] };
        for (0..mine.count) |i| {
            const after: ?Uid = if (i == 0) null else mine.uidAt(i - 1);
            const replaces = self.taken.place(mine.uidAt(i)) orelse {
                while (i + n < mine.count and self.taken.find(mine.uidAt(i + n)) == null) : (n += 1) room.entries[n] = mine.at(i + n);
                return .{ .add = .{ .after = after, .entries = room.entries[0..n] } };
            };
            if (replaces == mine.placeAt(i)) continue;
            return .{ .move = .{ .entry = mine.uidAt(i), .after = after, .place = mine.placeAt(i), .replaces = replaces } };
        }
        return null;
    }

    /// Keeps what is about to be sent, in place of what was sent before.
    pub fn sending(self: *Tie, edit: Edit) void {
        self.sent.count = 0;
        self.sent_is = if (edit == .remove) .removed else .put;
        // an edit has no more entries than a list
        switch (edit) {
            .add => |add| for (add.entries) |entry| {
                _ = self.sent.set(.{ .uid = entry.uid, .place = entry.place });
            },
            .move => |move| _ = self.sent.set(.{ .uid = move.entry, .place = move.place }),
            .remove => |uids| for (uids) |uid| {
                _ = self.sent.set(.{ .uid = uid, .place = uid });
            },
        }
    }

    /// The primary has made the edit that was sent, or found it made. It may have left a part,
    /// as an entry that was removed there since, and its list then need not have moved: so once
    /// nothing more is owed, and something was sent, the list is read and put on top once more.
    pub fn answered(self: *Tie) void {
        for (self.sent.slice()) |mark| switch (self.sent_is) {
            // no more than the list had when it was sent, as its removals were answered first
            .put => _ = self.taken.set(mark),
            .removed => self.taken.remove(mark.uid),
        };
        self.sent.count = 0;
    }

    /// Puts what `mine` has changed on top of `primary`, a copy of the list as its primary has
    /// it: the copy is then the list to show and to keep here, and this is what was last taken.
    /// The entries that do not fit are left out, and their uids given, a view of `room`.
    ///
    /// No edit was on its way at any time from the read of `primary` to this: one that was sent
    /// is answered, or its link is over and it is made no more. Only for a primary that knows
    /// the revision last taken; else `join`.
    ///
    /// The primary's own list is changed by `edits.apply` alone, which knows what was removed
    /// from it: what comes of this is never taken for it.
    ///
    /// Each entry of either list is looked for a few times in the other and in `taken`, each a
    /// walk of at most `entries_most` uids, and each removal closes its gap in the paths.
    pub fn putOnTop(self: *Tie, primary: *List, mine: *const List, id: Uid, room: *Room) []const Uid {
        // an answer that was lost: what the primary shows of the edit was made
        for (self.sent.slice()) |mark| {
            const at = primary.find(mark.uid) orelse continue;
            if (self.taken.place(mark.uid) == null or primary.placeAt(at) == mark.place) _ = self.taken.set(mark);
        }
        self.sent.count = 0;
        const before = &room.marks;
        before.* = self.taken;
        self.takeMarks(primary);

        var changed = false;
        for (before.slice()) |mark| {
            if (mine.find(mark.uid) != null) continue;
            primary.remove(primary.find(mark.uid) orelse continue);
            changed = true;
        }
        var refusals: usize = 0;
        // the nearest entry before this one in `mine` that the result has
        var behind: ?Uid = null;
        for (0..mine.count) |i| {
            const uid = mine.uidAt(i);
            const was = before.place(uid);
            if (primary.find(uid)) |at| {
                if (was != null and was.? != mine.placeAt(i) and was.? == primary.placeAt(at)) {
                    primary.move(at, if (behind) |b| primary.find(b).? else null, mine.placeAt(i));
                    changed = true;
                }
            } else {
                // removed there
                if (was != null) continue;
                const entry = mine.at(i);
                if (!primary.fits(1, entry.pathBytes())) {
                    room.uids[refusals] = uid;
                    refusals += 1;
                    continue;
                }
                primary.insert(if (behind) |b| primary.find(b).? + 1 else 0, entry);
                changed = true;
            }
            behind = uid;
        }
        if (changed) primary.revision = primary.revision.after(id);
        return room.uids[0..refusals];
    }

    /// The two lists put together where there is no telling what was changed in which: the
    /// primary's in its order, and each entry it lacks behind the one it follows in `mine`.
    pub fn join(self: *Tie, primary: *List, mine: *const List, id: Uid, room: *Room) []const Uid {
        self.taken.count = 0;
        self.sent.count = 0;
        return self.putOnTop(primary, mine, id, room);
    }
};

/// What `owed` makes its edit in, and `putOnTop` works in. About 106 KiB: its owner's, and not
/// on a stack. What either gave is gone when the other is called.
pub const Room = struct { entries: [value.entries_most]Entry, uids: [value.entries_most]Uid, marks: Marks };

const testing = std.testing;
const made = @import("testing.zig");

/// A desktop's list and a player's copy of it, and what goes between them.
const Two = struct {
    desktop: List,
    player: List,
    other: List,
    tie: Tie,
    room: Room,
    ids: [2][4096]Uid,
    removed: [2]edits.Seen,
    random: std.Random.DefaultPrng,
    next: u64,

    fn create(uids: []const u64) !*Two {
        const t = try testing.allocator.create(Two);
        made.fill(&t.desktop, uids);
        t.player.copyFrom(&t.desktop);
        t.tie = .{};
        t.tie.take(&t.desktop);
        for (&t.removed, &t.ids) |*removed, *ids| removed.* = .{ .ids = ids };
        t.random = .init(5);
        t.next = 1_000;
        return t;
    }

    fn fresh(t: *Two) Uid {
        t.next += 1;
        return .from(t.next);
    }
    fn at(t: *Two, which: enum { desktop, player }, edit: Edit) !void {
        const list = if (which == .desktop) &t.desktop else &t.player;
        try testing.expect(try edits.apply(list, &t.removed[@backingInt(which)], edit, t.fresh()));
    }
    fn add(t: *Two, which: anytype, n: u64, after: ?u64) !void {
        var room: made.Room = undefined;
        try t.at(which, .{ .add = .{ .after = of(after), .entries = &.{made.entry(&room, n)} } });
    }
    fn remove(t: *Two, which: anytype, n: u64) !void {
        try t.at(which, .{ .remove = &.{.from(n)} });
    }
    fn move(t: *Two, which: anytype, n: u64, after: ?u64) !void {
        const list = if (which == .desktop) &t.desktop else &t.player;
        try t.at(which, .{ .move = .{ .entry = .from(n), .after = of(after), .place = t.fresh(), .replaces = list.placeAt(list.find(.from(n)).?) } });
    }

    /// The player reads the desktop's list and puts its own changes on top.
    fn read(t: *Two) []const Uid {
        t.other.copyFrom(&t.desktop);
        const refused = t.tie.putOnTop(&t.other, &t.player, t.fresh(), &t.room);
        t.player.copyFrom(&t.other);
        return refused;
    }
    /// The next edit owed, made at the desktop or lost, and its answer heard or lost. False
    /// when none is owed or the desktop refused it.
    fn send(t: *Two, arrives: bool, heard: bool) bool {
        const edit = t.tie.owed(&t.player, &t.room) orelse return false;
        t.tie.sending(edit);
        if (arrives) _ = edits.apply(&t.desktop, &t.removed[0], edit, t.fresh()) catch return false;
        if (arrives and heard) t.tie.answered();
        return true;
    }
    /// Read, everything owed sent, and read once more: what the desktop left of an edit it knows
    /// only so.
    fn settle(t: *Two) !void {
        _ = t.read();
        // the removals are one edit, and each of the others makes an entry or more no longer owed
        for (0..1 + value.entries_most) |_| {
            if (!t.send(true, true)) break;
        } else return error.OwedForEver;
        _ = t.read();
        try made.expectEqual(&t.desktop, &t.player);
        // and a list read again is the one that is there
        try testing.expectEqual(0, t.read().len);
        try made.expectEqual(&t.desktop, &t.player);
        try testing.expectEqual(t.desktop.revision, t.player.revision);
        try testing.expectEqual(null, t.tie.owed(&t.player, &t.room));
    }
    fn expect(t: *Two, order: []const u64) !void {
        try t.settle();
        try made.expectOrder(&t.desktop, order);
    }
};

fn of(n: ?u64) ?Uid {
    return .from(n orelse return null);
}

test "both sides changed: each row of the table" {
    var t = try Two.create(&.{ 1, 2, 3, 4 });
    defer testing.allocator.destroy(t);
    // different entries: both stand
    try t.add(.desktop, 10, 1);
    try t.add(.player, 11, 3);
    try t.expect(&.{ 1, 10, 2, 3, 11, 4 });
    // removed on one side, moved on the other, each way: removed
    try t.remove(.desktop, 10);
    try t.move(.player, 10, null);
    try t.remove(.player, 11);
    try t.move(.desktop, 11, null);
    try t.expect(&.{ 1, 2, 3, 4 });
    // moved on both: the desktop's place
    try t.move(.desktop, 4, null);
    try t.move(.player, 4, 1);
    try t.expect(&.{ 4, 1, 2, 3 });
    // an addition and a move after an entry that is gone: after the nearest before it that is there
    try t.remove(.desktop, 2);
    try t.remove(.desktop, 1);
    try t.add(.player, 20, 2);
    try t.move(.player, 3, 2);
    try t.expect(&.{ 4, 3, 20 });
    // and to the start where there is none
    try t.add(.player, 21, 4);
    try t.remove(.desktop, 4);
    try t.expect(&.{ 21, 3, 20 });
    // removed on both
    try t.remove(.desktop, 3);
    try t.remove(.player, 3);
    try t.expect(&.{ 21, 20 });
}

test "an answer that was lost: the last act stands, and nothing comes back" {
    var t = try Two.create(&.{ 1, 2, 3 });
    defer testing.allocator.destroy(t);
    // an addition, then removed at the desktop
    try t.add(.player, 10, 1);
    try testing.expect(t.send(true, false));
    try t.remove(.desktop, 10);
    try t.expect(&.{ 1, 2, 3 });
    // an addition, then removed at the player
    try t.add(.player, 11, 1);
    try testing.expect(t.send(true, false));
    try t.remove(.player, 11);
    try t.expect(&.{ 1, 2, 3 });
    // a move, then moved again at the player
    try t.move(.player, 3, null);
    try testing.expect(t.send(true, false));
    try t.move(.player, 3, 1);
    try t.expect(&.{ 1, 3, 2 });
    // a move, then moved at the desktop
    try t.move(.player, 2, null);
    try testing.expect(t.send(true, false));
    try t.move(.desktop, 2, 1);
    try t.expect(&.{ 1, 2, 3 });
    // one that never arrived is sent again
    try t.add(.player, 12, 3);
    try testing.expect(t.send(false, false));
    try t.expect(&.{ 1, 2, 3, 12 });
    // so is a move
    try t.move(.player, 12, null);
    try testing.expect(t.send(false, false));
    try t.expect(&.{ 12, 1, 2, 3 });
    try t.move(.player, 12, 3);
    try t.expect(&.{ 1, 2, 3, 12 });
    // an addition, moved at the desktop, then removed at the player
    try t.add(.player, 14, 12);
    try testing.expect(t.send(true, false));
    try t.move(.desktop, 14, null);
    try t.remove(.player, 14);
    try t.expect(&.{ 1, 2, 3, 12 });
    // past what the desktop remembers the entry is back, and nothing else differs
    try t.add(.player, 13, 12);
    try testing.expect(t.send(true, false));
    try t.remove(.desktop, 13);
    t.removed[0].count = 0;
    t.removed[0].next = 0;
    try t.expect(&.{ 1, 2, 3, 12, 13 });
}

test "what does not fit is left out, each entry by itself, and said" {
    var t = try Two.create(&.{1});
    defer testing.allocator.destroy(t);
    for (1..value.entries_most - 1) |i| try t.add(.desktop, 1_000_000 + i, null);
    for (0..3) |i| try t.add(.player, 2_000_000 + i, null);
    const refused = t.read();
    try testing.expectEqual(value.entries_most, t.player.count);
    // they stand in the player's order, last added first
    try testing.expectEqualSlices(Uid, &.{ .from(2_000_001), .from(2_000_000) }, refused);
    try testing.expectEqual(Uid.from(2_000_002), t.player.uidAt(0));
    try t.settle();
}

test "two lists joined by their uids: the primary's order, and each entry it lacks behind the one it followed" {
    var t = try Two.create(&.{ 1, 2, 3, 4 });
    defer testing.allocator.destroy(t);
    made.fill(&t.desktop, &.{ 4, 2, 7 });
    t.other.copyFrom(&t.desktop);
    _ = t.tie.join(&t.other, &t.player, .from(1), &t.room);
    try made.expectOrder(&t.other, &.{ 1, 4, 2, 3, 7 });
}

test "two machines at any edits, with answers and edits lost: they end alike, and what one side alone changed stands" {
    var t = try Two.create(&.{ 1, 2, 3, 4, 5, 6 });
    defer testing.allocator.destroy(t);
    const r = t.random.random();
    var n: u64 = 5_000_000;
    for (0..1_500) |_| {
        const one_sided = r.boolean();
        for (0..r.uintLessThan(usize, 5)) |_| {
            const player = one_sided or r.boolean();
            const list = if (player) &t.player else &t.desktop;
            const any: ?u64 = if (list.count == 0) null else list.uidAt(r.uintLessThan(usize, list.count)).value();
            const after: ?u64 = if (list.count == 0 or r.uintLessThan(u8, 4) == 0) null else list.uidAt(r.uintLessThan(usize, list.count)).value();
            n += 1;
            const act = if (list.count > 30) 2 else r.uintLessThan(u8, 3);
            switch (player) {
                inline else => |is| {
                    const which = if (is) .player else .desktop;
                    if (act == 0 or any == null) try t.add(which, n, after) else if (act == 1 and any != after) try t.move(which, any.?, after) else try t.remove(which, any.?);
                },
            }
        }
        if (one_sided and t.tie.sent.count == 0) {
            // with nothing changed at the desktop the player's list is the one that stands
            t.other.copyFrom(&t.player);
            try t.settle();
            try made.expectEqual(&t.other, &t.player);
            continue;
        }
        _ = t.read();
        for (0..r.uintLessThan(usize, 3)) |_| {
            const heard = r.boolean();
            if (!t.send(heard or r.boolean(), heard)) break;
            if (!heard) break;
        }
        if (r.boolean()) try t.settle();
    }
}

test "an edit that is refused: the list is read and put on top again, and what is left is owed" {
    var t = try Two.create(&.{ 1, 2, 3 });
    defer testing.allocator.destroy(t);
    try t.add(.player, 10, 1);
    try testing.expect(t.send(true, false));
    try t.remove(.desktop, 10);
    try t.move(.player, 3, 10);
    _ = t.read();
    // the addition changes nothing, as its entry was removed there, and the move goes behind it
    try testing.expect(t.send(true, true));
    try testing.expectEqual(Uid.from(10), t.tie.owed(&t.player, &t.room).?.move.after);
    try testing.expect(!t.send(true, true));
    try t.expect(&.{ 1, 3, 2 });
}

test "a list at its most: what is answered there is still known" {
    var t = try Two.create(&.{1});
    defer testing.allocator.destroy(t);
    for (1..value.entries_most) |i| try t.add(.desktop, 1_000_000 + i, null);
    _ = t.read();
    for ([_]bool{ true, false }, 1_000_001.., 2_000_001..) |heard, old, new| {
        try t.remove(.player, old);
        try testing.expect(t.send(true, true));
        try t.add(.player, new, 1);
        try testing.expect(t.send(true, heard));
        try testing.expectEqual(value.entries_most, t.desktop.count);
        try t.remove(.player, new);
        try t.settle();
        try testing.expectEqual(value.entries_most - 1, t.desktop.count);
        try t.add(.desktop, 3_000_000 + new, null);
        _ = t.read();
    }
}

test "what is owed goes in an order the primary can take: removals, then the list from its start" {
    var t = try Two.create(&.{ 1, 2, 3, 4 });
    defer testing.allocator.destroy(t);
    try t.move(.player, 4, null);
    try t.add(.player, 10, 4);
    try t.add(.player, 11, 10);
    try t.add(.player, 12, 3);
    try t.remove(.player, 2);
    const mine = &t.player;
    try testing.expectEqualSlices(Uid, &.{.from(2)}, t.tie.owed(mine, &t.room).?.remove);
    try testing.expect(t.send(true, true));
    const move = t.tie.owed(mine, &t.room).?.move;
    try testing.expectEqual(Uid.from(4), move.entry);
    try testing.expectEqual(null, move.after);
    try testing.expectEqual(Uid.from(4), move.replaces);
    try testing.expect(t.send(true, true));
    // what stands together goes together
    const add = t.tie.owed(mine, &t.room).?.add;
    try testing.expectEqual(Uid.from(4), add.after);
    try testing.expectEqual(2, add.entries.len);
    try testing.expectEqual(Uid.from(11), add.entries[1].uid);
    try testing.expect(t.send(true, true));
    try testing.expectEqual(Uid.from(3), t.tie.owed(mine, &t.room).?.add.after);
    try testing.expect(t.send(true, true));
    try t.expect(&.{ 4, 10, 11, 1, 3, 12 });
}

test "what was changed here moves the revision, and nothing else does" {
    var t = try Two.create(&.{ 1, 2 });
    defer testing.allocator.destroy(t);
    _ = t.read();
    try testing.expectEqual(t.desktop.revision, t.player.revision);
    try t.add(.player, 10, 1);
    _ = t.read();
    try testing.expectEqual(t.desktop.revision.count + 1, t.player.revision.count);
    try testing.expectEqual(t.desktop.revision, t.tie.revision);
}

test "what does not fit by its paths is left out, and a shorter one after it is not" {
    var t = try Two.create(&.{1});
    defer testing.allocator.destroy(t);
    var long: [4096]u8 = @splat('a');
    var i: usize = 255;
    while (i < long.len - 1) : (i += 256) long[i] = '/';
    var room: made.Room = undefined;
    var entry = made.entry(&room, 1);
    entry.track.source.path = &long;
    for (0..15) |n| {
        entry.uid = .from(100 + n);
        try t.at(.desktop, .{ .add = .{ .after = null, .entries = &.{entry} } });
    }
    entry.uid = .from(200);
    try t.at(.player, .{ .add = .{ .after = null, .entries = &.{entry} } });
    try t.add(.player, 201, 200);
    try testing.expectEqualSlices(Uid, &.{.from(200)}, t.read());
    try testing.expectEqual(Uid.from(201), t.player.uidAt(0));
    try t.settle();
}
