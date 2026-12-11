//! An absolute control's reading as the value it sets, and its catch-up: a knob or a fader
//! whose place is not the value it sets until a hand brings it there. docs/spec/control.md.
//!
//! After anything changes the value under the control (the program's start, what it sets
//! changing, a preset, an unlock, a drive's file) it is not caught: it sets nothing until
//! its reading reaches or passes the value, then follows it. A reading within the control's
//! dead band of the last change's is not a change: it neither shows nor moves a value.
//!
//! Every number of a machine (the control's top, its band, the value at its top stop) is
//! the caller's, in a `Line`. Pure, and in whole numbers: no I/O, no allocation, no float.
const std = @import("std");

/// A control's range.
pub const Line = struct {
    /// The control's reading at its far stop from 0. A reading above it is taken as it.
    top: u16,
    /// Readings either side of the last change's that are no change, and the width of each
    /// stop zone: a pot resting a few readings short of its stop still reaches the end.
    band: u16,
    /// The value at the top stop; 0 at the other.
    most: u32,
};

/// How the value rises with the reading between the stop zones.
pub const Curve = enum(u8) {
    /// In a straight line.
    line,
    /// With the reading's square over the same range: fine near the bottom, every value
    /// still reached.
    square,
};

/// The value `line` sets at `reading` on `curve`. Within `band` of 0 it is 0; within `band`
/// of `top`, or above it, `most`; between, the curve from 0 to `most`. A pot cannot pass
/// its own stop, and one resting short of it would never reach a value held at the end of
/// the range, so the stop zones make both ends reachable.
pub fn value(line: Line, curve: Curve, reading: u16) u32 {
    if (reading <= line.band) return 0;
    if (reading >= line.top -| line.band) return line.most;
    // here band < reading < top - band, so the span between the zones is not empty
    const x: u64 = reading - line.band;
    const span: u64 = line.top - 2 * @as(u64, line.band);
    const most: u64 = line.most;
    // x and span are below 2^16 and most below 2^32: the square's product is below 2^64
    return @intCast(switch (curve) {
        .line => x * most / span,
        .square => x * x * most / (span * span),
    });
}

/// Whether a control moved from `was` to `now` reached `held`: on it, or passed over it,
/// either way. A control not read before reaches it only on it.
pub fn reaches(held: u32, was: ?u32, now: u32) bool {
    const from = was orelse now;
    return (from <= held and held <= now) or (now <= held and held <= from);
}

/// What a reading did.
pub const Turned = struct {
    /// A value moved: a hand's change, for whatever keeps it.
    moved: bool = false,
    /// A change seen past the band (not a level): what shows an overlay.
    seen: bool = false,
};

/// An absolute control's state, the caller's, kept and handed back each call.
pub const Catch = struct {
    /// The reading at its last change, the centre of its dead band; null before it was read.
    reading: ?u16 = null,
    /// Its own place, as the value it would set on the curve of what it sets; null before
    /// it was read.
    place: ?u32 = null,
    /// Whether it has reached the value it sets since that last changed under it. Not at
    /// the start: a control's place at power-on sets nothing.
    caught: bool = false,

    /// The control read at `reading`, as a change seen or, when `level`, as where it stands
    /// (a link's first reply, or the first after lost replies). `held` is the value it sets,
    /// set when the control has caught it and moved it.
    ///
    /// A reading within the band of the last is nothing, a level as well: the first reply
    /// after lost replies finds a control nobody touched where it was, give or take its
    /// wobble. A level past it is where the control is, moved while unheard: taken, and not
    /// seen. The very first reading is taken whatever it is.
    pub fn turned(self: *Catch, line: Line, curve: Curve, held: *u32, reading: u16, level: bool) Turned {
        const r = @min(reading, line.top);
        if (self.reading) |last| {
            if (@max(last, r) - @min(last, r) <= line.band) return .{};
        }
        const seen = !level;
        self.reading = r;
        const was = self.place;
        const at = value(line, curve, r);
        self.place = at;
        if (!self.caught) self.caught = reaches(held.*, was, at);
        if (!self.caught or held.* == at) return .{ .seen = seen };
        held.* = at;
        return .{ .moved = true, .seen = seen };
    }

    /// What the control sets has changed: its place read on the new curve, and caught only
    /// if it stands on `held`.
    pub fn follow(self: *Catch, line: Line, curve: Curve, held: u32) void {
        self.place = if (self.reading) |r| value(line, curve, r) else null;
        self.uncatch(held);
    }

    /// The value changed under it (a preset, an unlock, a drive's file): caught only if it
    /// stands on `held`.
    pub fn uncatch(self: *Catch, held: u32) void {
        self.caught = if (self.place) |at| at == held else false;
    }
};

const testing = std.testing;

/// The XDJ-XZ's VINYL SPEED ADJUST, as zlktr-xz's tests have it: 1,023 readings, a band of
/// 8, 5,000 ms at the top.
const knob: Line = .{ .top = 1023, .band = 8, .most = 5_000 };

/// The least reading that sets `ms` or more on the line: 1,023 readings make 5,000, so not
/// every value has a reading.
fn readingOf(ms: u32) u16 {
    var r: u16 = 0;
    while (value(knob, .line, r) < ms) r += 1;
    return r;
}

/// The value the line sets at the reading for `ms`: what a test holds and expects, so that
/// a reading lands on it.
fn heldAt(ms: u32) u32 {
    return value(knob, .line, readingOf(ms));
}

test "VINYL SPEED ADJUST is no time within its dead band of 0, the longest within it of its top and past it, rising between: a line for the brake and the start, a square for the lift" {
    const band = knob.band;
    const top = knob.top;
    const most = knob.most;
    for ([_]Curve{ .line, .square }) |curve| {
        try testing.expectEqual(@as(u32, 0), value(knob, curve, 0));
        try testing.expectEqual(@as(u32, 0), value(knob, curve, band));
        try testing.expectEqual(most, value(knob, curve, top));
        try testing.expectEqual(most, value(knob, curve, top - band));
        try testing.expect(value(knob, curve, top - band - 1) < most);
        try testing.expectEqual(most, value(knob, curve, std.math.maxInt(u16)));
        var last: u32 = 0;
        for (0..@as(usize, top) + 1) |r| {
            const v = value(knob, curve, @intCast(r));
            try testing.expect(v >= last);
            last = v;
        }
    }
    try testing.expect(value(knob, .line, band + 1) > 0);
    // the middle reading: half the range on the line, a quarter on the square
    try testing.expectEqual(@as(u32, 2_497), value(knob, .line, 511));
    try testing.expectEqual(@as(u32, 1_247), value(knob, .square, 511));
}

test "the lift moves in steps of under 15 ms about its default and under a second's range, where the brake's line moves in about 45" {
    const band = knob.band;
    // the lift's default, 100 ms; the least change a hand makes past the band about it
    const r = blk: {
        var at: u16 = 0;
        while (value(knob, .square, at) < 100) at += 1;
        break :blk at;
    };
    const step_lift = value(knob, .square, r + band + 1) - value(knob, .square, r);
    const step_brake = value(knob, .line, r + band + 1) - value(knob, .line, r);
    try testing.expect(step_lift < 15);
    try testing.expect(step_brake >= 40);
    // a second of lift is under half the knob's travel
    var second: u16 = 0;
    while (value(knob, .square, second) < 1_000) second += 1;
    try testing.expect(second < knob.top / 2);
}

test "the knob reaches its value on it or passing over it, either way; not read before, only on it" {
    try testing.expect(reaches(700, 600, 700));
    try testing.expect(reaches(700, 600, 800));
    try testing.expect(reaches(700, 900, 650));
    try testing.expect(!reaches(700, 600, 690));
    try testing.expect(!reaches(2000, 600, 800));
    try testing.expect(reaches(2000, 2100, 1990));
    try testing.expect(reaches(100, 50, 150));
    try testing.expect(reaches(700, null, 700));
    try testing.expect(!reaches(700, null, 705));
}

test "at the start the knob's place sets nothing; it catches up to the held value, then follows it" {
    var c: Catch = .{};
    var v = heldAt(1_000);
    // power-on: the knob stands at 2,000 ms, a level; nothing set, nothing shown
    try testing.expectEqual(Turned{}, c.turned(knob, .line, &v, readingOf(2_000), true));
    try testing.expectEqual(heldAt(1_000), v);
    try testing.expect(!c.caught);
    // turned down, short of the value: shown, nothing set
    try testing.expectEqual(Turned{ .seen = true }, c.turned(knob, .line, &v, readingOf(1_500), false));
    try testing.expectEqual(heldAt(1_000), v);
    // over the value: caught, and it sets where it stands
    try testing.expectEqual(Turned{ .moved = true, .seen = true }, c.turned(knob, .line, &v, readingOf(500), false));
    try testing.expect(c.caught);
    try testing.expectEqual(heldAt(500), v);
    // and follows it
    try testing.expect(c.turned(knob, .line, &v, readingOf(3_000), false).moved);
    try testing.expectEqual(heldAt(3_000), v);
}

test "a reading within the dead band of the last change is nothing: no value moves and the overlay is not kept up" {
    const band = knob.band;
    var c: Catch = .{};
    var v = heldAt(1_000);
    _ = c.turned(knob, .line, &v, readingOf(1_000), true);
    try testing.expect(c.caught);
    try testing.expect(c.turned(knob, .line, &v, readingOf(2_000), false).moved);
    const r = readingOf(2_000);
    // a wobble either side, up to the band: nothing
    for ([_]u16{ r + 1, r - 1, r + band, r - band, r }) |wobble| {
        try testing.expectEqual(Turned{}, c.turned(knob, .line, &v, wobble, false));
        try testing.expectEqual(heldAt(2_000), v);
    }
    // past it: a change
    try testing.expect(c.turned(knob, .line, &v, r + band + 1, false).moved);
    try testing.expectEqual(value(knob, .line, r + band + 1), v);
    // the band is around the last change, not the first: a slow turn moves on
    try testing.expect(c.turned(knob, .line, &v, r + 2 * band + 2, false).moved);
}

test "the first reply after lost replies: a caught knob's level within the band is nothing; past it, taken and shown nothing" {
    const band = knob.band;
    var c: Catch = .{};
    var v = heldAt(1_000);
    _ = c.turned(knob, .line, &v, readingOf(1_000), true);
    try testing.expect(c.turned(knob, .line, &v, readingOf(2_000), false).moved);
    const r = readingOf(2_000);
    // replies lost; the knob untouched reads within its wobble: no value moves, no hand
    for ([_]u16{ r + band, r - band, r }) |wobble| {
        try testing.expectEqual(Turned{}, c.turned(knob, .line, &v, wobble, true));
        try testing.expectEqual(heldAt(2_000), v);
    }
    // turned while unheard: the value follows the knob, and nothing is shown
    try testing.expectEqual(Turned{ .moved = true }, c.turned(knob, .line, &v, readingOf(3_000), true));
    try testing.expectEqual(heldAt(3_000), v);
}

test "a value held at either end of the range is caught at its stop within the dead band, brake, start and lift: a pot cannot pass its own stop" {
    const band = knob.band;
    const top = knob.top;
    const most = knob.most;
    for ([_]Curve{ .line, .square }) |curve| {
        // 0 held, the knob resting a few readings above its 0 stop at power-on: caught
        var low: Catch = .{};
        var v: u32 = 0;
        try testing.expect(!low.turned(knob, curve, &v, band / 2, true).moved);
        try testing.expect(low.caught);
        // and from the middle, turned down to its stop, never reading 0: caught, the value
        // left at 0, and followed once the knob comes back up
        low = .{};
        _ = low.turned(knob, curve, &v, 500, true);
        try testing.expect(!low.caught);
        try testing.expect(!low.turned(knob, curve, &v, band, false).moved);
        try testing.expect(low.caught);
        try testing.expectEqual(@as(u32, 0), v);
        try testing.expect(low.turned(knob, curve, &v, 100, false).moved);
        try testing.expectEqual(value(knob, curve, 100), v);
        // the longest held, the knob resting a few readings short of its top: caught
        var high: Catch = .{};
        v = most;
        _ = high.turned(knob, curve, &v, 500, true);
        try testing.expect(!high.caught);
        try testing.expect(!high.turned(knob, curve, &v, top - band, false).moved);
        try testing.expect(high.caught);
        try testing.expectEqual(most, v);
        high = .{};
        try testing.expect(!high.turned(knob, curve, &v, top - band / 2, true).moved);
        try testing.expect(high.caught);
    }
}

test "a reading above the top is the top, and a line with no room between its zones is never a fault" {
    var c: Catch = .{};
    var v: u32 = knob.most;
    _ = c.turned(knob, .line, &v, knob.top, true);
    // past the top is the top: no change seen
    try testing.expectEqual(Turned{}, c.turned(knob, .line, &v, std.math.maxInt(u16), false));
    // a band as wide as the range: every reading is a stop
    const narrow: Line = .{ .top = 10, .band = 10, .most = 5 };
    for ([_]u16{ 0, 5, 10, 11, std.math.maxInt(u16) }) |r| for ([_]Curve{ .line, .square }) |curve| {
        try testing.expect(value(narrow, curve, r) <= narrow.most);
    };
    // the widest numbers a Line holds: the square's product stays in 64 bits
    const wide: Line = .{ .top = std.math.maxInt(u16), .band = 0, .most = std.math.maxInt(u32) };
    try testing.expectEqual(wide.most, value(wide, .square, wide.top));
    try testing.expect(value(wide, .square, wide.top - 1) < wide.most);
}
