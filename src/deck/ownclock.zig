//! A deck's own clock: its track's beats, as another deck, a light or a cable's clock reads
//! them. docs/spec/deck-follow.md, "The deck's own clock".
//!
//! It is kept by whoever makes the deck's blocks, and told of each block that is heard, once.
//! While nobody follows it, it is kept on the track. While it is followed it runs on, whatever
//! the track does, and the deck's motor is held to it. Pure, and a constant amount of work but
//! for the grid's search.
const std = @import("std");
const units = @import("../units.zig");
const sinc = @import("../sinc.zig");
const grid = @import("../model/grid.zig");
const timing = @import("../timing.zig");

const Beats = units.Beats;
const BeatFrames = units.BeatFrames;
const beat = units.beat;
const Clock = timing.Clock;
const Moment = timing.Moment;

/// How a loop has taken a deck back: by a seam that an event made before the block, and as
/// often as it went round in the block.
pub const Returned = struct {
    seam: ?Seam = null,
    /// The loop it plays, of which it has gone round `times`. Null where it plays none.
    loop: ?sinc.Loop = null,
    times: i32 = 0,

    /// From one frame of the track to another. Two before one block are one, from where the
    /// first was made to where the second went.
    pub const Seam = struct {
        from: u32,
        to: u32,

        pub fn then(self: ?Seam, from: u32, to: u32) Seam {
            return .{ .from = if (self) |s| s.from else from, .to = to };
        }
    };
};

/// What a deck's motor has done as a block ends.
pub const Motor = struct {
    /// It plays, forward or back, and is not stopped.
    plays: bool = false,
    /// It had come to its tempo's speed before the block, since it last stood or a track was
    /// loaded: the clock can run on without it.
    up: bool = false,
    /// The place the motor has: the one underneath where slip keeps the deck away.
    at: grid.Place = .{ .frame = 0 },
    /// The speed its tempo is, above 0 either way it goes, and 0 at a tempo of none.
    speed: timing.join.Speed = 0,
    returned: Returned = .{},
    /// How far from the beat of another clock it is kept by a nudge.
    offset: Beats = 0,
};

pub const Own = struct {
    clock: ?Clock = null,
    /// How far the returns of its loop have taken the deck back, in 2^-16 of a micro-beat.
    looped: i64 = 0,

    /// The block that ended at `end` was heard. `runs`: the clock is followed, and the deck
    /// follows no other, so it runs on once the deck has come to its speed: a new
    /// tempo begins `lead` frames on, which no block made of this clock has reached. True when
    /// the clock is another, to be published.
    pub fn heard(self: *Own, motor: *const Motor, track: *const grid.Grid, end: Moment, runs: bool, lead: u32) bool {
        const anchors = switch (track.*) {
            .grid => |*a| a,
            .none, .tempo => return self.stands(),
        };
        if (motor.returned.seam) |s| self.looped +|= anchors.fineBetween(s.to, s.from);
        if (motor.returned.loop) |l| self.looped +|= anchors.fineBetween(l.in, l.out) *| motor.returned.times else self.looped = 0;
        if (!motor.plays or motor.speed <= 0) return self.stands();
        const ahead = if (runs) motor.at.frame + @as(u64, @intCast((@as(i128, motor.speed) * lead) >> 32)) else motor.at.frame;
        const tempo = std.math.lossyCast(BeatFrames, units.divNearest(@as(i128, anchors.beatFrames(ahead)) << 32, motor.speed));
        if (runs and motor.up) if (self.clock) |clock| {
            // one change at a time: the next is made when this one has come, since a clock has
            // right only what is past the change before its last
            if (clock.tempo == tempo or clock.pending(end)) return false;
            self.clock = clock.retempo(Moment.of(end.fixed() + (@as(i128, lead) << 32)) orelse return false, tempo) orelse return false;
            return true;
        };
        return self.put(anchors, motor, end, tempo);
    }

    /// The clock put on the track, where it is not there.
    fn put(self: *Own, track: *const grid.Anchors, motor: *const Motor, end: Moment, tempo: BeatFrames) bool {
        const raw = track.beatOn(motor.at);
        const has = std.math.lossyCast(Beats, @as(i128, raw) + (self.looped >> 16) - motor.offset);
        const bar = track.sections.within(raw);
        const was = self.clock orelse Clock.begin(end, tempo);
        const counts = if (self.clock == null) has else was.beatAt(end);
        // the nearest beat at which it is right
        const out = @mod(has -% counts + beat / 2, beat) - beat / 2;
        const on = counts +| out;
        // and the nearest at which its bars are
        const long = bar.signature.bar();
        const in_bar = std.math.lossyCast(Beats, @mod(@as(i128, bar.in) + (self.looped >> 16) - motor.offset, long));
        const off = @mod(@as(i128, on) - in_bar - was.bar_from + @divTrunc(long, 2), long) - @divTrunc(long, 2);
        const bar_from = std.math.lossyCast(Beats, was.bar_from + off);
        const near = units.divNearest(@as(i128, beat) << 31, tempo);
        if (self.clock != null and was.playing and was.tempo == tempo and !was.pending(end) and @abs(out) <= near and @abs(off) <= near and
            std.meta.eql(was.signature, bar.signature) and was.one == bar.one) return false;
        self.clock = .{
            .generation = was.generation +% 1,
            .tempo = tempo,
            .before = tempo,
            .origin = end,
            .beat = on,
            .playing = true,
            .signature = bar.signature,
            .bar_from = bar_from,
            .one = bar.one,
        };
        return true;
    }

    /// The deck does not play, or has no beats: the clock stays as it was, stopped.
    fn stands(self: *Own) bool {
        if (self.clock) |*clock| if (clock.playing) {
            clock.playing = false;
            clock.generation +%= 1;
            return true;
        };
        return false;
    }
};

const testing = std.testing;
const unit = sinc.position.unit;

/// A track at 22,050 frames a beat from frame 0, in 3/4 from its beat 0 and in 7/8 from its
/// beat 12.
fn twoBars() grid.Grid {
    var track = grid.Anchors.of(&.{0}, &.{0}, 22_050 << 32) catch unreachable;
    track.sections = timing.Sections.of(&.{
        .{ .from = 0, .signature = .{ .count = 3, .unit = 4, .units_a_beat = 1 }, .one = .set },
        .{ .from = 12 * beat, .signature = .{ .count = 7, .unit = 8, .units_a_beat = 2, .groups = .{ 2, 2, 3, 0, 0, 0, 0, 0 } }, .one = .found, .sure = 200 },
    }) catch unreachable;
    return .{ .grid = track };
}

/// A deck at its track's own speed, at a place.
fn at(frame: u64) Motor {
    return .{ .plays = true, .up = true, .at = .{ .frame = frame }, .speed = unit };
}

test "a clock on its track says the track's bars, and a jump moves its beat by half a beat at most and its bars by less than a bar" {
    const track = twoBars();
    var own: Own = .{};
    try testing.expect(own.heard(&at(5 * 22_050), &track, .at(1_000_000), false, 256));
    var now: u64 = 1_000_000;
    for ([_]u64{ 5 * 22_050, 7 * 22_050 + 9_000, 13 * 22_050 + 100, 2 * 22_050 + 11_024, 40 * 22_050 + 20_000, 0 }) |place| {
        const was = own.clock.?;
        now += 128;
        _ = own.heard(&at(place), &track, .at(now), false, 256);
        const clock = own.clock.?;
        try testing.expect(clock.playing);
        try testing.expect(@abs(clock.beatAt(.at(now)) - was.beatAt(.at(now))) <= beat / 2 + 1);
        try testing.expect(@abs(clock.bar_from - was.bar_from) < clock.signature.bar());
        const has = clock.barAt(.at(now));
        const wants = track.barAt(place).?;
        try testing.expectEqualDeep(wants.signature, has.signature);
        try testing.expectEqual(wants.one, has.one);
        try testing.expectEqual(wants.place.segment, has.place.segment);
        try testing.expect(@abs(@as(i32, wants.place.part) - has.place.part) <= 1);
    }
}

test "a clock on its track is written once while the deck plays on, and again at a new tempo" {
    const track = twoBars();
    var own: Own = .{};
    var motor = at(0);
    var now: u64 = 50_000;
    _ = own.heard(&motor, &track, .at(now), false, 256);
    const first = own.clock.?;
    for (0..1000) |_| {
        now += 128;
        motor.at.frame += 128;
        try testing.expect(!own.heard(&motor, &track, .at(now), false, 256));
    }
    motor.speed = unit / 2;
    now += 128;
    motor.at.frame += 64;
    try testing.expect(own.heard(&motor, &track, .at(now), false, 256));
    try testing.expectEqual(44_100 << 32, own.clock.?.tempo);
    try testing.expectEqual(first.generation + 1, own.clock.?.generation);
}

test "a clock that is followed runs on, and a new tempo begins the lead on; a second waits for the first" {
    const track = twoBars();
    var own: Own = .{};
    var motor = at(1_000);
    _ = own.heard(&motor, &track, .at(1_000_000), false, 256);
    const was = own.clock.?;
    // put elsewhere, it is where it was
    motor.at.frame = 77_777;
    try testing.expect(!own.heard(&motor, &track, .at(1_000_128), true, 256));
    motor.speed = unit / 2;
    try testing.expect(own.heard(&motor, &track, .at(1_000_256), true, 256));
    const next = own.clock.?;
    try testing.expectEqual(was.beatAt(.at(1_000_511)), next.beatAt(.at(1_000_511)));
    try testing.expectEqual(was.tempo, next.tempoAt(.at(1_000_511)));
    try testing.expectEqual(44_100 << 32, next.tempoAt(.at(1_000_513)));
    motor.speed = unit;
    try testing.expect(!own.heard(&motor, &track, .at(1_000_384), true, 256));
    try testing.expectEqualDeep(next, own.clock.?);
    try testing.expect(own.heard(&motor, &track, .at(1_000_640), true, 256));
    try testing.expectEqual(was.tempo, own.clock.?.tempo);
}

test "a deck that stops, or has no beats, stops its clock where it was, and one that starts has it on its track again" {
    const track = twoBars();
    var own: Own = .{};
    try testing.expect(!own.heard(&.{}, &track, .at(900_000), false, 256));
    try testing.expectEqual(null, own.clock);
    _ = own.heard(&at(1_000), &track, .at(1_000_000), false, 256);
    var was = own.clock.?;
    try testing.expect(own.heard(&.{ .at = .{ .frame = 1_000 }, .speed = unit }, &track, .at(1_000_128), true, 256));
    was.playing = false;
    was.generation += 1;
    try testing.expectEqualDeep(was, own.clock.?);
    try testing.expect(!own.heard(&.{}, &track, .at(1_000_256), true, 256));
    // it starts as it is followed, and is not at its speed yet
    var motor = at(1_020);
    motor.up = false;
    try testing.expect(own.heard(&motor, &track, .at(1_000_384), true, 256));
    try testing.expectEqual(1_020 * beat / 22_050, @mod(own.clock.?.beatAt(.at(1_000_384)), beat));
    try testing.expect(own.clock.?.playing);
    try testing.expect(own.heard(&at(1_020), &.{ .none = .no_source }, .at(1_000_512), false, 256));
    try testing.expect(!own.clock.?.playing);
}

test "a loop of part of a beat moves neither its clock's beat nor its bars until it is left, and a nudge off another's beat neither" {
    const track = twoBars();
    var own: Own = .{};
    var motor = at(30_000);
    _ = own.heard(&motor, &track, .at(1_000_000), false, 256);
    const was = own.clock.?;
    const loop: sinc.Loop = .{ .in = 20_000, .out = 30_128 };
    for (1..50) |n| {
        // a block round the loop, whole
        motor.at.frame = 20_000;
        motor.returned = .{ .loop = loop, .times = 1 };
        try testing.expect(!own.heard(&motor, &track, .at(1_000_000 + 128 + (n - 1) * 10_128), false, 256));
    }
    // halved by an event, which put it back by the half
    motor.at.frame = 20_128;
    motor.returned = .{ .loop = .{ .in = 20_000, .out = 25_064 }, .seam = .{ .from = 25_064, .to = 20_000 } };
    try testing.expect(!own.heard(&motor, &track, .at(1_000_000 + 128 + 48 * 10_128 + 5_064 + 128), false, 256));
    try testing.expectEqualDeep(was, own.clock.?);
    motor.returned = .{};
    try testing.expect(own.heard(&motor, &track, .at(2_000_000), false, 256));
    try testing.expectEqual(20_128 * beat / 22_050, @mod(own.clock.?.beatAt(.at(2_000_000)), beat));
    // a tenth of a beat on by a nudge, as a follower keeps it
    motor.offset = beat / 10;
    try testing.expect(own.heard(&motor, &track, .at(2_000_000), false, 256));
    try testing.expectEqual(20_128 * beat / 22_050 - beat / 10, @mod(own.clock.?.beatAt(.at(2_000_000)), beat));
    try testing.expectEqual(0, @mod(own.clock.?.bar_from, beat));
}
