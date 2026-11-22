//! A queue between exactly two threads: one pushes, one pops, neither ever waits.
//! docs/spec/realtime.md, The ring.
const std = @import("std");

const Index = std.atomic.Value(u32);

pub const Spec = struct {
    /// Elements the ring holds; a power of two, at least 2.
    capacity: u32,
    /// The element's size in bytes, stated by the caller and checked: a mailbox's element
    /// is small and fixed, and a change to it is seen where the ring is declared.
    element_bytes: usize,
};

/// A single-producer single-consumer ring of `T`.
///
/// Lifetime: the ring holds its elements itself and owns no other memory. It is placed
/// once and not moved while either thread uses it. An element is copied in by `push` and
/// copied out by `pop`: nothing it points to is kept alive by the ring.
///
/// Threads: `push` from one thread only, `pop` from one other only; `len` from either.
pub fn Ring(comptime T: type, comptime spec: Spec) type {
    comptime {
        std.debug.assert(spec.capacity >= 2 and std.math.isPowerOfTwo(spec.capacity));
        if (@sizeOf(T) != spec.element_bytes) @compileError(std.fmt.comptimePrint(
            "{s} is {d} bytes, declared as {d}",
            .{ @typeName(T), @sizeOf(T), spec.element_bytes },
        ));
    }
    return struct {
        const Self = @This();
        pub const capacity = spec.capacity;
        const mask = capacity - 1;

        // The two indices are on lines of their own, so the thread that writes one does
        // not take the other's line from the thread that writes that. They count pushes
        // and pops and wrap at 2^32, which a power-of-two capacity divides.
        /// Pops made. The consumer's.
        head: Index align(std.atomic.cache_line) = .init(0),
        /// Pushes made. The producer's.
        tail: Index align(std.atomic.cache_line) = .init(0),
        items: [capacity]T align(std.atomic.cache_line) = undefined,

        /// The producer's side. False, with nothing changed, when the ring is full: the
        /// item is dropped, and counting the drop is the caller's.
        pub fn push(self: *Self, item: *const T) bool {
            const tail = self.tail.load(.monotonic);
            if (tail -% self.head.load(.acquire) == capacity) return false;
            self.items[tail & mask] = item.*;
            self.tail.store(tail +% 1, .release);
            return true;
        }

        /// The consumer's side. False, with `out` untouched, when the ring is empty.
        pub fn pop(self: *Self, out: *T) bool {
            const head = self.head.load(.monotonic);
            if (head == self.tail.load(.acquire)) return false;
            out.* = self.items[head & mask];
            self.head.store(head +% 1, .release);
            return true;
        }

        /// How many elements wait, as of some moment during the call.
        pub fn len(self: *const Self) u32 {
            return self.tail.load(.acquire) -% self.head.load(.acquire);
        }
    };
}

const testing = std.testing;

test "a ring gives back what was pushed, in order, and drops when full" {
    var ring: Ring(u32, .{ .capacity = 4, .element_bytes = 4 }) = .{};
    var got: u32 = 99;
    try testing.expect(!ring.pop(&got));
    try testing.expectEqual(@as(u32, 99), got);
    for ([_]u32{ 1, 2, 3, 4 }) |v| try testing.expect(ring.push(&v));
    try testing.expect(!ring.push(&5));
    try testing.expectEqual(@as(u32, 4), ring.len());
    try testing.expect(ring.pop(&got) and got == 1);
    try testing.expect(ring.pop(&got) and got == 2);
    try testing.expect(ring.push(&5));
    for ([_]u32{ 3, 4, 5 }) |v| try testing.expect(ring.pop(&got) and got == v);
    try testing.expect(!ring.pop(&got));
}

test "a ring's indices wrap where the counter does" {
    var ring: Ring(u32, .{ .capacity = 2, .element_bytes = 4 }) = .{};
    ring.head.store(std.math.maxInt(u32), .release);
    ring.tail.store(std.math.maxInt(u32), .release);
    var got: u32 = 0;
    try testing.expect(ring.push(&7) and ring.push(&8) and !ring.push(&9));
    try testing.expectEqual(@as(u32, 2), ring.len());
    try testing.expect(ring.pop(&got) and got == 7);
    try testing.expect(ring.pop(&got) and got == 8);
    try testing.expectEqual(@as(u32, 0), ring.len());
}

test "a ring between two threads loses nothing and keeps the order" {
    if (@import("builtin").single_threaded) return error.SkipZigTest;
    const R = Ring(u32, .{ .capacity = 64, .element_bytes = 4 });
    const count = 200_000;
    var ring: R = .{};
    const producer = try std.Thread.spawn(.{}, struct {
        fn run(r: *R) void {
            var i: u32 = 0;
            while (i < count) {
                if (r.push(&i)) i += 1 else std.Thread.yield() catch {};
            }
        }
    }.run, .{&ring});
    var expected: u32 = 0;
    var got: u32 = 0;
    while (expected < count) {
        if (ring.pop(&got)) {
            try testing.expectEqual(expected, got);
            expected += 1;
        } else std.Thread.yield() catch {};
    }
    producer.join();
    try testing.expectEqual(@as(u32, 0), ring.len());
}
