//! A deck's beat pulse: where the sound is in its bar, as a ring cut into the bar's segments
//! with the present one lit. docs/spec/scene.md, The beat pulse.
//!
//! It is drawn from the track's place as heard and nothing else, so a picture that comes
//! late is late once and never wrong after. Where it stands on the screen, and its inks, are
//! its caller's. At most `commands` commands, each a constant amount of work.
const std = @import("std");
const core = @import("../root.zig");
const draw = core.draw;
const units = core.units;
const timing = core.timing;
const Ring = draw.ring.Ring;

/// The most commands one takes of a list.
pub const commands = 6;

/// The ink of the ring and its ticks, of the first segment, and of the edge round it all.
pub const Inks = struct { segment: draw.Ink, one: draw.Ink, edge: draw.Ink };

/// How much of its ink each part is drawn in: the design's first values.
pub const Covers = struct {
    /// What is drawn in the ring's ink has this share of its cover below, in 255ths. The
    /// first segment's ink and the edge's have all of theirs.
    segment: u8 = 224,
    /// The present segment, as it begins and as it ends, which is no brighter.
    light: u8 = 255,
    light_end: u8 = 97,
    /// A segment not lit, and the first one not lit.
    rest: u8 = 36,
    one: u8 = 77,
    tick: u8 = 140,
    /// A ring not cut, where no beats are known.
    none: u8 = 31,
    edge: u8 = 224,
};

/// Where the sound is, and how far it goes along the track in one refresh at the speed it has
/// there, in the grid's beats, back below 0. It is not the distance between two pictures: a
/// jump and a loop's return are no speed.
pub const Heard = struct { bar: timing.Bar, travel: units.Beats = 0 };

/// The pulse in the middle of `rect`. `heard` is null for a track with no beats, or a
/// tempo and no beat's place. A deck with no track has no pulse, and this is not called.
pub fn build(list: anytype, rect: draw.Rect, heard: ?Heard, inks: Inks, covers: Covers) void {
    const at = heard orelse {
        list.ring(rect, .{ .count = 1, .part = .edge, .which = 0 }, inks.edge, covers.edge);
        list.ring(rect, .{ .count = 1, .part = .segments, .which = 1 }, inks.segment, part(covers.none, covers.segment));
        return;
    };
    const s = at.bar.signature;
    const starts = groupStarts(s);
    list.ring(rect, .{ .count = s.count, .part = .edge, .which = starts }, inks.edge, covers.edge);

    // faster than it can be seen: more than half a segment in a refresh
    const quick = @as(i128, @abs(at.travel)) * s.units_a_beat * 2 > units.beat;
    const lit: ?u5 = if (quick) null else @intCast(at.bar.place.segment);
    const light = lightAt(at.bar.place.part, covers);
    const known = at.bar.one == .set or at.bar.one == .stated;

    const all: u32 = @intCast((@as(u64, 1) << @intCast(s.count)) - 1);
    const others = all & ~@as(u32, 1) & ~(if (lit) |k| bit(k) else 0);
    list.ring(rect, .{ .count = s.count, .part = .segments, .which = others }, inks.segment, part(covers.rest, covers.segment));
    if (lit) |k| if (k != 0) {
        list.ring(rect, .{ .count = s.count, .part = .segments, .which = bit(k) }, inks.segment, part(light, covers.segment));
    };
    // the one is in an ink of its own: whole where someone said it, its outer quarter where not
    const one = if (lit == 0) light else covers.one;
    list.ring(rect, .{ .count = s.count, .part = if (known) .segments else .rim, .which = 1 }, inks.one, one);
    if (!known) list.ring(rect, .{ .count = s.count, .part = .within, .which = 1 }, inks.segment, part(if (lit == 0) light else covers.rest, covers.segment));
    list.ring(rect, .{ .count = s.count, .part = .ticks, .which = starts }, inks.segment, part(covers.tick, covers.segment));
}

/// The present segment's cover: whole as it begins, falling fast and then slowly to its end.
fn lightAt(into: u16, covers: Covers) u8 {
    std.debug.assert(covers.light_end <= covers.light);
    const left: u64 = (1 << 16) - @as(u64, into);
    return @intCast(covers.light_end + (((covers.light - covers.light_end) * left * left) >> 32));
}

/// The segments a tick stands at: the bar's first, and each group's.
fn groupStarts(s: timing.Signature) u32 {
    var starts: u32 = 1;
    var at: u8 = 0;
    for (s.groups) |g| {
        if (g == 0) break;
        starts |= bit(@intCast(at));
        at += g;
    }
    return starts;
}

fn bit(k: u5) u32 {
    return @as(u32, 1) << k;
}

/// A part `of` a cover.
fn part(of: u8, cover: u8) u8 {
    return @intCast(@as(u32, of) * cover / 255);
}

const testing = std.testing;
const List = draw.List(.{ .commands = commands, .glyphs = 1 });
const test_inks: Inks = .{ .segment = 1, .one = 2, .edge = 3 };
const square: draw.Rect = .{ .x = 100, .y = 50, .w = 48, .h = 48 };
const six: timing.Signature = .{ .count = 6, .unit = 8, .units_a_beat = 3, .groups = .{ 3, 3, 0, 0, 0, 0, 0, 0 } };
const seven: timing.Signature = .{ .count = 7, .unit = 8, .units_a_beat = 2, .groups = .{ 2, 2, 3, 0, 0, 0, 0, 0 } };

/// A place `in_bar` beats into a bar of `s`.
fn heardAt(s: timing.Signature, in_bar: units.Beats, one: timing.One) Heard {
    return .{ .bar = .{ .number = 3, .place = s.place(in_bar), .signature = s, .one = one } };
}

const Said = struct { part: draw.ring.Part, which: u32, ink: draw.Ink, cover: u8 };

fn expect(heard: ?Heard, count: u8, said: []const Said) !void {
    var list: List = .empty;
    build(&list, square, heard, test_inks, .{});
    try testing.expectEqual(@as(u32, 0), list.dropped);
    try testing.expectEqual(said.len, list.items().len);
    for (said, list.items()) |s, c| {
        try testing.expectEqual(draw.Op.ring, c.op);
        try testing.expectEqual(square, c.rect);
        try testing.expectEqual(Ring{ .count = count, .part = s.part, .which = s.which }, c.ring());
        try testing.expectEqual(s.ink, c.ink);
        try testing.expectEqual(s.cover, c.cover);
    }
}

test "the one said, and lit: the others faint, one tick at twelve o'clock" {
    try expect(heardAt(.common, 0, .stated), 4, &.{
        .{ .part = .edge, .which = 1, .ink = 3, .cover = 224 },
        .{ .part = .segments, .which = 0b1110, .ink = 1, .cover = 31 },
        .{ .part = .segments, .which = 1, .ink = 2, .cover = 255 },
        .{ .part = .ticks, .which = 1, .ink = 1, .cover = 122 },
    });
}

test "another beat lit, half way through it, and the one not lit" {
    // 97 + 158 / 4 is 136, of 224 of 255
    try expect(heardAt(.common, 2_500_000, .set), 4, &.{
        .{ .part = .edge, .which = 1, .ink = 3, .cover = 224 },
        .{ .part = .segments, .which = 0b1010, .ink = 1, .cover = 31 },
        .{ .part = .segments, .which = 0b0100, .ink = 1, .cover = 119 },
        .{ .part = .segments, .which = 1, .ink = 2, .cover = 77 },
        .{ .part = .ticks, .which = 1, .ink = 1, .cover = 122 },
    });
}

test "a one that is found or taken has its outer quarter alone, lit and not" {
    for ([_]timing.One{ .found, .taken }) |one| {
        try expect(heardAt(.common, 0, one), 4, &.{
            .{ .part = .edge, .which = 1, .ink = 3, .cover = 224 },
            .{ .part = .segments, .which = 0b1110, .ink = 1, .cover = 31 },
            .{ .part = .rim, .which = 1, .ink = 2, .cover = 255 },
            .{ .part = .within, .which = 1, .ink = 1, .cover = 224 },
            .{ .part = .ticks, .which = 1, .ink = 1, .cover = 122 },
        });
        try expect(heardAt(.common, 1_000_000, one), 4, &.{
            .{ .part = .edge, .which = 1, .ink = 3, .cover = 224 },
            .{ .part = .segments, .which = 0b1100, .ink = 1, .cover = 31 },
            .{ .part = .segments, .which = 0b0010, .ink = 1, .cover = 224 },
            .{ .part = .rim, .which = 1, .ink = 2, .cover = 77 },
            .{ .part = .within, .which = 1, .ink = 1, .cover = 31 },
            .{ .part = .ticks, .which = 1, .ink = 1, .cover = 122 },
        });
    }
}

test "6/8 and 7/8 have a segment for each eighth and a tick at each group" {
    // the fifth eighth of 6/8 is a beat and a third in; the sixth of 7/8 two beats and a half
    var list: List = .empty;
    build(&list, square, heardAt(six, 1_333_334, .set), test_inks, .{});
    try testing.expectEqual(Ring{ .count = 6, .part = .edge, .which = 0b001001 }, list.items()[0].ring());
    try testing.expectEqual(Ring{ .count = 6, .part = .segments, .which = 0b010000 }, list.items()[2].ring());
    list.reset();
    build(&list, square, heardAt(seven, 2_500_000, .set), test_inks, .{});
    try testing.expectEqual(Ring{ .count = 7, .part = .segments, .which = 0b0100000 }, list.items()[2].ring());
    try testing.expectEqual(Ring{ .count = 7, .part = .ticks, .which = 0b0010101 }, list.items()[4].ring());
}

test "a speed of more than half a segment in a refresh lights none, either way" {
    for ([_]timing.Signature{ .common, seven }, [_]units.Beats{ 500_000, 250_000 }) |s, half| {
        for ([_]units.Beats{ half, -half, half + 1, -half - 1 }) |travel| {
            var heard = heardAt(s, 1_000_000, .set);
            heard.travel = travel;
            var list: List = .empty;
            build(&list, square, heard, test_inks, .{});
            const all = (@as(u32, 1) << @intCast(s.count)) - 2;
            const lit = list.items()[1].ring().which != all;
            try testing.expectEqual(@abs(travel) <= half, lit);
        }
    }
    var far = heardAt(seven, 0, .set);
    far.travel = std.math.minInt(units.Beats);
    var list: List = .empty;
    build(&list, square, far, test_inks, .{});
    try testing.expectEqual(@as(u8, 77), list.items()[2].cover);
}

test "no beats: the ring is not cut, and has no tick" {
    try expect(null, 1, &.{
        .{ .part = .edge, .which = 0, .ink = 3, .cover = 224 },
        .{ .part = .segments, .which = 1, .ink = 1, .cover = 27 },
    });
}

test "the light falls all the way through a segment, from the whole to what it ends at" {
    var last: u8 = 255;
    try testing.expectEqual(@as(u8, 255), lightAt(0, .{}));
    for (0..256) |i| {
        const now = lightAt(@intCast(i * 256), .{});
        try testing.expect(now <= last);
        last = now;
    }
    try testing.expectEqual(@as(u8, 97), lightAt(std.math.maxInt(u16), .{}));
}

test "the longest bar, every segment its own group's or not" {
    const long: timing.Signature = .{ .count = 32, .unit = 32, .units_a_beat = 8, .groups = @splat(4) };
    try testing.expect(long.holds());
    var list: List = .empty;
    build(&list, square, heardAt(long, 3_999_999, .taken), test_inks, .{});
    try testing.expectEqual(@as(u16, commands), list.len);
    try testing.expectEqual(@as(u32, 1 << 31), list.items()[2].ring().which);
    try testing.expectEqual(@as(u32, 0x1111_1111), list.items()[5].ring().which);
}

test "a beat looped, and the deck in reverse, are the track's own place in its bar" {
    const grid: core.model.grid.Grid = .{ .grid = core.model.grid.Anchors.of(&.{1_000}, &.{0}, 22_050 << 32) catch unreachable };
    // three beats looped from the one: 1, 2, 3 and 1 again
    for ([_]u32{ 0, 1, 2, 0 }) |k| {
        var list: List = .empty;
        build(&list, square, .{ .bar = grid.barAt(1_000 + 22_050 * k).? }, test_inks, .{});
        const lit = if (k == 0) 0b1110 else 0b1110 & ~(@as(u32, 1) << @intCast(k));
        try testing.expectEqual(lit, list.items()[1].ring().which);
    }
    // a picture of a place is one picture, whichever way the deck came to it
    var on: List = .empty;
    var back: List = .empty;
    build(&on, square, .{ .bar = grid.barAt(50_000).?, .travel = 30_000 }, test_inks, .{});
    build(&back, square, .{ .bar = grid.barAt(50_000).?, .travel = -30_000 }, test_inks, .{});
    try testing.expectEqualSlices(draw.Cmd, on.items(), back.items());
}

test "a loop of one bar has a segment lit in every picture, and the first again at its return" {
    const grid: core.model.grid.Grid = .{ .grid = core.model.grid.Anchors.of(&.{0}, &.{0}, 22_050 << 32) catch unreachable };
    // 716 frames a refresh of 16.24 ms at 44,100, at the track's own speed
    const travel: units.Beats = @divTrunc(716 * units.beat, 22_050);
    var place: units.Frames = 0;
    var last: units.Frames = 0;
    for (0..1_000) |_| {
        var list: List = .empty;
        build(&list, square, .{ .bar = grid.barAt(place).?, .travel = travel }, test_inks, .{});
        // one of the three others is not among those not lit, or the first is at its light
        const first = 88_200 > place * 4;
        try testing.expectEqual(first, list.items()[1].ring().which == 0b1110);
        try testing.expectEqual(first, list.items()[1 + @as(usize, if (first) 1 else 2)].cover > 77);
        // at a return the light is at its whole, or a refresh from it
        if (place < last) try testing.expect(list.items()[3].cover > 190);
        last = place;
        place = (place + 716) % 88_200;
    }
}
