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

    /// A reader ends a read of contents it found through a table: whether the generation is
    /// still `at` AND the table still named them when the reader looked again, `named`.
    /// The look must be taken before this call, and so inside the generation's interval:
    /// as an argument it is, since an argument is worked out before the call and `end`'s
    /// release keeps the look before it. A look taken after `end` admits a page reused
    /// for another slot and back between the two (docs/spec/realtime.md).
    pub fn endNamed(self: *Generation, at: u32, named: bool) bool {
        return self.end(at) and named;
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

/// A page that a table names for a slot, as an arena's are: the writer's order is to open a
/// page before naming it, and to clear its name before closing it.
const Paged = struct {
    gen: Generation = .{},
    contents: u32 = 0,
    entry: std.atomic.Value(u32) = .init(none),

    const none = std.math.maxInt(u32);
    const page = 0;

    fn give(self: *Paged, contents: u32) void {
        self.gen.close();
        self.contents = contents;
        self.gen.open();
        self.entry.store(page, .release);
    }

    fn takeBack(self: *Paged) void {
        self.entry.store(none, .release);
        self.gen.close();
    }

    fn named(self: *const Paged) bool {
        return self.entry.load(.acquire) == page;
    }
};

test "a page reused for another slot and back between a reader's looks is refused" {
    // Two whole reuse cycles while a reader is pre-empted: the look after `end` is fooled,
    // the look before it is not. Slot A's contents are 1, slot B's are 2.
    var p: Paged = .{};
    p.give(1);
    try testing.expect(p.named()); // the reader finds slot A's page
    p.takeBack();
    p.gen.close();
    p.contents = 2; // the page, for slot B (named in slot B's entry, not modelled)
    p.gen.open();
    const at = p.gen.begin().?;
    const copied = p.contents; // slot B's contents
    // the order core states: look again before `end`, inside the interval
    const named_inside = p.named();
    const whole = p.gen.endNamed(at, named_inside);
    const ended = p.gen.end(at); // what the wrong order would have ended with
    p.takeBack();
    p.give(1); // back to slot A
    const named_late = p.named(); // the wrong order's look, after `end`
    try testing.expectEqual(@as(u32, 2), copied);
    try testing.expect(!whole); // refused: slot B's contents are never taken as slot A's
    try testing.expect(ended and named_late); // the wrong order would have taken them
}

test "the generation skips 'never published' when it wraps" {
    var g: Generation = .{};
    g.word.store(std.math.maxInt(u32), .release); // closed, at the top
    g.open();
    try testing.expectEqual(@as(?u32, 2), g.begin());
}
