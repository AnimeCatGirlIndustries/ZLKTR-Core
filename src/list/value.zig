//! A list of tracks in fixed memory: its entries in play order, each with a uid of its own.
//! docs/spec/deck-transport.md, "A prepare playlist as a value".
const std = @import("std");
const constants = @import("../constants.zig").list;
const Uid = @import("../ids.zig").Uid;
const Text = @import("../text.zig").Text;
const Reference = @import("reference.zig").Reference;

pub const entries_most = constants.entries_most;

/// Which state of a list this is: another after every change to it. Compared for the same or
/// not; the count alone orders nothing between two machines.
pub const Revision = struct {
    count: u64 = 0,
    id: Uid = .from(0),

    /// The one after this, by 64 random bits.
    pub fn after(self: Revision, id: Uid) Revision {
        return .{ .count = self.count +% 1, .id = id };
    }
};

/// One place in a list. Its text and its paths are views: of the list, where it came from one.
pub const Entry = struct {
    uid: Uid,
    /// The id of where it stands, drawn anew by whoever moves it.
    place: Uid,
    /// What is shown when nothing of it can be opened.
    title: []const u8,
    artist: []const u8,
    track: Reference,

    /// Whether a list can hold it: text of at most its room, and a valid reference.
    pub fn valid(self: Entry) bool {
        return self.title.len <= constants.title_bytes and std.unicode.utf8ValidateSlice(self.title) and
            self.artist.len <= constants.artist_bytes and std.unicode.utf8ValidateSlice(self.artist) and
            self.track.valid();
    }

    /// The bytes of its paths, which a list has one store of.
    pub fn pathBytes(self: Entry) usize {
        return self.track.source.path.len + if (self.track.copy) |copy| copy.path.len else 0;
    }
};

/// Under 300 KiB: kept where its owner has room for it, and not on a stack. One thread changes
/// it. No uid is in it twice. A change a person or another machine makes is an `edit.apply`,
/// which moves the revision; `insert`, `remove` and `move` are its parts, and do not.
pub const List = struct {
    uid: Uid,
    revision: Revision,
    count: u16,
    paths_len: u32,
    /// In play order, the first `count`.
    order: [entries_most]Order,
    /// In no order, the first `count`.
    slots: [entries_most]Slot,
    /// Every slot's paths, one after the other with nothing between.
    paths: [constants.paths_bytes]u8,

    const Order = struct { uid: Uid, slot: u16 };
    const Slot = struct {
        /// Its slices hold nothing: `at` gives them.
        entry: Entry,
        title: Text(constants.title_bytes),
        artist: Text(constants.artist_bytes),
        /// Where its paths are: the source's, then the copy's.
        at: u32,
        source_len: u16,
        copy_len: u16,

        fn len(slot: Slot) u32 {
            return @as(u32, slot.source_len) + slot.copy_len;
        }
    };

    /// An empty list.
    pub fn init(self: *List, uid: Uid) void {
        self.uid = uid;
        self.revision = .{};
        self.count = 0;
        self.paths_len = 0;
    }

    pub fn copyFrom(self: *List, other: *const List) void {
        self.init(other.uid);
        self.revision = other.revision;
        self.count = other.count;
        self.paths_len = other.paths_len;
        @memcpy(self.order[0..other.count], other.order[0..other.count]);
        @memcpy(self.slots[0..other.count], other.slots[0..other.count]);
        @memcpy(self.paths[0..other.paths_len], other.paths[0..other.paths_len]);
    }

    /// The entry at a place in play order, a view until the list is next changed.
    pub fn at(self: *const List, i: usize) Entry {
        const slot = &self.slots[self.order[0..self.count][i].slot];
        var entry = slot.entry;
        entry.title = slot.title.slice();
        entry.artist = slot.artist.slice();
        entry.track.source.path = self.paths[slot.at..][0..slot.source_len];
        if (entry.track.copy) |*copy| copy.path = self.paths[slot.at + slot.source_len ..][0..slot.copy_len];
        return entry;
    }

    pub fn uidAt(self: *const List, i: usize) Uid {
        return self.order[0..self.count][i].uid;
    }

    /// The id of where the entry stands.
    pub fn placeAt(self: *const List, i: usize) Uid {
        return self.slots[self.order[0..self.count][i].slot].entry.place;
    }

    pub fn find(self: *const List, uid: Uid) ?usize {
        for (self.order[0..self.count], 0..) |order, i| if (order.uid == uid) return i;
        return null;
    }

    /// Whether so many more entries, with so many bytes of paths, fit.
    pub fn fits(self: *const List, entries: usize, path_bytes: usize) bool {
        return entries <= entries_most - self.count and path_bytes <= constants.paths_bytes - self.paths_len;
    }

    /// Puts an entry at place `i` in play order. It is valid, fits, and is not in the list, and
    /// nothing of it is a view of this list.
    pub fn insert(self: *List, i: usize, entry: Entry) void {
        std.debug.assert(entry.valid() and self.fits(1, entry.pathBytes()) and self.find(entry.uid) == null);
        const slot = &self.slots[self.count];
        slot.* = .{
            .entry = entry,
            .title = Text(constants.title_bytes).of(entry.title).?,
            .artist = Text(constants.artist_bytes).of(entry.artist).?,
            .at = self.paths_len,
            .source_len = @intCast(entry.track.source.path.len),
            .copy_len = if (entry.track.copy) |copy| @intCast(copy.path.len) else 0,
        };
        @memcpy(self.paths[slot.at..][0..slot.source_len], entry.track.source.path);
        if (entry.track.copy) |copy| @memcpy(self.paths[slot.at + slot.source_len ..][0..slot.copy_len], copy.path);
        slot.entry.title = "";
        slot.entry.artist = "";
        slot.entry.track.source.path = "";
        if (slot.entry.track.copy) |*copy| copy.path = "";
        self.paths_len += slot.len();
        self.open(i, .{ .uid = entry.uid, .slot = self.count });
        self.count += 1;
    }

    pub fn remove(self: *List, i: usize) void {
        const hole = self.order[i].slot;
        const gone = self.slots[hole];
        const end = gone.at + gone.len();
        std.mem.copyForwards(u8, self.paths[gone.at..], self.paths[end..self.paths_len]);
        self.paths_len -= gone.len();
        std.mem.copyForwards(Order, self.order[i..], self.order[i + 1 .. self.count]);
        self.count -= 1;
        for (self.slots[0 .. self.count + 1]) |*slot| {
            if (slot.at >= end) slot.at -= gone.len();
        }
        // the last slot goes into the hole, so that the first `count` are the ones in use
        if (hole == self.count) return;
        self.slots[hole] = self.slots[self.count];
        for (self.order[0..self.count]) |*order| {
            if (order.slot == self.count) order.slot = hole;
        }
    }

    /// Takes the entry at `from` out of the order and puts it directly behind the entry at
    /// `behind`, or first, with the id of its new place.
    pub fn move(self: *List, from: usize, behind: ?usize, place: Uid) void {
        const moved = self.order[from];
        std.debug.assert(behind != from);
        std.mem.copyForwards(Order, self.order[from..], self.order[from + 1 .. self.count]);
        self.count -= 1;
        const to = if (behind) |i| if (i > from) i else i + 1 else 0;
        self.open(to, moved);
        self.count += 1;
        self.slots[moved.slot].entry.place = place;
    }

    fn open(self: *List, i: usize, order: Order) void {
        std.mem.copyBackwards(Order, self.order[i + 1 ..], self.order[i..self.count]);
        self.order[i] = order;
    }
};

const testing = std.testing;
const made = @import("testing.zig");

test "a list holds its entries in order, each with its own text and paths, through inserts, moves and removals" {
    const list = try testing.allocator.create(List);
    defer testing.allocator.destroy(list);
    var plain: std.ArrayList(u64) = .empty;
    defer plain.deinit(testing.allocator);
    list.init(.from(1));
    var random = std.Random.DefaultPrng.init(7);
    const r = random.random();
    for (1..3_000) |n| {
        switch (r.uintLessThan(u8, 5)) {
            0, 1 => if (list.count < 40) {
                const i = r.uintAtMost(usize, list.count);
                var room: made.Room = undefined;
                list.insert(i, made.entry(&room, n));
                try plain.insert(testing.allocator, i, n);
            },
            2 => if (list.count != 0) {
                const i = r.uintLessThan(usize, list.count);
                list.remove(i);
                _ = plain.orderedRemove(i);
            },
            else => if (list.count > 1) {
                const from = r.uintLessThan(usize, list.count);
                const behind = r.uintLessThan(usize, list.count);
                const moved = plain.orderedRemove(from);
                if (behind == from) {
                    list.move(from, null, .from(n));
                    try plain.insert(testing.allocator, 0, moved);
                } else {
                    list.move(from, behind, .from(n));
                    try plain.insert(testing.allocator, if (behind > from) behind else behind + 1, moved);
                }
            },
        }
        try testing.expectEqual(plain.items.len, list.count);
        var paths: usize = 0;
        for (plain.items, 0..) |uid, i| {
            try testing.expectEqual(Uid.from(uid), list.uidAt(i));
            try made.expectSame(uid, list.at(i));
            paths += list.at(i).pathBytes();
        }
        try testing.expectEqual(paths, list.paths_len);
    }
}

test "a copy is the list, and is its own" {
    const two = try testing.allocator.alloc(List, 2);
    defer testing.allocator.free(two);
    made.fill(&two[0], &.{ 3, 1, 2 });
    two[1].copyFrom(&two[0]);
    two[0].remove(0);
    try made.expectOrder(&two[1], &.{ 3, 1, 2 });
    try testing.expectEqual(Uid.from(made.list_uid), two[1].uid);
}
