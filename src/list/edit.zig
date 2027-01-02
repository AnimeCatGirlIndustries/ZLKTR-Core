//! One change to a list, and the one rule for making it: what comes twice, or late, does no
//! harm. docs/spec/profiles.md, "An edit".
const std = @import("std");
const constants = @import("../constants.zig").list;
const Uid = @import("../ids.zig").Uid;
const value = @import("value.zig");
const Entry = value.Entry;
const List = value.List;

/// What a person did to a list, or one machine asks of another. Its slices are the caller's.
pub const Edit = union(enum) {
    /// Entries put in directly behind the entry `after`, in their order, or first.
    add: struct { after: ?Uid, entries: []const Entry },
    /// Entries taken out. A clear is a removal of the entries its sender saw.
    remove: []const Uid,
    /// An entry put directly behind `after`, or first. `place` is the id of its new place, and
    /// `replaces` the one its sender last had from the list's holder.
    move: struct { entry: Uid, after: ?Uid, place: Uid, replaces: Uid },
};

pub const Error = error{
    /// It is no edit: an entry no list can hold, one uid added twice, an entry moved behind
    /// itself, more entries than a list has.
    Malformed,
    /// The entry to go behind is not in the list.
    Gone,
    /// The entries or their paths do not fit.
    Full,
};

/// Makes the edit whole or not at all, and says whether the list changed. Where it did, its
/// revision is the next, by `id`'s 64 random bits. `removed` is the holder's memory of what
/// was taken out. Nothing in the edit is a view of this list.
///
/// Each of its entries, at most `entries_most`, is looked for in the list and in `removed`, and
/// each removal closes its gap in the paths.
pub fn apply(list: *List, removed: *Seen, edit: Edit, id: Uid) Error!bool {
    const changed = switch (edit) {
        .add => |add| try addAll(list, removed, add.after, add.entries),
        .remove => |uids| if (uids.len > value.entries_most) return error.Malformed else removeAll(list, removed, uids),
        .move => |move| moved: {
            if (move.after == move.entry) return error.Malformed;
            const from = list.find(move.entry) orelse break :moved false;
            // made already, or the entry was moved since by someone else, whose place stands
            if (list.placeAt(from) != move.replaces or move.place == move.replaces) break :moved false;
            const behind = if (move.after) |uid| list.find(uid) orelse return error.Gone else null;
            list.move(from, behind, move.place);
            break :moved true;
        },
    };
    if (changed) list.revision = list.revision.after(id);
    return changed;
}

fn addAll(list: *List, removed: *const Seen, after: ?Uid, entries: []const Entry) Error!bool {
    if (entries.len > value.entries_most) return error.Malformed;
    var count: usize = 0;
    var path_bytes: usize = 0;
    for (entries, 0..) |entry, i| {
        if (!entry.valid()) return error.Malformed;
        for (entries[0..i]) |before| if (before.uid == entry.uid) return error.Malformed;
        if (list.find(entry.uid) != null or removed.has(entry.uid)) continue;
        count += 1;
        path_bytes += entry.pathBytes();
    }
    // before the rest is asked: an edit that comes twice is no error, whatever went since
    if (count == 0) return false;
    var at = if (after) |uid| (list.find(uid) orelse return error.Gone) + 1 else 0;
    if (!list.fits(count, path_bytes)) return error.Full;
    for (entries) |entry| {
        if (removed.has(entry.uid)) continue;
        if (list.find(entry.uid)) |there| {
            at = there + 1;
            continue;
        }
        list.insert(at, entry);
        at += 1;
    }
    return true;
}

fn removeAll(list: *List, removed: *Seen, uids: []const Uid) bool {
    var changed = false;
    for (uids) |uid| {
        // one not there is remembered too, so an addition of it that comes later is left
        removed.add(uid);
        list.remove(list.find(uid) orelse continue);
        changed = true;
    }
    return changed;
}

/// The last ids a holder had, in the caller's memory: entries removed from a list, or the
/// revisions of it. Past its room the oldest is forgotten.
pub const Seen = struct {
    ids: []Uid,
    count: usize = 0,
    next: usize = 0,

    pub fn has(self: *const Seen, id: Uid) bool {
        return std.mem.indexOfScalar(Uid, self.ids[0..self.count], id) != null;
    }

    pub fn add(self: *Seen, id: Uid) void {
        if (self.has(id)) return;
        self.ids[self.next] = id;
        self.next = (self.next + 1) % self.ids.len;
        self.count = @min(self.count + 1, self.ids.len);
    }
};

const testing = std.testing;
const made = @import("testing.zig");

fn uidsOf(comptime numbers: []const u64) [numbers.len]Uid {
    var uids: [numbers.len]Uid = undefined;
    for (&uids, numbers) |*uid, n| uid.* = .from(n);
    return uids;
}

const Bench = struct {
    list: *List,
    ids: [600]Uid = undefined,
    removed: Seen = undefined,
    random: std.Random.DefaultPrng = .init(3),

    fn init(self: *Bench, uids: []const u64) !void {
        self.* = .{ .list = try testing.allocator.create(List) };
        self.removed = .{ .ids = &self.ids };
        made.fill(self.list, uids);
    }
    fn deinit(self: *Bench) void {
        testing.allocator.destroy(self.list);
    }
    fn do(self: *Bench, edit: Edit) Error!bool {
        return apply(self.list, &self.removed, edit, .from(self.random.random().int(u64)));
    }
    /// The edit, with what it is to give and the order after it.
    fn expect(self: *Bench, edit: Edit, want: Error!bool, order: []const u64) !void {
        const before = self.list.revision;
        try testing.expectEqual(want, self.do(edit));
        try made.expectOrder(self.list, order);
        try testing.expectEqual(if (want catch false) before.count + 1 else before.count, self.list.revision.count);
        try testing.expectEqual(want catch false, self.list.revision.id != before.id);
    }
};

fn adding(rooms: []made.Room, entries: []Entry, first: u64) []Entry {
    for (rooms, entries, 0..) |*room, *entry, i| entry.* = made.entry(room, first + i);
    return entries;
}

test "each edit, and the same edit again" {
    var b: Bench = undefined;
    try b.init(&.{ 1, 2, 3 });
    defer b.deinit();
    var rooms: [2]made.Room = undefined;
    var entries: [2]Entry = undefined;
    const add: Edit = .{ .add = .{ .after = .from(1), .entries = adding(&rooms, &entries, 10) } };
    try b.expect(add, true, &.{ 1, 10, 11, 2, 3 });
    try b.expect(add, false, &.{ 1, 10, 11, 2, 3 });
    const move: Edit = .{ .move = .{ .entry = .from(3), .after = null, .place = .from(99), .replaces = .from(3) } };
    try b.expect(move, true, &.{ 3, 1, 10, 11, 2 });
    try b.expect(move, false, &.{ 3, 1, 10, 11, 2 });
    const remove: Edit = .{ .remove = &comptime uidsOf(&.{ 1, 10 }) };
    try b.expect(remove, true, &.{ 3, 11, 2 });
    try b.expect(remove, false, &.{ 3, 11, 2 });
    // the addition late, when what it goes behind has gone too: one is there, one was removed
    try b.expect(add, false, &.{ 3, 11, 2 });
}

test "an edit that is none, goes behind an entry that is gone, or does not fit changes nothing" {
    var b: Bench = undefined;
    try b.init(&.{ 1, 2 });
    defer b.deinit();
    var rooms: [2]made.Room = undefined;
    var entries: [2]Entry = undefined;
    const new = adding(&rooms, &entries, 10);
    try b.expect(.{ .add = .{ .after = .from(7), .entries = new } }, error.Gone, &.{ 1, 2 });
    try b.expect(.{ .move = .{ .entry = .from(1), .after = .from(7), .place = .from(50), .replaces = .from(1) } }, error.Gone, &.{ 1, 2 });
    try b.expect(.{ .move = .{ .entry = .from(1), .after = .from(1), .place = .from(50), .replaces = .from(1) } }, error.Malformed, &.{ 1, 2 });
    try b.expect(.{ .move = .{ .entry = .from(7), .after = null, .place = .from(50), .replaces = .from(1) } }, false, &.{ 1, 2 });
    new[1].uid = new[0].uid;
    try b.expect(.{ .add = .{ .after = null, .entries = new } }, error.Malformed, &.{ 1, 2 });
    new[1].uid = .from(11);
    new[1].title = "\xff";
    try b.expect(.{ .add = .{ .after = null, .entries = new } }, error.Malformed, &.{ 1, 2 });
}

test "a move made on an older place is dropped, and the place set since stands" {
    var b: Bench = undefined;
    try b.init(&.{ 1, 2, 3 });
    defer b.deinit();
    const first: Edit = .{ .move = .{ .entry = .from(3), .after = null, .place = .from(50), .replaces = .from(3) } };
    const second: Edit = .{ .move = .{ .entry = .from(3), .after = .from(1), .place = .from(51), .replaces = .from(50) } };
    const other: Edit = .{ .move = .{ .entry = .from(3), .after = .from(2), .place = .from(52), .replaces = .from(3) } };
    try b.expect(first, true, &.{ 3, 1, 2 });
    try b.expect(other, false, &.{ 3, 1, 2 });
    try b.expect(second, true, &.{ 1, 3, 2 });
    try b.expect(first, false, &.{ 1, 3, 2 });
}

test "a removal stands against an addition that comes after it, for as long as it is remembered" {
    var b: Bench = undefined;
    try b.init(&.{1});
    defer b.deinit();
    b.removed.ids = b.ids[0..2];
    var rooms: [1]made.Room = undefined;
    var entries: [1]Entry = undefined;
    const add: Edit = .{ .add = .{ .after = null, .entries = adding(&rooms, &entries, 10) } };
    try b.expect(.{ .remove = &comptime uidsOf(&.{10}) }, false, &.{1});
    try b.expect(add, false, &.{1});
    try b.expect(.{ .remove = &comptime uidsOf(&.{ 20, 21 }) }, false, &.{1});
    try b.expect(add, true, &.{ 10, 1 });
}

test "a list is full by its entries or by its paths, and an edit one over is refused whole" {
    var b: Bench = undefined;
    try b.init(&.{});
    defer b.deinit();
    for (0..value.entries_most - 1) |i| {
        var room: made.Room = undefined;
        b.list.insert(i, made.entry(&room, i + 1));
    }
    var rooms: [2]made.Room = undefined;
    var entries: [2]Entry = undefined;
    const two = adding(&rooms, &entries, 1_000);
    try testing.expectError(error.Full, b.do(.{ .add = .{ .after = null, .entries = two } }));
    try testing.expectEqual(value.entries_most - 1, b.list.count);
    try testing.expect(try b.do(.{ .add = .{ .after = null, .entries = two[0..1] } }));
    // one that is there already takes no room
    try testing.expect(!try b.do(.{ .add = .{ .after = null, .entries = two[0..1] } }));
    try testing.expectError(error.Full, b.do(.{ .add = .{ .after = null, .entries = two[1..] } }));

    b.list.init(.from(1));
    var long: [4096]u8 = @splat('a');
    var i: usize = 255;
    while (i < long.len - 1) : (i += 256) long[i] = '/';
    two[0] = made.entry(&rooms[0], 1);
    two[0].track.source.path = &long;
    for (1..constants.paths_bytes / long.len + 1) |n| {
        two[0].uid = .from(n);
        try testing.expect(try b.do(.{ .add = .{ .after = null, .entries = two[0..1] } }));
    }
    try testing.expectEqual(constants.paths_bytes, b.list.paths_len);
    try testing.expectError(error.Full, b.do(.{ .add = .{ .after = null, .entries = two[1..] } }));
}

test "any edit that was made, come again at any time after, changes nothing" {
    var b: Bench = undefined;
    try b.init(&.{ 1, 2, 3, 4, 5 });
    defer b.deinit();
    const Kept = struct { edit: Edit, rooms: [3]made.Room, entries: [3]Entry, uids: [3]Uid };
    const kept = try testing.allocator.alloc(Kept, 400);
    defer testing.allocator.free(kept);
    const r = b.random.random();
    var next: u64 = 100;
    for (kept, 0..) |*k, i| {
        const any: ?usize = if (b.list.count == 0) null else r.uintLessThan(usize, b.list.count);
        const after: ?Uid = if (any == null or r.boolean()) null else b.list.uidAt(r.uintLessThan(usize, b.list.count));
        switch (r.uintLessThan(u8, 3)) {
            0 => {
                const n = r.intRangeAtMost(usize, 1, 3);
                k.edit = .{ .add = .{ .after = after, .entries = adding(k.rooms[0..n], k.entries[0..n], next) } };
                next += n;
            },
            1 => {
                const n = @min(b.list.count, r.intRangeAtMost(usize, 1, 3));
                for (k.uids[0..n]) |*uid| uid.* = b.list.uidAt(r.uintLessThan(usize, b.list.count));
                k.edit = .{ .remove = k.uids[0..n] };
            },
            else => {
                const from = any orelse 0;
                const uid: Uid = if (any != null) b.list.uidAt(from) else .from(1);
                k.edit = .{ .move = .{
                    .entry = uid,
                    .after = if (after == uid) null else after,
                    .place = .from(next),
                    .replaces = if (any != null) b.list.placeAt(from) else .from(1),
                } };
                next += 1;
            },
        }
        _ = try b.do(k.edit);
        for (0..3) |_| {
            const before = b.list.revision;
            try testing.expect(!try b.do(kept[r.uintAtMost(usize, i)].edit));
            try testing.expectEqual(before, b.list.revision);
        }
    }
}

test "two edits of one list, in both orders, and each again: the second time changes nothing" {
    const four = [_]Edit{
        .{ .add = .{ .after = .from(2), .entries = &.{} } },
        .{ .remove = &comptime uidsOf(&.{ 2, 3 }) },
        .{ .move = .{ .entry = .from(1), .after = .from(3), .place = .from(50), .replaces = .from(1) } },
        .{ .remove = &comptime uidsOf(&.{ 1, 2, 3, 4 }) },
    };
    var rooms: [2]made.Room = undefined;
    var entries: [2]Entry = undefined;
    for (0..four.len) |x| for (0..four.len) |y| {
        var b: Bench = undefined;
        try b.init(&.{ 1, 2, 3, 4 });
        defer b.deinit();
        var pair = [_]Edit{ four[x], four[y] };
        for (&pair, 0..) |*edit, i| if (edit.* == .add) {
            edit.add.entries = adding(rooms[i..][0..1], entries[i..][0..1], 10 + i);
        };
        // one that goes behind an entry the other took out is refused, and is no edit that was made
        var was_made: [2]bool = undefined;
        for (pair, &was_made) |edit, *is| is.* = if (b.do(edit)) |_| true else |_| false;
        const after = b.list.revision;
        for ([_]usize{ 0, 1, 1, 0 }) |i| if (was_made[i]) try testing.expect(!try b.do(pair[i]));
        try testing.expectEqual(after, b.list.revision);
    };
}

test "a removal of more entries than a list has is none, and nothing is forgotten for it" {
    var b: Bench = undefined;
    try b.init(&.{1});
    defer b.deinit();
    const many: [value.entries_most + 1]Uid = @splat(.from(1));
    try b.expect(.{ .remove = &many }, error.Malformed, &.{1});
    try testing.expectEqual(0, b.removed.count);
}
