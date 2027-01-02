//! A track's beat grid: where its beats are in its own audio. docs/spec/grid.md.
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
//!
//! LIFETIME. A `Grid` is a value with no pointer in it: it may be copied and published. It
//! is about 3.4 KiB, so it is placed in memory reserved for it, never put on a small stack.
const std = @import("std");
const constants = @import("../constants.zig");
const units = @import("../units.zig");
const points = @import("points.zig");
const timing = @import("../timing.zig");

const Beats = units.Beats;
const BeatFrames = units.BeatFrames;
const Frames = units.Frames;
const Sections = timing.Sections;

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

/// A place in a track finer than a frame: a frame, and 2^-32 parts of the way to the next.
pub const Place = struct { frame: Frames, part: u32 = 0 };

/// Anchors and the tempo after the last. Sorted, strictly increasing in frame and in beat;
/// `count` in use, at least one in a grid that `holds`.
pub const Anchors = struct {
    count: u16,
    /// The tempo after the last anchor, and of a single one before it too. Before the first of
    /// several, the first stretch's is carried back.
    tail: BeatFrames,
    /// Where its bars are. A source that states none has them taken: 4/4 from beat 0.
    sections: Sections = .taken,
    frames: [max_anchors]Frames,
    beats: [max_anchors]u32,

    /// A grid of the anchors `frames` and `beats`, alike in length, and a tail tempo; its
    /// bars taken.
    /// `TooMany` for more than `max_anchors`: refused, never cut.
    pub fn of(frames: []const Frames, beats: []const u32, tail: BeatFrames) error{TooMany}!Anchors {
        std.debug.assert(frames.len == beats.len);
        if (frames.len > max_anchors) return error.TooMany;
        var a: Anchors = .{ .count = @intCast(frames.len), .tail = tail, .frames = undefined, .beats = undefined };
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
        return self.beatOn(.{ .frame = frame });
    }

    /// The same at a place between two frames: the last whole micro-beat reached.
    pub fn beatOn(self: *const Anchors, place: Place) Beats {
        const seg = self.segment(self.byFrame(place.frame));
        const df: i128 = @as(i128, place.frame) - seg.frame;
        // held at the type's ends for a frame no track has
        return std.math.lossyCast(Beats, seg.beats() + @divFloor(df * seg.num + ((seg.num * place.part) >> 32), seg.den));
    }

    /// How many of the track's beats lie between two frames, in 2^-16 of a micro-beat: for what
    /// is added up, as a loop's returns are. For frames below 2^56, which every track's are.
    pub fn fineBetween(self: *const Anchors, from: Frames, to: Frames) i64 {
        return std.math.lossyCast(i64, self.fineAt(to) - self.fineAt(from));
    }

    fn fineAt(self: *const Anchors, frame: Frames) i128 {
        const seg = self.segment(self.byFrame(frame));
        return (@as(i128, seg.beats()) << 16) + units.divNearest(((@as(i128, frame) - seg.frame) * seg.num) << 16, seg.den);
    }

    /// The first frame at which the track's beat is at least `at`; null when that frame is
    /// before the file's first. So a beat less than a frame before the file is at frame 0.
    pub fn frameAt(self: *const Anchors, at: Beats) ?Frames {
        const first = self.reached(at);
        const frame = first.whole + @intFromBool(first.part != 0);
        return if (frame < 0) null else std.math.lossyCast(Frames, frame);
    }

    /// The first place at which the track's beat is at least `at`, to a part of a frame; null
    /// when that is before the file's first frame.
    pub fn placeAt(self: *const Anchors, at: Beats) ?Place {
        const first = self.reached(at);
        return if (first.whole < 0) null else .{ .frame = std.math.lossyCast(Frames, first.whole), .part = first.part };
    }

    /// The same, before the file's first frame as well.
    fn reached(self: *const Anchors, at: Beats) struct { whole: i128, part: u32 } {
        const seg = self.segment(self.byBeat(at));
        const over = (@as(i128, at) - seg.beats()) * seg.den;
        // rounded up, so it may be a whole frame
        const part = -@divFloor(-(@mod(over, seg.num) << 32), seg.num);
        return .{ .whole = seg.frame + @divFloor(over, seg.num) + (part >> 32), .part = @truncate(@as(u128, @intCast(part))) };
    }

    /// The frame `by` micro-beats on from `frame`, or back from it when `by` is negative, to
    /// the nearest frame; null when it is before the file's first frame. Within one stretch
    /// of tempo it is the same count of frames from every frame and both ways, exactly, so a
    /// jump on and a jump back leave a deck on the frame it began on. Across a change of
    /// tempo the beat at `frame` is carried to 2^-16 of a micro-beat, far finer than a frame.
    /// For a track of less than 2^56 frames.
    pub fn frameOn(self: *const Anchors, frame: Frames, by: Beats) ?Frames {
        const s = self.byFrame(frame);
        const t = self.byBeat(self.beatAt(frame) +| by);
        const from = self.segment(s);
        const landed: i128 = if (s == t) @as(i128, frame) + units.divNearest(@as(i128, by) * from.den, from.num) else across: {
            const to = self.segment(t);
            const fine = 16;
            const part = units.divNearest(((@as(i128, frame) - from.frame) * from.num) << fine, from.den);
            const on = ((@as(i128, from.beats()) - to.beats() + by) << fine) + part;
            break :across to.frame + units.divNearest(on * to.den, to.num << fine);
        };
        return if (landed < 0) null else std.math.lossyCast(Frames, landed);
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

pub const Grid = union(enum) {
    /// No beats: the track can neither follow nor lead.
    none: Why,
    /// A tempo and no beat's place: the track's tempo can be matched, its beats cannot.
    tempo: BeatFrames,
    /// Every beat has a place.
    grid: Anchors,

    /// What a grid must be to be one, in a track `length` frames long, so that whoever
    /// reads it checks nothing: a tempo that is some tempo; anchors at least one and at
    /// most `max_anchors`, strictly increasing in frame and in beat, each inside the track,
    /// a tail that is some tempo, and sections that hold. Some tempo is a beat of `beat_frames_min` to
    /// `beat_frames_max` frames, in every stretch between two anchors as in the tail: what
    /// the readers' arithmetic is bounded by. Work bounded by `max_anchors`.
    pub fn holds(self: *const Grid, length: Frames) bool {
        switch (self.*) {
            .none => return true,
            .tempo => |t| return someTempo(t),
            .grid => |*a| {
                if (a.count == 0 or a.count > max_anchors or !someTempo(a.tail) or !a.sections.holds()) return false;
                for (0..a.count) |i| {
                    if (a.frames[i] >= length) return false;
                    if (i == 0) continue;
                    if (a.frames[i] <= a.frames[i - 1] or a.beats[i] <= a.beats[i - 1]) return false;
                    const frames: u128 = a.frames[i] - a.frames[i - 1];
                    const beats: u128 = a.beats[i] - a.beats[i - 1];
                    if (frames < beats * beat_frames_min or frames > beats * beat_frames_max) return false;
                }
                return true;
            },
        }
    }

    const beat_frames_min = constants.grid.beat_frames_min;
    const beat_frames_max = constants.grid.beat_frames_max;

    /// Whether a tempo, as frames a beat, is one a grid holds.
    fn someTempo(tempo: BeatFrames) bool {
        const one = 1 << constants.tempo.beat_frames_fraction_bits;
        return tempo >= beat_frames_min * one and tempo <= beat_frames_max * one;
    }

    /// Where in the track's bars a frame is: what its beat pulse is drawn from. Null where
    /// no beat has a place.
    pub fn barAt(self: *const Grid, frame: Frames) ?timing.Bar {
        return switch (self.*) {
            .none, .tempo => null,
            .grid => |*a| a.sections.barAt(a.beatAt(frame)),
        };
    }

    /// Why a loop of beats is refused.
    pub const LoopError = error{
        /// The grid is `none`: a loop of beats needs a beat's length.
        NoBeats,
        /// The loop would start at or past the track's end, or end past it. It is never
        /// cut short.
        OutOfTrack,
        /// A loop of no beats, or of less.
        EmptyLoop,
    };

    /// A loop `beats` long (micro-beats: `units.beat` is one beat, and a part of a beat is
    /// a length too), from the frame `from`, in a track `length` frames long. It starts at
    /// `from`, on a beat or not. With every beat's place (`grid`) it ends at the first frame
    /// at which the track's beat is `beats` on, so across a change of tempo it is that many
    /// of the grid's beats long: two searches of the anchors. With a tempo alone it ends
    /// the first frame that many of the tempo's beats after `from`. Exact in 128-bit
    /// integers, and never shorter than a frame.
    pub fn loopOf(self: *const Grid, from: Frames, beats: Beats, length: Frames) LoopError!points.Loop {
        if (from >= length) return error.OutOfTrack;
        if (beats <= 0) return error.EmptyLoop;
        const out: Frames = switch (self.*) {
            .none => return error.NoBeats,
            .tempo => |tempo| from +| @max(1, std.math.lossyCast(Frames, divCeil(@as(u128, @intCast(beats)) * tempo, beat_fixed))),
            // a beat past `from`'s is at a frame past it: `frameAt` gives the first frame at
            // which the beat is reached
            .grid => |*a| a.frameAt(a.beatAt(from) + beats).?,
        };
        std.debug.assert(out > from);
        if (out > length) return error.OutOfTrack;
        return .{ .in = from, .out = out };
    }

    /// The tempo at a frame, as a beat's length there: the grid's in the stretch the frame
    /// is in, a tempo alone the whole track's. Null with no beat's length (`none`).
    pub fn beatFramesAt(self: *const Grid, frame: Frames) ?BeatFrames {
        return switch (self.*) {
            .none => null,
            .tempo => |tempo| tempo,
            .grid => |*anchors| anchors.beatFrames(frame),
        };
    }

    /// The beats a stretch of the track is long, from `loop.in` to `loop.out`, in
    /// micro-beats, rounded down; null with no beat's length (`none`), and for a stretch
    /// that ends before it starts.
    pub fn beatsIn(self: *const Grid, loop: points.Loop) ?Beats {
        if (loop.out < loop.in) return null;
        return switch (self.*) {
            .none => null,
            .tempo => |tempo| std.math.lossyCast(Beats, @as(u128, loop.out - loop.in) * beat_fixed / tempo),
            .grid => |*a| a.beatAt(loop.out) -| a.beatAt(loop.in),
        };
    }

    /// The power of two of beats `loop` is long, when it is one: the loop of two to that
    /// power beats from its start (`loopOf`) ends within a frame of its end, so a loop made
    /// from two beats' frames is one as a loop made by `loopOf` is. Null for any other loop,
    /// and with no beat's length. A bounded count of steps and at most one `loopOf`.
    pub fn expOf(self: *const Grid, loop: points.Loop, length: Frames) ?i8 {
        if (loop.out <= loop.in) return null;
        const have = self.beatsIn(loop) orelse return null;
        var exp: i8 = loop_min_exp;
        while (exp <= loop_max_exp) : (exp += 1) {
            const beats = beatsOf(exp).?;
            // within a quarter of the length: no two powers of two are
            if (@as(u128, @abs(have -| beats)) * 4 > beats) continue;
            const exact = self.loopOf(loop.in, beats, length +| 1) catch return null;
            const off = if (exact.out > loop.out) exact.out - loop.out else loop.out - exact.out;
            return if (off <= 1) exp else null;
        }
        return null;
    }

    /// Whether `frame` is in the first half of its beat: where something that shows the beat
    /// is lit. Null with no beat's place (`none`, `tempo`).
    pub fn firstHalf(self: *const Grid, frame: Frames) ?bool {
        return switch (self.*) {
            .none, .tempo => null,
            .grid => |*a| @mod(a.beatAt(frame), units.beat) < @divExact(units.beat, 2),
        };
    }

    /// The frame of the grid's beat nearest `frame`, in a track `length` frames long: where
    /// a point set there is put, on the beat. Null with no beat's place (`none`, `tempo`),
    /// and when the nearest beat is past the track's end. A beat before the file's first
    /// frame has none, and the beat after it is taken.
    pub fn beatNear(self: *const Grid, frame: Frames, length: Frames) ?Frames {
        const a = switch (self.*) {
            .none, .tempo => return null,
            .grid => |*a| a,
        };
        const near = @divFloor(a.beatAt(frame) + @divExact(units.beat, 2), units.beat) * units.beat;
        const at = a.frameAt(near) orelse a.frameAt(near + units.beat).?;
        return if (at < length) at else null;
    }

    /// The frame of the first of the grid's beats at or after `frame`: the beat a deck there
    /// is coming to, a deck on a beat's frame being on it. Null with no beat's place, and
    /// when that beat is past the track's end.
    pub fn beatFrom(self: *const Grid, frame: Frames, length: Frames) ?Frames {
        const a = switch (self.*) {
            .none, .tempo => return null,
            .grid => |*a| a,
        };
        const before = @divFloor(a.beatAt(frame), units.beat) * units.beat;
        const at = if (a.frameAt(before)) |on| (if (on == frame) on else a.frameAt(before + units.beat).?) else a.frameAt(before + units.beat).?;
        return if (at < length) at else null;
    }

    /// Why a jump of beats has no frame.
    pub const JumpError = error{
        /// The grid is `none`: a jump of beats needs a beat's length.
        NoBeats,
        /// The jump would land before the file's first frame.
        BeforeStart,
    };

    /// The frame `beats` on from `frame`, or back from it when `beats` is negative
    /// (micro-beats): where a jump of beats lands, to the nearest frame. Where the tempo
    /// does not change on the way it is the same count of frames on as back, from every
    /// frame, so jumps on and back never walk a deck off the frame it began on; with every
    /// beat's place and a change of tempo on the way, it is that many of the grid's beats
    /// (`Anchors.frameOn`). The track's end is the caller's to hold it to.
    pub fn frameOn(self: *const Grid, frame: Frames, beats: Beats) JumpError!Frames {
        switch (self.*) {
            .none => return error.NoBeats,
            .tempo => |tempo| {
                const by = std.math.lossyCast(Frames, (@as(u128, @abs(beats)) * tempo + beat_fixed / 2) / beat_fixed);
                if (beats >= 0) return frame +| by;
                return if (by <= frame) frame - by else error.BeforeStart;
            },
            .grid => |*a| return a.frameOn(frame, beats) orelse error.BeforeStart,
        }
    }

    /// One beat in the fixed point a tempo's frames a beat are in.
    const beat_fixed: u128 = @as(u128, units.beat) << constants.tempo.beat_frames_fraction_bits;

    fn divCeil(num: u128, den: u128) u128 {
        return (num + den - 1) / den;
    }
};

/// The shortest and the longest loop of beats, as powers of two of a beat.
pub const loop_min_exp = constants.grid.loop_min_exp;
pub const loop_max_exp = constants.grid.loop_max_exp;

/// Two to the power `exp` beats, in micro-beats: a beat loop's length. Null for a power
/// outside `loop_min_exp` to `loop_max_exp`.
pub fn beatsOf(exp: i8) ?Beats {
    if (exp < loop_min_exp or exp > loop_max_exp) return null;
    return if (exp >= 0) units.beat << @intCast(exp) else units.beat >> @intCast(-exp);
}

comptime {
    // the shortest loop of beats is a whole count of micro-beats
    std.debug.assert((units.beat >> -loop_min_exp) << -loop_min_exp == units.beat);
}

const testing = std.testing;

/// 120 beats a minute at 44,100 Hz: exactly 22,050 frames a beat.
const at120 = units.beatFramesFromMicroBpm(44_100, 120_000_000);
const at150 = units.beatFramesFromMicroBpm(44_100, 150_000_000);

fn gridOf(frames: []const Frames, beats: []const u32, tail: BeatFrames) Grid {
    return .{ .grid = Anchors.of(frames, beats, tail) catch unreachable };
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
    try testing.expect((Grid{ .tempo = at120 }).holds(1));
    try testing.expect(!(Grid{ .tempo = 0 }).holds(1));
    // a beat of less than a frame, or of more than 2^24 frames, is no tempo: alone, as a
    // tail, and between two anchors
    try testing.expect((Grid{ .tempo = 1 << 32 }).holds(1));
    try testing.expect(!(Grid{ .tempo = (1 << 32) - 1 }).holds(1));
    try testing.expect((Grid{ .tempo = 1 << 56 }).holds(1));
    try testing.expect(!(Grid{ .tempo = (1 << 56) + 1 }).holds(1));
    try testing.expect(!gridOf(&.{100}, &.{0}, 1).holds(44_100));
    try testing.expect(gridOf(&.{ 100, 102 }, &.{ 0, 2 }, at120).holds(44_100));
    try testing.expect(!gridOf(&.{ 100, 102 }, &.{ 0, 3 }, at120).holds(44_100));
    // four thousand million beats in a frame: what a source's nonsense can say
    try testing.expect(!gridOf(&.{ 44_100, 44_101, 88_200 }, &.{ 0, 4_000_000_000, 4_000_000_001 }, at120).holds(100_000));
    try testing.expect(!gridOf(&.{ 0, (1 << 24) + 1 }, &.{ 0, 1 }, at120).holds(1 << 25));
}

test "more anchors than a grid holds are refused, never cut" {
    var frames: [max_anchors + 1]Frames = undefined;
    var beats: [max_anchors + 1]u32 = undefined;
    for (&frames, &beats, 0..) |*f, *b, i| {
        f.* = i;
        b.* = @intCast(i);
    }
    try testing.expectError(error.TooMany, Anchors.of(&frames, &beats, at120));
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
    try testing.expectEqual(points.Loop{ .in = 22_050, .out = 5 * 22_050 }, try g.loopOf(22_050, 4 * units.beat, length));
    // from between two beats it starts where it was asked, and is four beats long
    try testing.expectEqual(points.Loop{ .in = 1_000, .out = 1_000 + 4 * 22_050 }, try g.loopOf(1_000, 4 * units.beat, length));
    try testing.expectEqual(points.Loop{ .in = 1_000, .out = 1_000 + 8 * 22_050 }, try g.loopOf(1_000, 8 * units.beat, length));
    // a grid whose first anchor is past the track's start carries its tempo back to it
    const late = gridOf(&.{44_100}, &.{2}, at120);
    try testing.expectEqual(points.Loop{ .in = 0, .out = 4 * 22_050 }, try late.loopOf(0, 4 * units.beat, length));
}

test "a loop of beats across a change of tempo is that many of the grid's beats long" {
    const length: Frames = 10_000_000;
    // 120 beats a minute for four beats, then 150 (17,640 frames a beat) from beat 4
    const g = gridOf(&.{ 0, 4 * 22_050 }, &.{ 0, 4 }, at150);
    // from beat 2, four beats: two at 120 and two at 150
    try testing.expectEqual(points.Loop{ .in = 2 * 22_050, .out = 4 * 22_050 + 2 * 17_640 }, try g.loopOf(2 * 22_050, 4 * units.beat, length));
}

test "a loop of beats is refused with no beat's length, for no beats, and past the track's end" {
    const length: Frames = 100_000;
    const none: Grid = .{ .none = .no_source };
    try testing.expectError(error.NoBeats, none.loopOf(1_000, 4 * units.beat, length));
    const g = gridOf(&.{0}, &.{0}, at120);
    try testing.expectError(error.EmptyLoop, g.loopOf(1_000, 0, length));
    try testing.expectError(error.EmptyLoop, g.loopOf(1_000, -units.beat, length));
    // four beats from 20,000 end at 108,200: past a track of 100,000, refused and not cut
    try testing.expectError(error.OutOfTrack, g.loopOf(20_000, 4 * units.beat, length));
    // a loop ending on the track's last frame's end is whole
    try testing.expectEqual(points.Loop{ .in = length - 4 * 22_050, .out = length }, try g.loopOf(length - 4 * 22_050, 4 * units.beat, length));
    try testing.expectError(error.OutOfTrack, g.loopOf(length, 4 * units.beat, length));
}

test "a part of a beat is a loop's length: a quarter and a half of one, exact where the tempo gives whole frames" {
    const length: Frames = 10_000_000;
    const g = gridOf(&.{0}, &.{0}, at120);
    try testing.expectEqual(points.Loop{ .in = 22_050, .out = 22_050 + 11_025 }, try g.loopOf(22_050, units.beat / 2, length));
    // a quarter of 22,050 frames is 5,512.5: the first frame that has reached the beat
    try testing.expectEqual(points.Loop{ .in = 22_050, .out = 22_050 + 5_513 }, try g.loopOf(22_050, units.beat / 4, length));
    try testing.expectEqual(@as(?Beats, units.beat / 2), g.beatsIn(.{ .in = 22_050, .out = 22_050 + 11_025 }));
}

test "with a tempo alone a loop of beats is that many of the tempo's beats from where it is asked" {
    const length: Frames = 10_000_000;
    const g: Grid = .{ .tempo = at120 };
    try testing.expectEqual(points.Loop{ .in = 1_000, .out = 1_000 + 4 * 22_050 }, try g.loopOf(1_000, 4 * units.beat, length));
    try testing.expectEqual(points.Loop{ .in = 1_000, .out = 1_000 + 5_513 }, try g.loopOf(1_000, units.beat / 4, length));
    try testing.expectError(error.OutOfTrack, g.loopOf(length - 1_000, units.beat, length));
    try testing.expectEqual(@as(?Beats, 4 * units.beat), g.beatsIn(.{ .in = 1_000, .out = 1_000 + 4 * 22_050 }));
    try testing.expectEqual(@as(?i8, 2), g.expOf(.{ .in = 1_000, .out = 1_000 + 4 * 22_050 }, length));
    try testing.expectEqual(@as(?Beats, null), (Grid{ .none = .no_source }).beatsIn(.{ .in = 0, .out = 1 }));
}

test "the powers of two of a beat a loop is long: each from its own loop, one made of two beats' frames, and none for any other" {
    const length: Frames = 100_000_000;
    // 128 beats a minute at 44,100: 20,671.875 frames a beat, so a beat's frame is rounded
    const tempo = units.beatFramesFromMicroBpm(44_100, 128_000_000);
    const g = gridOf(&.{1_234}, &.{0}, tempo);
    var exp: i8 = loop_min_exp;
    while (exp <= 10) : (exp += 1) {
        const loop = try g.loopOf(50_000, beatsOf(exp).?, length);
        try testing.expectEqual(@as(?i8, exp), g.expOf(loop, length));
    }
    // from beat 3's frame to beat 7's, each the first frame that has reached its beat
    const a = &g.grid;
    const four: points.Loop = .{ .in = a.frameAt(3 * units.beat).?, .out = a.frameAt(7 * units.beat).? };
    try testing.expectEqual(@as(?i8, 2), g.expOf(four, length));
    // two frames longer is no loop of beats; nor is three beats, nor one of no length
    try testing.expectEqual(@as(?i8, null), g.expOf(.{ .in = four.in, .out = four.out + 2 }, length));
    try testing.expectEqual(@as(?i8, null), g.expOf(.{ .in = four.in, .out = a.frameAt(6 * units.beat).? }, length));
    try testing.expectEqual(@as(?i8, null), g.expOf(.{ .in = 5, .out = 5 }, length));
    try testing.expectEqual(@as(?i8, null), (Grid{ .none = .too_many }).expOf(four, length));
    // a loop that ends on the track's end is one still
    const last = try g.loopOf(50_000, 4 * units.beat, length);
    try testing.expectEqual(@as(?i8, 2), g.expOf(last, last.out));
    try testing.expectEqual(@as(?Beats, null), beatsOf(loop_min_exp - 1));
    try testing.expectEqual(@as(?Beats, null), beatsOf(loop_max_exp + 1));
    try testing.expectEqual(@as(?Beats, units.beat / 64), beatsOf(-6));
}

test "the beat nearest a frame and the beat a frame is coming to: on a beat's frame both are it; none with no beat's place, nor past the track's end" {
    const length: Frames = 1_000_000;
    // 128 beats a minute at 44,100: 20,671.875 frames a beat, the first at frame 1,234
    const g = gridOf(&.{1_234}, &.{0}, units.beatFramesFromMicroBpm(44_100, 128_000_000));
    const a = &g.grid;
    for (0..40) |n| {
        const on = a.frameAt(@as(Beats, @intCast(n)) * units.beat).?;
        const next = a.frameAt(@as(Beats, @intCast(n + 1)) * units.beat).?;
        try testing.expectEqual(@as(?Frames, on), g.beatNear(on, length));
        try testing.expectEqual(@as(?Frames, on), g.beatFrom(on, length));
        // a frame past it, it is still the nearest, and the next is the one to come
        try testing.expectEqual(@as(?Frames, on), g.beatNear(on + 1, length));
        try testing.expectEqual(@as(?Frames, next), g.beatFrom(on + 1, length));
        // past half way the next is the nearest
        try testing.expectEqual(@as(?Frames, on), g.beatNear(on + 10_000, length));
        try testing.expectEqual(@as(?Frames, next), g.beatNear(on + 11_000, length));
        try testing.expectEqual(@as(?Frames, next), g.beatFrom(next - 1, length));
    }
    // before the first anchor the tempo is carried back: beat -1 falls before the file
    try testing.expectEqual(@as(?Frames, 1_234), g.beatNear(0, length));
    try testing.expectEqual(@as(?Frames, 1_234), g.beatFrom(0, length));
    // the last beat inside a track of 30,000 frames is beat 1, at 21,906
    try testing.expectEqual(@as(?Frames, 21_906), g.beatNear(29_999, 30_000));
    try testing.expectEqual(@as(?Frames, null), g.beatFrom(29_999, 30_000));
    try testing.expectEqual(@as(?Frames, null), g.beatNear(40_000, 41_000));
    const tempo_only: Grid = .{ .tempo = at120 };
    try testing.expectEqual(@as(?Frames, null), tempo_only.beatNear(5, length));
    try testing.expectEqual(@as(?Frames, null), tempo_only.beatFrom(5, length));
    try testing.expectEqual(@as(?Frames, null), (Grid{ .none = .no_source }).beatFrom(5, length));
}

test "the half of its beat a frame is in: the first from the beat's own frame to before its middle, before the first anchor too; none with no beat's place" {
    const one = 22_050;
    const grid = gridOf(&.{1_000}, &.{0}, at120);
    for ([_]u64{ 0, 1, 7 }) |n| {
        const beat = 1_000 + n * one;
        try testing.expectEqual(true, grid.firstHalf(beat).?);
        try testing.expectEqual(true, grid.firstHalf(beat + one / 2 - 1).?);
        try testing.expectEqual(false, grid.firstHalf(beat + one / 2).?);
        try testing.expectEqual(false, grid.firstHalf(beat + one - 1).?);
    }
    try testing.expectEqual(false, grid.firstHalf(999).?);
    try testing.expectEqual(null, (Grid{ .tempo = at120 }).firstHalf(0));
    try testing.expectEqual(null, (Grid{ .none = .no_source }).firstHalf(0));
}

test "the frame a number of beats on or back: by the grid's beats across a change of tempo, a loop's beats on from its start its end; by a tempo's frames; none before the file's first frame, nor with no beat's length" {
    // 120 beats a minute for four beats, then 150 (17,640 frames a beat) from beat 4
    const g = gridOf(&.{ 0, 4 * 22_050 }, &.{ 0, 4 }, at150);
    try testing.expectEqual(@as(Frames, 4 * 22_050 + 2 * 17_640), try g.frameOn(2 * 22_050, 4 * units.beat));
    try testing.expectEqual(@as(Frames, 2 * 22_050), try g.frameOn(4 * 22_050 + 2 * 17_640, -4 * units.beat));
    // between two beats it keeps its part of the beat: 1,000 frames past beat 1, to past beat 2
    try testing.expectEqual(@as(Frames, 2 * 22_050 + 1_000), try g.frameOn(22_050 + 1_000, units.beat));
    try testing.expectEqual(@as(Frames, 11_025), try g.frameOn(0, @divExact(units.beat, 2)));
    try testing.expectEqual(@as(Frames, 0), try g.frameOn(22_050, -units.beat));
    try testing.expectError(error.BeforeStart, g.frameOn(22_050, -8 * units.beat));
    const loop = try g.loopOf(30_000, 4 * units.beat, 10_000_000);
    try testing.expectEqual(loop.out, try g.frameOn(loop.in, 4 * units.beat));

    const tempo_only: Grid = .{ .tempo = at120 };
    try testing.expectEqual(@as(Frames, 1_000 + 4 * 22_050), try tempo_only.frameOn(1_000, 4 * units.beat));
    try testing.expectEqual(@as(Frames, 50_000 - 22_050), try tempo_only.frameOn(50_000, -units.beat));
    try testing.expectError(error.BeforeStart, tempo_only.frameOn(1_000, -units.beat));
    try testing.expectError(error.NoBeats, (Grid{ .none = .no_source }).frameOn(1_000, units.beat));
}

test "jumps of beats on and back leave a frame where it began: within one tempo the same count of frames both ways, from every frame; across a change of tempo, the grid's beats" {
    // 128 beats a minute: 20,671.875 frames a beat, no whole number
    const at128 = units.beatFramesFromMicroBpm(44_100, 128_000_000);
    const g = gridOf(&.{1_000}, &.{0}, at128);
    var frame: Frames = 100_000;
    for (0..20) |_| {
        frame = try g.frameOn(frame, units.beat);
        frame = try g.frameOn(frame, -units.beat);
    }
    try testing.expectEqual(@as(Frames, 100_000), frame);
    // the same count from any frame, a beat's frames to the nearest
    try testing.expectEqual(@as(Frames, 20_672), try g.frameOn(0, units.beat));
    try testing.expectEqual(@as(Frames, 7 + 20_672), try g.frameOn(7, units.beat));
    try testing.expectEqual(@as(Frames, 500_000 - 20_672), try g.frameOn(500_000, -units.beat));
    for ([_]i8{ -6, -1, 3 }) |exp| {
        const by = beatsOf(exp).?;
        try testing.expectEqual(@as(Frames, 31_337), try g.frameOn(try g.frameOn(31_337, by), -by));
    }

    // two tempos: four beats at 120, then 150 after the anchor at 88,200. From a beat and a
    // half before the change, two beats on are a beat and a half of 22,050 and a half of
    // 17,640; and back from there is where it began
    const two = gridOf(&.{ 0, 88_200 }, &.{ 0, 4 }, at150);
    const from: Frames = 88_200 - 33_075;
    const on = try two.frameOn(from, 2 * units.beat);
    try testing.expectEqual(@as(Frames, 88_200 + 8_820), on);
    try testing.expectEqual(from, try two.frameOn(on, -2 * units.beat));
    var walked: Frames = 70_001;
    for (0..20) |_| {
        walked = try two.frameOn(walked, 2 * units.beat);
        walked = try two.frameOn(walked, -2 * units.beat);
    }
    try testing.expectEqual(@as(Frames, 70_001), walked);
    try testing.expectError(error.BeforeStart, two.frameOn(10, -units.beat));
}

test "the grid's readers given what no track has: no overflow, an answer held at its type's end or none" {
    const tempo_only: Grid = .{ .tempo = at120 };
    const g = gridOf(&.{0}, &.{0}, at120);
    // a stretch that ends before it starts has no length in beats
    try testing.expectEqual(@as(?Beats, null), tempo_only.beatsIn(.{ .in = 10, .out = 5 }));
    try testing.expectEqual(@as(?Beats, null), g.beatsIn(.{ .in = 10, .out = 5 }));
    // a loop from the last frame a count holds
    const far = std.math.maxInt(Frames) - 1;
    try testing.expectEqual(points.Loop{ .in = far, .out = std.math.maxInt(Frames) }, try tempo_only.loopOf(far, units.beat, std.math.maxInt(Frames)));
    _ = g.grid.beatAt(std.math.maxInt(Frames));
    // a tempo below any a grid holds, read all the same: a loop is no power of two of beats
    const tiny: Grid = .{ .tempo = 1 };
    try testing.expectEqual(@as(?i8, null), tiny.expOf(.{ .in = 0, .out = 4_096 }, 10_000));
}

test "the tempo at a frame: the grid's in the stretch the frame is in, a tempo alone the whole track's, none with no beats" {
    // four beats of 22,050 frames (120 a minute), then 150 a minute
    const g = gridOf(&.{ 0, 88_200 }, &.{ 0, 4 }, at150);
    try testing.expectEqual(@as(?BeatFrames, at120), g.beatFramesAt(0));
    try testing.expectEqual(@as(?BeatFrames, at120), g.beatFramesAt(88_199));
    try testing.expectEqual(@as(?BeatFrames, at150), g.beatFramesAt(88_200));
    try testing.expectEqual(@as(?BeatFrames, at150), g.beatFramesAt(10_000_000));
    try testing.expectEqual(@as(?BeatFrames, at120), (Grid{ .tempo = at120 }).beatFramesAt(5));
    try testing.expectEqual(@as(?BeatFrames, null), (Grid{ .none = .no_source }).beatFramesAt(5));
}

test "a place between two frames and the beat there, both ways, across a change of tempo and before the first anchor" {
    const g = gridOf(&.{ 1_000, 23_050 + 1, 60_000 }, &.{ 0, 1, 3 }, units.beatFramesFromMicroBpm(44_100, 133_333_333));
    const a = &g.grid;
    // half of the first stretch's 22,051 frames
    try testing.expectEqual(@as(Beats, 500_000), a.beatOn(.{ .frame = 12_025, .part = 1 << 31 }));
    try testing.expectEqual(Place{ .frame = 12_025, .part = 1 << 31 }, a.placeAt(500_000).?);
    try testing.expectEqual(@as(Frames, 12_026), a.frameAt(500_000).?);
    try testing.expectEqual(@as(Beats, 499_999), a.beatOn(.{ .frame = 12_025, .part = (1 << 31) - 1 }));
    var at: Beats = -45_000;
    while (at < 9_000_000) : (at += 7_919) {
        const p = a.placeAt(at) orelse continue;
        try testing.expectEqual(at, a.beatOn(p));
        const fixed = (@as(u128, p.frame) << 32 | p.part) - 1;
        try testing.expectEqual(at - 1, a.beatOn(.{ .frame = @intCast(fixed >> 32), .part = @truncate(fixed) }));
    }
    // a beat on a frame is there and no part past it
    try testing.expectEqual(Place{ .frame = 60_000 }, a.placeAt(3 * units.beat).?);
    try testing.expectEqual(@as(?Place, null), a.placeAt(-1_000_000));
    // a beat less than 2^-32 of a frame short of a frame is on it
    const near = gridOf(&.{0}, &.{0}, 85233626202203);
    try testing.expectEqual(Place{ .frame = 61550930025255 }, near.grid.placeAt(3101583767769133).?);
}

test "where a frame is in the track's bars; none with no beat's place" {
    var g = gridOf(&.{1_000}, &.{0}, at120);
    g.grid.sections = try .of(&.{.{ .from = units.beat, .signature = .{ .count = 3, .unit = 4, .units_a_beat = 1 }, .one = .set }});
    try testing.expect(g.holds(10 * 44_100));
    for (0..3) |n| {
        const bar = g.barAt(1_000 + 22_050 * (1 + n) + 11_025).?;
        try testing.expectEqual(@as(u8, @intCast(n)), bar.place.segment);
        try testing.expectEqual(@as(u16, 1 << 15), bar.place.part);
        try testing.expectEqual(@as(i64, 0), bar.number);
    }
    try testing.expectEqual(@as(?timing.Bar, null), (Grid{ .tempo = at120 }).barAt(0));
    try testing.expectEqual(@as(?timing.Bar, null), (Grid{ .none = .no_source }).barAt(0));
    // a grid is none with sections that are not
    g.grid.sections.count = 0;
    try testing.expect(!g.holds(10 * 44_100));
}

test "a grid whose first stretch gives way keeps its bars at the same sound" {
    var whole = gridOf(&.{ 100, 88_300, 264_700 }, &.{ 0, 4, 14 }, at120);
    whole.grid.sections = try .of(&.{
        .{ .from = 2 * units.beat, .signature = .{ .count = 3, .unit = 4, .units_a_beat = 1 }, .one = .set },
        .{ .from = 9 * units.beat, .signature = .common, .one = .stated },
    });
    // the same audio begun 50,000 frames later: its first anchor is before the file
    var cut = gridOf(&.{ 38_300, 214_700 }, &.{ 4, 14 }, at120);
    cut.grid.sections = whole.grid.sections;
    var frame: Frames = 88_300;
    while (frame < 500_000) : (frame += 997) try testing.expectEqual(whole.barAt(frame).?, cut.barAt(frame - 50_000).?);
}

test "a beat less than a frame before the file's first is at that frame, and to a part of a frame it is nowhere" {
    // a track cut on its beat: beat 0 is 0.18 of a frame before it
    const g = gridOf(&.{22_050}, &.{1}, units.beatFramesFromMicroBpm(44_100, 119_999_000));
    try testing.expectEqual(@as(?Place, null), g.grid.placeAt(0));
    try testing.expectEqual(@as(?Frames, 0), g.grid.frameAt(0));
    try testing.expectEqual(@as(?Frames, 0), g.beatNear(5_000, 44_100));
    try testing.expectEqual(@as(?Frames, 0), g.beatFrom(0, 44_100));
    // a frame before it and more is before the file
    const early = gridOf(&.{22_049}, &.{1}, at120);
    try testing.expectEqual(@as(?Frames, null), early.grid.frameAt(0));
}
