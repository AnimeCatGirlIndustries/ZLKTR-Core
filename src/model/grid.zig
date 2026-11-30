//! A track's beat grid: where its beats are in its own audio. docs/spec/model.md, The grid.
//!
//! Integers only. A position is a frame of the file's own audio at the file's rate. An
//! anchor says "beat number `beat` is at `frame`"; between two anchors the tempo is exactly
//! their frames over their beats, and after the last it is the tail's tempo.
//!
//! The grid is a union over its state, so what a state means is all a value of it holds: a
//! grid with no beats says why; a tempo alone is one tempo; a grid is anchors and a tail.
//! Its anchors are two arrays, frames and beats, so a search by frame or by beat reads only
//! the array it searches.
//!
//! Moved from xzii's `deck/model/grid.zig` (its final commit, `bfd982e7`), with only what its
//! running program used: no publishing table (`rt.Published` serves), no float conversion
//! (`units` serves), no next-beat search, no stated-bar flag, none of which ran.
//!
//! LIFETIME. A `Grid` is a value with no pointer in it: it may be copied and published. It
//! is about 3 KiB, so it is placed in memory reserved for it, never put on a small stack.
const std = @import("std");
const constants = @import("../constants.zig");
const units = @import("../units.zig");
const enums = @import("enums.zig");
const points = @import("points.zig");

const Beats = units.Beats;
const BeatFrames = units.BeatFrames;
const Frames = units.Frames;

/// The most anchors a grid holds. A source with more is no grid, with that reason: it is
/// never cut short.
pub const max_anchors = constants.grid.max_anchors;

/// Why a track has no grid: a load's reason, for its answer and the screen. Not stored: a
/// library holds a grid or holds none.
pub const Why = enum(u8) {
    /// The file carries no grid and no tempo.
    no_source = 0,
    /// The source has more anchors than `max_anchors`.
    too_many = 1,
    /// The source does not hold together: unreadable, anchors out of order or outside the
    /// track, a tempo that is no number.
    malformed = 2,
    /// A tempo outside the tempo range (`units.inRange`).
    tempo_range = 3,
};

/// Anchors and the tempo after the last. Sorted, strictly increasing in frame and in beat;
/// `count` in use, at least one in a grid that `holds`.
pub const Anchors = struct {
    count: u16,
    /// The tempo after the last anchor, and before the first.
    tail: BeatFrames,
    /// A beat that is a bar's first. A source that states no bar gives 0.
    bar_beat: u32,
    frames: [max_anchors]Frames,
    beats: [max_anchors]u32,

    /// A grid of the anchors `frames` and `beats`, alike in length, and a tail tempo.
    /// `TooMany` for more than `max_anchors`: refused, never cut.
    pub fn of(frames: []const Frames, beats: []const u32, tail: BeatFrames, bar_beat: u32) error{TooMany}!Anchors {
        std.debug.assert(frames.len == beats.len);
        if (frames.len > max_anchors) return error.TooMany;
        var a: Anchors = .{ .count = @intCast(frames.len), .tail = tail, .bar_beat = bar_beat, .frames = undefined, .beats = undefined };
        @memcpy(a.frames[0..frames.len], frames);
        @memcpy(a.beats[0..beats.len], beats);
        return a;
    }

    // The functions below read anchors that `Grid.holds` has passed and check nothing. A
    // search is over at most `max_anchors` anchors: nine steps for 256. Each is a constant
    // amount of work, in 128-bit integers, exact on a 32-bit target.

    /// The track's beat at a frame. Before the first anchor the first stretch's tempo is
    /// carried backwards, so a beat before the grid's first is negative.
    pub fn beatAt(self: *const Anchors, frame: Frames) Beats {
        const seg = self.segment(self.byFrame(frame));
        const df: i128 = @as(i128, frame) - seg.frame;
        return seg.beats() + @as(Beats, @intCast(@divFloor(df * seg.num, seg.den)));
    }

    /// The first frame at which the track's beat is at least `at`; null when that beat
    /// falls before the file's first frame.
    pub fn frameAt(self: *const Anchors, at: Beats) ?Frames {
        const seg = self.segment(self.byBeat(at));
        const db: i128 = @as(i128, at) - seg.beats();
        const frame = seg.frame + -@divFloor(-(db * seg.den), seg.num);
        return if (frame < 0) null else @intCast(frame);
    }

    /// The tempo in force at a frame.
    pub fn beatFrames(self: *const Anchors, frame: Frames) BeatFrames {
        const seg = self.segment(self.byFrame(frame));
        return @intCast(@divFloor((seg.den << fraction_bits) * units.beat, seg.num));
    }

    const fraction_bits = constants.tempo.beat_frames_fraction_bits;

    /// A stretch of one tempo: from an anchor, `num / den` micro-beats a frame.
    const Segment = struct {
        frame: i128,
        beat: u32,
        num: i128,
        den: i128,

        fn beats(self: Segment) Beats {
            return @as(Beats, self.beat) * units.beat;
        }
    };

    /// The stretch that starts at anchor `i`: up to the next anchor, or the tail after the
    /// last.
    fn segment(self: *const Anchors, i: usize) Segment {
        const frame = self.frames[i];
        const beat = self.beats[i];
        if (i + 1 < self.count) return .{
            .frame = frame,
            .beat = beat,
            .num = @as(i128, self.beats[i + 1] - beat) * units.beat,
            .den = self.frames[i + 1] - frame,
        };
        return .{ .frame = frame, .beat = beat, .num = @as(i128, units.beat) << fraction_bits, .den = self.tail };
    }

    /// The last anchor at or before `frame`; the first when `frame` is before them all.
    fn byFrame(self: *const Anchors, frame: Frames) usize {
        var lo: usize = 0;
        var hi: usize = self.count;
        while (lo < hi) {
            const mid = lo + (hi - lo) / 2;
            if (self.frames[mid] <= frame) lo = mid + 1 else hi = mid;
        }
        return if (lo == 0) 0 else lo - 1;
    }

    /// The last anchor at or before the beat `at`; the first when `at` is before them all.
    fn byBeat(self: *const Anchors, at: Beats) usize {
        var lo: usize = 0;
        var hi: usize = self.count;
        while (lo < hi) {
            const mid = lo + (hi - lo) / 2;
            if (@as(Beats, self.beats[mid]) * units.beat <= at) lo = mid + 1 else hi = mid;
        }
        return if (lo == 0) 0 else lo - 1;
    }
};

pub const Grid = union(enums.GridState) {
    /// No beats: the track can neither follow nor lead.
    none: Why,
    /// A tempo and no beat's place: the track's tempo can be matched, its beats cannot.
    tempo: BeatFrames,
    /// Every beat has a place.
    grid: Anchors,

    /// What a grid must be to be one, in a track `length` frames long, so that whoever
    /// reads it checks nothing: a tempo that is some tempo; anchors at least one and at
    /// most `max_anchors`, strictly increasing in frame and in beat, each inside the track,
    /// and a tail that is some tempo. Work bounded by `max_anchors`.
    pub fn holds(self: *const Grid, length: Frames) bool {
        switch (self.*) {
            .none => return true,
            .tempo => |t| return t != 0,
            .grid => |*a| {
                if (a.count == 0 or a.count > max_anchors or a.tail == 0) return false;
                for (0..a.count) |i| {
                    if (a.frames[i] >= length) return false;
                    if (i > 0 and (a.frames[i] <= a.frames[i - 1] or a.beats[i] <= a.beats[i - 1])) return false;
                }
                return true;
            },
        }
    }

    /// Why a loop of beats is refused.
    pub const LoopError = error{
        /// The grid is `none` or `tempo`: a loop of beats needs every beat's place.
        NoBeats,
        /// The loop would start at or past the track's end, or end past it. It is never
        /// cut short.
        OutOfTrack,
        /// A loop of no beats.
        EmptyLoop,
    };

    /// A loop of `beats` whole beats of the grid, from the frame `from`, in a track `length`
    /// frames long: it starts at `from`, on a beat or not, and ends at the first frame at
    /// which the track's beat is `beats` beats on, so across a change of tempo it is that
    /// many of the grid's beats long. Two searches of the anchors, exact in 128-bit
    /// integers.
    pub fn loopOf(self: *const Grid, from: Frames, beats: u32, length: Frames) LoopError!points.Loop {
        if (from >= length) return error.OutOfTrack;
        if (beats == 0) return error.EmptyLoop;
        const anchors = switch (self.*) {
            .none, .tempo => return error.NoBeats,
            .grid => |*a| a,
        };
        // a beat past `from`'s is at a frame past it: `frameAt` gives the first frame at
        // which the beat is reached
        const at = anchors.beatAt(from) + @as(Beats, beats) * units.beat;
        const out = anchors.frameAt(at).?;
        std.debug.assert(out > from);
        if (out > length) return error.OutOfTrack;
        return .{ .in = from, .out = out };
    }
};

const testing = std.testing;

/// 120 beats a minute at 44,100 Hz: exactly 22,050 frames a beat.
const at120 = units.beatFramesFromMicroBpm(44_100, 120_000_000);
const at150 = units.beatFramesFromMicroBpm(44_100, 150_000_000);

fn gridOf(frames: []const Frames, beats: []const u32, tail: BeatFrames) Grid {
    return .{ .grid = Anchors.of(frames, beats, tail, 0) catch unreachable };
}

test "what a grid promises" {
    var g = gridOf(&.{ 100, 22_150 }, &.{ 0, 1 }, at120);
    try testing.expect(g.holds(44_100));
    // an anchor outside the track
    try testing.expect(!g.holds(22_150));
    // frames that do not rise, beats that do not rise
    g.grid.frames[1] = 100;
    try testing.expect(!g.holds(44_100));
    g.grid.frames[1] = 22_150;
    g.grid.beats[1] = 0;
    try testing.expect(!g.holds(44_100));
    // no tail tempo
    g.grid.beats[1] = 1;
    g.grid.tail = 0;
    try testing.expect(!g.holds(44_100));
    // no anchors at all is no grid
    try testing.expect(!gridOf(&.{}, &.{}, at120).holds(1));
    try testing.expect((Grid{ .none = .too_many }).holds(1));
    try testing.expect((Grid{ .tempo = 1 }).holds(1));
    try testing.expect(!(Grid{ .tempo = 0 }).holds(1));
}

test "more anchors than a grid holds are refused, never cut" {
    var frames: [max_anchors + 1]Frames = undefined;
    var beats: [max_anchors + 1]u32 = undefined;
    for (&frames, &beats, 0..) |*f, *b, i| {
        f.* = i;
        b.* = @intCast(i);
    }
    try testing.expectError(error.TooMany, Anchors.of(&frames, &beats, at120, 0));
}

test "one anchor: the tail's tempo both ways from it" {
    const a = &gridOf(&.{100}, &.{0}, at120).grid;
    try testing.expectEqual(@as(Beats, 0), a.beatAt(100));
    try testing.expectEqual(units.beat, a.beatAt(22_150));
    try testing.expectEqual(units.beat / 2, a.beatAt(100 + 11_025));
    // before the grid's first beat a beat is negative: 100 frames of 22,050 a beat
    try testing.expectEqual(@as(Beats, -4_536), a.beatAt(0));
    try testing.expectEqual(@as(?Frames, 100), a.frameAt(0));
    try testing.expectEqual(@as(?Frames, 22_150), a.frameAt(units.beat));
    // a beat that falls before the file's first frame has no frame
    try testing.expectEqual(@as(?Frames, null), a.frameAt(-units.beat));
    try testing.expectEqual(at120, a.beatFrames(0));
}

test "two tempos: each stretch exact, the tail after the last anchor" {
    // click-change.wav's grid: 120 for sixteen beats, then 150
    const a = &gridOf(&.{ 0, 352_800 }, &.{ 0, 16 }, at150).grid;
    try testing.expectEqual(8 * units.beat, a.beatAt(176_400));
    try testing.expectEqual(16 * units.beat, a.beatAt(352_800));
    try testing.expectEqual(17 * units.beat, a.beatAt(352_800 + 17_640));
    try testing.expectEqual(@as(?Frames, 370_440), a.frameAt(17 * units.beat));
    try testing.expectEqual(@as(?Frames, 352_800), a.frameAt(16 * units.beat));
    try testing.expectEqual(@as(?Frames, 330_750), a.frameAt(15 * units.beat));
    try testing.expectEqual(at120, a.beatFrames(352_799));
    try testing.expectEqual(at150, a.beatFrames(352_800));
    // the frame of a beat is the first frame that has reached it, across the change
    var frame: Frames = 352_000;
    while (frame < 354_000) : (frame += 7) {
        const at = a.beatAt(frame);
        const back = a.frameAt(at).?;
        try testing.expect(back <= frame and a.beatAt(back) == at);
    }
}

test "a full grid: every anchor found, before the first and after the last" {
    var frames: [max_anchors]Frames = undefined;
    var beats: [max_anchors]u32 = undefined;
    for (&frames, &beats, 0..) |*f, *b, i| {
        f.* = 1_000 + @as(Frames, i) * 22_050;
        b.* = @intCast(i);
    }
    const a = &gridOf(&frames, &beats, at120).grid;
    for (0..max_anchors) |i| {
        const frame = 1_000 + @as(Frames, i) * 22_050;
        try testing.expectEqual(@as(Beats, @intCast(i)) * units.beat, a.beatAt(frame));
        try testing.expectEqual(@as(?Frames, frame), a.frameAt(@as(Beats, @intCast(i)) * units.beat));
    }
    try testing.expect(a.beatAt(0) < 0);
    const last: Frames = 1_000 + (max_anchors - 1) * 22_050;
    try testing.expectEqual(@as(Beats, max_anchors) * units.beat, a.beatAt(last + 22_050));
}

test "a loop of beats on one tempo: from a beat, between two, and from before the first anchor" {
    const length: Frames = 10_000_000;
    // one anchor at the track's start, 120 beats a minute: 22,050 frames a beat
    const g = gridOf(&.{0}, &.{0}, at120);
    // from beat 1, four beats: to beat 5
    try testing.expectEqual(points.Loop{ .in = 22_050, .out = 5 * 22_050 }, try g.loopOf(22_050, 4, length));
    // from between two beats it starts where it was asked, and is four beats long
    try testing.expectEqual(points.Loop{ .in = 1_000, .out = 1_000 + 4 * 22_050 }, try g.loopOf(1_000, 4, length));
    try testing.expectEqual(points.Loop{ .in = 1_000, .out = 1_000 + 8 * 22_050 }, try g.loopOf(1_000, 8, length));
    // a grid whose first anchor is past the track's start carries its tempo back to it
    const late = gridOf(&.{44_100}, &.{2}, at120);
    try testing.expectEqual(points.Loop{ .in = 0, .out = 4 * 22_050 }, try late.loopOf(0, 4, length));
}

test "a loop of beats across a change of tempo is that many of the grid's beats long" {
    const length: Frames = 10_000_000;
    // 120 beats a minute for four beats, then 150 (17,640 frames a beat) from beat 4
    const g = gridOf(&.{ 0, 4 * 22_050 }, &.{ 0, 4 }, at150);
    // from beat 2, four beats: two at 120 and two at 150
    try testing.expectEqual(points.Loop{ .in = 2 * 22_050, .out = 4 * 22_050 + 2 * 17_640 }, try g.loopOf(2 * 22_050, 4, length));
}

test "a loop of beats is refused with no beats' places, for no beats, and past the track's end" {
    const length: Frames = 100_000;
    const none: Grid = .{ .none = .no_source };
    const tempo_only: Grid = .{ .tempo = at120 };
    try testing.expectError(error.NoBeats, none.loopOf(1_000, 4, length));
    try testing.expectError(error.NoBeats, tempo_only.loopOf(1_000, 4, length));
    const g = gridOf(&.{0}, &.{0}, at120);
    try testing.expectError(error.EmptyLoop, g.loopOf(1_000, 0, length));
    // four beats from 20,000 end at 108,200: past a track of 100,000, refused and not cut
    try testing.expectError(error.OutOfTrack, g.loopOf(20_000, 4, length));
    // a loop ending on the track's last frame's end is whole
    try testing.expectEqual(points.Loop{ .in = length - 4 * 22_050, .out = length }, try g.loopOf(length - 4 * 22_050, 4, length));
    try testing.expectError(error.OutOfTrack, g.loopOf(length, 4, length));
}
