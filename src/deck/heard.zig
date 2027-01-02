//! A deck as it is heard, for tests: key and hand events go in, each at its time, and the
//! block's samples come out, over a track whose every sample names its frame. It is a
//! program's deck thread with nothing of a program: the model (`model.zig`), the jog's
//! tracker, and the block's sound made by the same resampler both programs play with.
//! docs/spec/deck.md, "How it is checked".
//!
//! A case says what was heard, and nothing of the deck's state; one, of the long run's own
//! rules, reads the state it has to bring about. The long run sends a deck
//! what nobody would, from a seed, and holds it to what is true of every deck.
const std = @import("std");
const sinc = @import("../sinc.zig");
const model = @import("model.zig");
const platter = @import("../jog/platter.zig");
const sent = @import("sent.zig");
const shared = @import("shared.zig");
const points = @import("../model/points.zig");
const grid = @import("../model/grid.zig");
const follow = @import("follow.zig");
const ownclock = @import("ownclock.zig");
const timing = @import("../timing.zig");
const units = @import("../units.zig");
const control = @import("../control.zig");

const testing = std.testing;
const ms = std.time.ns_per_ms;

/// A load named as zlktr-xz names one: 32 bits, a lane and its load's number.
pub const Lane = packed struct(u32) { lane: u8, load: u24 };

/// The cases' deck, at zlktr-xz's numbers as values: its jog of 6,480 counts a turn of 1.8 s,
/// a tick of 1.92 us and a period of two counts, still under 0.05 of the record's speed, its
/// replies read 2 ms back; 44,100 frames a second in blocks of 128; a tempo held to the
/// track's own speed either way; a scrub of 30 s a turn; the shape both programs play with.
pub const description: model.Description = .{
    .Loaded = Lane,
    .jog = .{ .counts_a_turn = 6_480, .turn_ps = 1_800_000_000_000, .period_tick_ps = 1_920_000, .counts_a_period = 2, .still_ppm = 50_000, .cadence_most_ms = 10, .look_back_ms = 2, .rest_after_ms = 10, .recent = 8 },
    .rate = 44_100,
    .block_frames = 128,
    .tempo_limit_ppm = 1_000_000,
    .scrub_turn_frames = 44_100 * 30,
    .loop_hold_ms = 700,
    .shape = sinc.shape.shared,
};

/// zlktr-xz's thresholds, as values: the release 25 ms, a hand at a quarter of the record's
/// speed, a grab losing a quarter of a spin's speed within 20 ms, a band of 24 counts, the
/// correction over 50 ms held to 3% or 15% of the platter's speed, a nudge of 250,000 ppm a
/// turn a second held to 4%.
pub const limits: platter.Limits = .{ .release_ms = 25, .hand_speed_ppm = 250_000, .grab_drop_ppm = 250_000, .grab_window_ms = 20, .hold_band = 24, .correction_ms = 50, .correction_floor_ppm = 30_000, .correction_share_ppm = 150_000, .nudge_ppm_a_turn_a_second = 250_000, .nudge_most_ppm = 40_000 };

const D = model.Of(description);
const R = sinc.Resampler(description.shape);
const Position = sinc.position.Position;
const Step = sinc.position.Step;
const unit = sinc.position.unit;

const block = description.block_frames;
const block_ns: u64 = @as(u64, block) * std.time.ns_per_s / description.rate;

/// What the platter turns in a millisecond at a thousandth of the record's speed, in ten
/// thousandths of a count, and the period the jog says at that speed, in its ticks.
const turned_a_ms: i64 = @as(u64, description.jog.counts_a_turn) * 10_000 * std.time.ns_per_ms / description.jog.turn_ps;
const period_ticks: u32 = description.jog.turn_ps * description.jog.counts_a_period * 1000 / (@as(u64, description.jog.counts_a_turn) * description.jog.period_tick_ps);

/// The step under which a program makes a block silence, its place moving all the same.
const still: Step = unit / 1000;

/// The frames of the track, longer than a scan skips either way, and of a beat of its grid:
/// no whole number of blocks, so that a beat falls inside one.
const track_frames = 1 << 19;
const beat = 1000;

/// What a sample of silence is heard as.
const silence: f32 = -1;

/// The frames a block reads of the track: left is the frame's number, counted from the first
/// the block reads, and right is 1, so the left over the right is the frame heard at any
/// speed, whatever the kernel's gain there, and 0 of 0 is silence. Counted so because a large
/// number of 32 bits, filtered, is rounded by most of a frame.
var read: [2 * R.spanFrames(block)][2]f32 = undefined;

/// What a block left, for the long run to hold the deck to.
const Turn = struct {
    before: D.Deck,
    stepped: D.Stepped,
    walked: R.Block,
    places: [block]u64,
    after: D.After,
};

/// The track's marks as its file has them: a grid from its first frame.
const file_marks: model.Marks = .{ .grid = .{ .grid = grid.Anchors.of(&.{0}, &.{0}, beat << 32) catch unreachable } };

/// A deck being played.
const Player = struct {
    deck: D.Deck = .{},
    marks: model.TrackMarks = .{},
    /// What the program last said there is of the track.
    there: model.There = .{},
    /// What the program last said of the points that another deck changed.
    points: shared.Change = .{},
    jog: D.Tracker = .{},
    now: u64 = 0,
    /// The hand: on the record or off it, and the speed the platter turns at, in thousandths
    /// of the record's.
    touch: bool = false,
    speed: i32 = 0,
    /// Where the platter is, in ten thousandths of a count, and the jog's next reply.
    turned: i64 = 0,
    next_reply: u64 = 0,
    seq: u32 = 0,
    /// The clock the program gives a deck to follow, and the frame its next block sounds from.
    clock: ?timing.Clock = null,
    named: timing.follow.Name = .global,
    how: timing.join.How = .{},
    /// That clock is the deck's own, which another follows.
    leads: bool = false,
    sounded: u64 = 1 << 20,
    /// The frame each sample of the last block was heard at, or `silence`.
    names: [block]f32 = undefined,
    /// The first rule an event broke, for the long run.
    broke: ?[]const u8 = null,

    /// A deck with the track on it, its start and brake at once, and its jog answering.
    fn loaded() Player {
        var p: Player = .{};
        p.does(.{ .brake_ms = 0 });
        p.does(.{ .start_ms = 0 });
        p.does(.{ .load = .{ .of = .{ .lane = 0, .load = 1 }, .frames = track_frames } });
        p.take(.{ .marks = &file_marks });
        p.turn();
        return p;
    }

    fn take(p: *Player, event: D.Event) void {
        const was = p.deck;
        const marks = p.marks;
        // the same deck given a reply with nothing in it
        var idle_marks = p.marks;
        const idle = D.next(was, &idle_marks, &p.jog, &limits, .{ .reply = .{ .ns = p.now } }, p.now);
        const n = D.next(was, &p.marks, &p.jog, &limits, event, p.now);
        p.deck = n.deck;
        p.broke = p.broke orelse broken(n.deck) orelse mistaken(was, &idle, p.now, p.jog.touch, &marks, event, &n, &p.marks);
    }

    /// An event sent the deck.
    fn does(p: *Player, command: D.Command) void {
        p.take(.{ .command = command });
    }

    /// PLAY or CUE, which come with the jog's reply.
    fn press(p: *Player, pressed: sent.Pressed) void {
        p.take(.{ .reply = .{ .pressed = pressed, .ns = p.now } });
    }

    /// A pad pressed in a mode.
    fn pad(p: *Player, mode: sent.PadMode, n: u8) void {
        p.does(.{ .pad_mode = mode });
        p.does(.{ .pad = n });
    }

    /// The jog's reply of now: where the platter is, its period and the touch.
    fn turn(p: *Player) void {
        const count: u16 = @truncate(@as(u64, @bitCast(@divFloor(p.turned, 10_000))));
        const edges = p.jog.feed(.{
            .count = count,
            .period = if (p.speed == 0) null else @intCast(@min(std.math.maxInt(u16), period_ticks / @abs(p.speed))),
            .down = p.speed < 0,
            .touch = p.touch,
        }, .from(p.now), p.seq);
        p.seq +%= 1;
        p.take(.{ .reply = .{ .edges = edges, .ns = p.now } });
    }

    /// One block: the jog's replies up to it, a millisecond apart, its time told a deck whose
    /// keys wait, then its samples.
    fn plays(p: *Player) Turn {
        const wake = p.now + block_ns;
        while (p.next_reply <= wake) : (p.next_reply += ms) {
            p.now = p.next_reply;
            p.turned += turned_a_ms * p.speed;
            p.turn();
        }
        p.now = wake;
        if (p.deck.holds.waiting()) p.take(.wake);
        return p.sounds();
    }

    fn sounds(p: *Player) Turn {
        const given: ?follow.Given = if (p.clock) |clock| .{ .clock = clock, .named = p.named, .from = .at(p.sounded), .grid = &p.marks.marks.grid, .how = p.how, .leads = p.leads } else null;
        p.sounded += block;
        var t: Turn = .{ .before = p.deck, .stepped = D.step(p.deck, &p.jog, &limits, p.now, if (given) |*g| g else null), .walked = undefined, .places = undefined, .after = undefined };
        p.names = @splat(silence);
        switch (t.stepped.deck.track) {
            .empty => t.walked = R.block(&t.places, .{ .frame = 0 }, 0, 0, null, 0),
            .loaded => |now| {
                t.walked = R.block(&t.places, now.at, t.stepped.from, t.stepped.asked, now.loop.played(), now.frames);
                if (@abs(t.walked.first) >= still or @abs(t.walked.last) >= still) {
                    const s = t.walked.walked.spans;
                    var out: [block][2]f32 = undefined;
                    const from: i64 = s.before.first;
                    const frames = read[0 .. s.before.count + s.after.count];
                    for (frames, 0..) |*f, n| {
                        const frame = if (n < s.before.count) from + @as(i64, @intCast(n)) else s.after.first + @as(i64, @intCast(n - s.before.count));
                        f.* = .{ @floatFromInt(frame - from), 1 };
                    }
                    R.fill(&out, .{ .before = frames[0..s.before.count], .after = frames[s.before.count..] }, &t.places, t.walked.walked);
                    for (&p.names, out) |*name, f| {
                        if (f[1] != 0) name.* = f[0] / f[1] + @as(f32, @floatFromInt(from));
                    }
                }
            },
        }
        t.after = D.after(t.before, t.stepped, .{ .at = t.walked.walked.at, .held = t.walked.held, .ended = t.walked.walked.ended });
        p.deck = t.after.deck;
        return t;
    }

    /// What is heard of the next `blocks`, every sample.
    fn hears(p: *Player, comptime blocks: usize) [blocks * block]f32 {
        var out: [blocks * block]f32 = undefined;
        for (0..blocks) |n| {
            _ = p.plays();
            out[n * block ..][0..block].* = p.names;
        }
        return out;
    }

    /// The next blocks are heard as `from` and on by `step` a sample, each to the frame.
    fn expect(p: *Player, comptime blocks: usize, from: i64, step: i64) !void {
        for (p.hears(blocks), 0..) |name, n| {
            const want: f32 = @floatFromInt(from + step * @as(i64, @intCast(n)));
            if (name != want) {
                std.debug.print("sample {d} is frame {d}, not {d}\n", .{ n, name, want });
                return error.TestUnexpectedResult;
            }
        }
    }

    fn expectSilence(p: *Player, comptime blocks: usize) !void {
        for (p.hears(blocks)) |name| try testing.expectEqual(silence, name);
    }
};

test "heard: PLAY plays the track's frames as they are, a pause is silence, and PLAY again goes on at the next frame" {
    var p: Player = .loaded();
    try p.expectSilence(2);
    p.press(.{ .play = true });
    try p.expect(10, 0, 1);
    p.press(.{ .play = true });
    try p.expectSilence(3);
    p.press(.{ .play = true });
    try p.expect(2, 1280, 1);
}

test "heard: a tempo a tenth up moves a tenth further a sample, with no step where it changes; back at its own speed the frames are whole again" {
    var p: Player = .loaded();
    p.press(.{ .play = true });
    try p.expect(8, 0, 1);
    p.does(.{ .slide = 1_000_000 });
    var was: f32 = 1023;
    for (p.hears(8), 0..) |name, n| {
        try testing.expectApproxEqAbs(@as(f32, if (n == 0) 1 else 1.1), name - was, 0.02);
        was = name;
    }
    p.does(.tempo_reset);
    // on the whole frame nearest where the tenth's next sample would have been, and on from it
    const back = p.hears(2);
    try testing.expectApproxEqAbs(was + 1.1, back[0], 0.52);
    for (back, 0..) |name, n| try testing.expectEqual(@round(back[0]) + @as(f32, @floatFromInt(n)), name);
}

test "heard: a brake slows to silence in its time and a start rises from it in its own, no sample further from the last than the track's own speed" {
    var p: Player = .loaded();
    p.does(.{ .brake_ms = 50 });
    p.does(.{ .start_ms = 50 });
    var was: f32 = 0;
    for ([_]bool{ true, false }) |rises| {
        p.press(.{ .play = true });
        var last: f32 = if (rises) 0 else 1;
        var between: f32 = 0;
        for (p.hears(30), 0..) |name, n| {
            // the last block of a brake has no sound under the still step
            if (name == silence) continue;
            const by = name - was;
            // back at the track's own speed the block begins on the nearest whole frame
            const room: f32 = if (n % block == 0) 0.5 else 0.02;
            try testing.expect(if (rises) by > last - room and by < 1 + room else by < last + room and by > -room);
            if (n % block != 0) last = by;
            if (by > 0.1 and by < 0.9) between += 1;
            was = name;
        }
        // eight tenths of the speed are eight tenths of the time
        try testing.expectApproxEqAbs(@as(f32, description.rate * 50 / 1000) * 0.8, between, block);
        if (rises) try testing.expectEqual(@as(f32, 1), last) else try p.expectSilence(1);
    }
}

test "heard: a loop of a beat goes round with no frame lost or said twice, and left plays on past its end" {
    var p: Player = .loaded();
    p.press(.{ .play = true });
    try p.expect(2, 0, 1);
    p.pad(.beat_loop, 2);
    for (p.hears(20), 0..) |name, n| try testing.expectEqual(@as(f32, @floatFromInt(256 + n % beat)), name);
    p.does(.reloop);
    try p.expect(8, 256 + 2560 % beat, 1);
}

test "heard: CUE held on the cue point sounds from it each time and is silent let go; pressed while playing the deck is back on it, silent" {
    var p: Player = .loaded();
    p.press(.{ .play = true });
    try p.expect(3, 0, 1);
    p.press(.{ .play = true });
    p.press(.{ .cue = true });
    p.press(.{ .cue_up = true });
    for (0..2) |_| {
        p.press(.{ .cue = true });
        try p.expect(4, 384, 1);
        p.press(.{ .cue_up = true });
        try p.expectSilence(2);
    }
    p.press(.{ .play = true });
    try p.expect(4, 384, 1);
    p.press(.{ .cue = true });
    try p.expectSilence(2);
}

test "heard: CUE stops a playing deck at once, a stored loop called does, and a key that sounds a stopped deck does let go, whatever the brake's time" {
    for ([_]enum { cue, called, cue_let_go, pad_let_go }{ .cue, .called, .cue_let_go, .pad_let_go }) |by| {
        errdefer std.debug.print("by {t}\n", .{by});
        var p: Player = .loaded();
        // a loop of a beat kept from the track's start, and a hot cue there
        p.pad(.hot_cue, 1);
        p.does(.{ .pad_up = 1 });
        p.press(.{ .play = true });
        p.pad(.beat_loop, 2);
        p.does(.loop_store);
        p.does(.reloop);
        p.press(.{ .cue = true });
        p.press(.{ .cue_up = true });
        p.does(.{ .brake_ms = 150 });
        switch (by) {
            .cue, .called => p.press(.{ .play = true }),
            .cue_let_go => p.press(.{ .cue = true }),
            .pad_let_go => p.pad(.hot_cue, 1),
        }
        try p.expect(20, 0, 1);
        switch (by) {
            .cue => p.press(.{ .cue = true }),
            .called => p.does(.{ .loop_call = .previous }),
            .cue_let_go => p.press(.{ .cue_up = true }),
            .pad_let_go => p.does(.{ .pad_up = 1 }),
        }
        try p.expectSilence(20);
        // and no motor was left running under it: PLAY is from the place, at once
        p.press(.{ .play = true });
        try p.expect(4, 0, 1);
    }
}

test "heard: CUE and then PLAY within a block start the deck from rest in its start's time, not from the speed it had" {
    var p: Player = .loaded();
    p.does(.{ .start_ms = 150 });
    p.press(.{ .play = true });
    _ = p.hears(80);
    p.press(.{ .cue = true });
    p.press(.{ .play = true });
    const first = p.hears(1);
    // a block of a line up from nothing over 150 ms: it moves, and under two frames
    const moved = first[block - 1] - first[0];
    try testing.expect(moved > 0 and moved < 2);
}

test "heard: a hot cue is at once, and with QUANTIZE the sample that would have been the beat is the point" {
    var p: Player = .loaded();
    p.press(.{ .play = true });
    try p.expect(4, 0, 1);
    p.pad(.hot_cue, 0);
    p.does(.{ .pad_up = 0 });
    try p.expect(1, 512, 1);
    p.does(.{ .pad = 0 });
    p.does(.{ .pad_up = 0 });
    try p.expect(1, 512, 1);
    p.does(.{ .quantize = true });
    p.does(.{ .pad = 0 });
    p.does(.{ .pad_up = 0 });
    // taken at the start of the block the beat falls in, the 104 frames still to go before it
    for (p.hears(6), 640..) |name, n| try testing.expectEqual(@as(f32, @floatFromInt(if (n < 896) n else n + 512 - beat)), name);
}

test "heard: a jump of a beat and a SEARCH key's tap of four move the deck by exactly that" {
    var p: Player = .loaded();
    p.press(.{ .play = true });
    try p.expect(1, 0, 1);
    p.pad(.beat_jump, 1);
    try p.expect(1, 128 + beat, 1);
    p.does(.{ .search = .forward });
    try p.expect(1, 256 + beat, 1);
    p.does(.{ .search_up = .forward });
    try p.expect(1, 384 + 5 * beat, 1);
}

test "heard: in reverse the frames come backward from where the deck was; on its first frame it stops" {
    var p: Player = .loaded();
    p.press(.{ .play = true });
    try p.expect(3, 0, 1);
    p.does(.reverse);
    try p.expect(3, 384, -1);
    for (p.hears(1), 0..) |name, n| try testing.expectEqual(if (n == 0) 0 else silence, name);
    try p.expectSilence(2);
}

test "heard: what slip takes away it gives back: a slip loop, a rev slip, a hot cue's pad and a hand on the record each end on the sample the deck would have been on" {
    const Away = enum { slip_loop, rev_slip, hot_cue, hand };
    for (std.enums.values(Away)) |away| {
        errdefer std.debug.print("away by {t}\n", .{away});
        var p: Player = .loaded();
        // a point to go to
        p.pad(.hot_cue, 1);
        p.does(.{ .pad_up = 1 });
        p.press(.{ .play = true });
        try p.expect(10, 0, 1);
        p.does(.slip);
        switch (away) {
            .slip_loop => {
                p.pad(.slip_loop, 0);
                for (p.hears(20), 0..) |name, n| try testing.expectEqual(@as(f32, @floatFromInt(1280 + n % (beat / 4))), name);
                p.does(.{ .pad_up = 0 });
            },
            .rev_slip => {
                p.does(.{ .shift = true });
                p.does(.reverse);
                try p.expect(5, 1280, -1);
                _ = p.hears(15);
                p.does(.reverse_up);
                p.does(.{ .shift = false });
            },
            .hot_cue => {
                p.does(.{ .pad = 1 });
                try p.expect(20, 0, 1);
                p.does(.{ .pad_up = 1 });
            },
            .hand => {
                p.touch = true;
                _ = p.hears(5);
                try p.expectSilence(15);
                p.touch = false;
                // the hand is off once the jog's touch has been off its time
                var blocks: u32 = 0;
                while (true) : (blocks += 1) {
                    try testing.expect(blocks <= (limits.release_ms * ms) / block_ns + 2);
                    _ = p.plays();
                    if (p.names[0] != silence) break;
                }
                try testing.expectEqual(@as(f32, @floatFromInt(1280 + (20 + blocks) * block)), p.names[0]);
                try p.expect(4, 1280 + (21 + blocks) * block, 1);
                continue;
            },
        }
        try p.expect(4, 1280 + 20 * block, 1);
    }
}

test "heard: a rev slip in a loop is given back where the deck would have been in the loop, though the loop was left meanwhile" {
    var p: Player = .loaded();
    p.press(.{ .play = true });
    try p.expect(2, 0, 1);
    p.pad(.beat_loop, 2);
    _ = p.hears(4);
    p.does(.{ .shift = true });
    p.does(.reverse);
    _ = p.hears(20);
    // the loop left: a place not taken round it would now be heard past its end
    p.does(.reloop);
    p.does(.reverse_up);
    try p.expect(4, 256 + 24 * block % beat, 1);
}

test "heard: a SEARCH key held plays on, then skips its way by its distance, each in its time, and let go the deck plays on from there" {
    var p: Player = .loaded();
    p.press(.{ .play = true });
    const search = description.search;
    var at: f32 = -1;
    for ([_]struct { sent.Search, i64 }{ .{ .forward, search.scan_forward_ms }, .{ .back, -@as(i64, search.scan_back_ms) } }) |way| {
        const by = @divTrunc(way[1] * description.rate, 1000);
        p.does(.{ .search = way[0] });
        // held its time, then heard its time, each to whole blocks
        const time = (search.hold_ms + search.scan_heard_ms) * ms / block_ns;
        for (0..time + 3) |n_block| {
            const names = p.hears(1);
            const from = at;
            at = names[block - 1];
            for (names, 1..) |name, n| try testing.expectEqual(names[0] + @as(f32, @floatFromInt(n - 1)), name);
            if (names[0] == from + 1) continue;
            try testing.expectEqual(from + 1 + @as(f32, @floatFromInt(by)), names[0]);
            try testing.expect(n_block + 1 >= time);
            break;
        } else return error.TestUnexpectedResult;
        p.does(.{ .search_up = way[0] });
        // on for so long that the way back has room
        for (p.hears(200)) |name| {
            try testing.expectEqual(at + 1, name);
            at = name;
        }
    }
}

test "heard: a turn of the jog off the record bends a playing deck's speed by its share, and no longer than it turns" {
    for ([_]i32{ 100, -100 }) |speed| {
        var p: Player = .loaded();
        p.press(.{ .play = true });
        try p.expect(4, 0, 1);
        p.speed = speed;
        _ = p.hears(20);
        const names = p.hears(20);
        const turns_a_second = @as(f64, @floatFromInt(speed)) / 1000 * (std.time.ns_per_s * 1000) / description.jog.turn_ps;
        const bent = 1 + turns_a_second * limits.nudge_ppm_a_turn_a_second / std.time.us_per_s;
        try testing.expectApproxEqAbs(bent, (names[names.len - 1] - names[0]) / (names.len - 1), 0.001);
        p.speed = 0;
        _ = p.hears(20);
        const after = p.hears(2);
        try p.expect(1, @as(i64, @intFromFloat(after[after.len - 1])) + 1, 1);
    }
}

test "heard: a deck stopped while slip has it away is given back where its brake would have left it" {
    // the one goes away to a hot cue and the other does not; PLAY brakes both
    var away: Player = .loaded();
    away.pad(.hot_cue, 1);
    away.does(.{ .pad_up = 1 });
    away.does(.{ .brake_ms = 50 });
    away.does(.slip);
    away.press(.{ .play = true });
    try away.expect(10, 0, 1);
    var stays = away;
    away.does(.{ .pad = 1 });
    for ([_]*Player{ &away, &stays }) |p| {
        _ = p.hears(4);
        p.press(.{ .play = true });
        _ = p.hears(25);
    }
    away.does(.{ .pad_up = 1 });
    for ([_]*Player{ &away, &stays }) |p| {
        try p.expectSilence(1);
        p.press(.{ .play = true });
        _ = p.hears(1);
    }
    try testing.expect(stays.names[0] != silence);
    try testing.expectApproxEqAbs(stays.names[0], away.names[0], 1);
}

test "heard: a hand turns the record at its own speed either way, and a hand resting on it is silence" {
    for ([_]i32{ 500, 1000, -1000, 2000, -300 }) |speed| {
        errdefer std.debug.print("at {d} thousandths\n", .{speed});
        var p: Player = .loaded();
        p.does(.{ .search = .forward });
        p.does(.{ .search_up = .forward });
        for (0..6) |_| p.pad(.beat_jump, 7);
        p.touch = true;
        try p.expectSilence(5);
        p.speed = speed;
        // the counts a hand moves before it is past the band it rests in are made up first
        _ = p.hears(160);
        const names = p.hears(40);
        const by = (names[names.len - 1] - names[0]) / (names.len - 1);
        try testing.expectApproxEqRel(@as(f32, @floatFromInt(speed)) / 1000, by, 0.01);
        p.speed = 0;
        _ = p.hears(5);
        try p.expectSilence(10);
    }
}

test "heard: the track's last frame is heard once, and then silence, which PLAY does not end" {
    var p: Player = .loaded();
    p.does(.{ .load = .{ .of = .{ .lane = 0, .load = 2 }, .frames = 1000 } });
    p.press(.{ .play = true });
    for (p.hears(10), 0..) |name, n| try testing.expectEqual(if (n < 1000) @as(f32, @floatFromInt(n)) else silence, name);
    p.press(.{ .play = true });
    try p.expectSilence(2);
}

/// The beat of the cases that follow a clock, 120 a minute, and its track's grid. The track has
/// 23 of them.
const follow_beat = 22_050;
const follow_marks: model.Marks = .{ .grid = .{ .grid = grid.Anchors.of(&.{0}, &.{0}, follow_beat << 32) catch unreachable } };

/// A deck that plays, and a clock that is there and is not followed yet: its beat `per_beat`
/// frames, and `late` frames past one of them as the deck's first frame sounds.
fn beside(per_beat: u32, late: u32) Player {
    var p: Player = .loaded();
    p.does(.{ .load = .{ .of = .{ .lane = 0, .load = 2 }, .frames = track_frames } });
    p.take(.{ .marks = &follow_marks });
    p.press(.{ .play = true });
    p.clock = .begin(.at(p.sounded - late), @as(units.BeatFrames, per_beat) << 32);
    return p;
}

/// How many of the track's frames the last sample heard is past the beat, the nearer way.
fn past(p: *const Player) f64 {
    const clock = p.clock.?;
    const moment: timing.Moment = .at(p.sounded - 1);
    const wants = @as(f64, @floatFromInt(@mod(clock.beatAt(moment), units.beat))) / units.beat * follow_beat;
    return @mod(@as(f64, p.names[block - 1]) - wants + follow_beat / 2, follow_beat) - follow_beat / 2;
}

/// The speed the last block was heard at.
fn speedHeard(p: *const Player) f64 {
    return (@as(f64, p.names[block - 1]) - p.names[0]) / (block - 1);
}

/// Plays as many blocks, each in the beat to within `most` frames.
fn inBeat(p: *Player, blocks: usize, most: f64) !void {
    for (0..blocks) |n| {
        _ = p.plays();
        if (@abs(past(p)) <= most) continue;
        std.debug.print("block {d}: {d} frames from the beat\n", .{ n, past(p) });
        return error.TestUnexpectedResult;
    }
}

/// The blocks of a slide's eight beats, and of the last few frames it leaves.
const slide_blocks = 8 * 21_000 / block + 150;

test "heard: SYNC slides a playing deck into the clock's tempo and beat over eight of its beats, with no cut and no step of its speed" {
    for ([_]u32{ 0, 3_000, 10_400, 20_000 }) |late| {
        var p = beside(21_000, late);
        try p.expect(4, 0, 1);
        p.does(.sync);
        var speed: f64 = 1;
        for (0..slide_blocks) |_| {
            const t = p.plays();
            try testing.expectEqual(null, t.stepped.taken);
            // each block takes the speed up from where the last one left it
            try testing.expectEqual(t.before.track.loaded.step, t.stepped.from);
            try testing.expectApproxEqAbs(speed, speedHeard(&p), 0.003);
            speed = speedHeard(&p);
        }
        try inBeat(&p, 1000, 0.6);
        try testing.expectApproxEqAbs(@as(f64, follow_beat) / 21_000, speedHeard(&p), 0.0005);
    }
}

test "heard: brought in by a jump a deck is in the beat and at the tempo at once, by one cut" {
    var p = beside(21_000, 9_000);
    try p.expect(4, 0, 1);
    p.how.by = .jump;
    p.does(.sync);
    // it cannot go back past the track's start, and goes on to the next
    try testing.expect(p.plays().stepped.taken == .jump);
    for (0..3000) |_| {
        try testing.expectEqual(null, p.plays().stepped.taken);
        try testing.expect(@abs(past(&p)) <= 4);
    }
    try testing.expect(@abs(past(&p)) <= 0.6);
}

test "heard: brought in on the beat a deck plays on as it was, and its own beat is on the clock's next" {
    var p = beside(21_000, 9_000);
    try p.expect(4, 0, 1);
    p.how.by = .beat;
    p.does(.sync);
    try p.expect((21_000 - 9_000) / block - 4, 4 * block, 1);
    var cuts: usize = 0;
    for (0..3) |_| cuts += @intFromBool(p.plays().stepped.taken != null);
    try testing.expectEqual(1, cuts);
    try inBeat(&p, 500, 4);
    try inBeat(&p, 500, 0.6);
}

test "heard: a deck that follows goes with each change of its clock's tempo" {
    var p = beside(21_000, 0);
    p.does(.sync);
    _ = p.hears(slide_blocks);
    for ([_]u32{ 21_500, 23_000, 20_800 }) |per_beat| {
        p.clock = p.clock.?.retempo(.at(p.sounded + 50), @as(units.BeatFrames, per_beat) << 32).?;
        try inBeat(&p, 300, 6);
        try inBeat(&p, 30, 0.6);
        try testing.expectApproxEqAbs(@as(f64, follow_beat) / @as(f64, @floatFromInt(per_beat)), speedHeard(&p), 0.0005);
    }
}

test "heard: a stopped deck started with a clock to follow is at its tempo from the first sample" {
    var p = beside(21_000, 0);
    p.press(.{ .play = true });
    p.does(.sync);
    try p.expectSilence(3);
    try testing.expectEqual(@as(i32, 50_000), D.view(&p.deck).tempo);
    p.press(.{ .play = true });
    _ = p.plays();
    try testing.expectApproxEqAbs(1.05, speedHeard(&p), 0.03);
}

test "heard: a nudge of a deck that follows stays, until its SYNC is turned off and on" {
    var p = beside(21_000, 0);
    p.pad(.hot_cue, 1);
    p.does(.{ .pad_up = 1 });
    p.does(.sync);
    _ = p.hears(slide_blocks);
    p.speed = 200;
    _ = p.hears(150);
    p.speed = 0;
    _ = p.hears(20);
    const by = past(&p);
    try testing.expect(by > 300);
    for (0..300) |_| {
        _ = p.plays();
        try testing.expectApproxEqAbs(by, past(&p), 0.8);
    }
    // a jump of beats keeps it
    var far = p;
    p.pad(.beat_jump, 3);
    _ = p.hears(1);
    try testing.expectApproxEqAbs(by, past(&p), 0.8);
    // and a hot cue that slip takes back
    var cued = p;
    cued.does(.slip);
    cued.does(.{ .pad_mode = .hot_cue });
    cued.does(.{ .pad = 1 });
    _ = cued.hears(40);
    cued.does(.{ .pad_up = 1 });
    _ = cued.hears(1);
    try testing.expectApproxEqAbs(by, past(&cued), 0.8);
    // one that stays does not, nor one of 20 s
    cued.does(.slip);
    cued.does(.{ .pad = 1 });
    far.does(.{ .shift = true });
    far.does(.{ .search = .back });
    far.does(.{ .search_up = .back });
    for ([_]*Player{ &p, &far, &cued }) |q| {
        if (q == &p) {
            p.does(.sync);
            _ = p.hears(5);
            p.does(.sync);
        }
        _ = q.hears(slide_blocks);
        try inBeat(q, 20, 0.6);
    }
}

test "heard: a deck that follows, put elsewhere while the wheel bends it, stays where the wheel leaves it" {
    var p = beside(21_000, 0);
    p.does(.sync);
    _ = p.hears(slide_blocks);
    p.speed = 200;
    _ = p.hears(50);
    p.pad(.hot_cue, 1);
    p.does(.{ .pad_up = 1 });
    _ = p.hears(150);
    try testing.expect(p.deck.platter == .nudge);
    p.does(.{ .pad = 1 });
    const landed = past(&p);
    _ = p.hears(50);
    p.speed = 0;
    _ = p.hears(20);
    const by = past(&p);
    try testing.expect(@abs(by - landed) > 50);
    for (0..300) |_| {
        _ = p.plays();
        try testing.expectApproxEqAbs(by, past(&p), 0.8);
    }
}

test "heard: a loop of any length on a deck that follows goes round as it was set, and the deck is brought in as it is left" {
    for ([_]bool{ false, true }) |late| {
        var p = beside(21_000, 0);
        p.does(.sync);
        _ = p.hears(slide_blocks);
        // from a frame to one three quarters of a beat on, or so
        p.does(.loop_in);
        p.does(.loop_in_up);
        _ = p.hears(124);
        p.does(.loop_out);
        p.does(.loop_out_up);
        const l = p.deck.track.loaded.loop.looping;
        const speed = speedHeard(&p);
        // halved as the deck is in its second half, and so put back by a seam
        if (late) {
            while (p.deck.track.loaded.at.frame < l.in + (l.out - l.in) * 3 / 4) _ = p.plays();
            p.does(.{ .shift = true });
            p.does(.four_beat);
            p.does(.four_beat_up);
            p.does(.{ .shift = false });
            try testing.expectEqual((l.out - l.in) / 2, p.deck.track.loaded.loop.looping.out - l.in);
        }
        for (0..700) |_| {
            const t = p.plays();
            try testing.expectEqual(null, t.stepped.taken);
            try testing.expectApproxEqAbs(speed, @as(f64, @floatFromInt(t.stepped.asked)) / unit, 0.0005);
        }
        p.does(.reloop);
        _ = p.hears(slide_blocks);
        try inBeat(&p, 20, 0.6);
    }
}

test "heard: slip gives a deck that follows back in the beat, whatever was played meanwhile" {
    var p = beside(21_000, 0);
    p.pad(.hot_cue, 1);
    p.does(.{ .pad_up = 1 });
    p.does(.sync);
    _ = p.hears(slide_blocks);
    p.does(.slip);
    p.does(.{ .pad = 1 });
    _ = p.hears(50);
    p.does(.{ .pad_up = 1 });
    try inBeat(&p, 20, 0.6);
    p.touch = true;
    p.speed = -1500;
    _ = p.hears(50);
    p.touch = false;
    p.speed = 0;
    while (p.deck.track.loaded.slip != null) _ = p.hears(1);
    try inBeat(&p, 20, 0.6);
}

test "heard: a hand on a deck that follows has it, and it is brought in as it is let go" {
    var p = beside(21_000, 0);
    p.does(.sync);
    _ = p.hears(slide_blocks);
    p.touch = true;
    _ = p.hears(40);
    try p.expectSilence(2);
    p.touch = false;
    _ = p.hears(slide_blocks + 20);
    try inBeat(&p, 20, 0.6);
}

test "heard: with SYNC turned off, its clock gone or in reverse a deck keeps its speed, which the slider has then to meet" {
    for ([_]enum { off, gone, reverse }{ .off, .gone, .reverse }) |by| {
        var p = beside(21_000, 0);
        p.does(.{ .slide = 0 });
        p.does(.sync);
        _ = p.hears(slide_blocks);
        // no control of the tempo has it while the deck follows
        p.does(.{ .slide = -500_000 });
        p.does(.tempo_range);
        p.does(.tempo_reset);
        try inBeat(&p, 20, 0.6);
        switch (by) {
            .off => p.does(.sync),
            .gone => p.clock = null,
            .reverse => p.does(.reverse),
        }
        _ = p.hears(3);
        p.does(.{ .slide = -400_000 });
        _ = p.hears(2);
        try testing.expectEqual(@as(i32, 50_000), D.view(&p.deck).tempo);
        try testing.expectApproxEqAbs(@as(f64, if (by == .reverse) -1.05 else 1.05), speedHeard(&p), 0.0005);
        // past it, the slider has it
        p.does(.{ .slide = 1_000_000 });
        _ = p.hears(2);
        try testing.expect(D.view(&p.deck).tempo > 50_000);
    }
}

test "heard: a clock that is there and not followed changes no bit of what a deck does" {
    for (0..8) |seed| {
        var prng: std.Random.DefaultPrng = .init(seed);
        const r = prng.random();
        var p: Player = .loaded();
        for (0..1500) |_| {
            if (r.uintLessThan(u8, 3) == 0) {
                const event = anything(&p, r);
                if (event != .command or event.command != .sync) p.take(event);
            }
            var other = p;
            other.clock = .begin(.at(1 << 20), 900 << 32);
            _ = p.plays();
            _ = other.plays();
            try testing.expectEqualDeep(p.deck, other.deck);
            try testing.expectEqualSlices(f32, &p.names, &other.names);
        }
    }
}

test "heard: a deck away by slip has the place underneath held to the clock, through a change of its tempo, a nudge and a slide not yet ended" {
    for ([_]enum { hand, nudge, loop }{ .hand, .nudge, .loop }) |by| {
        errdefer std.debug.print("{t}\n", .{by});
        var p = beside(21_000, 5_000);
        p.pad(.hot_cue, 1);
        p.does(.{ .pad_up = 1 });
        _ = p.hears(4);
        p.does(.slip);
        p.does(.sync);
        _ = p.hears(300);
        switch (by) {
            .hand => {
                p.touch = true;
                p.speed = -1500;
            },
            .nudge => {
                p.does(.{ .pad = 1 });
                p.speed = 200;
            },
            // half a beat, held by its pad, and the clock put a third of a beat on meanwhile
            .loop => p.pad(.slip_loop, 1),
        }
        _ = p.hears(200);
        if (by == .loop) {
            p.how.by = .jump;
            p.clock.?.beat += units.beat / 3;
            p.clock.?.generation += 1;
        } else p.clock = p.clock.?.retempo(.at(p.sounded), 20_500 << 32).?;
        _ = p.hears(slide_blocks);
        // in the beat as it is given back, and not brought in after
        p.how.by = .slide;
        p.touch = false;
        p.speed = 0;
        for (0..sent.pads) |n| p.does(.{ .pad_up = @intCast(n) });
        for (0..200) |_| {
            if (p.deck.track.loaded.slip == null) break;
            _ = p.hears(1);
        }
        try testing.expectEqual(null, p.deck.track.loaded.slip);
        try inBeat(&p, 100, 1);
    }
}

test "heard: a hand with slip on a looping deck that follows, and the loop halved under it, leave the place underneath going round as it was set" {
    var p = beside(21_000, 0);
    p.does(.sync);
    _ = p.hears(slide_blocks);
    p.does(.loop_in);
    p.does(.loop_in_up);
    _ = p.hears(124);
    p.does(.loop_out);
    p.does(.loop_out_up);
    p.does(.slip);
    p.touch = true;
    p.speed = 300;
    const own = p.deck.track.loaded.motor;
    for (0..600) |n| {
        if (n == 290) {
            p.does(.{ .shift = true });
            p.does(.four_beat);
            p.does(.four_beat_up);
            p.does(.{ .shift = false });
        }
        const t = p.plays();
        try testing.expect(p.deck.track.loaded.slip != null);
        try testing.expectApproxEqAbs(@as(f64, @floatFromInt(own)) / unit, @as(f64, @floatFromInt(t.stepped.deck.track.loaded.motor)) / unit, 0.0005);
    }
}

test "heard: a deck stopped has lost its nudge, and one sounded from a point or searched through is brought in by nothing" {
    var p = beside(21_000, 0);
    p.does(.sync);
    _ = p.hears(slide_blocks);
    p.speed = 200;
    _ = p.hears(150);
    p.speed = 0;
    _ = p.hears(20);
    try testing.expect(past(&p) > 300);
    p.press(.{ .play = true });
    _ = p.hears(1);
    try p.expectSilence(3);
    p.press(.{ .play = true });
    _ = p.hears(slide_blocks);
    try inBeat(&p, 20, 0.6);

    p.how.by = .jump;
    p.press(.{ .play = true });
    _ = p.hears(2);
    // a place that is on no beat of the clock's as it is sounded
    p.press(.{ .cue = true });
    p.press(.{ .cue_up = true });
    p.press(.{ .cue = true });
    for (0..40) |_| {
        try testing.expectEqual(null, p.plays().stepped.taken);
        try testing.expectApproxEqAbs(1.05, speedHeard(&p), 0.0005);
    }
    p.press(.{ .cue_up = true });
    p.press(.{ .play = true });
    _ = p.hears(40);
    // up to its first two skips, each no whole number of beats
    p.does(.{ .search = .back });
    var last = false;
    var cuts: usize = 0;
    while (cuts < 2) {
        const cut = p.plays().stepped.taken != null;
        errdefer std.debug.print("cut {d} at {d}\n", .{ cuts, p.deck.track.loaded.at.frame });
        try testing.expect(!(cut and last));
        last = cut;
        cuts += @intFromBool(cut);
    }
    _ = p.plays();
    try testing.expectEqual(null, p.plays().stepped.taken);
}

test "heard: SYNC turned off as a deck is being brought in leaves it the speed it has" {
    var p = beside(21_000, 9_000);
    try p.expect(4, 0, 1);
    p.does(.sync);
    _ = p.hears(600);
    const speed = @as(f64, @floatFromInt(p.deck.track.loaded.motor)) / unit;
    try testing.expect(@abs(speed - 1.05) > 0.01);
    p.does(.sync);
    for (0..100) |_| {
        const t = p.plays();
        try testing.expectApproxEqAbs(speed, @as(f64, @floatFromInt(t.stepped.asked)) / unit, 0.000001);
    }
}

/// Two decks and the clock of each, as the threads that make their blocks have them: a turn
/// makes a block of each, and each reads the other's clock as it was last written.
const Pair = struct {
    decks: [2]Player,
    clocks: [2]ownclock.Own = @splat(.{}),
    /// The deck that is the master, and whether the other follows it.
    master: u1 = 0,
    followed: bool = true,
    /// The deck whose block is made first.
    first: u1 = 0,
    /// Turns in which a deck writes silence, and no block is made of it.
    silent: [2]u32 = @splat(0),

    /// How far ahead of its blocks a new tempo of a clock that is followed begins.
    const lead = 2 * block;

    /// Both play, each track with a grid of its own, and the second has SYNC on.
    fn playing(marks: [2]*const model.Marks) Pair {
        var pair: Pair = .{ .decks = @splat(.loaded()) };
        for (&pair.decks, marks) |*p, m| {
            p.does(.{ .load = .{ .of = .{ .lane = 0, .load = 2 }, .frames = track_frames } });
            p.take(.{ .marks = m });
            p.press(.{ .play = true });
        }
        pair.decks[1].does(.sync);
        return pair;
    }

    fn turn(pair: *Pair) void {
        for ([_]u1{ pair.first, ~pair.first }) |n| {
            const p = &pair.decks[n];
            if (pair.silent[n] != 0) {
                pair.silent[n] -= 1;
                p.sounded += block;
                p.now += block_ns;
                continue;
            }
            const leads = pair.followed and n == pair.master;
            p.leads = leads;
            p.named = .{ .deck = pair.master };
            p.clock = if (leads or n != pair.master) pair.clocks[pair.master].clock else null;
            if (p.clock) |clock| if (!clock.playing) {
                p.clock = null;
            };
            const t = p.plays();
            _ = pair.clocks[n].heard(&t.after.motor, &p.marks.marks.grid, .at(p.sounded), leads, lead);
        }
    }

    fn turns(pair: *Pair, n: usize) void {
        for (0..n) |_| pair.turn();
    }

    /// The beat of its track that a deck was last heard at.
    fn beatOf(pair: *const Pair, n: u1) f64 {
        const p = &pair.decks[n];
        const name: f64 = p.names[block - 1];
        const at: grid.Place = .{ .frame = @intFromFloat(name), .part = @intFromFloat(@mod(name, 1) * 4294967296) };
        return @as(f64, @floatFromInt(p.marks.marks.grid.grid.beatOn(at))) / units.beat;
    }

    /// How many frames of a beat of 22,050 the second is past the first's beat.
    fn apart(pair: *const Pair) f64 {
        return (@mod(pair.beatOf(1) - pair.beatOf(0) + 0.5, 1) - 0.5) * follow_beat;
    }

    fn together(pair: *Pair, turns_: usize, most: f64) !void {
        for (0..turns_) |n| {
            pair.turn();
            if (@abs(pair.apart()) <= most) continue;
            std.debug.print("turn {d}: {d} frames apart\n", .{ n, pair.apart() });
            return error.TestUnexpectedResult;
        }
    }
};

/// A track whose tempo is another from its eighth beat on and another from its twelfth.
const turning_marks: model.Marks = .{ .grid = .{ .grid = grid.Anchors.of(&.{ 500, 168_500, 250_500 }, &.{ 0, 8, 12 }, 21_500 << 32) catch unreachable } };
const other_marks: model.Marks = .{ .grid = .{ .grid = grid.Anchors.of(&.{7_000}, &.{0}, 21_000 << 32) catch unreachable } };

test "heard: two decks, the second with SYNC on, are in the beat with each other through every move of the first's slider, whichever is made first" {
    for ([_]u1{ 0, 1 }) |first| {
        var pair: Pair = .playing(.{ &follow_marks, &other_marks });
        pair.first = first;
        // round eight beats each, so that the track does not end
        for (&pair.decks) |*p| {
            p.pad(.beat_loop, 5);
            p.does(.{ .pad_up = 5 });
        }
        pair.turns(slide_blocks);
        try pair.together(200, 1);
        // for 20 s; it was held so for an hour
        try pair.together(20 * 44_100 / block, 1.2);
        var prng: std.Random.DefaultPrng = .init(first);
        const r = prng.random();
        for (0..40) |_| {
            pair.decks[0].does(.{ .slide = r.intRangeAtMost(i32, -1_000_000, 1_000_000) });
            try pair.together(5, 12);
            pair.turns(100);
            try pair.together(200, 1);
            // the first is where its own clock has it
            const p = &pair.decks[0];
            const has = p.marks.marks.grid.grid.beatOn(.{ .frame = p.deck.track.loaded.at.frame, .part = p.deck.track.loaded.at.part });
            const off = @mod(has - pair.clocks[0].clock.?.beatAt(.at(p.sounded)) + units.beat / 2, units.beat) - units.beat / 2;
            try testing.expect(@abs(off) <= 30);
        }
    }
}

test "heard: a track that changes its own tempo takes the deck that follows with it, and is taken by the one it follows" {
    for ([_][2]*const model.Marks{ .{ &turning_marks, &other_marks }, .{ &follow_marks, &turning_marks } }) |marks| {
        var pair: Pair = .playing(marks);
        pair.decks[1].how.slide_beats = 4;
        pair.turns(4 * follow_beat / block + 200);
        for (0..1800) |_| {
            pair.turn();
            if (@abs(pair.apart()) > 20) {
                std.debug.print("{d} apart at beat {d}\n", .{ pair.apart(), pair.beatOf(0) });
                return error.TestUnexpectedResult;
            }
        }
        try pair.together(100, 1);
    }
}

test "heard: nothing done to the track of a deck that is followed moves the one that follows" {
    for ([_]enum { hot_cue, hand, nudge, loop, reverse, silence }{ .hot_cue, .hand, .nudge, .loop, .reverse, .silence }) |what| {
        errdefer std.debug.print("{t}\n", .{what});
        var pair: Pair = .playing(.{ &follow_marks, &other_marks });
        const p = &pair.decks[0];
        pair.turns(20);
        p.pad(.hot_cue, 1);
        p.does(.{ .pad_up = 1 });
        pair.turns(slide_blocks);
        const clock = pair.clocks[0].clock.?;
        switch (what) {
            .hot_cue => p.does(.{ .pad = 1 }),
            .hand => p.touch = true,
            .nudge => p.speed = 200,
            .loop => {
                p.does(.loop_in);
                p.does(.loop_in_up);
                pair.turns(60);
                p.does(.loop_out);
                p.does(.loop_out_up);
            },
            .reverse => p.does(.reverse),
            .silence => pair.silent[0] = 30,
        }
        const speed = speedHeard(&pair.decks[1]);
        for (0..200) |_| {
            pair.turn();
            try testing.expectApproxEqAbs(speed, speedHeard(&pair.decks[1]), 0.0005);
        }
        // not once was the clock written anew
        try testing.expectEqualDeep(clock, pair.clocks[0].clock.?);
        // and where it is, the first stays: it is not brought back
        if (what != .hand) try testing.expect(@abs(pair.apart()) > 100 or what == .loop);
        if (what == .reverse) continue;
        if (what == .hand) p.touch = false;
        if (what == .nudge) p.speed = 0;
        pair.turns(200);
        if (what == .loop) continue;
        const apart = pair.apart();
        for (0..200) |_| {
            pair.turn();
            try testing.expectApproxEqAbs(apart, pair.apart(), 1);
        }
    }
}

test "heard: a deck in the beat that is made the master has the other follow it, and no one hears it, in a loop of any length too" {
    for ([_]bool{ false, true }) |looped| {
        var pair: Pair = .playing(.{ &follow_marks, &other_marks });
        pair.decks[0].does(.sync);
        pair.turns(slide_blocks);
        if (looped) {
            const p = &pair.decks[1];
            p.does(.loop_in);
            p.does(.loop_in_up);
            pair.turns(60);
            p.does(.loop_out);
            p.does(.loop_out_up);
            pair.turns(100);
        }
        const speeds = [_]f64{ speedHeard(&pair.decks[0]), speedHeard(&pair.decks[1]) };
        pair.master = 1;
        for (0..300) |_| {
            pair.turn();
            for (&pair.decks, speeds) |*p, speed| if (!looped or p == &pair.decks[0]) try testing.expectApproxEqAbs(speed, speedHeard(p), 0.0005);
            if (!looped) try testing.expect(@abs(pair.apart()) <= 1);
        }
        // and the tempo is now the second's slider's, once that has met it
        pair.decks[1].does(.{ .slide = -1_000_000 });
        pair.decks[1].does(.{ .slide = 1_000_000 });
        pair.turns(100);
        try testing.expect(speedHeard(&pair.decks[1]) > 1.05);
        try testing.expectApproxEqAbs(speedHeard(&pair.decks[1]) * 22_050 / 21_000, speedHeard(&pair.decks[0]), 0.001);
    }
}

test "heard: a deck that no one follows has its clock on its track, wherever that is put: one that follows it next is in the beat that is heard" {
    for ([_]bool{ false, true }) |reversed| {
        var pair: Pair = .playing(.{ &follow_marks, &other_marks });
        pair.followed = false;
        pair.decks[1].does(.sync);
        const p = &pair.decks[0];
        pair.turns(30);
        p.pad(.hot_cue, 1);
        p.does(.{ .pad_up = 1 });
        pair.turns(77);
        p.does(.{ .pad = 1 });
        pair.turns(20);
        if (reversed) {
            p.does(.reverse);
            pair.turns(10);
            p.does(.reverse);
            pair.turns(1);
        }
        pair.followed = true;
        pair.decks[1].does(.sync);
        pair.turns(slide_blocks);
        try pair.together(100, 1);
    }
}

/// What is true of every deck, whatever it was sent: the rule broken, or null.
fn broken(deck: D.Deck) ?[]const u8 {
    const holds = deck.holds;
    const now = switch (deck.track) {
        .empty => {
            // a loop key is down whatever the deck holds
            for (std.enums.values(model.Holds.Slot)) |slot| switch (slot) {
                .loop_in, .loop_out, .four_beat => {},
                .preview, .hand, .loop, .pad, .rev_slip, .search_forward, .search_back => if (holds.on(slot)) return "an empty deck is held by nothing",
            };
            return null;
        },
        .loaded => |now| now,
    };
    const end: Position = .{ .frame = now.frames };
    if (now.at.fixed() > end.fixed()) return "a deck is in its track";
    if (now.cue > now.frames) return "a cue point is in its track";
    switch (now.loop) {
        .none => {},
        .started => |in| if (in > now.frames) return "a loop's start is in its track",
        .set, .looping => |l| if (l.in >= l.out or l.out > now.frames) return "a loop is a stretch of its track",
    }
    if (now.slip) |under| if (under.fixed() > end.fixed()) return "the place underneath is in its track";
    if ((now.slip != null) != holds.away()) return "a deck is away exactly while something holds it away";
    if (holds.on(.loop) and now.loop != .looping) return "a loop holds a deck away only while it plays";
    if (holds.on(.hand) and deck.platter != .held) return "a hand holds a deck away only while it is on the record";
    if (now.waiting) |wait| if (wait.to > now.frames) return "a jump waits for a place in the track";
    if (@abs(now.motor) > R.greatest) return "the motor goes no faster than a block can";
    if (@abs(now.step) > R.greatest) return "no step is past the greatest";
    return null;
}

/// What is true of every block, by what was heard of it.
fn misheard(t: *const Turn, names: *const [block]f32) ?[]const u8 {
    const now = switch (t.stepped.deck.track) {
        // nothing to hear
        .empty => return null,
        .loaded => |now| now,
    };
    const was = t.before.track.loaded;
    if (t.stepped.deck.rim and was.transport == .playing and t.stepped.deck.platter == .held) return "a jog that is all rim holds no record that plays";
    // off its track's start and going on back: on its first frame still, and nothing of it heard
    const off_start = std.meta.eql(now.at, Position.before_start);
    if (off_start and (was.at.fixed() != 0 or t.walked.walked.made != 0)) return "a deck off its start is on its first frame, silent";
    // and a deck that was off it has nothing made of it until it goes forward or is put elsewhere
    const still_off = was.off_start and now.at.fixed() == 0 and now.loop.played() == null and t.stepped.taken == null;
    if (still_off and sinc.position.heading(t.stepped.from, t.stepped.asked) <= 0) return "a deck off its start gives its first frame again";
    const moved = !off_start and !std.meta.eql(now.at, was.at);
    // a platter at rest puts the deck on its place, silently
    if (moved and t.stepped.taken == null and !t.stepped.jumped and (t.walked.first != 0 or t.walked.last != 0)) return "a deck heard is moved only by a cut that is said";
    if (t.stepped.taken == .slip and !t.stepped.jumped and (was.slip == null or !std.meta.eql(now.at, was.slip.?))) return "slip ends on the place underneath";
    // a deck that would stop is at an end of its track, and never at one of what there is of it
    if (was.transport == .playing and t.after.deck.track.loaded.transport == .stopped) {
        const at = t.after.deck.track.loaded.at.frame;
        if (now.remains) |there| if (at < there.in or at > there.out or (at != 0 and at + 1 < now.frames)) return "a playing deck is stopped by no end but its track's";
    }
    if (now.transport == .playing) if (now.remains) |there| if (now.slip) |under| if (under.frame < there.in or (under.frame >= there.out and there.out < now.frames)) return "the place underneath is of what there is";
    const walked = t.walked.walked;
    const seam = walked.spans.after.count != 0;
    const near = walked.stretch.below + walked.stretch.above;
    for (names, 0..) |name, n| {
        if (name == silence) continue;
        if (n >= walked.made) return "past the track's end is silence";
        if (!(name > -1 and name < @as(f32, @floatFromInt(now.frames)) + 1)) return "a sample heard is of the track";
        const place = Position.of(t.places[n]);
        if (now.remains) |there| if (now.transport == .playing and (place.frame < there.in or place.frame >= there.out)) return "a playing deck reads only what there is of a track that can no longer be read";
        // across a loop's seam and at the track's ends the kernel has frames of elsewhere, or none
        if (seam or place.frame < near or place.frame + near >= now.frames) continue;
        const at = @as(f64, @floatFromInt(place.fixed())) / @as(f64, @floatFromInt(unit));
        // the last bit of a 32-bit name near the track's end
        if (@abs(at - name) > 1.0 / 32.0) return "a sample is of the place it is made at";
    }
    return null;
}

/// One of `T`, the same from a seed whatever a target's `usize`.
fn oneOf(r: std.Random, comptime T: type) T {
    return r.enumValueWithIndex(T, u32);
}

/// The longest brake, start and lift the long run sets.
const longest_ms = 199;

/// One thing done to a deck, whatever its state: an event of any kind, in or out of turn.
fn anything(p: *Player, r: std.Random) D.Event {
    const Command = D.Command;
    switch (r.uintLessThan(u8, 12)) {
        0, 1 => return .{ .reply = .{ .pressed = switch (r.uintLessThan(u8, 4)) {
            0, 1 => .{ .play = true },
            2 => .{ .cue = true },
            else => .{ .cue_up = true },
        }, .ns = p.now } },
        2 => p.touch = !p.touch,
        // still, as slow as a nudge, or as fast as a hand throws it
        3 => p.speed = switch (r.uintLessThan(u8, 4)) {
            0, 1 => 0,
            2 => r.intRangeAtMost(i32, -240, 240),
            else => r.intRangeAtMost(i32, -9_000, 9_000),
        },
        4 => if (r.boolean()) return .{ .marks = &file_marks } else if (r.boolean()) {
            // every point put elsewhere or cleared by another deck, before or after a press here
            p.points = .{ .slots = r.int(points.Points.Mask) & ~points.Points.bit(.cue), .stamps = @splat(.of(.program, p.now -| r.uintLessThan(u64, 2 * block_ns))) };
            for (0..points.hot_cues) |i| if (r.boolean()) p.points.points.set(.{ .hot_cue = @intCast(i) }, r.uintLessThan(u32, track_frames), track_frames) catch unreachable;
            for (0..points.loops) |i| if (r.boolean()) {
                const in = r.uintLessThan(u32, track_frames);
                p.points.points.setLoop(@intCast(i), in, r.intRangeAtMost(u32, in + 1, track_frames), track_frames) catch unreachable;
            };
            return .{ .points = &p.points };
        } else {
            // no more of the track to come, of some parts of it round anywhere or from its first
            // frame or to its last, or all of it again
            const frames = switch (p.deck.track) {
                .empty => track_frames,
                .loaded => |now| now.frames,
            };
            if (r.uintLessThan(u8, 4) == 0) return .{ .remains = null };
            p.there = .{ .count = r.intRangeAtMost(u8, 1, 3) };
            for (p.there.runs[0..p.there.count]) |*stretch| {
                const in = if (r.boolean()) 0 else r.uintLessThan(u32, frames);
                stretch.* = .{ .in = in, .out = if (r.uintLessThan(u8, 3) == 0) frames else in + r.intRangeAtMost(u32, 1, track_frames) };
            }
            return .{ .remains = &p.there };
        },
        // replies of the jog's that never came, or its link lost
        5 => if (r.boolean()) {
            p.seq +%= r.uintLessThan(u32, 5);
        } else return .{ .reply = .{ .edges = p.jog.lost(.from(p.now)), .ns = p.now } },
        else => return .{ .command = switch (oneOf(r, std.meta.Tag(Command))) {
            .load => if (r.uintLessThan(u8, 4) != 0) .reloop else .{ .load = .{ .of = .{ .lane = 0, .load = r.int(u24) }, .frames = r.intRangeAtMost(u32, 1, track_frames) } },
            .unload => if (r.uintLessThan(u8, 8) != 0) .reloop else .unload,
            .pad => .{ .pad = r.uintLessThan(u8, sent.pads + 1) },
            .pad_up => .{ .pad_up = r.uintLessThan(u8, sent.pads + 1) },
            .pad_mode => .{ .pad_mode = oneOf(r, sent.PadMode) },
            .loop_call => .{ .loop_call = oneOf(r, sent.LoopCall) },
            .shift => .{ .shift = r.boolean() },
            .slide => .{ .slide = r.intRangeAtMost(i32, -1_000_000, 1_000_000) },
            .brake_ms => .{ .brake_ms = r.uintAtMost(u16, longest_ms) * r.uintLessThan(u16, 2) },
            .start_ms => .{ .start_ms = r.uintAtMost(u16, longest_ms) * r.uintLessThan(u16, 2) },
            .lift_ms => .{ .lift_ms = r.uintAtMost(u16, longest_ms) },
            .quantize => .{ .quantize = r.boolean() },
            .tempo_range_kept => .{ .tempo_range_kept = r.uintLessThan(u8, control.tempo.ranges_ppm.len + 1) },
            .search => .{ .search = oneOf(r, sent.Search) },
            .search_up => .{ .search_up = oneOf(r, sent.Search) },
            inline .tempo_reset, .loop_in, .loop_out, .reloop, .four_beat, .loop_store, .loop_delete, .slip, .released, .loop_in_up, .loop_out_up, .four_beat_up, .tempo_range, .reverse, .reverse_up, .jog_mode, .sync => |bare| @unionInit(Command, @tagName(bare), {}),
        } },
    }
    return .wake;
}

/// Another clock, another tempo of the one there is, none, or another way to be brought in.
fn anyClock(p: *Player, r: std.Random) void {
    const per_beat = @as(units.BeatFrames, r.intRangeAtMost(u32, beat / 5, beat * 4)) << 32;
    switch (r.uintLessThan(u8, 4)) {
        0 => p.clock = null,
        1 => p.clock = .begin(.at(p.sounded - r.uintLessThan(u32, 4 * beat)), per_beat),
        2 => if (p.clock) |clock| {
            p.clock = clock.retempo(.at(p.sounded + r.uintLessThan(u32, 2 * block)), per_beat);
        },
        else => p.how = .{ .by = oneOf(r, timing.join.By), .slide_beats = 4 },
    }
    p.named = if (r.boolean()) .global else .link;
}

/// The hold of the key an event is of, which is down or up though the event is refused.
fn keyOf(command: D.Command) ?model.Holds.Slot {
    return switch (command) {
        .loop_out => .loop_out,
        .four_beat => .four_beat,
        .search_up => |way| switch (way) {
            .forward => .search_forward,
            .back => .search_back,
        },
        else => null,
    };
}

/// Whether an event may put a stopped deck elsewhere, which is no cut to say.
fn moves(was: D.Deck, event: D.Event) bool {
    return switch (event) {
        .marks, .points, .remains => false,
        // a key held its time
        .wake => was.holds.waiting(),
        .reply => |reply| reply.pressed.cue or reply.pressed.cue_up or reply.edges.moved != 0,
        .command => |command| switch (command) {
            .load, .pad, .pad_up, .pad_mode, .search_up, .loop_call, .reloop, .loop_in, .loop_out, .four_beat, .released => true,
            else => false,
        },
    };
}

/// Whether an event may move the cue point of the track it finds.
fn cues(event: D.Event) bool {
    return switch (event) {
        .reply => |reply| reply.pressed.cue,
        .command => |command| command == .pad or command == .loop_call,
        .wake, .marks, .points, .remains => false,
    };
}

/// Whether a deck's loop and its keys give the jog a loop's end to move.
fn adjusts(deck: D.Deck) bool {
    return deck.track.loaded.loop == .looping and deck.holds.adjust() != .none;
}

/// Where the loop a deck plays round starts, null for a deck that plays none.
fn loopStart(deck: D.Deck) ?u32 {
    return switch (deck.track) {
        .empty => null,
        .loaded => |now| if (now.loop.played()) |l| l.in else null,
    };
}

/// The keys that wait their time.
const timed = [_]model.Holds.Slot{ .loop_in, .four_beat, .search_forward, .search_back };

/// What is true of every event, by the deck before it and after: the rule broken, or null.
fn mistaken(was: D.Deck, idle: *const D.Next, now_ns: u64, touch: bool, marks: *const model.TrackMarks, event: D.Event, n: *const D.Next, marks_now: *const model.TrackMarks) ?[]const u8 {
    if (n.refused != null) {
        var same = was;
        var cut: ?model.Cut = null;
        // a loop that a block began or left gives the jog its end, or the platter back to
        // the hand, at the next event, whichever it is: a hand may then hold the deck away, or
        // no longer, and slip's end puts the deck on the place underneath
        if (was.track == .loaded and adjusts(was) != (was.track.loaded.adjusting != null)) {
            same.platter = idle.deck.platter;
            same.holds.slots[@backingInt(model.Holds.Slot.hand)] = idle.deck.holds.of(.hand);
            same.track.loaded.adjusting = idle.deck.track.loaded.adjusting;
            same.track.loaded.slip = idle.deck.track.loaded.slip;
            if (was.track.loaded.slip) |under| if (same.track.loaded.slip == null) {
                same.track.loaded.at = under;
                same.track.loaded.step = was.track.loaded.motor;
                same.track.loaded.slid = false;
                cut = idle.cut;
            };
        }
        var alone = true;
        switch (event) {
            .command => |command| if (keyOf(command)) |slot| {
                same.holds.slots[@backingInt(slot)] = n.deck.holds.of(slot);
                if (command == .loop_out and !n.deck.holds.on(slot)) return "a key is down though its press is refused";
                if (command == .search_up and n.deck.holds.on(slot)) return "a key is up though its let-go is refused";
            },
            .wake => {
                var due: u32 = 0;
                for (timed) |slot| if (was.holds.of(slot).flag and !std.meta.eql(was.holds.of(slot), n.deck.holds.of(slot))) {
                    same.holds.slots[@backingInt(slot)] = n.deck.holds.of(slot);
                    due += 1;
                };
                // of two keys due at once one may be refused and the other not
                alone = due <= 1;
            },
            .reply, .marks, .points, .remains => {},
        }
        if (alone and (!std.meta.eql(same, n.deck) or !std.meta.eql(marks.*, marks_now.*) or !std.meta.eql(n.cut, cut))) return "an event refused changes nothing but its own key";
    }
    if (event == .points and !std.meta.eql(n.*, idle.*)) return "a change of the track's points made on another deck changes nothing of this one but its marks";
    if (event == .wake) for (timed) |slot| {
        // 4 BEAT's hold is of the loop its press made, and is over when that is left
        if (slot == .four_beat and !std.meta.eql(loopStart(was), loopStart(n.deck))) continue;
        const hold = was.holds.of(slot);
        const held: model.Holds.Ms = @as(model.Holds.Ms, @truncate(now_ns / ms)) -% hold.since();
        const time: u32 = switch (slot) {
            .search_forward, .search_back => description.search.hold_ms,
            else => description.loop_hold_ms,
        };
        if (hold.flag and held < time and !std.meta.eql(hold, n.deck.holds.of(slot))) return "a key whose time has not come is as it was after a wake";
    };
    if (event == .wake) for (timed ++ [_]model.Holds.Slot{.loop_out}) |slot| {
        if (!was.holds.of(slot).flag and !std.meta.eql(was.holds.of(slot), n.deck.holds.of(slot))) return "a key that waits for nothing is as it was after a wake";
    };
    if (n.deck.track == .empty) return null;
    const now = n.deck.track.loaded;
    if ((now.adjusting != null) != adjusts(n.deck)) return "a loop's end is moved exactly while its key is down and the loop plays";
    if (was.track == .empty) return null;
    const before = was.track.loaded;
    if (before.adjusting != null and now.adjusting == null and now.of == before.of and (touch and !n.deck.rim) != (n.deck.platter == .held)) return "the jog, done with a loop's end, is the hand's that is on it";
    if (now.cue != before.cue and now.of == before.of and !cues(event)) return "the cue point is moved only by CUE, a pad or a stored loop";
    const moved = !std.meta.eql(now.at, before.at) or now.of != before.of;
    if (moved and n.cut == null and (before.transport == .playing or !moves(was, event))) return "a playing deck is moved by an event only by a cut that is said, and a stopped one only by an event that may";
    if (n.cut == .slip and !std.meta.eql(now.at, before.slip.?)) return "slip ends on the place underneath";
    return null;
}

/// Every key let go and the hand taken off a platter that is still, a spin soon over.
fn letGo(p: *Player) void {
    p.touch = false;
    p.speed = 0;
    p.press(.{ .cue_up = true });
    for (0..sent.pads) |n| p.does(.{ .pad_up = @intCast(n) });
    for (std.enums.values(sent.Search)) |way| p.does(.{ .search_up = way });
    for ([_]D.Command{ .loop_in_up, .loop_out_up, .four_beat_up, .reverse_up, .{ .shift = false }, .{ .lift_ms = 10 } }) |up| p.does(up);
}

/// A block, and the rule it or an event up to its end broke, or null.
fn plays(p: *Player) ?[]const u8 {
    const t = p.plays();
    return p.broke orelse broken(p.deck) orelse misheard(&t, &p.names);
}

/// One run from a seed: the rule it broke, or null. The keys are let go at times further
/// apart than the longest a key is held for.
fn run(seed: u64) ?[]const u8 {
    var prng: std.Random.DefaultPrng = .init(seed);
    const r = prng.random();
    var p: Player = .loaded();
    p.does(.{ .quantize = seed & 1 == 1 });
    // two runs of four have a clock to follow, from the first or the keys' own time
    const clocked = seed & 2 == 2;
    if (clocked) p.does(.sync);
    for (0..2) |_| {
        for (0..2 * description.loop_hold_ms * ms / block_ns) |_| {
            if (clocked and r.uintLessThan(u8, 64) == 0) anyClock(&p, r);
            if (r.uintLessThan(u8, 3) == 0) p.take(anything(&p, r));
            if (plays(&p)) |rule| return rule;
        }
        letGo(&p);
        // longer than the longest brake, of a motor at twice the record's speed, and two
        // releases: one the brake's end may find begun, and the one after it
        for (0..(2 * longest_ms + 2 * limits.release_ms) * ms / block_ns + 4) |_| if (plays(&p)) |rule| return rule;
        for (std.enums.values(model.Holds.Slot)) |slot| {
            if (slot != .loop and p.deck.holds.on(slot)) return "a key let go holds nothing";
        }
        if (p.deck.platter != .free) return "a still platter with no hand on it is free";
    }
    return null;
}

test "heard: whatever a deck with a clock was sent, once it plays on by itself with SYNC on it is in the beat" {
    for (0..64) |seed| {
        errdefer std.debug.print("seed {d}\n", .{seed});
        var prng: std.Random.DefaultPrng = .init(seed);
        const r = prng.random();
        var p: Player = .loaded();
        p.does(.sync);
        for (0..800) |_| {
            if (r.uintLessThan(u8, 64) == 0) anyClock(&p, r);
            if (r.uintLessThan(u8, 3) == 0) p.take(anything(&p, r));
            _ = p.plays();
        }
        letGo(&p);
        p.take(.{ .remains = null });
        p.clock = .begin(.at(p.sounded - 77), @as(units.BeatFrames, r.intRangeAtMost(u32, beat * 3 / 5, beat * 5 / 3)) << 32);
        p.how = .{ .by = oneOf(r, timing.join.By), .slide_beats = 4 };
        if (D.view(&p.deck).reverse) p.does(.reverse);
        _ = p.hears(200);
        // a track long enough to play on, with its grid, no loop, and the deck early in it
        if (p.deck.track == .empty or p.deck.track.loaded.frames < track_frames / 2) p.does(.{ .load = .{ .of = .{ .lane = 0, .load = 3 }, .frames = track_frames } });
        p.take(.{ .marks = &file_marks });
        if (p.deck.track.loaded.loop == .looping) p.does(.reloop);
        if (p.deck.track.loaded.transport == .stopped) p.press(.{ .play = true });
        p.does(.{ .shift = true });
        p.does(.{ .search = .back });
        p.does(.{ .search_up = .back });
        p.does(.{ .shift = false });
        if (!D.view(&p.deck).sync) p.does(.sync);
        _ = p.hears(400);
        try testing.expect(D.view(&p.deck).follows);
        const track = &p.marks.marks.grid.grid;
        for (0..50) |_| {
            _ = p.plays();
            const now = p.deck.track.loaded;
            const kept = now.follower.kept.?;
            const out = kept.distance(p.clock.?, .at(p.sounded), track, .{ .frame = now.at.frame, .part = now.at.part });
            // a frame is 1,000 micro-beats
            if (@abs(out) <= 1_500 and kept.offset == 0) continue;
            std.debug.print("{d} micro-beats from the beat, kept {d} off it\n", .{ out, kept.offset });
            return error.TestUnexpectedResult;
        }
    }
}

test "heard: whatever two decks were sent, and however often the one or the other was master, a deck that no one follows has its clock on its track and the other comes into its beat" {
    for (0..24) |seed| {
        errdefer std.debug.print("seed {d}\n", .{seed});
        var prng: std.Random.DefaultPrng = .init(seed);
        const r = prng.random();
        var pair: Pair = .playing(.{ &file_marks, &file_marks });
        for (0..800) |_| {
            switch (r.uintLessThan(u8, 128)) {
                0 => pair.master = r.int(u1),
                1 => pair.followed = r.boolean(),
                2 => pair.silent[r.int(u1)] = r.uintLessThan(u32, 20),
                3 => pair.first = r.int(u1),
                else => {},
            }
            for (&pair.decks) |*p| if (r.uintLessThan(u8, 3) == 0) p.take(anything(p, r));
            pair.turn();
            for (&pair.decks) |*p| if (broken(p.deck)) |rule| {
                std.debug.print("{s}\n", .{rule});
                return error.TestUnexpectedResult;
            };
        }
        pair.silent = @splat(0);
        pair.master = 0;
        pair.followed = false;
        for (&pair.decks) |*p| {
            letGo(p);
            p.take(.{ .remains = null });
            if (D.view(&p.deck).reverse) p.does(.reverse);
        }
        pair.turns(200);
        for (&pair.decks) |*p| {
            p.does(.{ .load = .{ .of = .{ .lane = 0, .load = 3 }, .frames = track_frames } });
            p.take(.{ .marks = &follow_marks });
            if (p.deck.track.loaded.transport == .stopped) p.press(.{ .play = true });
            p.does(.tempo_reset);
            if (p.deck.tempo.ppm != 0 or p.deck.tempo.locked) p.does(.tempo_reset);
            pair.turns(7);
        }
        if (!D.view(&pair.decks[1].deck).sync) pair.decks[1].does(.sync);
        pair.followed = true;
        // a slide begun while the first came to its speed leaves up to 1/32 of a beat
        pair.turns(slide_blocks + 400);
        try pair.together(100, 1.2);
    }
}

test "heard: the track's end is the end of slip: a deck away that runs onto it stays there when its pad is let go" {
    var p: Player = .loaded();
    p.does(.{ .load = .{ .of = .{ .lane = 0, .load = 2 }, .frames = 4000 } });
    p.press(.{ .play = true });
    try p.expect(24, 0, 1);
    // a point late in the track, and the deck early in it
    p.pad(.hot_cue, 1);
    p.does(.{ .pad_up = 1 });
    p.press(.{ .cue = true });
    p.press(.{ .cue_up = true });
    p.press(.{ .play = true });
    try p.expect(4, 0, 1);
    p.does(.slip);
    p.does(.{ .pad = 1 });
    try p.expect(7, 24 * block, 1);
    _ = p.hears(1);
    p.does(.{ .pad_up = 1 });
    p.press(.{ .play = true });
    try p.expectSilence(2);
}

test "heard: a refused key that finds a loop just begun under a hand breaks no rule, though slip ends there" {
    var p: Player = .loaded();
    p.does(.{ .quantize = true });
    p.press(.{ .play = true });
    _ = p.hears(4);
    p.does(.loop_in);
    p.does(.loop_in_up);
    _ = p.hears(20);
    p.does(.loop_out);
    p.does(.loop_out_up);
    p.does(.reloop);
    _ = p.hears(2);
    // RELOOP waits for its beat with LOOP OUT down, and a hand takes the record with SLIP on
    p.does(.slip);
    p.does(.reloop);
    p.does(.loop_out);
    p.touch = true;
    while (p.deck.track.loaded.loop != .looping) {
        p.turn();
        if (p.deck.holds.on(.hand) and p.deck.slip) p.does(.slip);
        _ = p.sounds();
        try testing.expect(p.now < std.time.ns_per_s);
        p.now += block_ns;
    }
    try testing.expect(p.deck.track.loaded.slip != null);
    p.does(.{ .loop_call = .next });
    try testing.expectEqual(null, p.broke);
    try testing.expectEqual(null, p.deck.track.loaded.slip);
}

test "heard: whatever a deck is sent, in any order, it is in its track, held by nothing let go, put by slip's end on the place underneath, moved while it plays by nothing it does not say, and unchanged by what it refuses" {
    for (0..64) |seed| if (run(seed)) |rule| {
        std.debug.print("seed {d}: {s}\n", .{ seed, rule });
        return error.TestUnexpectedResult;
    };
}
