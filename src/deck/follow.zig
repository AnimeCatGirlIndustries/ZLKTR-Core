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
    /// A loop's seam has put the deck from one frame to another since the last block.
    seam: ?Seam = null,

    const Seam = struct { from: u32, to: u32 };

    /// The speed at which the track's beats are as long as the clock's, or half or twice as
    /// long. `own` is the speed the deck has, or would start at. Null, and nothing followed,
    /// where the track has no beats or would need more than twice its own speed.
    pub fn speed(self: *Follower, given: *const Given, at: grid.Place, own: join.Speed) ?join.Speed {
        const track = given.beats() orelse return self.none();
        const in_force = track.beatFrames(at.frame);
        const tempo = given.clock.tempoAt(given.from);
        const same = std.meta.eql(self.named, given.named);
        if (self.kept == null or !same) {
            const factor = join.Factor.of(in_force, tempo, if (self.fresh or own <= 0) sinc.position.unit else own) orelse return self.none();
            if (self.kept) |*kept| {
                kept.factor = factor;
                kept.how = .begun;
            } else self.kept = .{ .factor = factor };
            self.named = given.named;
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
        self.seam = null;
        if (loop == null) kept.left();
        if (nudged) kept.nudged(given.clock, given.from, track, at);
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

    /// The deck went from `from` by `moved`, in 2^-32 of a frame, and is at `to`: as often as
    /// that is round `loop`, it is told.
    pub fn went(self: *Follower, given: *const Given, from: i64, moved: i64, to: i64, loop: sinc.Loop) void {
        const track = given.beats() orelse return;
        const kept = if (self.kept) |*kept| kept else return;
        kept.returned(track, loop.in, loop.out, times(from + moved - to, loop));
    }

    /// How often `by` is round a loop, to the nearest.
    fn times(by: i64, loop: sinc.Loop) i32 {
        return std.math.lossyCast(i32, units.divNearest(by, @as(i64, loop.out - loop.in) << 32));
    }

    /// The deck is under a hand, or moved through its track: what it is next is looked at anew.
    pub fn rests(self: *Follower) void {
        self.running = false;
        self.seam = null;
        if (self.kept) |*kept| {
            kept.how = .begun;
            kept.left();
        }
    }

    /// A loop's seam put the deck from one place to another: a return like any, told the next
    /// block. Two before it are one.
    pub fn seamed(self: *Follower, from: u32, to: u32) void {
        const first = if (self.seam) |s| s.from else from;
        self.seam = .{ .from = first, .to = to };
    }

    /// Whether the deck is being brought in, at a speed that is not the clock's.
    pub fn sliding(self: *const Follower) bool {
        const kept = self.kept orelse return false;
        return self.running and kept.how != .in;
    }

    /// The deck was put elsewhere: what a nudge made of it is gone.
    pub fn jumped(self: *Follower) void {
        if (self.kept) |*kept| kept.offset = 0;
    }
};

fn fixed(place: grid.Place) i64 {
    return @intCast(@as(i128, place.frame) << 32 | place.part);
}

comptime {
    // what it adds to a deck's state
    std.debug.assert(@sizeOf(Follower) <= 128);
}
