//! A deck's lights: what its keys and pads show, from the deck's view (`model.View`), what is
//! about it (`About`: its hot cues, its grid, its load, what is chosen and a setting) and a clock.
//! docs/spec/deck-lights.md.
//!
//! The lights blink, and each blink begins when what it shows began: so they are a state,
//! which takes each view as it is seen (`seen`), and a function of that state and the time
//! (`at`). One light goes by the track's beat and not by the clock: SLIP's, while the deck is
//! held away. Its beat is as of the view last seen, so a program sees a view at each look.
//! Beside a deck's keys and pads they are the LOAD light of the deck and its jog's ring.
//! A program keeps one state a deck and no rule of its own. The blinks' times are the
//! program's (`Times`): they are a machine's, written once in its configuration, and have no
//! default here.
//!
//! SOURCES. The patterns of PLAY, CUE, LOOP IN and LOOP OUT are candidates, not authority:
//! read from frames written to the lights, each state seen once or twice, and never checked
//! against a unit's lights. So are the pad mode keys' colours, from one frame. The loop's
//! patterns and the other lights' are our own choice (docs/spec/deck-lights.md).
const std = @import("std");
const model = @import("model.zig");
const sent = @import("sent.zig");
const constants = @import("../constants.zig");
const Grid = @import("../model/grid.zig").Grid;

const PadMode = sent.PadMode;

/// The blinks' half periods, how long a mark shows and the pulse's times, in milliseconds.
/// None is 0.
pub const Times = struct {
    /// PLAY on a deck stopped on its cue point.
    play_at_cue_ms: u32,
    /// PLAY on a deck stopped elsewhere.
    play_stopped_ms: u32,
    /// CUE on a deck stopped elsewhere.
    cue_stopped_ms: u32,
    /// LOOP IN and LOAD while a track loads, and LOOP IN after a cue is set or returned to, and
    /// with a loop started. Its use for a started loop is our own choice, with no source.
    loop_in_ms: u32,
    /// How long LOOP IN blinks after a cue is set or returned to.
    marked_for_ms: u32,
    /// LOOP IN, LOOP OUT, RELOOP and the loop's pad together while the deck plays round its loop: the
    /// pattern is our own choice, with no source.
    looping_ms: u32,
    /// SLIP with instant start on: how often its pulse comes, and how long it lasts.
    instant_every_ms: u32,
    instant_for_ms: u32,
    /// SLIP while the deck is away from its place underneath, where no beat passes there; and
    /// how long that place stands still before none does.
    away_ms: u32,
    /// The jog's ring while the track runs out.
    ending_ms: u32,
};

/// What a light with colours shows: each colour a share of 255 of its full light, and all
/// three 0 for a light that is dark.
pub const Colour = struct {
    red: u8 = 0,
    green: u8 = 0,
    blue: u8 = 0,
    /// Lit, and less than one that is not dim.
    dim: bool = false,

    pub const dark: Colour = .{};
    pub const white: Colour = .{ .red = 255, .green = 255, .blue = 255 };

    /// The colour of a pad mode's key.
    pub fn of(mode: PadMode) Colour {
        return switch (mode) {
            .hot_cue => white,
            .beat_loop => .{ .red = 255, .green = 128 },
            .slip_loop => .{ .blue = 255 },
            .beat_jump => .{ .red = 255 },
        };
    }
};

/// A deck's lights, each key's by its name. A key whose function is not built is not here
/// (docs/spec/deck-lights.md, "Open").
pub const Lights = struct {
    play: bool = false,
    cue: bool = false,
    loop_in: bool = false,
    loop_out: bool = false,
    reloop: bool = false,
    slip: bool = false,
    reverse: bool = false,
    tempo_reset: bool = false,
    /// LOAD's, the key that loads this deck.
    load: bool = false,
    /// The jog's ring.
    ring: bool = true,
    /// JOG MODE's and the jog's own beside its ring: its top stops the record.
    top: bool = true,
    /// The pad mode keys.
    modes: std.enums.EnumArray(PadMode, Colour) = .initFill(.dark),
    pads: [sent.pads]Colour = @splat(.dark),
};

/// What a deck's lights show: its track, whether it plays, and where it stands.
pub const Lit = enum(u8) { empty, loading, cued, playing, stopped };

/// A light blinking `half_ms` on, then `half_ms` off, `ms` after it began: on first.
fn blink(ms: u64, half_ms: u64) bool {
    return (ms / half_ms) % 2 == 0;
}

/// What the lights go by beside the deck's view.
pub const About = struct {
    /// The hot cues set in the track the deck holds.
    hot: [sent.pads]bool = @splat(false),
    /// That track's grid; null where none is known.
    grid: ?*const Grid = null,
    /// The deck's next track loads.
    loading: bool = false,
    /// What LOAD would load is a track: the browser's chosen row, where it is shown.
    chosen: bool = false,
    /// The ring is to say that the track runs out: the settings row `jog.end_warning`.
    end_warning: bool = true,
};

/// The lights of a deck whose view is `View` (`model.Of(d).View`), its frames `rate` a second.
pub fn Of(comptime View: type, comptime rate: u32) type {
    return struct {
        /// Whether the deck runs out: it plays forward, and at its tempo the track ends within
        /// `constants.deck.ending_s`. Held away, by the place it goes back to, also while that
        /// rests on the track's end. Not round a loop, which has no end, but for one that holds
        /// the deck away: the track goes on beneath it.
        pub fn ending(view: *const View) bool {
            if (view.of == null or view.transport != .playing or view.reverse) return false;
            if (view.loop.state == .looping and !view.slip_loop) return false;
            const left: u64 = view.frames -| (view.slip orelse view.at.frame);
            const speed: u64 = @intCast(@max(0, 1_000_000 + @as(i64, view.tempo)));
            return left * 1_000_000 <= @as(u64, constants.deck.ending_s) * rate * speed;
        }

        /// What the lights remember of the views seen: what they show and since when, when
        /// a cue was last set or returned to, the loop's state and since when. Times are
        /// the clock `seen` was given, in milliseconds.
        pub const State = struct {
            lit: Lit = .empty,
            since_ms: u64 = 0,
            marked_ms: ?u64 = null,
            loop: model.LoopView.State = .none,
            loop_since_ms: u64 = 0,
            slip_on: bool = false,
            /// The jog is all rim.
            rim: bool = false,
            /// The deck's direction is reverse, or a rev slip is held.
            reverse: bool = false,
            /// Since when instant start is on; null while it is off.
            instant_ms: ?u64 = null,
            /// Since when something holds the deck away from its place underneath; null while
            /// nothing does.
            away_ms: ?u64 = null,
            /// That place, and since when it is where it is.
            under: ?u32 = null,
            under_ms: u64 = 0,
            /// It is in the first half of its beat; null where no beat is known there.
            first_half: ?bool = null,
            /// A track is held and its tempo is its own.
            own_speed: bool = false,
            /// Since when the track runs out, the ring to say so; null while it does not.
            ending_ms: ?u64 = null,
            chosen: bool = false,
            pads: PadMode = .hot_cue,
            hot: [sent.pads]bool = @splat(false),
            /// The pad whose loop is played round, in a mode whose pads make loops.
            looped: ?u8 = null,
            /// The track and the cue point of the view last seen.
            of: @FieldType(View, "of") = null,
            cue: u32 = 0,

            /// The state after `view` is seen at `now_ms`, with what is `about` it. A load is
            /// shown by PLAY, CUE, the loop's lights and LOAD whatever the deck holds. A cue is marked
            /// when the deck comes to stand on its cue point from playing or from elsewhere,
            /// and when the same track's cue point moves; not by a load.
            pub fn seen(state: State, view: *const View, about: About, now_ms: u64) State {
                var out = state;
                const lit: Lit = if (about.loading)
                    .loading
                else if (view.of == null)
                    .empty
                else switch (view.transport) {
                    .playing => .playing,
                    .stopped => if (view.on_cue) .cued else .stopped,
                };
                const stood = lit == .cued and (state.lit == .playing or state.lit == .stopped);
                const moved = view.of != null and std.meta.eql(state.of, view.of) and state.cue != view.cue;
                if (stood or moved) out.marked_ms = now_ms;
                if (lit != state.lit) {
                    out.lit = lit;
                    out.since_ms = now_ms;
                }
                if (view.loop.state != state.loop) {
                    out.loop = view.loop.state;
                    out.loop_since_ms = now_ms;
                }
                out.slip_on = view.slip_on;
                out.rim = view.rim;
                out.reverse = view.reverse or view.rev_slip;
                out.instant_ms = if (view.instant) state.instant_ms orelse now_ms else null;
                out.away_ms = if (view.slip != null) state.away_ms orelse now_ms else null;
                if (!std.meta.eql(view.slip, state.under)) out.under_ms = now_ms;
                out.under = view.slip;
                out.first_half = if (about.grid) |grid| if (view.slip) |under| grid.firstHalf(under) else null else null;
                out.own_speed = view.of != null and view.tempo == 0;
                out.ending_ms = if (about.end_warning and ending(view)) state.ending_ms orelse now_ms else null;
                out.chosen = about.chosen;
                out.pads = view.pads;
                out.hot = if (view.of == null) @splat(false) else about.hot;
                out.looped = loopedPad(view, about.grid);
                out.of = view.of;
                out.cue = view.cue;
                return out;
            }

            /// The pad whose loop the deck plays round, by the loop's length and not by what made
            /// it: null in a mode whose pads make none, for a length no pad has, and with no
            /// beat's length known.
            fn loopedPad(view: *const View, of: ?*const Grid) ?u8 {
                switch (view.pads) {
                    .beat_loop, .slip_loop => {},
                    .hot_cue, .beat_jump => return null,
                }
                if (view.of == null or view.loop.state != .looping) return null;
                const grid = of orelse return null;
                const exp = grid.expOf(.{ .in = view.loop.in, .out = view.loop.out }, view.frames) orelse return null;
                for (0..sent.pads) |pad| if (PadMode.beats(@intCast(pad)) == exp) return @intCast(pad);
                return null;
            }

            /// The lights at `now_ms`, each blink lit first and SLIP's beat as it was last
            /// seen. With no track LOOP IN and LOOP OUT are lit. Through a load PLAY is lit
            /// and LOOP IN blinks. On its cue point
            /// PLAY blinks and CUE is lit; playing, both are lit; stopped elsewhere both
            /// blink, each at its own time. On a deck that holds a track a cue just marked
            /// blinks LOOP IN, a loop started blinks LOOP IN, and a loop played round
            /// blinks LOOP IN, LOOP OUT and RELOOP together; else LOOP OUT is lit in every
            /// state, and RELOOP while a loop is set. REV is lit in reverse and
            /// through a rev slip. SLIP is lit while it is on, and instant start turns it over
            /// for a moment at each pulse; while the deck is held away it is lit in the first
            /// half of each beat of the place underneath instead, whatever SLIP and instant
            /// start are, and blinks at its own time where no beat is known there or the place
            /// stands still. The chosen pad mode's key is lit and the others are dim; the HOT CUE
            /// pads are lit where a hot cue is set; in BEAT LOOP and SLIP LOOP the pad whose loop is
            /// played round blinks with the loop's lights, in its mode's colour; every other pad is
            /// dark. TEMPO RESET is lit while the track held is at its own speed. LOAD blinks
            /// with LOOP IN while the deck loads, and is lit while what it would load is a track.
            /// The ring is lit, and blinks while the track runs out.
            pub fn at(state: *const State, times: Times, now_ms: u64) Lights {
                const in_ms = now_ms -| state.since_ms;
                var lights: Lights = switch (state.lit) {
                    .empty => .{ .loop_in = true, .loop_out = true },
                    .loading => .{ .play = true, .loop_in = blink(in_ms, times.loop_in_ms), .loop_out = true },
                    .cued => .{ .play = blink(in_ms, times.play_at_cue_ms), .cue = true, .loop_in = true, .loop_out = true },
                    .playing => .{ .play = true, .cue = true, .loop_in = true, .loop_out = true },
                    .stopped => .{ .play = blink(in_ms, times.play_stopped_ms), .cue = blink(in_ms, times.cue_stopped_ms), .loop_in = true, .loop_out = true },
                };
                switch (state.lit) {
                    .empty, .loading => {},
                    .cued, .playing, .stopped => {
                        if (state.marked_ms) |marked| {
                            const since = now_ms -| marked;
                            if (since < times.marked_for_ms) lights.loop_in = blink(since, times.loop_in_ms);
                        }
                        const loop_ms = now_ms -| state.loop_since_ms;
                        // OUR OWN CHOICE, no source: no frame that was read has a
                        // loop begun or played. Both loop patterns are candidates.
                        switch (state.loop) {
                            .none => {},
                            .set => lights.reloop = true,
                            .started => lights.loop_in = blink(loop_ms, times.loop_in_ms),
                            .looping => {
                                lights.loop_in = blink(loop_ms, times.looping_ms);
                                lights.loop_out = lights.loop_in;
                                lights.reloop = lights.loop_in;
                                if (state.looped) |pad| if (lights.loop_in) {
                                    lights.pads[pad] = .of(state.pads);
                                };
                            },
                        }
                    },
                }
                lights.reverse = state.reverse;
                lights.top = !state.rim;
                const pulse = if (state.instant_ms) |since| (now_ms -| since) % times.instant_every_ms < times.instant_for_ms else false;
                lights.slip = if (state.away_ms) |since| away: {
                    // a beat that the place stands in would hold the light lit or dark by chance
                    if (now_ms -| state.under_ms < times.away_ms) if (state.first_half) |lit| break :away lit;
                    break :away blink(now_ms -| since, times.away_ms);
                } else state.slip_on != pulse;
                for (std.enums.values(PadMode)) |mode| {
                    var colour: Colour = .of(mode);
                    colour.dim = mode != state.pads;
                    lights.modes.set(mode, colour);
                }
                if (state.pads == .hot_cue) for (&lights.pads, state.hot) |*pad, set| {
                    if (set) pad.* = .of(.hot_cue);
                };
                lights.tempo_reset = state.own_speed;
                lights.load = if (state.lit == .loading) blink(in_ms, times.loop_in_ms) else state.chosen;
                if (state.ending_ms) |since| lights.ring = blink(now_ms -| since, times.ending_ms);
                return lights;
            }
        };
    };
}

const testing = std.testing;
const units = @import("../units.zig");

const TestView = struct {
    of: ?u32 = null,
    frames: u32 = 100 * test_rate,
    at: struct { frame: u32 } = .{ .frame = 0 },
    tempo: i32 = 0,
    transport: model.Transport = .stopped,
    on_cue: bool = false,
    cue: u32 = 0,
    loop: model.LoopView = .{},
    slip_on: bool = false,
    slip: ?u32 = null,
    slip_loop: bool = false,
    reverse: bool = false,
    rev_slip: bool = false,
    instant: bool = false,
    rim: bool = false,
    pads: PadMode = .hot_cue,
};
const no_hot: [sent.pads]bool = @splat(false);
const test_rate = 44_100;
const L = Of(TestView, test_rate);

/// Two grids of 120 beats a minute, in which the track's first frames are in the first half of a
/// beat, and in the second.
const beats = [2]Grid{ gridFrom(0), gridFrom(10_000) };
const a_beat: u32 = test_rate / 2;
fn gridFrom(comptime first: u32) Grid {
    return .{ .grid = comptime @import("../model/grid.zig").Anchors.of(&.{first}, &.{0}, units.beatFramesFromMicroBpm(test_rate, 120_000_000)) catch unreachable };
}
fn beat(first_half: bool) *const Grid {
    return &beats[@intFromBool(!first_half)];
}
/// Times no two of which are equal, nor one a multiple of another: a rule that read the
/// wrong one fails. They are no machine's.
const t: Times = .{ .play_at_cue_ms = 510, .play_stopped_ms = 430, .cue_stopped_ms = 190, .loop_in_ms = 310, .marked_for_ms = 1500, .looping_ms = 570, .instant_every_ms = 1_010, .instant_for_ms = 130, .away_ms = 270, .ending_ms = 370 };

fn four(lights: Lights) [4]bool {
    return .{ lights.play, lights.cue, lights.loop_in, lights.loop_out };
}

/// The state of a deck that has shown `view` from time 0.
fn showing(view: TestView, loading: bool) L.State {
    return (L.State{}).seen(&view, .{ .loading = loading }, 0);
}

const playing: TestView = .{ .of = 1, .transport = .playing };
const cued: TestView = .{ .of = 1, .on_cue = true };
const stopped: TestView = .{ .of = 1, .cue = 7 };

test "what the lights show: no track, loading whatever is held, on the cue point, playing, stopped elsewhere" {
    try testing.expectEqual(Lit.empty, showing(.{}, false).lit);
    try testing.expectEqual(Lit.loading, showing(.{}, true).lit);
    try testing.expectEqual(Lit.loading, showing(playing, true).lit);
    try testing.expectEqual(Lit.cued, showing(cued, false).lit);
    try testing.expectEqual(Lit.playing, showing(playing, false).lit);
    try testing.expectEqual(Lit.stopped, showing(stopped, false).lit);
}

test "the patterns: steady with no track and playing; PLAY lit through a load, LOOP IN blinking; on the cue point PLAY blinking; stopped elsewhere PLAY and CUE each at its time; LOOP OUT always lit" {
    for ([_]u64{ 0, 333, 10_000 }) |ms| {
        try testing.expectEqual([4]bool{ false, false, true, true }, four(showing(.{}, false).at(t, ms)));
        try testing.expectEqual([4]bool{ true, true, true, true }, four(showing(playing, false).at(t, ms)));
    }
    const loading = showing(.{}, true);
    try testing.expectEqual([4]bool{ true, false, true, true }, four(loading.at(t, 0)));
    try testing.expectEqual([4]bool{ true, false, false, true }, four(loading.at(t, t.loop_in_ms)));
    try testing.expectEqual([4]bool{ true, false, true, true }, four(loading.at(t, 2 * t.loop_in_ms)));
    const on_cue = showing(cued, false);
    try testing.expectEqual([4]bool{ true, true, true, true }, four(on_cue.at(t, t.play_at_cue_ms - 1)));
    try testing.expectEqual([4]bool{ false, true, true, true }, four(on_cue.at(t, t.play_at_cue_ms)));
    const off = showing(stopped, false);
    try testing.expectEqual([4]bool{ true, true, true, true }, four(off.at(t, 0)));
    try testing.expectEqual([4]bool{ true, false, true, true }, four(off.at(t, t.cue_stopped_ms)));
    try testing.expectEqual([4]bool{ false, true, true, true }, four(off.at(t, t.play_stopped_ms)));
    try testing.expectEqual([4]bool{ false, false, true, true }, four(off.at(t, t.play_stopped_ms + t.cue_stopped_ms)));
}

test "a blink begins when what it shows began, not at the clock's zero" {
    const began = 10_000;
    const off = showing(playing, false).seen(&stopped, .{}, began);
    try testing.expectEqual(@as(u64, began), off.since_ms);
    try testing.expect(off.at(t, began).play);
    try testing.expect(!off.at(t, began + t.play_stopped_ms).play);
    // seen again unchanged, the blink goes on from where it began
    try testing.expectEqual(off, off.seen(&stopped, .{}, began + 123));
}

test "a cue is marked when the deck comes to stand on it from playing or from elsewhere, and when the same track's cue point moves; not by another track, a load's arrival, or standing there still" {
    const marked = struct {
        fn by(from: L.State, view: TestView, loading: bool) bool {
            return from.seen(&view, .{ .loading = loading }, 50).marked_ms != null;
        }
    }.by;
    try testing.expect(marked(showing(playing, false), cued, false));
    try testing.expect(marked(showing(stopped, false), cued, false));
    try testing.expect(marked(showing(stopped, false), .{ .of = 1, .cue = 500 }, false));
    try testing.expect(!marked(showing(cued, false), cued, false));
    try testing.expect(!marked(showing(stopped, false), .{ .of = 2, .cue = 500 }, false));
    try testing.expect(!marked(showing(.{}, true), .{ .of = 2, .on_cue = true }, false));
}

test "a cue marked blinks LOOP IN for its time, then it is steady again" {
    const state = showing(playing, false).seen(&cued, .{}, 1_000);
    try testing.expect(state.at(t, 1_000).loop_in);
    try testing.expect(!state.at(t, 1_000 + t.loop_in_ms).loop_in);
    try testing.expect(state.at(t, 1_000 + 2 * t.loop_in_ms).loop_in);
    try testing.expect(state.at(t, 1_000 + t.marked_for_ms + t.loop_in_ms).loop_in);
}

test "the loop's lights: a loop started blinks LOOP IN; one played round blinks LOOP IN and LOOP OUT together, from when it began; one set and not played, as with none; none of it with no track or through a load" {
    var view = playing;
    view.loop = .{ .state = .started, .in = 5 };
    const started = showing(playing, false).seen(&view, .{}, 2_000);
    try testing.expectEqual([4]bool{ true, true, true, true }, four(started.at(t, 2_000)));
    try testing.expectEqual([4]bool{ true, true, false, true }, four(started.at(t, 2_000 + t.loop_in_ms)));
    view.loop = .{ .state = .looping, .in = 5, .out = 9 };
    const looping = started.seen(&view, .{}, 3_000);
    try testing.expectEqual([4]bool{ true, true, true, true }, four(looping.at(t, 3_000)));
    try testing.expectEqual([4]bool{ true, true, false, false }, four(looping.at(t, 3_000 + t.looping_ms)));
    try testing.expectEqual([4]bool{ true, true, true, true }, four(looping.at(t, 3_000 + 2 * t.looping_ms)));
    view.loop.state = .set;
    const set = looping.seen(&view, .{}, 4_000);
    try testing.expectEqual(four(showing(playing, false).at(t, 0)), four(set.at(t, 4_000 + t.looping_ms)));
    // no track, and a load: no loop is shown
    var empty: TestView = .{};
    empty.loop = .{ .state = .looping, .in = 5, .out = 9 };
    try testing.expectEqual([4]bool{ false, false, true, true }, four(showing(empty, false).at(t, t.looping_ms)));
    try testing.expectEqual(four(showing(.{}, true).at(t, t.looping_ms)), four(showing(empty, true).at(t, t.looping_ms)));
}

test "a loop's blink is LOOP IN's over a cue's mark: a loop started, and one played round, LOOP OUT with it" {
    var view = stopped;
    view.loop = .{ .state = .started, .in = 5 };
    var state = showing(playing, false).seen(&view, .{}, 1_000);
    view.on_cue = true;
    state = state.seen(&view, .{}, 1_100);
    try testing.expectEqual(@as(?u64, 1_100), state.marked_ms);
    // the loop's blink is off where the mark's, begun 100 ms later, is lit
    try testing.expect(blink(t.loop_in_ms - 100, t.loop_in_ms));
    try testing.expect(!state.at(t, 1_000 + t.loop_in_ms).loop_in);
    view.on_cue = false;
    view.transport = .playing;
    view.loop = .{ .state = .looping, .in = 5, .out = 9 };
    state = state.seen(&view, .{}, 2_000);
    view.on_cue = true;
    view.transport = .stopped;
    state = state.seen(&view, .{}, 2_100);
    try testing.expectEqual(@as(?u64, 2_100), state.marked_ms);
    const at = 2_100 + 2 * t.loop_in_ms;
    try testing.expect(blink(at - 2_100, t.loop_in_ms));
    try testing.expect(!blink(at - 2_000, t.looping_ms));
    try testing.expectEqual([4]bool{ false, true, false, false }, four(state.at(t, at)));
}

/// The lights of a deck that has shown `view`, its hot cues `hot`, from time 0.
fn litAt(view: TestView, hot: [sent.pads]bool, now_ms: u64) Lights {
    return (L.State{}).seen(&view, .{ .hot = hot }, 0).at(t, now_ms);
}

test "RELOOP: lit while a loop is set, blinking with LOOP IN while it is played round, dark with none, one only started, no track or through a load" {
    var view = playing;
    view.loop.state = .set;
    for ([_]u64{ 0, t.looping_ms }) |ms| try testing.expect(litAt(view, no_hot, ms).reloop);
    try testing.expect(!showing(view, true).at(t, 0).reloop);
    view.loop.state = .looping;
    for ([_]u64{ 0, t.looping_ms, 2 * t.looping_ms }) |ms| {
        const lights = litAt(view, no_hot, ms);
        try testing.expectEqual(lights.loop_in, lights.reloop);
    }
    try testing.expect(!litAt(view, no_hot, t.looping_ms).reloop);
    view.of = null;
    try testing.expect(!litAt(view, no_hot, 0).reloop);
    view = playing;
    try testing.expect(!litAt(view, no_hot, 0).reloop);
    view.loop.state = .started;
    try testing.expect(!litAt(view, no_hot, 0).reloop);
}

test "REV and SLIP are lit while each is on, on a deck with a track or none, and through a load" {
    for ([_]TestView{ .{}, playing, stopped }) |held| for ([_]bool{ false, true }) |loading| {
        var view = held;
        try testing.expect(!showing(view, loading).at(t, 0).reverse);
        try testing.expect(!showing(view, loading).at(t, 0).slip);
        view.reverse = true;
        try testing.expect(showing(view, loading).at(t, 0).reverse);
        try testing.expect(!showing(view, loading).at(t, 0).slip);
        view.reverse = false;
        view.slip_on = true;
        try testing.expect(!showing(view, loading).at(t, 0).reverse);
        try testing.expect(showing(view, loading).at(t, 0).slip);
    };
}

test "instant start pulses SLIP: a short dark in a lit light, a short light in a dark one, from when it was turned on, and none once it is off" {
    const on_at = 5_000;
    for ([_]bool{ false, true }) |slip_on| {
        var view = playing;
        view.slip_on = slip_on;
        const before = showing(view, false);
        view.instant = true;
        // seen again later, the pulse still counts from when instant start came on
        const on = before.seen(&view, .{}, on_at).seen(&view, .{}, on_at + 700);
        for ([_]u64{ 0, t.instant_every_ms, 7 * t.instant_every_ms }) |pulse| {
            try testing.expectEqual(!slip_on, on.at(t, on_at + pulse).slip);
            try testing.expectEqual(!slip_on, on.at(t, on_at + pulse + t.instant_for_ms - 1).slip);
            try testing.expectEqual(slip_on, on.at(t, on_at + pulse + t.instant_for_ms).slip);
            try testing.expectEqual(slip_on, on.at(t, on_at + pulse + t.instant_every_ms - 1).slip);
        }
        view.instant = false;
        try testing.expectEqual(slip_on, on.seen(&view, .{}, on_at + 900).at(t, on_at + t.instant_every_ms).slip);
    }
}

test "a rev slip lights REV, whatever the direction" {
    for ([_]bool{ false, true }) |reverse| {
        var view = playing;
        view.reverse = reverse;
        view.rev_slip = true;
        try testing.expect(showing(view, false).at(t, 0).reverse);
    }
}

test "a deck held away: SLIP lit in the first half of each beat of its place underneath, and at its own time from when it began where no beat is known; whatever SLIP and instant start are, which show again once it is back; REV is not lit by it" {
    const away_at = 5_000;
    for ([_]bool{ false, true }) |slip_on| {
        var view = playing;
        view.slip_on = slip_on;
        view.instant = true;
        const before = showing(view, false);
        view.slip = 0;
        // at every time instant start's pulse would be on or off at, the place gone on since
        const gone = before.seen(&view, .{ .grid = beat(true) }, away_at);
        view.slip = 1;
        // the deck's own place is in the other half of a beat of either grid
        view.at.frame = a_beat / 2;
        for ([_]u64{ 0, t.instant_for_ms, t.instant_every_ms }) |ms| for ([_]bool{ true, false }) |first_half| {
            const lights = gone.seen(&view, .{ .grid = beat(first_half) }, away_at + ms).at(t, away_at + ms);
            try testing.expectEqual(first_half, lights.slip);
            try testing.expect(!lights.reverse);
        };
        // seen again later, the blink still counts from when the deck went away
        const away = before.seen(&view, .{}, away_at).seen(&view, .{}, away_at + 100);
        try testing.expect(away.at(t, away_at + t.away_ms - 1).slip);
        try testing.expect(!away.at(t, away_at + t.away_ms).slip);
        try testing.expect(away.at(t, away_at + 2 * t.away_ms).slip);
        view.slip = null;
        // what is said of a beat is then of no place
        const back = away.seen(&view, .{ .grid = beat(true) }, away_at + 200);
        try testing.expectEqual(before.at(t, away_at + 200), back.at(t, away_at + 200));
    }
}

test "a deck held away, paused: its place underneath stands still, and SLIP blinks whichever half of a beat it stands in; gone on, the beat is shown again" {
    for ([_]bool{ true, false }) |first_half| {
        var view = stopped;
        view.slip_on = true;
        view.slip = 100;
        var state = showing(playing, false).seen(&view, .{ .grid = beat(first_half) }, 1_000);
        var lit: [4]bool = undefined;
        for (&lit, 2..) |*on, n| {
            const ms = 1_000 + n * t.away_ms;
            state = state.seen(&view, .{ .grid = beat(first_half) }, ms);
            on.* = state.at(t, ms).slip;
        }
        try testing.expectEqual([4]bool{ true, false, true, false }, lit);
        view.slip = 101;
        try testing.expectEqual(first_half, state.seen(&view, .{ .grid = beat(first_half) }, 9_000).at(t, 9_000).slip);
    }
}

test "a deck held away whose place underneath comes to a stand shows the beat for `away_ms` more, and then the blink, counted from when it went away and not from the stand" {
    // a stand begun half a blink, or one and a half, after the deck went away: the blink is
    // the other way than the beat on both sides of the edge
    for ([_]bool{ true, false }, [_]u64{ 1, 3 }) |first_half, halves| {
        const away_at = 1_000;
        const stood_at = away_at + halves * t.away_ms / 2;
        var view = playing;
        view.slip = 100;
        var state = showing(playing, false).seen(&view, .{ .grid = beat(first_half) }, away_at);
        view.slip = 101;
        state = state.seen(&view, .{ .grid = beat(first_half) }, stood_at);
        const edge = stood_at + t.away_ms;
        state = state.seen(&view, .{ .grid = beat(first_half) }, edge - 1);
        try testing.expectEqual(first_half, state.at(t, edge - 1).slip);
        state = state.seen(&view, .{ .grid = beat(first_half) }, edge);
        try testing.expectEqual(!first_half, state.at(t, edge).slip);
    }
}

test "the pad mode keys: the chosen one lit and the others dim, white, orange, blue and red, with a track or none" {
    for ([_]TestView{ .{}, playing }) |held| for (std.enums.values(PadMode)) |chosen| {
        var view = held;
        view.pads = chosen;
        const lights = litAt(view, no_hot, 0);
        for (std.enums.values(PadMode)) |mode| {
            const dim = mode != chosen;
            const want: Colour = switch (mode) {
                .hot_cue => .{ .red = 255, .green = 255, .blue = 255, .dim = dim },
                .beat_loop => .{ .red = 255, .green = 128, .dim = dim },
                .slip_loop => .{ .blue = 255, .dim = dim },
                .beat_jump => .{ .red = 255, .dim = dim },
            };
            try testing.expectEqual(want, lights.modes.get(mode));
        }
    };
}

test "the pads: lit where a hot cue is set in the HOT CUE mode; dark in every other mode, and with no track" {
    var hot = no_hot;
    hot[2] = true;
    hot[7] = true;
    for (litAt(playing, hot, 0).pads, 0..) |pad, n| try testing.expectEqual(if (n == 2 or n == 7) Colour.white else Colour.dark, pad);
    for (std.enums.values(PadMode)) |mode| {
        var view = playing;
        view.pads = mode;
        if (mode != .hot_cue) for (litAt(view, hot, 0).pads) |pad| try testing.expectEqual(Colour.dark, pad);
    }
    for (litAt(.{}, hot, 0).pads) |pad| try testing.expectEqual(Colour.dark, pad);
}

test "the pads follow the hot cues as they are set and cleared, and another track's in its place; through a load they stay as they were" {
    var hot = no_hot;
    hot[2] = true;
    var state = showing(playing, false).seen(&playing, .{ .hot = hot }, 10);
    try testing.expectEqual(Colour.white, state.at(t, 10).pads[2]);
    try testing.expectEqual(Colour.white, state.seen(&playing, .{ .hot = hot, .loading = true }, 20).at(t, 20).pads[2]);
    hot = no_hot;
    hot[5] = true;
    const another: TestView = .{ .of = 2 };
    for ([_]TestView{ playing, another }) |view| {
        const pads = state.seen(&view, .{ .hot = hot }, 30).at(t, 30).pads;
        try testing.expectEqual(Colour.dark, pads[2]);
        try testing.expectEqual(Colour.white, pads[5]);
    }
}

test "the top's light is lit but where the jog is all rim, whatever the deck holds" {
    try testing.expect((L.State{}).at(t, 0).top);
    for ([_]TestView{ .{}, stopped, playing }) |of| for ([_]bool{ true, false }) |rim| {
        var view = of;
        view.rim = rim;
        try testing.expectEqual(!rim, (L.State{}).seen(&view, .{ .loading = rim }, 0).at(t, 700).top);
    };
}

test "a clock gone back shows each blink and the pulse as they began" {
    var view = stopped;
    view.instant = true;
    view.loop.state = .looping;
    const state = (L.State{}).seen(&view, .{}, 9_000);
    try testing.expectEqual(state.at(t, 9_000), state.at(t, 1_000));
    view.slip = 3;
    const away = (L.State{}).seen(&view, .{}, 9_000);
    try testing.expectEqual(away.at(t, 9_000), away.at(t, 1_000));
    // and a cue's mark
    const marked = showing(stopped, false).seen(&cued, .{}, 9_000);
    try testing.expectEqual(marked.at(t, 9_000), marked.at(t, 1_000));
}

test "the rule over the model's own view: a deck's levels and its pad mode, and hot cues dark in another mode" {
    const D = model.Of(@import("heard.zig").description);
    var hot = no_hot;
    hot[1] = true;
    const deck: D.Deck = .{ .slip = true, .reverse = true, .pads = .beat_jump };
    const lights = (Of(D.View, test_rate).State{}).seen(&D.view(&deck), .{ .hot = hot }, 0).at(t, 0);
    try testing.expect(lights.slip and lights.reverse and !lights.play);
    try testing.expect(!lights.modes.get(.beat_jump).dim and lights.modes.get(.hot_cue).dim);
    for (lights.pads) |pad| try testing.expectEqual(Colour.dark, pad);
}

test "the pads of BEAT LOOP and SLIP LOOP: the one whose loop is played round blinks with the loop's lights in its mode's colour, by the loop's length, and no other" {
    for ([_]PadMode{ .beat_loop, .slip_loop }) |mode| for (0..sent.pads) |n| {
        var view = playing;
        view.pads = mode;
        const exp = PadMode.beats(@intCast(n));
        const long: u32 = if (exp < 0) a_beat >> @intCast(-exp) else a_beat << @intCast(exp);
        view.loop = .{ .state = .looping, .in = 1_000, .out = 1_000 + long };
        const state = showing(playing, false).seen(&view, .{ .grid = beat(true) }, 2_000);
        for ([_]u64{ 0, t.looping_ms - 1, t.looping_ms }, [_]bool{ true, true, false }) |ms, lit| {
            const lights = state.at(t, 2_000 + ms);
            try testing.expectEqual(lit, lights.loop_in);
            for (lights.pads, 0..) |pad, at| try testing.expectEqual(if (at == n and lit) Colour.of(mode) else Colour.dark, pad);
        }
        // dark through a load of the next, as the loop's own lights are not shown then
        const loading = state.seen(&view, .{ .grid = beat(true), .loading = true }, 2_000).at(t, 2_000);
        try testing.expect(!loading.reloop);
        for (loading.pads) |pad| try testing.expectEqual(Colour.dark, pad);
        // the same loop made longer or shorter is another pad's
        const other = if (n == 0) n + 1 else n - 1;
        view.loop.out = 1_000 + (if (n == 0) long * 2 else long / 2);
        try testing.expectEqual(@as(?u8, @intCast(other)), state.seen(&view, .{ .grid = beat(true) }, 2_100).looped);
    };
}

test "no pad blinks: a loop set and not played, of a length no pad has, with no grid, with no track, and in the modes whose pads make no loop" {
    var view = playing;
    view.pads = .beat_loop;
    view.loop = .{ .state = .looping, .in = 1_000, .out = 1_000 + a_beat };
    try testing.expectEqual(@as(?u8, 2), (L.State{}).seen(&view, .{ .grid = beat(true) }, 0).looped);
    var others: [5]TestView = @splat(view);
    others[0].loop.state = .set;
    others[1].loop.out += a_beat / 3;
    others[2].of = null;
    others[3].pads = .hot_cue;
    others[4].pads = .beat_jump;
    for (others) |other| for ((L.State{}).seen(&other, .{ .grid = beat(true) }, 0).at(t, 0).pads) |pad| try testing.expectEqual(Colour.dark, pad);
    for (litAt(view, no_hot, 0).pads) |pad| try testing.expectEqual(Colour.dark, pad);
}

test "TEMPO RESET is lit while the track held is at its own speed, playing or not, and dark off it and with no track" {
    for ([_]TestView{ playing, cued, stopped }) |held| {
        var view = held;
        try testing.expect(litAt(view, no_hot, 0).tempo_reset);
        for ([_]i32{ -1, 1, 60_000 }) |tempo| {
            view.tempo = tempo;
            try testing.expect(!litAt(view, no_hot, 0).tempo_reset);
        }
        // through a load of the next it is still the held one's
        try testing.expect((L.State{}).seen(&held, .{ .loading = true }, 0).at(t, 0).tempo_reset);
    }
    try testing.expect(!litAt(.{}, no_hot, 0).tempo_reset);
}

test "LOAD blinks with LOOP IN while its deck loads, whatever is chosen; else it is lit while what is chosen is a track" {
    for ([_]TestView{ .{}, playing }) |view| for ([_]bool{ false, true }) |chosen| {
        const still = (L.State{}).seen(&view, .{ .chosen = chosen }, 0);
        for ([_]u64{ 0, t.loop_in_ms }) |ms| try testing.expectEqual(chosen, still.at(t, ms).load);
        const loading = still.seen(&view, .{ .chosen = chosen, .loading = true }, 1_000);
        for ([_]u64{ 0, t.loop_in_ms, 2 * t.loop_in_ms }, [_]bool{ true, false, true }) |ms, lit| {
            try testing.expectEqual(lit, loading.at(t, 1_000 + ms).load);
            try testing.expectEqual(lit, loading.at(t, 1_000 + ms).loop_in);
        }
    };
}

test "a track runs out in the last `constants.deck.ending_s` as it is heard: at its tempo, and not stopped, in reverse, round a loop or with no track; held away, by the place it goes back to" {
    const last = constants.deck.ending_s * test_rate;
    var view = playing;
    view.at.frame = view.frames - last - 1;
    try testing.expect(!L.ending(&view));
    view.at.frame += 1;
    try testing.expect(L.ending(&view));
    // at half as fast again the same frames are heard in less, and at half the speed in more
    view.tempo = 500_000;
    view.at.frame = view.frames - last * 3 / 2;
    try testing.expect(L.ending(&view));
    view.at.frame -= 1;
    try testing.expect(!L.ending(&view));
    view.tempo = -500_000;
    view.at.frame = view.frames - last / 2;
    try testing.expect(L.ending(&view));
    view.at.frame -= 1;
    try testing.expect(!L.ending(&view));
    view.tempo = 0;
    view.at.frame = view.frames;
    var others: [4]TestView = @splat(view);
    others[0].transport = .stopped;
    others[1].reverse = true;
    others[2].loop = .{ .state = .looping, .in = 5, .out = 9 };
    others[3].of = null;
    for (others) |other| try testing.expect(!L.ending(&other));
    // a slip loop near the end: the track runs out underneath; away to the end from far before it
    others[2].slip = view.frames - 1;
    others[2].slip_loop = true;
    try testing.expect(L.ending(&others[2]));
    // round a loop that is not slip's the place beneath goes round too
    others[2].slip_loop = false;
    try testing.expect(!L.ending(&others[2]));
    view.slip = 0;
    try testing.expect(!L.ending(&view));
    // in a rev slip, by the place beneath, and while that rests on the track's end
    view.rev_slip = true;
    for ([_]u32{ view.frames - last - 1, view.frames - last, view.frames }, [_]bool{ false, true, true }) |under, ends| {
        view.slip = under;
        try testing.expectEqual(ends, L.ending(&view));
    }
}

test "the ring is lit, and blinks from when the track began to run out, where it is to say so" {
    var view = playing;
    const before = showing(view, false);
    try testing.expect(before.at(t, t.ending_ms).ring);
    try testing.expect(showing(.{}, false).at(t, t.ending_ms).ring);
    view.at.frame = view.frames - 1_000;
    const out = before.seen(&view, .{}, 7_000).seen(&view, .{}, 7_100);
    for ([_]u64{ 0, t.ending_ms - 1, t.ending_ms, 2 * t.ending_ms }, [_]bool{ true, true, false, true }) |ms, lit| try testing.expectEqual(lit, out.at(t, 7_000 + ms).ring);
    const off = out.seen(&view, .{ .end_warning = false }, 7_200);
    try testing.expect(off.at(t, 7_000 + t.ending_ms).ring);
    view.transport = .stopped;
    try testing.expect(out.seen(&view, .{}, 7_200).at(t, 7_000 + t.ending_ms).ring);
}
