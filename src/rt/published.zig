//! A value one thread writes and any thread reads without waiting.
//! docs/spec/realtime.md, The published value.
//!
//! The generation is odd while the value is being written. A reader takes the generation,
//! copies the value and takes the generation again: an odd or a moved generation means the
//! copy may be torn, and the reader is given nothing. A read is ONE attempt and there is no
//! retrying read: a reader of a real-time class on the writer's core can pre-empt the
//! writer mid-write, and a retry there cannot succeed until the reader yields. The reader
//! keeps the value it last read and asks again on its next turn.
//!
//! The two fences. The copy is not an atomic access, so nothing orders it against the
//! generation except what the generation's own operations give, and a processor that
//! reorders stores and loads (the deck's ARMv7) will use the freedom. The writer's odd
//! marker is therefore a read-modify-write with acquire: what follows it, the copy, cannot
//! become visible before it. The reader's recheck is a read-modify-write with release (an
//! add of 0): what precedes it, the copy's reads, cannot complete after it. A plain store
//! and a plain load do not give either, whatever their ordering.
const std = @import("std");
const constants = @import("../constants.zig");

const Generation = std.atomic.Value(u32);
const never = constants.rt.never_published;

comptime {
    std.debug.assert(@bitSizeOf(u32) <= constants.rt.atomic_bits);
}

/// The generation after a write that began at `before` (even). Never `never`.
fn next(before: u32) u32 {
    const after = before +% 2;
    return if (after == never) after +% 2 else after;
}

/// One value of `T`, replaced whole.
///
/// Lifetime: the value is held inside; a read copies it out, so nothing a reader holds
/// refers to this afterwards. `T` holds no pointer to memory the writer may change or
/// free. Placed once and not moved while any thread uses it.
///
/// Threads: `publish` from one thread only; `read` and `generation` from any.
pub fn Published(comptime T: type) type {
    return struct {
        const Self = @This();

        gen: Generation = .init(never),
        value: T = undefined,

        /// Replace the value. Never waits. The ONE writer's: the generation is taken and
        /// then stored, which two writers would tear.
        pub fn publish(self: *Self, new: *const T) void {
            const before = self.gen.fetchAdd(1, .acquire);
            @as(*volatile T, &self.value).* = new.*;
            self.gen.store(next(before), .release);
        }

        /// Copy the value into `out`: the generation it was read at, or null when nothing
        /// was ever published or a write was met. On null `out` may hold part of a value
        /// and is not to be used: a reader reads into a scratch value and keeps its own.
        /// The copy is made straight into `out`, so no `T` is put on this call's stack.
        /// One attempt.
        pub fn read(self: *Self, out: *T) ?u32 {
            const before = self.gen.load(.acquire);
            if (before == never or before & 1 == 1) return null;
            out.* = @as(*const volatile T, &self.value).*;
            return if (self.gen.fetchAdd(0, .acq_rel) == before) before else null;
        }

        /// The generation alone: a reader holding the value of one generation reads again
        /// only when this has moved.
        pub fn generation(self: *const Self) u32 {
            return self.gen.load(.acquire);
        }
    };
}

/// Up to `capacity` values of `T` with a count, replaced whole; a write and a read copy
/// only what is in use.
///
/// Lifetime and threads: as `Published`. A reader supplies the `capacity` elements a read
/// may fill; a list this size does not belong on a small stack.
pub fn PublishedList(comptime T: type, comptime capacity: u32) type {
    return struct {
        const Self = @This();
        pub const max = capacity;

        /// What a read gave: `out[0..len]` at `generation`.
        pub const Read = struct { generation: u32, len: u32 };

        gen: Generation = .init(never),
        len: u32 = 0,
        items: [capacity]T = undefined,

        /// Replace the list. False, with nothing changed, when `new` is longer than the
        /// list holds: it is refused, never cut short. Never waits. The one writer's.
        pub fn publish(self: *Self, new: []const T) bool {
            if (new.len > capacity) return false;
            const before = self.gen.fetchAdd(1, .acquire);
            @as(*volatile u32, &self.len).* = @intCast(new.len);
            const items: [*]volatile T = &self.items;
            for (new, 0..) |item, i| items[i] = item;
            self.gen.store(next(before), .release);
            return true;
        }

        /// Copy the list into `out`; null when nothing was ever published or a write was
        /// met, and then `out` may hold part of a list and is not to be used. One attempt.
        pub fn read(self: *Self, out: *[capacity]T) ?Read {
            const before = self.gen.load(.acquire);
            if (before == never or before & 1 == 1) return null;
            // a count read during a write may be anything: it is held to the list's size
            const len = @min(@as(*const volatile u32, &self.len).*, capacity);
            const items: [*]const volatile T = &self.items;
            for (out[0..len], 0..) |*slot, i| slot.* = items[i];
            if (self.gen.fetchAdd(0, .acq_rel) != before) return null;
            return .{ .generation = before, .len = len };
        }

        pub fn generation(self: *const Self) u32 {
            return self.gen.load(.acquire);
        }
    };
}

const testing = std.testing;

test "nothing is read before the first value, then the last one written" {
    var p: Published([3]u32) = .{};
    var mine: [3]u32 = .{ 9, 9, 9 };
    try testing.expectEqual(@as(?u32, null), p.read(&mine));
    try testing.expectEqual([3]u32{ 9, 9, 9 }, mine);
    p.publish(&.{ 0, 0, 0 });
    const first = p.read(&mine).?;
    try testing.expectEqual([3]u32{ 0, 0, 0 }, mine);
    p.publish(&.{ 4, 5, 6 });
    try testing.expect(p.generation() != first and p.generation() & 1 == 0);
    _ = p.read(&mine).?;
    try testing.expectEqual([3]u32{ 4, 5, 6 }, mine);
}

test "a read that meets a write gives nothing" {
    var p: Published(u64) = .{};
    p.publish(&1);
    var scratch: u64 = 7;
    _ = p.gen.fetchAdd(1, .acquire);
    try testing.expectEqual(@as(?u32, null), p.read(&scratch));
}

test "the generation skips 'never published' when it wraps" {
    var p: Published(u32) = .{};
    p.gen.store(std.math.maxInt(u32) - 1, .release);
    p.publish(&5);
    var mine: u32 = 0;
    try testing.expectEqual(@as(?u32, 2), p.read(&mine));
    try testing.expectEqual(@as(u32, 5), mine);
}

// A value of many words that must all be alike: a read that was accepted and holds two
// different words was torn. This is the test to run on the unit's own cores, where stores
// and loads are reordered; a host rarely shows a missing fence.
test "a reader never accepts a torn value while a writer runs" {
    if (@import("builtin").single_threaded) return error.SkipZigTest;
    const Words = [16]u32;
    const P = Published(Words);
    var p: P = .{};
    var stop: std.atomic.Value(bool) = .init(false);
    const writer = try std.Thread.spawn(.{}, struct {
        fn run(s: *P, done: *std.atomic.Value(bool)) void {
            var n: u32 = 1;
            while (!done.load(.acquire)) : (n +%= 1) {
                const words: Words = @splat(n);
                s.publish(&words);
                // as a deck thread does, a value and then a pause
                if (n % 64 == 0) std.Thread.yield() catch {};
            }
        }
    }.run, .{ &p, &stop });
    while (p.generation() == never) std.Thread.yield() catch {};
    var accepted: u32 = 0;
    var torn: u32 = 0;
    var got: Words = undefined;
    for (0..400_000) |_| {
        if (p.read(&got) == null) continue;
        accepted += 1;
        for (got[1..]) |word| {
            if (word != got[0]) {
                torn += 1;
                break;
            }
        }
    }
    stop.store(true, .release);
    writer.join();
    try testing.expectEqual(@as(u32, 0), torn);
    try testing.expect(accepted > 0);
}

test "a list is read with its count, and one too long is refused" {
    const L = PublishedList(u16, 4);
    var list: L = .{};
    var mine: [4]u16 = @splat(0);
    try testing.expectEqual(@as(?L.Read, null), list.read(&mine));
    try testing.expect(list.publish(&.{ 10, 20, 30 }));
    const first = list.read(&mine).?;
    try testing.expectEqual(@as(u32, 3), first.len);
    try testing.expectEqualSlices(u16, &.{ 10, 20, 30 }, mine[0..first.len]);
    try testing.expect(!list.publish(&.{ 1, 2, 3, 4, 5 }));
    try testing.expectEqual(first.generation, list.generation());
    try testing.expect(list.publish(&.{}));
    try testing.expectEqual(@as(u32, 0), list.read(&mine).?.len);
}
