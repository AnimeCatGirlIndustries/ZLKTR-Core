//! Made entries for this directory's tests: what each holds follows from its number.
const std = @import("std");
const Uid = @import("../ids.zig").Uid;
const value = @import("value.zig");
const Entry = value.Entry;
const List = value.List;

pub const list_uid = 0xAB;

pub const Room = struct { title: [32]u8, source: [64]u8, copy: [64]u8 };

/// Entry `n`. Its parts differ by what divides `n`, and its first place's id is `n` too.
pub fn entry(room: *Room, n: u64) Entry {
    const title = std.fmt.bufPrint(&room.title, "Title {d}", .{n}) catch unreachable;
    const source = std.fmt.bufPrint(&room.source, "Music/{d}/{s}.wav", .{ n, "abcdefghij"[0..@intCast(n % 11)] }) catch unreachable;
    const copy = std.fmt.bufPrint(&room.copy, "{d}.mp3", .{n}) catch unreachable;
    return .{
        .uid = .from(n),
        .place = .from(n),
        .title = title,
        .artist = if (n % 3 == 0) "" else "Ärtist",
        .track = .{
            .on = if (n % 2 == 0) .{ .desktop = .from(9) } else .{ .drive = .{ .uid = null, .serial = 1, .sectors = n } },
            .source = .{ .path = source, .length = n, .stamp = 1 },
            .track = if (n % 5 == 0) .{ .uid = .from(n + 1), .library = .from(9) } else null,
            .audio = if (n % 7 == 0) .{ .key = .from(n), .rule = 1, .rate = 44_100, .frames = n } else null,
            .copy = if (n % 4 == 0) .{ .path = copy, .length = n, .stamp = 2 } else null,
        },
    };
}

/// That `got` is entry `n`, wherever it stands now.
pub fn expectSame(n: u64, got: Entry) !void {
    var room: Room = undefined;
    var want = entry(&room, n);
    want.place = got.place;
    try std.testing.expectEqualDeep(want, got);
}

pub fn fill(list: *List, uids: []const u64) void {
    list.init(.from(list_uid));
    for (uids, 0..) |n, i| {
        var room: Room = undefined;
        list.insert(i, entry(&room, n));
    }
}

pub fn expectOrder(list: *const List, uids: []const u64) !void {
    var got: [value.entries_most]u64 = undefined;
    for (got[0..list.count], 0..) |*uid, i| uid.* = list.uidAt(i).value();
    try std.testing.expectEqualSlices(u64, uids, got[0..list.count]);
}

/// Two lists with the same entries, each at the same place and with the same place's id.
pub fn expectEqual(want: *const List, got: *const List) !void {
    try std.testing.expectEqual(want.count, got.count);
    for (0..want.count) |i| try std.testing.expectEqualDeep(want.at(i), got.at(i));
}
