//! A track's defined points: the positions a jump is exact and immediate to, and what a
//! deck keeps resident around. docs/spec/model.md, Points.
//!
//! The set is fixed by the format (`constants.points`): the track's beginning, the cue,
//! the hot cues, and the loops, each loop a start and an end. Positions are frames of the
//! file's own audio. A set is a value: one array a kind and one word saying which are
//! defined, 212 bytes with no optional in it.
//!
const std = @import("std");
const constants = @import("../constants.zig");
const units = @import("../units.zig");
const library = @import("library.zig");

const Frames = units.Frames;

pub const hot_cues = constants.points.hot_cues;
pub const loops = constants.points.loops;
/// Every position a set can define: its beginning, the cue, each hot cue, each loop's two
/// ends.
pub const max_positions = constants.points.max;

/// A point that is one position.
pub const Id = union(enum) {
    cue,
    hot_cue: u8,
};

/// A loop, from `in` up to and not including `out`.
pub const Loop = struct { in: Frames, out: Frames };

/// A point that is cleared whole: the cue, a hot cue, or a loop with both its ends.
pub const Which = union(enum) {
    cue,
    hot_cue: u8,
    loop: u8,
};

pub const Error = error{
    /// The index names no hot cue or loop.
    NoSuchPoint,
    /// The position is past the track's end.
    OutOfTrack,
    /// A loop's end is not after its start.
    EmptyLoop,
};

pub const Points = struct {
    cue: Frames = 0,
    hot: [hot_cues]Frames = @splat(0),
    loop: [loops]Loop = @splat(.{ .in = 0, .out = 0 }),
    /// A bit a point: the cue, then each hot cue, then each loop.
    defined: Defined = 0,

    const Defined = @Int(.unsigned, 1 + hot_cues + loops);
    /// Some of a set's points, a bit a point as `defined` holds them.
    pub const Mask = Defined;
    const cue_bit: Defined = 1;

    /// The bit of one point. The point is one the set has.
    pub fn bit(which: Which) Mask {
        return switch (which) {
            .cue => cue_bit,
            .hot_cue => |i| hotBit(i),
            .loop => |i| loopBit(i),
        };
    }

    fn hotBit(i: usize) Defined {
        return @as(Defined, 1) << @intCast(1 + i);
    }
    fn loopBit(i: usize) Defined {
        return @as(Defined, 1) << @intCast(1 + hot_cues + i);
    }

    /// Put the cue or a hot cue at `frame`, in a track `length` frames long.
    pub fn set(self: *Points, id: Id, frame: Frames, length: Frames) Error!void {
        if (frame >= length) return error.OutOfTrack;
        switch (id) {
            .cue => {
                self.cue = frame;
                self.defined |= cue_bit;
            },
            .hot_cue => |i| {
                if (i >= hot_cues) return error.NoSuchPoint;
                self.hot[i] = frame;
                self.defined |= hotBit(i);
            },
        }
    }

    /// Define loop `index` from `in` up to, not including, `out`, in a track `length`
    /// frames long.
    pub fn setLoop(self: *Points, index: u8, in: Frames, out: Frames, length: Frames) Error!void {
        if (index >= loops) return error.NoSuchPoint;
        if (out > length) return error.OutOfTrack;
        if (out <= in) return error.EmptyLoop;
        self.loop[index] = .{ .in = in, .out = out };
        self.defined |= loopBit(index);
    }

    /// The point is no longer defined: its bit cleared and its value 0, so two sets that
    /// define the same points are equal as values. Clearing a point that is not defined
    /// does nothing. `NoSuchPoint` for a hot cue or a loop past the set's count.
    pub fn clear(self: *Points, which: Which) Error!void {
        switch (which) {
            .cue => {
                self.cue = 0;
                self.defined &= ~cue_bit;
            },
            .hot_cue => |i| {
                if (i >= hot_cues) return error.NoSuchPoint;
                self.hot[i] = 0;
                self.defined &= ~hotBit(i);
            },
            .loop => |i| {
                if (i >= loops) return error.NoSuchPoint;
                self.loop[i] = .{ .in = 0, .out = 0 };
                self.defined &= ~loopBit(i);
            },
        }
    }

    /// Put a library's point row into the set, as its shape says.
    pub fn put(self: *Points, where: library.Point.Where, length: Frames) Error!void {
        return switch (where) {
            .cue => |frame| self.set(.cue, frame, length),
            .hot_cue => |h| self.set(.{ .hot_cue = h.slot }, h.frame, length),
            .loop => |l| self.setLoop(l.slot, l.in, l.out, length),
        };
    }

    /// What this set does not define, taken from `from`: each point not defined here that is
    /// defined there and is not one of `keep`. What is defined here stays, and a point of
    /// `keep` stays as it is, defined or not.
    pub fn fill(self: *Points, from: *const Points, keep: Mask) void {
        const take = from.defined & ~self.defined & ~keep;
        if (take & cue_bit != 0) self.cue = from.cue;
        for (0..hot_cues) |i| if (take & hotBit(i) != 0) {
            self.hot[i] = from.hot[i];
        };
        for (0..loops) |i| if (take & loopBit(i) != 0) {
            self.loop[i] = from.loop[i];
        };
        self.defined |= take;
    }

    pub fn cuePoint(self: *const Points) ?Frames {
        return if (self.defined & cue_bit != 0) self.cue else null;
    }

    /// Hot cue `i`, or null when it is not set or does not exist.
    pub fn hotCue(self: *const Points, i: usize) ?Frames {
        return if (i < hot_cues and self.defined & hotBit(i) != 0) self.hot[i] else null;
    }

    /// Loop `i`, or null when it is not set or does not exist.
    pub fn loopAt(self: *const Points, i: usize) ?Loop {
        return if (i < loops and self.defined & loopBit(i) != 0) self.loop[i] else null;
    }

    /// How many positions are defined, the beginning included: what has to be resident.
    pub fn count(self: *const Points) usize {
        const cue_and_hot = @popCount(self.defined & (loopBit(0) - 1));
        const loop_count = @popCount(self.defined >> (1 + hot_cues));
        return 1 + cue_and_hot + 2 * loop_count;
    }

    /// Every defined position into `out`, the beginning first, then the cue, the hot cues
    /// and each loop's start and end (`out`, the first frame after it), in that order. The
    /// slice of `out` in use.
    pub fn positions(self: *const Points, out: *[max_positions]Frames) []Frames {
        var n: usize = 0;
        out[n] = 0;
        n += 1;
        if (self.cuePoint()) |frame| {
            out[n] = frame;
            n += 1;
        }
        for (0..hot_cues) |i| if (self.hotCue(i)) |frame| {
            out[n] = frame;
            n += 1;
        };
        for (0..loops) |i| if (self.loopAt(i)) |l| {
            out[n] = l.in;
            out[n + 1] = l.out;
            n += 2;
        };
        return out[0..n];
    }
};

comptime {
    std.debug.assert(max_positions == 2 + hot_cues + 2 * loops);
}

const testing = std.testing;

test "the usual set is 26 positions" {
    try testing.expectEqual(@as(usize, 8), hot_cues);
    try testing.expectEqual(@as(usize, 8), loops);
    try testing.expectEqual(@as(usize, 26), max_positions);
}

test "a new set defines only its beginning" {
    const p: Points = .{};
    var out: [max_positions]Frames = undefined;
    try testing.expectEqual(@as(usize, 1), p.count());
    try testing.expectEqualSlices(Frames, &.{0}, p.positions(&out));
    try testing.expectEqual(@as(?Frames, null), p.cuePoint());
    try testing.expectEqual(@as(?Frames, null), p.hotCue(3));
    try testing.expectEqual(@as(?Loop, null), p.loopAt(0));
}

test "points are set inside the track and read back" {
    var p: Points = .{};
    try p.set(.cue, 100, 1000);
    try p.set(.{ .hot_cue = 7 }, 999, 1000);
    try p.setLoop(2, 400, 800, 1000);
    try testing.expectEqual(@as(?Frames, 100), p.cuePoint());
    try testing.expectEqual(@as(?Frames, 999), p.hotCue(7));
    try testing.expectEqual(@as(?Loop, .{ .in = 400, .out = 800 }), p.loopAt(2));
    try testing.expectEqual(@as(usize, 5), p.count());
    var out: [max_positions]Frames = undefined;
    try testing.expectEqualSlices(Frames, &.{ 0, 100, 999, 400, 800 }, p.positions(&out));
}

test "a loop may start at the beginning and end at the last frame" {
    var p: Points = .{};
    try p.setLoop(0, 0, 1000, 1000);
    try testing.expectEqual(@as(?Loop, .{ .in = 0, .out = 1000 }), p.loopAt(0));
}

test "what is not a point is refused, and changes nothing" {
    var p: Points = .{};
    try testing.expectError(error.OutOfTrack, p.set(.cue, 1000, 1000));
    try testing.expectError(error.NoSuchPoint, p.set(.{ .hot_cue = 8 }, 1, 1000));
    try testing.expectError(error.EmptyLoop, p.setLoop(0, 500, 500, 1000));
    try testing.expectError(error.EmptyLoop, p.setLoop(0, 600, 500, 1000));
    try testing.expectError(error.OutOfTrack, p.setLoop(0, 500, 1001, 1000));
    try testing.expectError(error.NoSuchPoint, p.setLoop(8, 0, 10, 1000));
    try testing.expectEqual(@as(?Frames, null), p.hotCue(200));
    try testing.expectEqual(@as(usize, 1), p.count());
}

test "a full set lists all 26 positions" {
    var p: Points = .{};
    try p.set(.cue, 1, 10_000);
    for (0..hot_cues) |i| try p.set(.{ .hot_cue = @intCast(i) }, 10 + i, 10_000);
    for (0..loops) |i| try p.setLoop(@intCast(i), 100 + i * 10, 105 + i * 10, 10_000);
    var out: [max_positions]Frames = undefined;
    try testing.expectEqual(@as(usize, max_positions), p.count());
    try testing.expectEqual(@as(usize, max_positions), p.positions(&out).len);
}

test "a library's point row goes into the set by its shape" {
    var p: Points = .{};
    const row: library.Point = .{ .kind = .loop, .slot = 3, .frame = 10, .end_frame = 20, .swatch = null, .colour = null, .name = null };
    try p.put(row.where().?, 1000);
    try testing.expectEqual(@as(?Loop, .{ .in = 10, .out = 20 }), p.loopAt(3));
    const hot: library.Point = .{ .kind = .hot_cue, .slot = 1, .frame = 5, .end_frame = null, .swatch = null, .colour = null, .name = null };
    try p.put(hot.where().?, 1000);
    try testing.expectEqual(@as(?Frames, 5), p.hotCue(1));
}

test "a set is small and holds no optional" {
    try testing.expect(@sizeOf(Points) <= 216);
}

test "a point cleared is not defined, its value is 0, and a set with the same points defined is the same value" {
    const length: Frames = 100_000;
    var p: Points = .{};
    try p.set(.cue, 500, length);
    try p.set(.{ .hot_cue = 3 }, 700, length);
    try p.setLoop(5, 1_000, 2_000, length);
    try p.clear(.cue);
    try p.clear(.{ .hot_cue = 3 });
    try p.clear(.{ .loop = 5 });
    try testing.expectEqual(@as(?Frames, null), p.cuePoint());
    try testing.expectEqual(@as(?Frames, null), p.hotCue(3));
    try testing.expectEqual(@as(?Loop, null), p.loopAt(5));
    try testing.expectEqual(@as(usize, 1), p.count());
    // what was set and then cleared leaves nothing behind
    try testing.expect(std.meta.eql(Points{}, p));
    // one point cleared leaves the others as they were
    try p.set(.cue, 500, length);
    try p.set(.{ .hot_cue = 0 }, 900, length);
    try p.clear(.{ .hot_cue = 0 });
    try testing.expectEqual(@as(?Frames, 500), p.cuePoint());
    var only_cue: Points = .{};
    try only_cue.set(.cue, 500, length);
    try testing.expect(std.meta.eql(only_cue, p));
}

test "clearing a point that is not defined does nothing; one past the set's count is refused" {
    var p: Points = .{};
    try p.set(.cue, 500, 100_000);
    const before = p;
    try p.clear(.{ .hot_cue = hot_cues - 1 });
    try p.clear(.{ .loop = loops - 1 });
    try testing.expect(std.meta.eql(before, p));
    try testing.expectError(error.NoSuchPoint, p.clear(.{ .hot_cue = hot_cues }));
    try testing.expectError(error.NoSuchPoint, p.clear(.{ .loop = loops }));
    try testing.expect(std.meta.eql(before, p));
}

test "a set filled from another takes what it does not define and is not told to keep, and keeps what it does" {
    const length: Frames = 1_000_000;
    var mine: Points = .{};
    try mine.set(.{ .hot_cue = 1 }, 111, length);
    try mine.setLoop(2, 200, 300, length);
    var theirs: Points = .{};
    try theirs.set(.cue, 5, length);
    try theirs.set(.{ .hot_cue = 0 }, 10, length);
    try theirs.set(.{ .hot_cue = 1 }, 20, length);
    try theirs.setLoop(2, 400, 500, length);
    try theirs.setLoop(7, 600, 700, length);
    try theirs.set(.{ .hot_cue = 4 }, 40, length);
    mine.fill(&theirs, Points.bit(.{ .hot_cue = 4 }));
    try testing.expectEqual(@as(?Frames, null), mine.hotCue(4));
    try testing.expectEqual(@as(?Frames, 5), mine.cuePoint());
    try testing.expectEqual(@as(?Frames, 10), mine.hotCue(0));
    try testing.expectEqual(@as(?Frames, 111), mine.hotCue(1));
    try testing.expectEqual(@as(?Loop, .{ .in = 200, .out = 300 }), mine.loopAt(2));
    try testing.expectEqual(@as(?Loop, .{ .in = 600, .out = 700 }), mine.loopAt(7));
    try testing.expectEqual(@as(?Frames, null), mine.hotCue(2));
    // filled from an empty set, and an empty set filled: nothing lost, everything taken
    const before = mine;
    mine.fill(&.{}, 0);
    try testing.expectEqual(before, mine);
    var empty: Points = .{};
    empty.fill(&theirs, 0);
    try testing.expectEqual(theirs, empty);
}
