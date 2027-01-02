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

    fn slice(self: *const Order) []const Uid {
        return self.uids[0..self.count];
    }
};

pub const Place = union(enum) {
    /// At an entry, wherever it stands.
    on: Uid,
    /// Where an entry was that is gone: between the last that stood before it and the first
    /// that followed it, of those still there. Once none that followed is, what stands right
    /// behind the last before it is next.
    between: struct { before: ?Uid, after: ?Uid },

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

    /// The place in `list`, where it was this one in the list whose order was `was`.
    pub fn follow(self: Place, was: *const Order, list: *const List) Place {
        const before, const after = switch (self) {
            .on => |uid| if (list.find(uid) != null) return self else .{ uid, uid },
            .between => |gap| .{ gap.before, gap.after },
        };
        const last = still(was, list, before, .back);
        return .{ .between = .{ .before = last, .after = still(was, list, after, .on) orelse behind(list, last) } };
    }

    /// The entry right behind `last`, or the list's first.
    fn behind(list: *const List, last: ?Uid) ?Uid {
        const i = if (last) |uid| list.find(uid).? + 1 else 0;
        return if (i == list.count) null else list.uidAt(i);
    }

    /// `from`, or the nearest to it that way in the old order, that `list` has.
    fn still(was: *const Order, list: *const List, from: ?Uid, way: enum { back, on }) ?Uid {
        var i = std.mem.indexOfScalar(Uid, was.slice(), from orelse return null) orelse return null;
        while (true) {
            if (list.find(was.uids[i]) != null) return was.uids[i];
            if (i == (if (way == .back) 0 else was.count - 1)) return null;
            if (way == .back) i -= 1 else i += 1;
        }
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
        // its neighbours too, one after the other and both at once
        .{ .list = &.{ 1, 2, 5 }, .previous = 2, .next = 5 },
        // one put between is not the next: the first that followed is
        .{ .list = &.{ 1, 2, 9, 5 }, .previous = 2, .next = 5 },
        // none that followed is left: what stands right behind is, and stays so
        .{ .list = &.{ 1, 9 }, .previous = 1, .next = 9 },
        .{ .list = &.{ 1, 11, 9, 10 }, .previous = 1, .next = 9 },
        // nothing stands behind, and what is put in before is not next
        .{ .list = &.{ 11, 1 }, .previous = 1, .next = null },
        .{ .list = &.{ 12, 11, 1 }, .previous = 1, .next = null },
        .{ .list = &.{ 12, 11, 1, 13 }, .previous = 1, .next = 13 },
        // those before go too, and then all
        .{ .list = &.{ 12, 11, 13 }, .previous = 11, .next = 13 },
        .{ .list = &.{13}, .previous = null, .next = 13 },
        .{ .list = &.{}, .previous = null, .next = null },
        .{ .list = &.{ 14, 15 }, .previous = null, .next = 14 },
    }) |step| {
        var was: Order = .{};
        was.take(list);
        made.fill(list, step.list);
        place = place.follow(&was, list);
        try testing.expectEqual(of(step.previous), place.previous(list));
        try testing.expectEqual(of(step.next), place.next(list));
    }
}

test "a place at each end of a list has nothing beyond it" {
    const list = try testing.allocator.create(List);
    defer testing.allocator.destroy(list);
    made.fill(list, &.{ 1, 2 });
    try testing.expectEqual(null, (Place{ .on = .from(1) }).previous(list));
    try testing.expectEqual(null, (Place{ .on = .from(2) }).next(list));
}
