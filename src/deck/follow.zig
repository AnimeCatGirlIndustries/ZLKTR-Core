//! A deck that follows a clock: what the deck keeps of it from block to block, and what its
//! motor does in the next one. docs/spec/deck-follow.md.
//!
//! The arithmetic is `timing.join`'s. Here is when a deck follows, by which share of the
//! clock's tempo, and what its loop, its slip and a hand are to that. Pure, and a constant
//! amount of work.
const std = @import("std");
const units = @import("../units.zig");
const sinc = @import("../sinc.zig");
const grid = @import("../model/grid.zig");
const timing = @import("../timing.zig");
const ownclock = @import("ownclock.zig");
const join = timing.join;
const Name = timing.follow.Name;

/// A clock for a deck's next block: what the deck's thread gives a deck that is to follow one.
pub const Given = struct {
    clock: timing.Clock,
    /// Whose it is: the master deck's by the deck's own name, so that another master is
    /// another clock.
    named: Name,
    /// The moment the block's first frame sounds.
    from: timing.Moment,
    grid: *const grid.Grid,
    how: join.How = .{},
    /// It is the deck's own clock, which others follow: the deck is held to it while it is on
    /// it, and is not brought back where it was put elsewhere.
    leads: bool = false,

    fn beats(self: *const Given) ?*const grid.Anchors {
        return switch (self.grid.*) {
            .grid => |*anchors| anchors,
            .none, .tempo => null,
        };
    }
};

/// What a deck with a track keeps of the clock it follows.
pub const Follower = struct {
    /// Null while it follows none.
    kept: ?join.Kept = null,
    named: Name = .master,
    /// Its share of the clock's tempo is to be the one that changes the track's own speed
    /// least: since its sync was turned on, or the track loaded.
    fresh: bool = true,
    /// Its motor is at speed, so the motor is the follower's.
    running: bool = false,
    /// The clock it is held to is its own, which others follow.
    leads: bool = false,
    /// A loop's seam has put the deck elsewhere since the last block that was heard.
    seam: ?ownclock.Returned.Seam = null,

    /// The speed at which the track's beats are as long as the clock's, or half or twice as
    /// long. `own` is the speed the deck has, or would start at. Null, and nothing followed,
    /// where the track has no beats or would need more than twice its own speed.
    pub fn speed(self: *Follower, given: *const Given, at: grid.Place, own: join.Speed) ?join.Speed {
        const track = given.beats() orelse return self.none();
        const in_force = track.beatFrames(at.frame);
        const tempo = given.clock.tempoAt(given.from);
        const same = self.leads == given.leads and std.meta.eql(self.named, given.named);
        if (given.leads) {
            if (!same or self.kept == null) self.kept = .{ .factor = .same };
            self.named = given.named;
            self.leads = true;
            self.fresh = false;
            if (!self.kept.?.factor.can(in_force, tempo)) return self.none();
        } else if (self.kept == null or !same) {
            const factor = join.Factor.of(in_force, tempo, if (self.fresh or own <= 0) sinc.position.unit else own) orelse return self.none();
            if (self.kept) |*kept| {
                kept.factor = factor;
                kept.how = .begun;
                // what its own beat was off its own clock is nothing to another's
                if (self.leads) kept.offset = 0;
            } else self.kept = .{ .factor = factor };
            self.named = given.named;
            self.leads = false;
            self.fresh = false;
        } else if (!self.kept.?.factor.can(in_force, tempo)) return self.none();
        return join.speedOf(in_force, tempo, self.kept.?.factor);
    }

    fn none(self: *Follower) ?join.Speed {
        self.kept = null;
        return null;
    }

    /// What the motor does in a block of `frames`, from `at`: its speed, and where it is put.
    /// `motor` is its speed in the block before. `loop` is the one its place goes round.
    /// `nudged`: a hand has nudged it since the block before.
    pub fn block(self: *Follower, given: *const Given, frames: u16, at: grid.Place, motor: join.Speed, loop: ?sinc.Loop, nudged: bool) ?join.Do {
        const track = given.beats() orelse return null;
        const kept = if (self.kept) |*kept| kept else return null;
        if (self.seam) |s| kept.returned(track, s.to, s.from, 1);
        if (loop == null) kept.left();
        if (nudged) kept.nudged(given.clock, given.from, track, at);
        // a deck that leads is where it is: no jump of its own is a distance to be closed
        if (given.leads and (kept.how != .in or !kept.inBeat(given.clock, given.from, track, at))) {
            kept.nudged(given.clock, given.from, track, at);
            kept.settle();
        }
        return kept.next(given.clock, .{ .from = given.from, .frames = frames }, track, at, motor, given.how);
    }

    /// A place the deck is put at, taken round the loop it plays, and back by whole beats
    /// from past `high`, the last it has, in 2^-32 of a frame.
    pub fn placed(self: *Follower, given: *const Given, to: grid.Place, loop: ?sinc.Loop, high: i64) grid.Place {
        const track = given.beats().?;
        const kept = &self.kept.?;
        var place = to;
        if (fixed(place) > high) place = track.placeAt(track.beatOn(to) - kept.factor.period()) orelse to;
        const l = loop orelse return place;
        const round = sinc.position.round(fixed(place), sinc.position.unit, l);
        kept.returned(track, l.in, l.out, times(fixed(place) - round, l));
        return .{ .frame = @intCast(round >> 32), .part = @truncate(@as(u64, @intCast(round))) };
    }

    /// The deck went round its loop in the block, as often as `returned` says.
    pub fn went(self: *Follower, given: *const Given, returned: ownclock.Returned) void {
        const track = given.beats() orelse return;
        const kept = if (self.kept) |*kept| kept else return;
        if (returned.loop) |l| kept.returned(track, l.in, l.out, returned.times);
    }

    /// A loop's seam put the deck from one place to another: a return like any, told the next
    /// block. Two before it are one.
    pub fn seamed(self: *Follower, from: u32, to: u32) void {
        const seam: ownclock.Returned.Seam = .then(self.seam, from, to);
        self.seam = seam;
    }

    /// The place that follows stays where it was with `was`, though the deck was put elsewhere:
    /// so does what a nudge made of it, and there was no seam.
    pub fn stays(self: *Follower, was: *const Follower) void {
        self.seam = was.seam;
        const kept = if (self.kept) |*kept| kept else return;
        if (was.kept) |before| kept.offset = before.offset;
    }

    /// Whether the deck is being brought in, at a speed that is not the clock's.
    pub fn sliding(self: *const Follower) bool {
        const kept = self.kept orelse return false;
        return self.running and kept.how != .in;
    }

    /// Whether the deck's tempo is another's clock's.
    pub fn follows(self: *const Follower) bool {
        return self.kept != null and !self.leads;
    }

    /// How far from the beat of another clock a nudge keeps it.
    pub fn offBy(self: *const Follower) units.Beats {
        return if (self.follows()) self.kept.?.offset else 0;
    }

    /// The deck was put elsewhere: what a nudge made of it is gone.
    pub fn jumped(self: *Follower) void {
        if (self.kept) |*kept| kept.offset = 0;
    }
};

/// How often `by`, in 2^-32 of a frame, is round a loop, to the nearest.
pub fn times(by: i64, loop: sinc.Loop) i32 {
    return std.math.lossyCast(i32, units.divNearest(by, @as(i64, loop.out - loop.in) << 32));
}

fn fixed(place: grid.Place) i64 {
    return @intCast(@as(i128, place.frame) << 32 | place.part);
}

comptime {
    // what it adds to a deck's state
    std.debug.assert(@sizeOf(Follower) <= 128);
}
