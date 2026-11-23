//! The two fences a value read without waiting is made of, as a type of their own: one
//! 32-bit word a writer closes and opens and a reader checks around its copy.
//! docs/spec/realtime.md, The generation.
//!
//! The word is odd while the contents are not readable (being written, or free) and even
//! when they are. A reader takes it at `begin`, copies what it wants of the contents, and
//! asks at `end` whether it is still the one it began at: if not, its copy may be torn and
//! is not to be used. One attempt; there is no retrying read.
//!
//! The fences. The contents are not atomic, so only the word's own operations order a copy
//! against it, and the deck's ARMv7 reorders stores and loads. So the writer's `close` is a
//! read-modify-write with acquire (what the writer writes after it cannot become visible
//! before it), and the reader's `end` is a read-modify-write with release, an add of 0
//! (what the reader read before it cannot complete after it). A plain store and a plain
//! load give neither.
//!
//! LIFETIME. A `Generation` is placed once, beside or apart from what it guards (inline in
//! a value, or in a table beside a large mapping), and not moved while any thread uses it.
//! THREADS. `close` and `open` from one writer only; `begin` and `end` from any number.
//! Every operation is a constant amount of work and never waits.
const std = @import("std");
const constants = @import("../constants.zig");

const never = constants.rt.never_published;

comptime {
    std.debug.assert(@bitSizeOf(u32) <= constants.rt.atomic_bits);
}

pub const Generation = struct {
    word: std.atomic.Value(u32) = .init(never),

    /// The writer's: the contents are not readable from now, for as long as it likes (a
    /// free page is one nobody may read). Closing what is closed changes nothing.
    pub fn close(self: *Generation) void {
        if (self.word.load(.monotonic) & 1 == 0) _ = self.word.fetchAdd(1, .acquire);
    }

    /// The writer's: the contents written since `close` are finished and readable. The
    /// new generation is never the one meaning "never published". Opening what is open is
    /// the writer's bug, and asserted.
    pub fn open(self: *Generation) void {
        const closed = self.word.load(.monotonic);
        std.debug.assert(closed & 1 == 1);
        self.word.store(next(closed - 1), .release);
    }

    /// A reader begins: the generation if the contents are readable, else null (never
    /// opened, or closed now).
    pub fn begin(self: *const Generation) ?u32 {
        const at = self.word.load(.acquire);
        return if (at == never or at & 1 == 1) null else at;
    }

    /// A reader ends: whether the generation is still `at`, so what it copied since
    /// `begin` is whole. Writes the word's cache line without changing it.
    pub fn end(self: *Generation, at: u32) bool {
        return self.word.fetchAdd(0, .acq_rel) == at;
    }

    /// The generation alone: a reader holding contents of one generation reads again only
    /// when this has moved.
    pub fn current(self: *const Generation) u32 {
        return self.word.load(.acquire);
    }

    /// The generation after an even `before`, skipping `never` when it wraps.
    fn next(before: u32) u32 {
        const after = before +% 2;
        return if (after == never) after +% 2 else after;
    }
};

const testing = std.testing;

test "nothing is readable until first opened, and nothing while closed" {
    var g: Generation = .{};
    try testing.expectEqual(@as(?u32, null), g.begin());
    g.close();
    try testing.expectEqual(@as(?u32, null), g.begin());
    g.open();
    const first = g.begin().?;
    try testing.expect(g.end(first));
    g.close();
    g.close(); // closing what is closed changes nothing
    try testing.expectEqual(@as(?u32, null), g.begin());
    try testing.expect(!g.end(first));
    g.open();
    const second = g.begin().?;
    try testing.expect(second != first and second & 1 == 0);
}

test "a read that a write overtook is not whole" {
    var g: Generation = .{};
    g.close();
    g.open();
    const at = g.begin().?;
    g.close();
    g.open();
    try testing.expect(!g.end(at));
}

test "the generation skips 'never published' when it wraps" {
    var g: Generation = .{};
    g.word.store(std.math.maxInt(u32), .release); // closed, at the top
    g.open();
    try testing.expectEqual(@as(?u32, 2), g.begin());
}
