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
//! The two fences are `Generation`'s (rt/generation.zig), written once there.
const std = @import("std");
const Generation = @import("generation.zig").Generation;

/// `len` bytes from `from` to `to`, a machine word at a time and the rest a byte at a time,
/// each through a volatile pointer: every load and store is made once, where it is written,
/// while another thread may be writing the same bytes; and the bytes go straight from the
/// one to the other. A volatile load of a whole value is not that: the compiler makes it a
/// copy to the stack and a second copy from there, a value's size of stack for each call.
fn copy(to: [*]volatile u8, from: [*]const volatile u8, len: usize) void {
    const word = @sizeOf(usize);
    const words = len / word;
    const to_words: [*]align(1) volatile usize = @ptrCast(to);
    const from_words: [*]align(1) const volatile usize = @ptrCast(from);
    for (0..words) |i| to_words[i] = from_words[i];
    for (words * word..len) |i| to[i] = from[i];
}

/// One value of `T`, replaced whole.
///
/// Lifetime: the value is held inside; a read copies it out, so nothing a reader holds
/// refers to this afterwards. `T` holds no pointer to memory the writer may change or
/// free. Placed once and not moved while any thread uses it.
///
/// Threads: `publish` from one thread only; `read`, `news` and `generation` from any.
pub fn Published(comptime T: type) type {
    return struct {
        const Self = @This();

        gen: Generation = .{},
        value: T = undefined,

        /// Replace the value. Never waits. The ONE writer's: the generation is taken and
        /// then stored, which two writers would tear.
        /// The copy is made straight from `new`, so no `T` is put on this call's stack.
        pub fn publish(self: *Self, new: *const T) void {
            self.gen.close();
            copy(@ptrCast(&self.value), @ptrCast(new), @sizeOf(T));
            self.gen.open();
        }

        /// Copy the value into `out`: the generation it was read at, or null when nothing
        /// was ever published or a write was met. On null `out` may hold part of a value
        /// and is not to be used: a reader reads into a scratch value and keeps its own.
        /// The copy is made straight into `out`, so no `T` is put on this call's stack.
        /// One attempt.
        pub fn read(self: *Self, out: *T) ?u32 {
            const at = self.gen.begin() orelse return null;
            copy(@ptrCast(out), @ptrCast(&self.value), @sizeOf(T));
            return if (self.gen.end(at)) at else null;
        }

        /// Copy the value into `out` when it has been published since `seen`, which then
        /// moves on to it: what a reader that acts on each new value asks once a turn. One
        /// attempt: a write met leaves `seen`, and the next turn's asks again. `seen` is 0
        /// before the first.
        pub fn news(self: *Self, seen: *u32, out: *T) News {
            if (self.gen.current() == seen.*) return .none;
            seen.* = self.read(out) orelse return .torn;
            return .read;
        }

        /// The generation alone: a reader holding the value of one generation reads again
        /// only when this has moved.
        pub fn generation(self: *const Self) u32 {
            return self.gen.current();
        }
    };
}

/// What `Published.news` found: nothing new, `out` as it was; a new value, in `out`; or a
/// write met, `out` perhaps part of a value and not to be used.
pub const News = enum { none, read, torn };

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

        gen: Generation = .{},
        len: u32 = 0,
        items: [capacity]T = undefined,

        /// Replace the list. False, with nothing changed, when `new` is longer than the
        /// list holds: it is refused, never cut short. Never waits. The one writer's.
        pub fn publish(self: *Self, new: []const T) bool {
            if (new.len > capacity) return false;
            self.gen.close();
            @as(*volatile u32, &self.len).* = @intCast(new.len);
            copy(@ptrCast(&self.items), @ptrCast(new.ptr), new.len * @sizeOf(T));
            self.gen.open();
            return true;
        }

        /// Copy the list into `out`; null when nothing was ever published or a write was
        /// met, and then `out` may hold part of a list and is not to be used. One attempt.
        pub fn read(self: *Self, out: *[capacity]T) ?Read {
            const at = self.gen.begin() orelse return null;
            // a count read during a write may be anything: it is held to the list's size
            const len = @min(@as(*const volatile u32, &self.len).*, capacity);
            copy(@ptrCast(out), @ptrCast(&self.items), @as(usize, len) * @sizeOf(T));
            if (!self.gen.end(at)) return null;
            return .{ .generation = at, .len = len };
        }

        pub fn generation(self: *const Self) u32 {
            return self.gen.current();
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
    p.gen.close();
    try testing.expectEqual(@as(?u32, null), p.read(&scratch));
}

test "a value is news once, and a write met leaves it news" {
    var p: Published(u64) = .{};
    var seen: u32 = 0;
    var mine: u64 = 7;
    try testing.expectEqual(News.none, p.news(&seen, &mine));
    p.publish(&1);
    try testing.expectEqual(News.read, p.news(&seen, &mine));
    try testing.expectEqual(News.none, p.news(&seen, &mine));
    try testing.expectEqual(@as(u64, 1), mine);
    const before = seen;
    p.gen.close();
    try testing.expectEqual(News.torn, p.news(&seen, &mine));
    try testing.expectEqual(before, seen);
    p.gen.open();
    try testing.expectEqual(News.read, p.news(&seen, &mine));
}

test "the generation skips 'never published' when it wraps" {
    var p: Published(u32) = .{};
    p.gen.word.store(std.math.maxInt(u32) - 1, .release);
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
    while (p.generation() == 0) std.Thread.yield() catch {};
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

// A value far larger than its reader's and its writer's stacks: a copy that went through
// the stack would run off it, and the test binary would end there.
test "a value larger than a thread's stack is published and read on it: no copy of it is put on the stack" {
    if (@import("builtin").single_threaded) return error.SkipZigTest;
    const Big = [1 << 20]u8;
    const S = struct {
        var slot: Published(Big) = .{};
        var written: Big = @splat(0x5a);
        var mine: Big = @splat(0);
        var got: ?u32 = null;

        fn run() void {
            slot.publish(&written);
            got = slot.read(&mine);
        }
    };
    const small = try std.Thread.spawn(.{ .stack_size = 128 * 1024 }, S.run, .{});
    small.join();
    try testing.expect(S.got != null);
    try testing.expectEqual(@as(u8, 0x5a), S.mine[0]);
    try testing.expectEqual(@as(u8, 0x5a), S.mine[S.mine.len - 1]);
}

test "a short list of large elements is published and read whole: the bytes copied are counted in a full word" {
    const Wide = extern struct { words: [38]u32 };
    var list: PublishedList(Wide, 8) = .{};
    var given: [8]Wide = undefined;
    for (&given, 0..) |*one, i| one.words = @splat(@intCast(i + 1));
    try testing.expect(list.publish(&given));

    var got: [8]Wide = undefined;
    const read = list.read(&got) orelse return error.TestUnexpectedResult;
    try testing.expectEqual(@as(u32, 8), read.len);
    for (got, 0..) |one, i| {
        try testing.expectEqual(@as(u32, @intCast(i + 1)), one.words[0]);
        try testing.expectEqual(@as(u32, @intCast(i + 1)), one.words[37]);
    }
}
