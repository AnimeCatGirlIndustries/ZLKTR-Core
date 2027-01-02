//! Where a deck is in a list that changes under it. docs/spec/profiles.md, "A list that
//! changes under a deck or a screen".
const std = @import("std");
const Uid = @import("../ids.zig").Uid;
const value = @import("value.zig");
const List = value.List;

/// A list's uids in play order: what a deck keeps of a list to find its place in the next.
pub const Order = struct {
    count: u16 = 0,
    uids: [value.entries_most]Uid = undefined,

    pub fn take(self: *Order, list: *const List) void {
        self.count = list.count;
        for (self.uids[0..list.count], 0..) |*uid, i| uid.* = list.uidAt(i);
    }

    fn find(self: *const Order, uid: Uid) ?usize {
        return std.mem.indexOfScalar(Uid, self.uids[0..self.count], uid);
    }
};

pub const Place = union(enum) {
    /// At an entry, wherever it stands.
    on: Uid,
    /// Where the entry `gone` was: between two that stand together, or at an end.
    between: struct { gone: Uid, before: ?Uid, after: ?Uid },

    /// The entry to play next, and the one before, in the list the place was last followed to.
    pub fn next(self: Place, list: *const List) ?Uid {
        switch (self) {
            .on => |uid| {
                const i = (list.find(uid) orelse return null) + 1;
                return if (i == list.count) null else list.uidAt(i);
            },
            .between => |gap| return gap.after,
        }
    }
    pub fn previous(self: Place, list: *const List) ?Uid {
        switch (self) {
            .on => |uid| {
                const i = list.find(uid) orelse return null;
                return if (i == 0) null else list.uidAt(i - 1);
            },
            .between => |gap| return gap.before,
        }
    }

    /// The place in `list`, where it was this one in the list whose order was `was`: the entry's
    /// own, when the list has it, or has it again. While it is gone it is where the fewest entries
    /// change sides: the fewest that stood before it are now behind, and the fewest that followed
    /// are now before. Of several such, the first, so that what is put in there is next. Each entry
    /// of `list` is looked for once in `was`: at most `entries_most` squared comparisons, which is
    /// not for an audio turn. An entry that neither list has puts the place behind the last one
    /// that `was` had.
    pub fn follow(self: Place, was: *const Order, list: *const List) Place {
        const entry, const followed = switch (self) {
            .on => |uid| .{ uid, uid },
            .between => |gap| .{ gap.gone, gap.after },
        };
        if (list.find(entry) != null) return .{ .on = entry };
        const from = if (followed) |uid| was.find(uid) orelse was.count else was.count;
        var at: usize = 0;
        // against a place at the start: how many more, or fewer, have changed sides
        var changed: i32 = 0;
        var fewest: i32 = 0;
        for (0..list.count) |i| {
            const stood = was.find(list.uidAt(i)) orelse continue;
            changed += if (stood < from) -1 else 1;
            if (changed < fewest) {
                fewest = changed;
                at = i + 1;
            }
        }
        return .{ .between = .{
            .gone = entry,
            .before = if (at == 0) null else list.uidAt(at - 1),
            .after = if (at == list.count) null else list.uidAt(at),
        } };
    }
};

const testing = std.testing;
const made = @import("testing.zig");

fn of(n: ?u64) ?Uid {
    return .from(n orelse return null);
}

test "a deck's place goes with its entry, and stands between its neighbours once that is gone" {
    const list = try testing.allocator.create(List);
    defer testing.allocator.destroy(list);
    made.fill(list, &.{ 1, 2, 3, 4, 5 });
    var place: Place = .{ .on = .from(3) };
    const Step = struct { list: []const u64, previous: ?u64, next: ?u64 };
    for ([_]Step{
        // moved: the deck goes with it
        .{ .list = &.{ 3, 1, 2, 4, 5 }, .previous = null, .next = 1 },
        .{ .list = &.{ 1, 2, 3, 4, 5 }, .previous = 2, .next = 4 },
        // removed
        .{ .list = &.{ 1, 2, 4, 5 }, .previous = 2, .next = 4 },
        // its neighbours too
        .{ .list = &.{ 1, 2, 5 }, .previous = 2, .next = 5 },
        // what a person puts there is next
        .{ .list = &.{ 1, 2, 9, 5 }, .previous = 2, .next = 9 },
        .{ .list = &.{ 1, 2, 8, 9, 5 }, .previous = 2, .next = 8 },
        // and not what they put in before, or further on
        .{ .list = &.{ 7, 1, 2, 8, 6, 9, 5 }, .previous = 2, .next = 8 },
        // none that followed is left
        .{ .list = &.{ 7, 1, 2 }, .previous = 2, .next = null },
        .{ .list = &.{ 11, 7, 1, 2 }, .previous = 2, .next = null },
        .{ .list = &.{ 11, 7, 1, 2, 13 }, .previous = 2, .next = 13 },
        // nor any before, and then none at all
        .{ .list = &.{13}, .previous = null, .next = 13 },
        .{ .list = &.{ 14, 13 }, .previous = null, .next = 14 },
        .{ .list = &.{}, .previous = null, .next = null },
        .{ .list = &.{ 15, 16 }, .previous = null, .next = 15 },
    }) |step| {
        var was: Order = .{};
        was.take(list);
        made.fill(list, step.list);
        place = place.follow(&was, list);
        try testing.expectEqual(of(step.previous), place.previous(list));
        try testing.expectEqual(of(step.next), place.next(list));
    }
}

test "entries moved past a deck's place leave it where it is, whichever way they go" {
    const list = try testing.allocator.create(List);
    defer testing.allocator.destroy(list);
    const Case = struct { list: []const u64, previous: ?u64, next: ?u64 };
    for ([_]Case{
        // the next moved up, which is no reason to go back there
        .{ .list = &.{ 5, 1, 2, 3, 6 }, .previous = 3, .next = 6 },
        .{ .list = &.{ 1, 5, 2, 3, 6 }, .previous = 3, .next = 6 },
        // the previous moved down, which leaves out none of those to come
        .{ .list = &.{ 1, 2, 5, 6, 3 }, .previous = 2, .next = 5 },
        .{ .list = &.{ 3, 1, 2, 5, 6 }, .previous = 2, .next = 5 },
        // of two that changed places there is no telling which moved: none is left out
        .{ .list = &.{ 1, 2, 5, 3, 6 }, .previous = 2, .next = 5 },
        // the two sides changed
        .{ .list = &.{ 5, 6, 1, 2, 3 }, .previous = 3, .next = null },
    }) |case| {
        made.fill(list, &.{ 1, 2, 3, 4, 5, 6 });
        var was: Order = .{};
        was.take(list);
        made.fill(list, case.list);
        const place = (Place{ .on = .from(4) }).follow(&was, list);
        try testing.expectEqual(of(case.previous), place.previous(list));
        try testing.expectEqual(of(case.next), place.next(list));
    }
}

test "a removed entry that is back in the list has its deck again, and the same track under another uid is next" {
    const list = try testing.allocator.create(List);
    defer testing.allocator.destroy(list);
    const Case = struct { list: []const u64, previous: ?u64, next: ?u64 };
    for ([_]Case{
        .{ .list = &.{ 1, 2, 3, 4, 5 }, .previous = 2, .next = 4 },
        .{ .list = &.{ 3, 1, 2, 4, 5 }, .previous = null, .next = 1 },
        .{ .list = &.{ 1, 2, 6, 4, 5 }, .previous = 2, .next = 6 },
    }) |case| {
        made.fill(list, &.{ 1, 2, 3, 4, 5 });
        var place: Place = .{ .on = .from(3) };
        // gone, the one behind it after that, and then the case
        for ([_][]const u64{ &.{ 1, 2, 4, 5 }, &.{ 1, 2, 5 }, case.list }) |uids| {
            var was: Order = .{};
            was.take(list);
            made.fill(list, uids);
            place = place.follow(&was, list);
        }
        try testing.expectEqual(of(case.previous), place.previous(list));
        try testing.expectEqual(of(case.next), place.next(list));
    }
}

test "a place among entries that are new, and one of an entry that no list had" {
    const list = try testing.allocator.create(List);
    defer testing.allocator.destroy(list);
    made.fill(list, &.{ 1, 2, 3 });
    var was: Order = .{};
    was.take(list);
    // more are put in before than stood there
    made.fill(list, &.{ 8, 7, 1, 3 });
    var place = (Place{ .on = .from(2) }).follow(&was, list);
    try testing.expectEqual(of(1), place.previous(list));
    try testing.expectEqual(of(3), place.next(list));
    // right behind the first
    made.fill(list, &.{ 1, 3 });
    place = (Place{ .on = .from(2) }).follow(&was, list);
    try testing.expectEqual(of(1), place.previous(list));
    try testing.expectEqual(of(3), place.next(list));
    made.fill(list, &.{ 1, 2, 3, 9 });
    place = (Place{ .on = .from(6) }).follow(&was, list);
    try testing.expectEqual(of(3), place.previous(list));
    try testing.expectEqual(of(9), place.next(list));
}

test "a place at each end of a list has nothing beyond it" {
    const list = try testing.allocator.create(List);
    defer testing.allocator.destroy(list);
    made.fill(list, &.{ 1, 2 });
    try testing.expectEqual(null, (Place{ .on = .from(1) }).previous(list));
    try testing.expectEqual(null, (Place{ .on = .from(2) }).next(list));
}
