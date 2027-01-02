//! A deck kept to a clock: the speed of its next block, so that its track's beats fall on the
//! clock's, and how it is brought in from elsewhere in the beat. docs/spec/timing.md, A deck
//! kept to a clock.
//!
//! The speed comes from the two tempos and the distance from the two places, each worked out
//! anew for every block, so nothing adds up. Integers only, and a constant amount of work.
const std = @import("std");
const units = @import("../units.zig");
const constants = @import("../constants.zig");
const clock_ = @import("clock.zig");
const grid = @import("../model/grid.zig");

const Beats = units.Beats;
const BeatFrames = units.BeatFrames;
const Clock = clock_.Clock;
const Moment = clock_.Moment;
const beat = units.beat;

/// Frames of the track for one of the clock's, in 2^-32: a deck's `sinc.position.Step`.
pub const Speed = i64;
const one: Speed = 1 << 32;

/// A deck's tempo as a share of the clock's.
pub const Factor = enum(u8) {
    half,
    same,
    double,

    /// Twice the share, a whole number.
    fn twice(self: Factor) i128 {
        return switch (self) {
            .half => 1,
            .same => 2,
            .double => 4,
        };
    }

    /// The distance between two places that are in the beat, in the deck's own beats: each
    /// beat of the slower falls on one of the faster's.
    pub fn period(self: Factor) Beats {
        return if (self == .half) beat / 2 else beat;
    }

    /// The one whose speed is nearest `speed`, as a ratio, of those of at most twice the
    /// track's own; of two as near, the slower. Null where every one is past that.
    pub fn of(track: BeatFrames, clock: BeatFrames, speed: Speed) ?Factor {
        std.debug.assert(speed > 0);
        // two speeds a factor of 2 apart are as near to one between whose square is twice the
        // slower's. So the slower is the nearer while `speed`^2 is less than that
        var last: ?Factor = null;
        for ([_]Factor{ .half, .same, .double }) |f| {
            if (!f.can(track, clock)) break;
            last = f;
            const slow: i128 = speedOf(track, clock, f);
            if (@as(i128, speed) * speed <= 2 * slow * slow) break;
        }
        return last;
    }

    /// Whether the track can be played so: at no more than twice its own speed.
    pub fn can(self: Factor, track: BeatFrames, clock: BeatFrames) bool {
        return speedOf(track, clock, self) <= 2 * one;
    }
};

/// The speed at which a beat of `track`, frames of the track a beat, is as long as a beat of a
/// clock, or two of them, or half of one.
pub fn speedOf(track: BeatFrames, clock: BeatFrames, factor: Factor) Speed {
    return std.math.lossyCast(Speed, units.divNearest((@as(i128, track) << 32) * factor.twice(), @as(i128, clock) * 2));
}

/// How a deck that plays is brought into the beat: a setting, one for every deck.
pub const By = enum(u8) { slide, jump, beat };

pub const How = struct {
    by: By = .slide,
    /// How many of the clock's beats a slide takes: one of `constants.sync.slide_beats`.
    slide_beats: u8 = constants.sync.slide_beats[0],
};

/// A block to be made: the moment its first frame sounds, and how many of the clock's frames
/// it has.
pub const Block = struct { from: Moment, frames: u16 };

/// What the deck is to do in a block.
pub const Do = struct {
    speed: Speed,
    /// The place to begin it at, where the deck is put elsewhere.
    to: ?grid.Place = null,
};

/// A deck that follows a clock, as it is kept from block to block. Made as the deck begins to
/// follow, and made again as its clock becomes another or its factor is chosen again.
pub const Kept = struct {
    factor: Factor,
    /// How far from the beat the deck is kept, in its own beats: what nudges made of it.
    offset: Beats = 0,
    /// How far the returns of a loop have taken the deck back, in 2^-16 of its own micro-beats.
    looped: i64 = 0,
    /// The change of speed that closes a small distance, as the last block had it.
    bend: Speed = 0,
    /// The clock's beat as the last block ended: what it is as the next begins, unless the clock
    /// was put elsewhere.
    due: Beats = 0,
    how: union(enum) {
        /// Not yet looked at: the deck is brought in from here.
        begun,
        /// In the beat, or within `constants.sync.near` of it.
        in,
        slide: Slide,
        /// Plays on as it was until this beat of the clock.
        beat: Beats,
    } = .begun,

    /// A slide: from the speed the deck had to the clock's in a straight line, and added to
    /// that a bend that closes what the line would leave. Both are of the clock's beats and not
    /// of time, so a clock whose tempo changes on the way is joined at its end all the same.
    const Slide = struct {
        /// The clock's beat it begins on, and how many micro-beats it takes.
        from: Beats,
        over: Beats,
        /// How much faster the deck went than the clock as it began, and how far from the beat
        /// the line alone would leave it: the deck's beats a beat of the clock in 2^-32, and
        /// the deck's micro-beats.
        faster: i64,
        left: Beats,

        /// The deck's beats a beat of the clock at a beat of the clock, past the clock's own
        /// share, in 2^-32.
        fn extra(self: Slide, at: Beats) i128 {
            const on: i128 = std.math.clamp(at -| self.from, 0, self.over);
            const line = @divTrunc(@as(i128, self.faster) * (self.over - on), self.over);
            // the bend's way is 3x^2 - 2x^3 of what is left, its speed 6x(1 - x)
            const bend = @divTrunc(((@as(i128, self.left) << 32) * 6 * on * (self.over - on)), @as(i128, self.over) * self.over * self.over);
            return line - bend;
        }

        /// How far from the beat the deck is to be at a beat of the clock, in its own: the rest
        /// of the way, `left * (1 - x)^2 * (1 + 2x)` less half of `faster * (1 - x)^2`.
        fn rest(self: Slide, at: Beats) i128 {
            const on: i128 = std.math.clamp(at -| self.from, 0, self.over);
            const go = @as(i128, self.over) - on;
            return @divTrunc(self.left * go * go * (self.over + 2 * on), @as(i128, self.over) * self.over * self.over) -
                (@divTrunc(self.faster * go * go, self.over) >> 33);
        }
    };

    /// How far past the beat a place is, in the deck's beats, the nearer way: what is to be
    /// closed. The offset is none of it.
    pub fn distance(self: Kept, clock: Clock, moment: Moment, track: *const grid.Anchors, at: grid.Place) Beats {
        const has = @as(i128, track.beatOn(at)) + (self.looped >> 16) - self.offset;
        const wants = @as(i128, clock.beatAt(moment)) * self.factor.twice();
        // in halves, so that half a clock's beat is a whole number of them
        return @intCast(@divFloor(nearest(2 * has - wants, 2 * self.factor.period()), 2));
    }

    /// The deck went round its loop: so many frames back, from `out` to `in`, as often as
    /// `times`, the other way where it is below 0. No return is a distance to be closed.
    pub fn returned(self: *Kept, track: *const grid.Anchors, in: units.Frames, out: units.Frames, times: i32) void {
        const whole = @as(i128, self.factor.period()) << 16;
        self.looped = @intCast(@mod(self.looped + @as(i128, track.fineBetween(in, out)) * times, whole));
    }

    /// The loop is left: where it has left the deck is what there is to close.
    pub fn left(self: *Kept) void {
        self.looped = 0;
    }

    /// A hand nudged the deck: it is kept where it now is.
    pub fn nudged(self: *Kept, clock: Clock, moment: Moment, track: *const grid.Anchors, at: grid.Place) void {
        self.offset = @intCast(nearest(@as(i128, self.offset) + self.distance(clock, moment, track, at), self.factor.period()));
    }

    /// The deck's next block. `speed` is the speed of the block before it, above 0. For a deck
    /// that goes forward; one that does not, or is under a hand, is not asked about. Null where
    /// the clock's tempo needs more than twice the track's own speed: it is not followed then,
    /// and is brought in when it can be again.
    pub fn next(self: *Kept, clock: Clock, block: Block, track: *const grid.Anchors, at: grid.Place, speed: Speed, how: How) ?Do {
        std.debug.assert(std.mem.findScalar(u8, &constants.sync.slide_beats, how.slide_beats) != null);
        const now = clock.beatAt(block.from);
        const per_beat = clock.tempoAt(block.from);
        const in_force = track.beatFrames(at.frame);
        if (!self.factor.can(in_force, per_beat)) {
            self.how = .begun;
            return null;
        }
        const out = self.distance(clock, block.from, track, at);
        const own = self.steady(clock, block, track, at);
        const near = isNear(out);
        const end = Moment.of(block.from.fixed() + (@as(i128, block.frames) << 32)) orelse block.from;
        const on = isNear(@as(i128, now) - self.due);
        self.due = clock.beatAt(end);
        // what has moved the deck or the clock meanwhile has it brought in anew
        switch (self.how) {
            .begun => {},
            .in => if (!near) {
                self.how = .begun;
            },
            .slide => |s| if (!on or !isNear(nearest(out - s.rest(now), self.factor.period()))) {
                self.how = .begun;
            } else if (now -| s.from >= s.over) self.settle(),
            .beat => |until| if (until -| now > beat or now -| until > constants.sync.near) {
                self.how = .begun;
            },
        }
        if (self.how == .begun) {
            // the deck's beats a beat of the clock, past its share
            const faster: i64 = std.math.lossyCast(i64, units.divNearest(@as(i128, speed) * per_beat, in_force) - (self.factor.twice() << 31));
            if (near and @abs(faster) <= (constants.sync.near_tempo << 32) / 1_000_000) {
                self.settle();
            } else switch (how.by) {
                .slide => self.how = .{ .slide = slide(now, @as(Beats, how.slide_beats) * beat, faster, out, self.factor) },
                .jump => return self.join(track, at, out, own),
                .beat => self.how = .{ .beat = (@divFloor(now, beat) +| 1) *| beat },
            }
        }
        switch (self.how) {
            .begun => unreachable,
            .beat => |until| {
                if (self.due < until) return .{ .speed = speed };
                // the block that reaches the beat begins as far before the deck's own
                return self.join(track, at, out, own);
            },
            .slide => |s| {
                const middle = Moment.of(block.from.fixed() + (@as(i128, block.frames) << 31)) orelse block.from;
                // as a share of the clock's own, which is `own`: so whatever tempo changes in the
                // block is in it
                const extra = std.math.lossyCast(i64, s.extra(clock.beatAt(middle)));
                return .{ .speed = own +| std.math.lossyCast(Speed, units.divNearest(@as(i128, own) * extra, self.factor.twice() << 31)) };
            },
            .in => return .{ .speed = own +| self.bent(own, out, in_force, block.frames) },
        }
    }

    /// Whether the deck is in the beat, or near it: what a small change of speed closes.
    pub fn inBeat(self: Kept, clock: Clock, moment: Moment, track: *const grid.Anchors, at: grid.Place) bool {
        return isNear(self.distance(clock, moment, track, at));
    }

    /// The deck is in the beat, or near it, at the clock's tempo or as good as at it.
    pub fn settle(self: *Kept) void {
        self.how = .in;
        self.bend = 0;
    }

    /// The deck takes the clock's tempo at once, and is put in the beat where it is not near it.
    fn join(self: *Kept, track: *const grid.Anchors, at: grid.Place, out: Beats, own: Speed) Do {
        self.settle();
        return .{ .speed = own, .to = if (isNear(out)) null else self.put(track, at, out) };
    }

    /// The change of speed that closes a small distance, as it is in this block: it comes and
    /// goes over blocks, so that the speed does not step.
    fn bent(self: *Kept, own: Speed, out: Beats, in_force: BeatFrames, frames: u16) Speed {
        const most: Speed = @intCast(@divTrunc(@as(i128, own) * constants.sync.near_speed, 1_000_000));
        const wants = std.math.clamp(closing(out, in_force), -most, most);
        const change: Speed = std.math.lossyCast(Speed, @divTrunc(@as(i128, most) * frames, constants.sync.near_frames / 2));
        self.bend = std.math.clamp(wants, self.bend -| change, self.bend +| change);
        return self.bend;
    }

    /// The speed that keeps a deck as far from the beat as it is through a block: the two
    /// tempos', each for the part of the block that it is in force.
    fn steady(self: Kept, clock: Clock, block: Block, track: *const grid.Anchors, at: grid.Place) Speed {
        const in_force = track.beatFrames(at.frame);
        const long = @as(i128, block.frames) << 32;
        const before = std.math.clamp(clock.origin.fixed() - block.from.fixed(), 0, long);
        const all = if (before == 0)
            speedOf(in_force, clock.tempo, self.factor)
        else if (before == long)
            speedOf(in_force, clock.before, self.factor)
        else
            std.math.lossyCast(Speed, units.divNearest(@as(i128, speedOf(in_force, clock.before, self.factor)) * before + @as(i128, speedOf(in_force, clock.tempo, self.factor)) * (long - before), long));
        // a track whose own tempo changes in the block: what it goes is counted in beats
        const from = @as(i128, at.frame) << 32 | at.part;
        const end = from + @as(i128, all) * block.frames;
        if (track.beatFrames(@intCast(end >> 32)) == in_force) return all;
        const gone = units.divNearest(@as(i128, all) * block.frames * beat, in_force);
        const to = track.placeAt(@intCast(track.beatOn(at) + gone)) orelse return all;
        return std.math.lossyCast(Speed, units.divNearest((@as(i128, to.frame) << 32 | to.part) - from, block.frames));
    }

    /// The place the deck is put at to be in the beat, by the shorter way; the longer where the
    /// shorter is before the track's start.
    fn put(self: Kept, track: *const grid.Anchors, at: grid.Place, out: Beats) ?grid.Place {
        const has = track.beatOn(at);
        return track.placeAt(has - out) orelse track.placeAt(has - out + self.factor.period());
    }
};

/// A slide that begins at a beat of the clock. What the line alone leaves is counted from the
/// beat nearest to where it ends, as the change of tempo moves the deck on the way.
fn slide(from: Beats, over: Beats, faster: i64, out: Beats, factor: Factor) Kept.Slide {
    const line = (@as(i128, faster) * over) >> 33;
    return .{ .from = from, .over = over, .faster = faster, .left = @intCast(nearest(out + line, factor.period())) };
}

/// The change of speed that closes a small distance: a share of it each frame, and none
/// within half a frame.
fn closing(out: Beats, in_force: BeatFrames) Speed {
    const frames = units.divNearest(@as(i128, out) * in_force, beat);
    return if (@abs(frames) <= one / 2) 0 else std.math.lossyCast(Speed, -@divTrunc(frames, constants.sync.near_frames));
}

/// Whether a distance is one that is closed by a small change of speed.
fn isNear(out: i128) bool {
    return @abs(out) <= constants.sync.near;
}

/// `of` less the nearest whole number of `period`s: from half of one below 0, up to half above.
fn nearest(of: i128, period: i128) i128 {
    return @mod(of + @divTrunc(period, 2), period) - @divTrunc(period, 2);
}

comptime {
    // a deck's state holds one: what it is there said to take
    std.debug.assert(@sizeOf(Kept) <= 80);
}

const testing = std.testing;

/// A tempo in thousandths of a beat a minute at 44,100 Hz.
fn bpm(milli: u32) BeatFrames {
    return units.beatFramesFromMicroBpm(44_100, milli * 1_000);
}

/// A deck made block by block against a clock, as the deck's thread would.
const Deck = struct {
    kept: Kept,
    track: grid.Anchors,
    /// Its place, in 2^-32 of a frame, and its speed.
    at: i128,
    speed: Speed = one,
    clock: Clock,
    now: u64 = 1_000_000,
    how: How = .{},

    const frames = 128;

    fn place(self: *const Deck) grid.Place {
        return .{ .frame = @intCast(self.at >> 32), .part = @truncate(@as(u128, @intCast(self.at))) };
    }

    fn block(self: *Deck) Do {
        const do = self.kept.next(self.clock, .{ .from = .at(self.now), .frames = frames }, &self.track, self.place(), self.speed, self.how).?;
        if (do.to) |to| self.at = @as(i128, to.frame) << 32 | to.part;
        self.at += @as(i128, do.speed) * frames;
        self.speed = do.speed;
        self.now += frames;
        return do;
    }

    /// How far from the beat it is, in the track's frames.
    fn off(self: *const Deck) f64 {
        const out: f64 = @floatFromInt(self.kept.distance(self.clock, .at(self.now), &self.track, self.place()));
        return out / 1e6 * @as(f64, @floatFromInt(self.track.beatFrames(self.place().frame))) / 4294967296.0;
    }
};

/// A track at one tempo whose beat 0 is at frame 500, the deck `in` micro-beats into it, and a
/// clock at another.
fn deckAt(track: BeatFrames, in: Beats, clock: BeatFrames) Deck {
    const anchors = grid.Anchors.of(&.{500}, &.{0}, track) catch unreachable;
    const at = anchors.placeAt(in).?;
    return .{
        .kept = .{ .factor = Factor.of(track, clock, one).? },
        .track = anchors,
        .at = @as(i128, at.frame) << 32 | at.part,
        .clock = .begin(.at(990_000), clock),
    };
}

test "the speed of a track on a clock, and a track at the clock's tempo plays its own frames" {
    try testing.expectEqual(one, speedOf(bpm(128_000), bpm(128_000), .same));
    // 126 under 128 goes 128/126 of its speed
    try testing.expectApproxEqAbs(@as(f64, 128.0 / 126.0), @as(f64, @floatFromInt(speedOf(bpm(126_000), bpm(128_000), .same))) / 4294967296.0, 1e-9);
    try testing.expectEqual(one, speedOf(44_100 << 32, 22_050 << 32, .half));
    try testing.expectEqual(one, speedOf(22_050 << 32, 44_100 << 32, .double));
}

test "half, the same or double: the one that changes the speed least, and none past twice the track's" {
    try testing.expectEqual(Factor.half, Factor.of(bpm(87_000), bpm(174_000), one).?);
    try testing.expectEqual(Factor.double, Factor.of(bpm(174_000), bpm(87_000), one).?);
    try testing.expectEqual(Factor.same, Factor.of(bpm(126_000), bpm(128_000), one).?);
    // 141 of 100 is the nearer to the same, and 142 to half
    try testing.expectEqual(Factor.same, Factor.of(bpm(100_000), bpm(141_000), one).?);
    try testing.expectEqual(Factor.half, Factor.of(bpm(100_000), bpm(142_000), one).?);
    // a deck already at twice its speed stays there
    try testing.expectEqual(Factor.same, Factor.of(bpm(87_000), bpm(174_000), 2 * one).?);
    // a clock that goes from 174 to 90 under a deck that was at half
    try testing.expectEqual(Factor.same, Factor.of(bpm(87_000), bpm(90_000), one).?);
    try testing.expectEqual(@as(?Factor, null), Factor.of(bpm(60_000), bpm(300_000), one));
    try testing.expectEqual(Factor.half, Factor.of(bpm(70_000), bpm(280_000), one).?);
    // at twice its speed double is the nearest to what the deck has, and is 2.4 times the track's
    try testing.expectEqual(Factor.same, Factor.of(bpm(100_000), bpm(120_000), 2 * one).?);
}

test "a clock too fast for the track is not followed, and is again when it is no longer" {
    var deck = deckAt(bpm(100_000), 8 * beat, bpm(140_000));
    deck.clock.origin = .at(deck.now);
    deck.speed = speedOf(bpm(100_000), bpm(140_000), .same);
    try testing.expect(deck.block().speed > one);
    const was = deck.clock;
    deck.clock = was.retempo(.at(deck.now), bpm(201_000)).?;
    // the change is on the first micro-beat there, a part of a frame on
    try testing.expectEqual(@as(?Do, null), deck.kept.next(deck.clock, .{ .from = .at(deck.now + 1), .frames = 128 }, &deck.track, deck.place(), deck.speed, .{}));
    deck.clock = was.retempo(.at(deck.now), bpm(200_000)).?;
    for (0..8 * 13_230 / Deck.frames + 500) |_| _ = deck.block();
    try testing.expectEqual(2 * one, deck.speed);
    try testing.expect(@abs(deck.off()) <= 0.55);
}

test "a deck in the beat stays within half a frame of it for an hour, at one speed" {
    for ([_]u32{ 126_000, 133_333, 87_001, 174_003 }) |own| {
        var deck = deckAt(bpm(own), 40 * beat, bpm(128_000));
        deck.clock.origin = .at(deck.now);
        deck.speed = speedOf(bpm(own), bpm(128_000), deck.kept.factor);
        _ = deck.block();
        const steady = deck.speed;
        for (0..3600 * 44_100 / Deck.frames) |_| {
            const do = deck.block();
            try testing.expectEqual(steady, do.speed);
            try testing.expect(@abs(deck.off()) < 0.5);
        }
    }
}

test "a slide ends in the beat and at the clock's tempo, its speed never stepping" {
    for (constants.sync.slide_beats) |beats| for ([_]Beats{ 0, 130_000, 499_000, 500_000, 870_000 }) |in| for ([_]u32{ 118_000, 126_000, 128_000, 140_000, 66_000 }) |own| {
        var deck = deckAt(bpm(own), 8 * beat + in, bpm(128_000));
        deck.how.slide_beats = beats;
        const first = deck.speed;
        var last = first;
        var most: f64 = 0;
        const target = speedOf(bpm(own), bpm(128_000), deck.kept.factor);
        const blocks = @as(usize, beats) * 20_672 / Deck.frames + 2;
        for (0..blocks) |_| {
            const do = deck.block();
            try testing.expectEqual(@as(?grid.Place, null), do.to);
            // a block's change is a small part of the whole
            most = @max(most, @as(f64, @floatFromInt(@abs(do.speed - last))) / 4294967296.0);
            last = do.speed;
        }
        const near_from_start = in == 0 and own == 128_000;
        if (!near_from_start and deck.kept.how == .in) try testing.expect(@abs(deck.off()) < 2);
        try testing.expectApproxEqAbs(@as(f64, @floatFromInt(target)), @as(f64, @floatFromInt(last)), 4294967296.0 * 0.0006);
        try testing.expect(most < 0.006);
        // and then to within half a frame
        for (0..500) |_| _ = deck.block();
        try testing.expect(@abs(deck.off()) <= 0.55);
        try testing.expectEqual(target, deck.speed);
    };
}

test "within 1/32 of a beat a deck is put right in two beats by 2 in a hundred at most, whatever is set" {
    for ([_]By{ .slide, .jump, .beat }) |by| for ([_]Beats{ -31_000, -900, 900, 31_000 }) |out| {
        var deck = deckAt(bpm(128_000), 8 * beat + out, bpm(128_000));
        deck.clock.origin = .at(deck.now);
        deck.how.by = by;
        for (0..2 * 20_672 / Deck.frames + 1) |_| {
            const do = deck.block();
            try testing.expectEqual(@as(?grid.Place, null), do.to);
            try testing.expect(@abs(do.speed - one) <= one / 50 + 1);
        }
        try testing.expect(@abs(deck.off()) < 8);
        for (0..500) |_| _ = deck.block();
        try testing.expect(@abs(deck.off()) <= 0.55);
        try testing.expectEqual(one, deck.speed);
    };
}

test "a jump is in the beat and at the clock's tempo from its first block, by half a beat at most" {
    var in: Beats = 0;
    while (in < 2 * beat) : (in += 61_003) {
        var deck = deckAt(bpm(126_000), 8 * beat + in, bpm(128_000));
        deck.how.by = .jump;
        const was = deck.at;
        const do = deck.block();
        const went = if (do.to) |to| (@as(i128, to.frame) << 32 | to.part) - was else 0;
        try testing.expect(@abs(went) <= bpm(126_000) / 2 + one);
        if (do.to != null) {
            try testing.expectEqual(speedOf(bpm(126_000), bpm(128_000), .same), do.speed);
            try testing.expect(@abs(deck.off()) < 0.5);
        }
    }
}

test "on the next beat: as it was until then, and its own nearest beat on that one" {
    var deck = deckAt(bpm(126_000), 8 * beat + 300_000, bpm(128_000));
    deck.how.by = .beat;
    const until = deck.clock.momentOf((@divFloor(deck.clock.beatAt(.at(deck.now)), beat) + 1) * beat).?.frame.value();
    var blocks: usize = 0;
    while (true) : (blocks += 1) {
        const begins = deck.now;
        const do = deck.block();
        if (do.to != null) {
            try testing.expect(begins <= until and until <= begins + Deck.frames);
            break;
        }
        try testing.expectEqual(one, do.speed);
    }
    try testing.expect(blocks > 80);
    try testing.expect(@abs(deck.off()) < 0.5);
    for (0..50) |_| try testing.expectEqual(speedOf(bpm(126_000), bpm(128_000), .same), deck.block().speed);
}

test "the clock's tempo changes where it says, inside a block too, and the deck stays in the beat" {
    var deck = deckAt(bpm(126_000), 8 * beat, bpm(128_000));
    deck.clock.origin = .at(deck.now);
    deck.speed = speedOf(bpm(126_000), bpm(128_000), .same);
    var random = std.Random.DefaultPrng.init(7);
    for (0..3_000) |k| {
        // told up to two blocks ahead, as a master's change is
        if (k % 9 == 0) {
            const from: Moment = .at(deck.now + random.random().uintLessThan(u64, 2 * Deck.frames));
            deck.clock = deck.clock.retempo(from, bpm(110_000 + random.random().uintLessThan(u32, 40_000))).?;
        }
        _ = deck.block();
        try testing.expect(@abs(deck.off()) < 1);
        try testing.expect(deck.kept.how == .in);
    }
}

test "a track that changes its own tempo is in the beat on both sides, and a slide goes across" {
    // 120, then 96, then 150 beats a minute
    const anchors = try grid.Anchors.of(&.{ 0, 22_050 * 16, 22_050 * 16 + 27_562 * 16 }, &.{ 0, 16, 32 }, bpm(150_000));
    for ([_]Beats{ 0, 400_000 }) |in| {
        var deck = deckAt(bpm(120_000), 0, bpm(124_000));
        deck.track = anchors;
        deck.clock.origin = .at(deck.now);
        if (in == 0) deck.speed = speedOf(bpm(120_000), bpm(124_000), .same);
        deck.at = @as(i128, anchors.placeAt(10 * beat + in).?.frame) << 32;
        var blocks: usize = 0;
        while (deck.place().frame < 1_000_000) : (blocks += 1) {
            _ = deck.block();
            if (in == 0) try testing.expect(@abs(deck.off()) < 2);
        }
        try testing.expect(@abs(deck.off()) <= 0.55);
    }
}

test "a loop of any length is told and none of its returns put right; left, the deck is brought in" {
    var deck = deckAt(bpm(128_000), 8 * beat, bpm(128_000));
    deck.clock.origin = .at(deck.now);
    _ = deck.block();
    // three eighths of a beat, looped from the ninth
    const from = deck.track.placeAt(9 * beat).?;
    const until = deck.track.placeAt(9 * beat + 375_000).?;
    var returns: usize = 0;
    while (returns < 10_001) {
        try testing.expectEqual(one, deck.block().speed);
        if (deck.place().frame >= until.frame) {
            deck.at -= @as(i128, until.frame - from.frame) << 32;
            deck.kept.returned(&deck.track, from.frame, until.frame, 1);
            returns += 1;
        }
    }
    deck.kept.left();
    try testing.expect(@abs(deck.off()) > 1_000);
    for (0..8 * 20_672 / Deck.frames + 500) |_| _ = deck.block();
    try testing.expect(@abs(deck.off()) <= 0.55);
}

test "returns are told as many as they are and either way, a deck under slip going round backwards too" {
    for ([_]i32{ 1, 2, 7, -1, -3 }) |times| {
        var deck = deckAt(bpm(128_000), 80 * beat, bpm(128_000));
        deck.clock.origin = .at(deck.now);
        _ = deck.block();
        deck.at -= (@as(i128, 7_000) << 32) * times;
        deck.kept.returned(&deck.track, 20_000, 27_000, times);
        for (0..100) |_| try testing.expectEqual(one, deck.block().speed);
        try testing.expect(@abs(deck.off()) < 0.5);
    }
}

test "a deck that was being put right and is then put far off has none of that once it has jumped" {
    for ([_]By{ .jump, .beat }) |by| {
        var deck = deckAt(bpm(128_000), 80 * beat + 30_000, bpm(128_000));
        deck.how.by = by;
        deck.clock.origin = .at(deck.now);
        for (0..30) |_| _ = deck.block();
        try testing.expect(deck.speed < one);
        deck.at += bpm(128_000) / 3;
        while (deck.block().to == null) {}
        for (0..20) |_| try testing.expectEqual(one, deck.block().speed);
    }
}

test "a nudge's offset is kept, and the deck is held there and not on the beat" {
    var deck = deckAt(bpm(128_000), 8 * beat + 100_000, bpm(128_000));
    deck.clock.origin = .at(deck.now);
    deck.kept.nudged(deck.clock, .at(deck.now), &deck.track, deck.place());
    try testing.expectApproxEqAbs(@as(f64, 100_000), @as(f64, @floatFromInt(deck.kept.offset)), 1);
    for (0..1_000) |_| try testing.expectEqual(one, deck.block().speed);
    // the beat again, once its offset is dropped
    deck.kept.offset = 0;
    try testing.expect(deck.off() > 2_000);
}

test "half the clock's tempo: each of the deck's beats is on one of the clock's, the nearer" {
    var deck = deckAt(bpm(87_000), 8 * beat + 450_000, bpm(174_000));
    deck.clock.origin = .at(deck.now);
    deck.how.by = .jump;
    // half a deck's beat is a whole one of the clock's: 50 thousandths on, and not 450 back
    const do = deck.block();
    try testing.expectEqual(deck.track.placeAt(8 * beat + 500_000).?, do.to.?);
    try testing.expectEqual(one, do.speed);
}

test "the most a slide bends is one and a half times what it closes, shared over its beats" {
    for ([_]u8{ 4, 8, 16, 32 }, [_]f64{ 0.1875, 0.09375, 0.046875, 0.0234375 }) |beats, most| {
        var deck = deckAt(bpm(128_000), 8 * beat + 499_000, bpm(128_000));
        deck.clock.origin = .at(deck.now);
        deck.how.slide_beats = beats;
        var fast: f64 = 0;
        for (0..@as(usize, beats) * 20_672 / Deck.frames) |_| fast = @max(fast, @abs(@as(f64, @floatFromInt(deck.block().speed - one))) / 4294967296.0);
        try testing.expect(fast <= most and fast > most * 0.99);
    }
}

/// What moves a deck or its clock while the deck is brought in.
const Moved = union(enum) { nudged, left: i32, clock: Beats, deck: Beats };

test "a deck or a clock that is moved on the way: one slide from there, as long as any, and no step" {
    for ([_]Moved{
        .nudged,                 .{ .left = 1 },           .{ .left = -1 },        .{ .left = 3 },
        .{ .clock = 300_000 },   .{ .clock = -300_000 },   .{ .clock = 4 * beat }, .{ .clock = -2_300_000 },
        .{ .clock = 40 * beat }, .{ .clock = -40 * beat }, .{ .deck = 250_000 },
    }) |moved| for ([_]usize{ 40, 640, 1_200 }) |after| {
        var deck = deckAt(bpm(128_000), 80 * beat + 400_000, bpm(128_000));
        deck.clock.origin = .at(deck.now);
        for (0..after) |_| _ = deck.block();
        try testing.expect(deck.kept.how == .slide);
        switch (moved) {
            .nudged => deck.kept.nudged(deck.clock, .at(deck.now), &deck.track, deck.place()),
            .left => |times| {
                // returns of three eighths of a beat, told as they are made, and the loop left
                const back = @divTrunc(@as(i128, 375 * 20_672) << 32, 1_000) * times;
                const frames: u64 = @intCast(@abs(back) >> 32);
                deck.at -= back;
                deck.kept.returned(&deck.track, 1_000, 1_000 + frames / @abs(times), times);
                deck.kept.left();
            },
            .clock => |by| deck.clock.beat += by,
            .deck => |by| deck.at += @divTrunc(@as(i128, by) * bpm(128_000), beat),
        }
        var last = deck.speed;
        var most: u64 = 0;
        for (0..8 * 20_672 / Deck.frames + 40) |_| {
            const do = deck.block();
            most = @max(most, @abs(do.speed - last));
            last = do.speed;
        }
        // no more than the small change of speed comes and goes by
        try testing.expect(most <= one * 2 / 100 / 16 + one / 5_000);
        try testing.expect(deck.kept.how == .in);
        try testing.expect(@abs(deck.off()) < 2);
    };
}

test "a clock put anywhere on the way: no step, though the deck is near where the slide has it there" {
    var random = std.Random.DefaultPrng.init(3);
    for (0..400) |k| {
        var deck = deckAt(bpm(128_000), 80 * beat + 400_000, bpm(128_000));
        deck.clock.origin = .at(deck.now);
        // one that is so near, and then any
        const after = if (k == 0) 847 else random.random().uintLessThan(usize, 1_280);
        for (0..after) |_| _ = deck.block();
        deck.clock.beat += if (k == 0) 2_080_115 else random.random().intRangeAtMost(Beats, -4 * beat, 4 * beat);
        // a slide, and what a move of less than 1/32 of a beat leaves
        for (0..1_800) |_| {
            const was = deck.speed;
            try testing.expect(@abs(deck.block().speed - was) < one / 600);
        }
        try testing.expect(@abs(deck.off()) < 1);
    }
}

test "a change of the clock's tempo in the last block of a slide is taken at its moment" {
    for ([_]u32{ 120_000, 134_400, 140_800 }) |to| for ([_]u64{ 1, 64, 120 }) |into| {
        var deck = deckAt(bpm(128_000), 80 * beat + 400_000, bpm(128_000));
        deck.clock.origin = .at(deck.now);
        _ = deck.block();
        const until = deck.kept.how.slide.from + deck.kept.how.slide.over;
        while (deck.clock.beatAt(.at(deck.now + Deck.frames)) < until) _ = deck.block();
        deck.clock = deck.clock.retempo(.at(deck.now + into), bpm(to)).?;
        _ = deck.block();
        for (0..400) |_| {
            _ = deck.block();
            try testing.expect(@abs(deck.off()) < 1);
            try testing.expectApproxEqAbs(@as(f64, @floatFromInt(to)) / 128_000, @as(f64, @floatFromInt(deck.speed)) / 4294967296.0, 1e-4);
        }
    };
}

test "a clock put back or on while a deck waits for its beat: it is joined on the next one it has" {
    for ([_]Beats{ -40 * beat, -2 * beat, -300_000, 300_000, 900_000, 40 * beat }) |moved| {
        var deck = deckAt(bpm(126_000), 8 * beat + 300_000, bpm(128_000));
        deck.how.by = .beat;
        for (0..60) |_| _ = deck.block();
        deck.clock.beat += moved;
        for (0..2 * 20_672 / Deck.frames) |_| {
            const begins = deck.clock.beatAt(.at(deck.now));
            if (deck.block().to == null) continue;
            // the block the beat falls in
            try testing.expect(@mod(-begins, beat) <= 6_200);
            try testing.expect(@abs(deck.off()) < 0.5);
            break;
        } else return error.NeverJoined;
    }
    // one that a change of tempo leaves a micro-beat or so past it is joined on it all the same
    var deck = deckAt(bpm(126_000), 8 * beat + 300_000, bpm(128_000));
    deck.how.by = .beat;
    _ = deck.block();
    deck.clock.beat += deck.kept.how.beat - deck.clock.beatAt(.at(deck.now)) + 2;
    try testing.expect(deck.block().to != null);
}

test "on the next beat a deck near it takes the tempo and is not moved" {
    for ([_]Beats{ 0, -25_000, 25_000 }) |out| {
        var deck = deckAt(bpm(126_000), 8 * beat, bpm(128_000));
        deck.how.by = .beat;
        const until = (@divFloor(deck.clock.beatAt(.at(deck.now)), beat) + 1) * beat;
        // at the track's own speed, as it is until the beat, it is `out` from it there
        const left = @as(i128, deck.clock.momentOf(until).?.frame.value() - deck.now) << 32;
        deck.at = (@as(i128, deck.track.placeAt(40 * beat + out).?.frame) << 32) - left;
        for (0..2 * 20_672 / Deck.frames) |_| try testing.expectEqual(@as(?grid.Place, null), deck.block().to);
        for (0..1_000) |_| _ = deck.block();
        try testing.expect(deck.kept.how == .in);
        try testing.expect(@abs(deck.off()) <= 0.55);
    }
}

test "a nudge after another is added to it, and the offset is kept however the deck is brought in" {
    for ([_]By{ .slide, .jump, .beat }) |by| {
        var deck = deckAt(bpm(126_000), 8 * beat + 100_000, bpm(128_000));
        deck.how.by = by;
        deck.clock.origin = .at(deck.now);
        deck.speed = speedOf(bpm(126_000), bpm(128_000), .same);
        for (1..4) |k| {
            deck.kept.nudged(deck.clock, .at(deck.now), &deck.track, deck.place());
            try testing.expectApproxEqAbs(@as(f64, 100_000) * @as(f64, @floatFromInt(k)), @as(f64, @floatFromInt(deck.kept.offset)), 20);
            deck.at += bpm(126_000) / 10;
        }
        const offset = deck.kept.offset;
        deck.at += bpm(126_000) / 4;
        for (0..8 * 20_672 / Deck.frames + 500) |_| _ = deck.block();
        try testing.expectEqual(offset, deck.kept.offset);
        try testing.expect(@abs(deck.off()) <= 0.55);
        // from the beat itself: the distance with no offset is the offset
        deck.kept.offset = 0;
        const out = deck.kept.distance(deck.clock, .at(deck.now), &deck.track, deck.place());
        try testing.expectApproxEqAbs(@as(f64, @floatFromInt(offset)), @as(f64, @floatFromInt(out)), 40);
    }
}

test "twice the clock's tempo: the nearest of the deck's own beats, two to each of the clock's" {
    for ([_]Beats{ 300_000, 700_000, 1_300_000, 1_700_000 }, [_]Beats{ 0, 1_000_000, 1_000_000, 2_000_000 }) |in, to| {
        var deck = deckAt(bpm(174_000), 8 * beat + in, bpm(87_000));
        try testing.expectEqual(Factor.double, deck.kept.factor);
        deck.clock.origin = .at(deck.now);
        deck.how.by = .jump;
        try testing.expectEqual(deck.track.placeAt(8 * beat + to).?, deck.block().to.?);
        try testing.expectEqual(one, deck.speed);
    }
}

test "at half the clock's tempo a slide goes to the nearer half of a beat" {
    var deck = deckAt(bpm(87_000), 8 * beat + 450_000, bpm(174_000));
    deck.clock.origin = .at(deck.now);
    const from = deck.at;
    const blocks = 8 * 15_207 / Deck.frames + 20;
    for (0..blocks) |_| _ = deck.block();
    // 50 thousandths of a beat of 30,414 frames further than at its own speed
    const more = deck.at - from - @as(i128, blocks * Deck.frames) * one;
    try testing.expectApproxEqAbs(@as(f64, 1_520.7), @as(f64, @floatFromInt(more)) / 4294967296.0, 2);
}

test "the way of a slide is the shorter one with what the change of tempo itself moves the deck" {
    for ([_]u32{ 84_000, 87_000, 91_000 }, [_]u32{ 174_000, 174_000, 174_000 }) |own, clock| {
        var in: Beats = 0;
        while (in < beat) : (in += 37_001) {
            var deck = deckAt(bpm(own), 8 * beat + in, bpm(clock));
            try testing.expectEqual(Factor.half, deck.kept.factor);
            _ = deck.block();
            // half a beat of the deck's is one of the clock's
            if (deck.kept.how == .slide) try testing.expect(@abs(deck.kept.how.slide.left) <= beat / 4);
        }
    }
}

test "the clock's tempo changed again and again on the way: a slide ends where it would have" {
    var random = std.Random.DefaultPrng.init(11);
    for ([_]Beats{ 130_000, 300_000, 499_000, 700_000 }) |in| {
        var deck = deckAt(bpm(126_000), 8 * beat + in, bpm(128_000));
        deck.clock.origin = .at(deck.now);
        _ = deck.block();
        const until = deck.kept.how.slide.from + deck.kept.how.slide.over;
        var blocks: usize = 0;
        while (deck.clock.beatAt(.at(deck.now)) < until) : (blocks += 1) {
            if (blocks % 20 == 7) deck.clock = deck.clock.retempo(.at(deck.now + random.random().uintLessThan(u64, 128)), bpm(118_000 + random.random().uintLessThan(u32, 20_000))).?;
            _ = deck.block();
            try testing.expect(deck.kept.how == .slide);
        }
        try testing.expect(@abs(deck.off()) < 4);
    }
}

test "any clock that holds, any speed and any place are worked out with no overflow" {
    const ends = [_]u64{ 1, 1 << 29, bpm(128_000), 1 << 50, std.math.maxInt(u64) };
    for ([_]By{ .slide, .jump, .beat }) |by| for (ends) |tempo| for (ends) |before| for ([_]Beats{ std.math.minInt(Beats), 0, std.math.maxInt(Beats) }) |at| for ([_]Speed{ 1, one, std.math.maxInt(Speed) }) |speed| for ([_]Factor{ .half, .same, .double }) |factor| {
        for ([_]u64{ 0, 1_000_100, std.math.maxInt(u64) }) |now| for (constants.sync.slide_beats) |beats| {
            var kept: Kept = .{ .factor = factor };
            const track = grid.Anchors.of(&.{500}, &.{0}, bpm(128_000)) catch unreachable;
            const clock: Clock = .{ .tempo = tempo, .before = before, .origin = .at(1_000_000), .beat = at };
            for (0..3) |k| _ = kept.next(clock, .{ .from = .at(now +| k * 128), .frames = 128 }, &track, .{ .frame = 90_000, .part = 0 }, speed, .{ .by = by, .slide_beats = beats });
        };
    };
}

test "a deck at the track's start is put in the beat ahead where the nearer is before it" {
    var deck = deckAt(bpm(128_000), 0, bpm(128_000));
    deck.clock.origin = .at(deck.now);
    deck.how.by = .jump;
    // a sixth of a beat past the track's beat 0, which is 500 frames into the file, and the
    // clock a tenth before a beat: the nearest place in the beat is before the file
    deck.at = @as(i128, 4_000) << 32;
    deck.clock.beat = 900_000;
    const to = deck.block().to.?;
    try testing.expect(to.frame > 4_000);
    try testing.expect(@abs(deck.off()) < 0.5);
}
