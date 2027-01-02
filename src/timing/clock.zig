//! A clock of musical time as a value: a tempo, and a beat at a moment of the machine's
//! audio clock. Whoever holds one can say the beat at any moment, so nothing ticks between
//! threads and a reading missed loses nothing. docs/spec/timing.md, A clock.
//!
//! Integers only; no clock is read here. Each function is a constant amount of work, in
//! 128-bit integers, exact on a 32-bit target.
const std = @import("std");
const units = @import("../units.zig");
const signature = @import("signature.zig");

const Beats = units.Beats;
const BeatFrames = units.BeatFrames;
const Signature = signature.Signature;
const One = signature.One;
const Bar = signature.Bar;

/// The machine's audio clock in frames, from the program's start and never reset. A type of
/// its own: it is no place in a track and no count of a stream's.
pub const ClockFrames = enum(u64) {
    _,

    pub fn from(frames: u64) ClockFrames {
        return @fromBackingInt(@intCast(frames));
    }
    pub fn value(self: ClockFrames) u64 {
        return @backingInt(self);
    }
};

/// A moment of the audio clock: a frame, and 2^-32 parts of the way to the next.
pub const Moment = struct {
    frame: ClockFrames,
    part: u32 = 0,

    pub fn at(frame: u64) Moment {
        return .{ .frame = .from(frame) };
    }

    /// As one number: the frame above the part.
    pub fn fixed(self: Moment) i128 {
        return @as(i128, self.frame.value()) << 32 | self.part;
    }

    /// The moment a number is; null for one before the clock's first or past its last.
    pub fn of(number: i128) ?Moment {
        if (number < 0 or number >> 32 > std.math.maxInt(u64)) return null;
        return .{ .frame = .from(@intCast(number >> 32)), .part = @truncate(@as(u128, @intCast(number))) };
    }
};

/// What is counted along a clock: its bars from `bar_from`, or so many equal parts of a beat
/// from beat 0, at least 1. A MIDI clock's tick is a part of 24.
pub const Every = union(enum) { bar, part: u32 };

pub const Clock = struct {
    /// Moves with every change.
    generation: u32 = 0,
    /// The tempo from the origin on, and the one up to it: frames of the audio clock a beat.
    /// The changes before the last are not kept.
    tempo: BeatFrames,
    before: BeatFrames,
    /// The moment `beat` falls on, a whole micro-beat.
    origin: Moment,
    beat: Beats = 0,
    /// The clock's transport.
    playing: bool = false,
    signature: Signature = .common,
    /// The one: where a bar begins, which need not be on a beat.
    bar_from: Beats = 0,
    one: One = .taken,

    /// A clock at one tempo, its first beat at `origin`.
    pub fn begin(origin: Moment, tempo: BeatFrames) Clock {
        return .{ .tempo = tempo, .before = tempo, .origin = origin };
    }

    /// Whether the clock is one: both its tempos some tempo, and its signature a
    /// signature. The functions below are for one that holds and check nothing.
    pub fn holds(self: Clock) bool {
        return self.tempo != 0 and self.before != 0 and self.signature.holds();
    }

    /// The clock's beat at a moment, before its origin as well as after: the last whole
    /// micro-beat reached. Before the origin it is right back to the change before the last.
    pub fn beatAt(self: Clock, moment: Moment) Beats {
        const since = moment.fixed() - self.origin.fixed();
        return std.math.lossyCast(Beats, self.beat + @divFloor(since * units.beat, self.tempoOn(since)));
    }

    /// The first moment at which the clock's beat is at least `at`; null for one before the
    /// audio clock began.
    pub fn momentOf(self: Clock, at: Beats) ?Moment {
        const since = @as(i128, at) - self.beat;
        return .of(self.origin.fixed() - @divFloor(-since * self.tempoOn(since), units.beat));
    }

    /// Whether the clock's last change is still to come at `moment`.
    pub fn pending(self: Clock, moment: Moment) bool {
        return moment.fixed() < self.origin.fixed();
    }

    /// The same clock at another tempo from `from` on, its beat unbroken. The change falls
    /// on the first whole micro-beat at or after `from`, so within 2^-33 of a frame of where
    /// the clock has that beat, and two changes never add a beat's part lost to rounding.
    /// Null while an earlier change is still to come at `from`: a clock holds one at a time.
    /// One at the last change's own moment takes its place.
    pub fn retempo(self: Clock, from: Moment, tempo: BeatFrames) ?Clock {
        std.debug.assert(tempo != 0);
        if (self.pending(from)) return null;
        const since = from.fixed() - self.origin.fixed();
        const on = -@divFloor(-since * units.beat, self.tempo);
        var next = self;
        next.generation +%= 1;
        next.origin = Moment.of(self.origin.fixed() + units.divNearest(on * self.tempo, units.beat)) orelse return null;
        next.beat = std.math.cast(Beats, self.beat + on) orelse return null;
        // at the origin itself the last tempo was never heard
        if (on != 0) next.before = self.tempo;
        next.tempo = tempo;
        return next;
    }

    /// Which bar a moment is in, counted from the one at `bar_from`, and where in it.
    pub fn barAt(self: Clock, moment: Moment) Bar {
        const from = self.beatAt(moment) -| self.bar_from;
        const long = self.signature.bar();
        return .{
            .number = @divFloor(from, long),
            .place = self.signature.place(@mod(from, long)),
            .signature = self.signature,
            .one = self.one,
        };
    }

    /// The tempo at a moment.
    pub fn tempoAt(self: Clock, moment: Moment) BeatFrames {
        return self.tempoOn(moment.fixed() - self.origin.fixed());
    }

    /// How many bars, or parts of a beat, the clock has reached at a moment: the number of
    /// the last one begun. One who keeps the count it acted on last, and acts on what is
    /// past it, acts on each once, however the moments it asks at fall and through changes
    /// of tempo. What else moves a count is in the specification, A clock.
    pub fn countAt(self: Clock, moment: Moment, every: Every) i64 {
        const beat: i128 = self.beatAt(moment);
        return std.math.lossyCast(i64, switch (every) {
            .bar => @divFloor(beat - self.bar_from, self.signature.bar()),
            .part => |parts| @divFloor(beat * parts, units.beat),
        });
    }

    /// The first moment at which the clock has reached that bar or part; null for one before
    /// the audio clock began, or past what is counted.
    pub fn momentOfCount(self: Clock, count: i64, every: Every) ?Moment {
        return self.momentOf(std.math.cast(Beats, switch (every) {
            .bar => self.bar_from + @as(i128, count) * self.signature.bar(),
            .part => |parts| -@divFloor(-@as(i128, count) * units.beat, parts),
        }) orelse return null);
    }

    fn tempoOn(self: Clock, since: i128) BeatFrames {
        return if (since < 0) self.before else self.tempo;
    }
};

const testing = std.testing;

/// 120 beats a minute at 44,100 Hz: 22,050 frames a beat.
const at_120: BeatFrames = 22_050 << 32;

test "the beat at a moment, and the moment of a beat, on both sides of the origin" {
    const c: Clock = .{ .tempo = at_120, .before = at_120, .origin = .at(441_000), .beat = 8 * units.beat };
    try testing.expect(c.holds());
    try testing.expectEqual(8 * units.beat, c.beatAt(.at(441_000)));
    try testing.expectEqual(9 * units.beat, c.beatAt(.at(463_050)));
    try testing.expectEqual(8 * units.beat + 500_000, c.beatAt(.at(452_025)));
    try testing.expectEqual(7 * units.beat, c.beatAt(.at(418_950)));
    try testing.expectEqual(-12 * units.beat, c.beatAt(.at(0)));
    try testing.expectEqual(Moment.at(463_050), c.momentOf(9 * units.beat).?);
    try testing.expectEqual(Moment.at(396_900), c.momentOf(6 * units.beat).?);
    try testing.expectEqual(@as(?Moment, null), c.momentOf(-13 * units.beat));
}

test "the moment of a beat is the first at which the clock has reached it" {
    // a tempo that divides nothing
    var c: Clock = .begin(.{ .frame = .from(1_000), .part = 12_345 }, units.beatFramesFromMicroBpm(44_100, 133_333_333));
    c.beat = -7;
    var b: Beats = -40_000;
    while (b < 3_000_000) : (b += 7_919) {
        const m = c.momentOf(b) orelse continue;
        try testing.expectEqual(b, c.beatAt(m));
        try testing.expectEqual(b - 1, c.beatAt(Moment.of(m.fixed() - 1).?));
    }
}

test "the beat at a moment and the moment of the next, against values worked in fractions" {
    // the origin's frame and part, the tempo from it and before it, its beat; a frame, the
    // beat reached there, and the first moment of the micro-beat after that one
    const vectors = [_]struct { u64, u32, u64, u64, i64, u64, i64, u64, u32 }{
        .{ 1000003, 12345, 85233626202204, 82751093400198, -7654321, 901238, -12780446, 901238, 79096789 },
        .{ 1000003, 12345, 85233626202204, 82751093400198, -7654321, 1000002, -7654373, 1000002, 74673878 },
        .{ 1000003, 12345, 85233626202204, 82751093400198, -7654321, 1000004, -7654271, 1000004, 51959986 },
        .{ 1000003, 12345, 85233626202204, 82751093400198, -7654321, 1054324, -4917058, 1054324, 18119079 },
        .{ 1000003, 12345, 85233626202204, 82751093400198, -7654321, 8654324, 378050943, 8654324, 13158367 },
        .{ 3811240003, 0, 130626246726621, 126821598763709, 992345679, 3811141238, 989000882, 3811141238, 68730982 },
        .{ 3811240003, 0, 130626246726621, 126821598763709, 992345679, 3811240002, 992345645, 3811240002, 109854537 },
        .{ 3811240003, 0, 130626246726621, 126821598763709, 992345679, 3811240004, 992345711, 3811240004, 15698846 },
        .{ 3811240003, 0, 130626246726621, 126821598763709, 992345679, 3811294324, 994131743, 3811294324, 48873767 },
        .{ 3811240003, 0, 130626246726621, 126821598763709, 992345679, 3818894324, 1244018364, 3818894324, 7701399 },
        .{ 114308200003, 4294967295, 65266815432471, 63365840225700, 29992345679, 114308101238, 29985651271, 114308101238, 15588928 },
        .{ 114308200003, 4294967295, 65266815432471, 63365840225700, 29992345679, 114308200002, 29992345543, 114308200002, 35546161 },
        .{ 114308200003, 4294967295, 65266815432471, 63365840225700, 29992345679, 114308200004, 29992345679, 114308200004, 65266815 },
        .{ 114308200003, 4294967295, 65266815432471, 63365840225700, 29992345679, 114308254324, 29995920276, 114308254324, 4392559 },
        .{ 114308200003, 4294967295, 65266815432471, 63365840225700, 29992345679, 114315854324, 30496048117, 114315854324, 45979762 },
        .{ 381025000003, 1, 189439631025438, 183921971869357, 99992345679, 381024901238, 99990039307, 381024901238, 142807141 },
        .{ 381025000003, 1, 189439631025438, 183921971869357, 99992345679, 381025000002, 99992345655, 381025000002, 64761945 },
        .{ 381025000003, 1, 189439631025438, 183921971869357, 99992345679, 381025000004, 99992345701, 381025000004, 62144219 },
        .{ 381025000003, 1, 189439631025438, 183921971869357, 99992345679, 381025054324, 99993577242, 381025054324, 111258198 },
        .{ 381025000003, 1, 189439631025438, 183921971869357, 99992345679, 381032654324, 100165884120, 381032654324, 53123358 },
    };
    for (vectors) |v| {
        const c: Clock = .{ .origin = .{ .frame = .from(v[0]), .part = v[1] }, .tempo = v[2], .before = v[3], .beat = v[4] };
        try testing.expectEqual(v[6], c.beatAt(.at(v[5])));
        try testing.expectEqual(Moment{ .frame = .from(v[7]), .part = v[8] }, c.momentOf(v[6] + 1).?);
    }
}

test "a change of tempo is heard from its moment on, and the clock before it is as it was" {
    const c: Clock = .begin(.at(0), at_120);
    const faster = units.beatFramesFromMicroBpm(44_100, 132_000_000);
    const next = c.retempo(.at(100_000), faster).?;
    try testing.expectEqual(c.generation + 1, next.generation);
    // it falls within a micro-beat of the frame asked for, never before it
    const late = next.origin.fixed() - Moment.at(100_000).fixed();
    try testing.expect(late >= 0 and late <= at_120 / 1_000_000 + 1);
    // a beat that falls on a frame to the last part may be told a micro-beat early: the
    // origin is at the nearest part, not at the exact one
    for ([_]u64{ 0, 50_000, 99_999, 100_000 }) |f| {
        try testing.expect(@abs(c.beatAt(.at(f)) - next.beatAt(.at(f))) <= 1);
    }
    // a beat later is a beat at the new tempo
    const on = next.momentOf(next.beat + units.beat).?;
    try testing.expectEqual(@as(i128, faster), on.fixed() - next.origin.fixed());
}

test "a clock holds one change at a time" {
    const c: Clock = .begin(.at(0), at_120);
    const next = c.retempo(.at(1_000), at_120 + 1).?;
    try testing.expect(next.pending(.at(1_000)) and !next.pending(.at(1_001)));
    try testing.expectEqual(@as(?Clock, null), next.retempo(.at(900), at_120));
    try testing.expect(next.retempo(.at(1_001), at_120) != null);
}

test "a second change keeps the beats back to the first; one at the same moment takes its place" {
    const at_60 = 2 * at_120;
    const c: Clock = .begin(.at(0), at_120);
    const slow = c.retempo(.at(22_050), at_60).?;
    const again = slow.retempo(.at(66_150), at_120).?;
    // between the two changes the tempo was 60
    try testing.expectEqual(units.beat + 500_000, again.beatAt(.at(44_100)));
    try testing.expectEqual(3 * units.beat, again.beatAt(.at(88_200)));
    // in the place of the first: the beats before it were at 120, and none was at 60
    const instead = slow.retempo(slow.origin, 3 * at_120).?;
    try testing.expectEqual(slow.generation + 1, instead.generation);
    try testing.expectEqual(@as(Beats, 0), instead.beatAt(.at(0)));
    try testing.expectEqual(2 * units.beat, instead.beatAt(.at(88_200)));
}

test "a change whose moment or beat is past what is counted is none" {
    var c: Clock = .begin(.at(0), at_120);
    c.beat = std.math.maxInt(Beats) - units.beat;
    try testing.expect(c.retempo(.at(22_050), at_120) != null);
    try testing.expectEqual(@as(?Clock, null), c.retempo(.at(22_051), at_120));
    const last: Moment = .{ .frame = .from(std.math.maxInt(u64)), .part = std.math.maxInt(u32) };
    try testing.expectEqual(last, Moment.of(last.fixed()).?);
    try testing.expectEqual(@as(?Moment, null), Moment.of(last.fixed() + 1));
    try testing.expectEqual(@as(?Moment, null), Moment.of(-1));
}

test "a clock of no tempo, or of no signature, is none" {
    const c: Clock = .begin(.at(0), at_120);
    try testing.expect(c.holds());
    var no = c;
    no.tempo = 0;
    try testing.expect(!no.holds());
    no = c;
    no.before = 0;
    try testing.expect(!no.holds());
    no = c;
    no.signature.count = 0;
    try testing.expect(!no.holds());
}

test "ten thousand changes of tempo put a beat within 2^-33 of a frame each of where it was" {
    var c: Clock = .begin(.at(0), at_120);
    var seed: u64 = 1;
    var at: u64 = 0;
    for (0..10_000) |_| {
        seed = seed *% 6364136223846793005 +% 1442695040888963407;
        // 60 to 200 beats a minute, a change every 128 to 8,319 frames
        const tempo = units.beatFramesFromMicroBpm(44_100, @intCast(60_000_000 + (seed >> 33) % 140_000_000));
        at += 128 + (seed >> 20) % 8_192;
        const next = c.retempo(.at(at), tempo).?;
        // twice the distance, over the million, is less than one part: the nearest was taken
        const on = @as(i128, next.beat - c.beat) * c.tempo;
        const off = (next.origin.fixed() - c.origin.fixed()) * units.beat - on;
        try testing.expect(2 * @as(i128, @intCast(@abs(off))) <= units.beat);
        try testing.expect(next.beat >= c.beat);
        c = next;
    }
}

test "the parts of a beat and the bars a clock has reached, and the first moment of each" {
    var c: Clock = .begin(.{ .frame = .from(441_000), .part = 777 }, units.beatFramesFromMicroBpm(44_100, 133_333_333));
    c.signature = .{ .count = 7, .unit = 8, .units_a_beat = 2, .groups = .{ 2, 2, 3, 0, 0, 0, 0, 0 } };
    c.bar_from = units.beat / 2;
    // a 24th of a beat is no whole number of micro-beats
    for ([_]Every{ .{ .part = 24 }, .{ .part = 1 }, .{ .part = 7 }, .bar }) |every| {
        var n: i64 = -1;
        while (n < 200) : (n += 1) {
            const m = c.momentOfCount(n, every).?;
            try testing.expectEqual(n, c.countAt(m, every));
            try testing.expectEqual(n - 1, c.countAt(Moment.of(m.fixed() - 1).?, every));
        }
    }
    try testing.expectEqual(c.barAt(.at(999_999)).number, c.countAt(.at(999_999), .bar));
    try testing.expectEqual(c.momentOf(units.beat), c.momentOfCount(24, .{ .part = 24 }));
    try testing.expectEqual(@as(?Moment, null), c.momentOfCount(std.math.maxInt(i64), .bar));
}

test "ticks are each counted once over blocks of any length, through changes of tempo" {
    var c: Clock = .begin(.at(0), at_120);
    var last = c.countAt(.at(0), .{ .part = 24 });
    var seed: u64 = 3;
    var at: u64 = 0;
    var ticks: i64 = 0;
    for (0..20_000) |_| {
        seed = seed *% 6364136223846793005 +% 1442695040888963407;
        at += 1 + (seed >> 40) % 300;
        if (seed >> 60 == 0) c = c.retempo(.at(at), units.beatFramesFromMicroBpm(44_100, @intCast(60_000_000 + (seed >> 33) % 140_000_000))) orelse c;
        const now = c.countAt(.at(at), .{ .part = 24 });
        // never more than one in 300 frames at 200 beats a minute, and none taken back
        try testing.expect(now == last or now == last + 1);
        ticks += now - last;
        last = now;
    }
    try testing.expectEqual(@divFloor(c.beatAt(.at(at)) * 24, units.beat), ticks);
}

test "the tempo at a moment is the one before a change until the change" {
    const c = Clock.begin(.at(0), at_120).retempo(.at(22_050), 2 * at_120).?;
    try testing.expectEqual(at_120, c.tempoAt(.at(22_049)));
    try testing.expectEqual(2 * at_120, c.tempoAt(.at(22_050)));
}

test "a clock a hundred days old is as exact as a new one" {
    const day = 44_100 * 86_400;
    const old: Clock = .begin(.at(0), at_120);
    const at = 100 * day;
    try testing.expectEqual(@as(Beats, at / 22_050) * units.beat, old.beatAt(.at(at)));
    try testing.expectEqual(Moment.at(at), old.momentOf(@as(Beats, at / 22_050) * units.beat).?);
}

test "bars are counted from the one, before it too, in the clock's own signature" {
    var c: Clock = .begin(.at(441_000), at_120);
    c.signature = .{ .count = 7, .unit = 8, .units_a_beat = 2, .groups = .{ 2, 2, 3, 0, 0, 0, 0, 0 } };
    c.bar_from = units.beat;
    c.one = .stated;
    const first = c.barAt(c.momentOf(units.beat).?);
    try testing.expectEqual(@as(i64, 0), first.number);
    try testing.expectEqual(@as(u8, 0), first.place.segment);
    try testing.expectEqual(c.signature, first.signature);
    try testing.expectEqual(One.stated, first.one);
    // the next bar begins three and a half beats on
    const second = c.barAt(c.momentOf(4_500_000).?);
    try testing.expectEqual(@as(i64, 1), second.number);
    try testing.expectEqual(@as(u8, 0), second.place.segment);
    // half a beat before the one is the last unit of the bar before
    const before = c.barAt(c.momentOf(500_000).?);
    try testing.expectEqual(@as(i64, -1), before.number);
    try testing.expectEqual(@as(u8, 6), before.place.segment);
}
