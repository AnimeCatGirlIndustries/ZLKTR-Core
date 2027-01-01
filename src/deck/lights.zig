//! A deck's lights: what its PLAY, CUE, LOOP IN and LOOP OUT keys show, from the deck's view
//! (`model.View`) and a clock. docs/spec/deck.md, "A deck's lights".
//!
//! The lights blink, and each blink begins when what it shows began: so they are a state,
//! which takes each view as it is seen (`seen`), and a function of that state and the time
//! (`at`). A program keeps one state a deck and no rule of its own. The blinks' times are
//! the program's (`Times`): they are a machine's, written once in its configuration, and
//! have no default here.
//!
//! SOURCES. The patterns are candidates, not authority: read from frames a stock program
//! wrote, each state seen once or twice, and never checked against a unit's lights. The two
//! loop patterns are our own choice (docs/spec/deck.md, "A deck's lights").
const std = @import("std");
const model = @import("model.zig");

/// The blinks' half periods and how long a mark shows, in milliseconds.
pub const Times = struct {
    /// PLAY on a deck stopped on its cue point.
    play_at_cue_ms: u32,
    /// PLAY on a deck stopped elsewhere.
    play_stopped_ms: u32,
    /// CUE on a deck stopped elsewhere.
    cue_stopped_ms: u32,
    /// LOOP IN while a track loads, after a cue is set or returned to, and with a loop
    /// started. Its use for a started loop is our own choice, with no source.
    loop_in_ms: u32,
    /// How long LOOP IN blinks after a cue is set or returned to.
    marked_for_ms: u32,
    /// LOOP IN and LOOP OUT together while the deck plays round its loop: the pattern is
    /// our own choice, with no source.
    looping_ms: u32,
};

/// The four lights, lit or not.
pub const Lights = struct {
    play: bool = false,
    cue: bool = false,
    loop_in: bool = false,
    loop_out: bool = false,
};

/// What a deck's lights show: its track, whether it plays, and where it stands.
pub const Lit = enum(u8) { empty, loading, cued, playing, stopped };

/// A light blinking `half_ms` on, then `half_ms` off, `ms` after it began: on first.
fn blink(ms: u64, half_ms: u64) bool {
    return (ms / half_ms) % 2 == 0;
}

/// The lights of a deck whose view is `View` (`model.Of(d).View`).
pub fn Of(comptime View: type) type {
    return struct {
        /// What the lights remember of the views seen: what they show and since when, when
        /// a cue was last set or returned to, the loop's state and since when. Times are
        /// the clock `seen` was given, in milliseconds.
        pub const State = struct {
            lit: Lit = .empty,
            since_ms: u64 = 0,
            marked_ms: ?u64 = null,
            loop: model.LoopView.State = .none,
            loop_since_ms: u64 = 0,
            /// The track and the cue point of the view last seen.
            of: @FieldType(View, "of") = null,
            cue: u32 = 0,

            /// The state after `view` is seen at `now_ms`; `loading` while the deck's next
            /// track loads, which the lights show whatever the deck holds. A cue is marked
            /// when the deck comes to stand on its cue point from playing or from elsewhere,
            /// and when the same track's cue point moves; not by a load.
            pub fn seen(state: State, view: *const View, loading: bool, now_ms: u64) State {
                var out = state;
                const lit: Lit = if (loading)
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
                out.of = view.of;
                out.cue = view.cue;
                return out;
            }

            /// The lights at `now_ms`, each blink lit first. With no track LOOP IN and LOOP
            /// OUT are lit. Through a load PLAY is lit and LOOP IN blinks. On its cue point
            /// PLAY blinks and CUE is lit; playing, both are lit; stopped elsewhere both
            /// blink, each at its own time. On a deck that holds a track a cue just marked
            /// blinks LOOP IN, a loop started blinks LOOP IN, and a loop played round
            /// blinks LOOP IN and LOOP OUT together; else LOOP OUT is lit in every state.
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
                        // OUR OWN CHOICE, no source: no capture of the stock program has a
                        // loop begun or played. Both loop patterns are candidates.
                        switch (state.loop) {
                            .none, .set => {},
                            .started => lights.loop_in = blink(loop_ms, times.loop_in_ms),
                            .looping => {
                                lights.loop_in = blink(loop_ms, times.looping_ms);
                                lights.loop_out = lights.loop_in;
                            },
                        }
                    },
                }
                return lights;
            }
        };
    };
}

const testing = std.testing;

const TestView = struct {
    of: ?u32 = null,
    transport: model.Transport = .stopped,
    on_cue: bool = false,
    cue: u32 = 0,
    loop: model.LoopView = .{},
};
const L = Of(TestView);
/// Times no two of which are equal, nor one a multiple of another: a rule that read the
/// wrong one fails. They are no machine's.
const t: Times = .{ .play_at_cue_ms = 510, .play_stopped_ms = 430, .cue_stopped_ms = 190, .loop_in_ms = 310, .marked_for_ms = 1500, .looping_ms = 570 };

fn four(lights: Lights) [4]bool {
    return .{ lights.play, lights.cue, lights.loop_in, lights.loop_out };
}

/// The state of a deck that has shown `view` from time 0.
fn showing(view: TestView, loading: bool) L.State {
    return (L.State{}).seen(&view, loading, 0);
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
    const off = showing(playing, false).seen(&stopped, false, began);
    try testing.expectEqual(@as(u64, began), off.since_ms);
    try testing.expect(off.at(t, began).play);
    try testing.expect(!off.at(t, began + t.play_stopped_ms).play);
    // seen again unchanged, the blink goes on from where it began
    try testing.expectEqual(off, off.seen(&stopped, false, began + 123));
}

test "a cue is marked when the deck comes to stand on it from playing or from elsewhere, and when the same track's cue point moves; not by another track, a load's arrival, or standing there still" {
    const marked = struct {
        fn by(from: L.State, view: TestView, loading: bool) bool {
            return from.seen(&view, loading, 50).marked_ms != null;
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
    const state = showing(playing, false).seen(&cued, false, 1_000);
    try testing.expect(state.at(t, 1_000).loop_in);
    try testing.expect(!state.at(t, 1_000 + t.loop_in_ms).loop_in);
    try testing.expect(state.at(t, 1_000 + 2 * t.loop_in_ms).loop_in);
    try testing.expect(state.at(t, 1_000 + t.marked_for_ms + t.loop_in_ms).loop_in);
}

test "the loop's lights: a loop started blinks LOOP IN; one played round blinks LOOP IN and LOOP OUT together, from when it began; one set and not played, as with none; none of it with no track or through a load" {
    var view = playing;
    view.loop = .{ .state = .started, .in = 5 };
    const started = showing(playing, false).seen(&view, false, 2_000);
    try testing.expectEqual([4]bool{ true, true, true, true }, four(started.at(t, 2_000)));
    try testing.expectEqual([4]bool{ true, true, false, true }, four(started.at(t, 2_000 + t.loop_in_ms)));
    view.loop = .{ .state = .looping, .in = 5, .out = 9 };
    const looping = started.seen(&view, false, 3_000);
    try testing.expectEqual([4]bool{ true, true, true, true }, four(looping.at(t, 3_000)));
    try testing.expectEqual([4]bool{ true, true, false, false }, four(looping.at(t, 3_000 + t.looping_ms)));
    try testing.expectEqual([4]bool{ true, true, true, true }, four(looping.at(t, 3_000 + 2 * t.looping_ms)));
    view.loop.state = .set;
    const set = looping.seen(&view, false, 4_000);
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
    var state = showing(playing, false).seen(&view, false, 1_000);
    view.on_cue = true;
    state = state.seen(&view, false, 1_100);
    try testing.expectEqual(@as(?u64, 1_100), state.marked_ms);
    // the loop's blink is off where the mark's, begun 100 ms later, is lit
    try testing.expect(blink(t.loop_in_ms - 100, t.loop_in_ms));
    try testing.expect(!state.at(t, 1_000 + t.loop_in_ms).loop_in);
    view.on_cue = false;
    view.transport = .playing;
    view.loop = .{ .state = .looping, .in = 5, .out = 9 };
    state = state.seen(&view, false, 2_000);
    view.on_cue = true;
    view.transport = .stopped;
    state = state.seen(&view, false, 2_100);
    try testing.expectEqual(@as(?u64, 2_100), state.marked_ms);
    const at = 2_100 + 2 * t.loop_in_ms;
    try testing.expect(blink(at - 2_100, t.loop_in_ms));
    try testing.expect(!blink(at - 2_000, t.looping_ms));
    try testing.expectEqual([4]bool{ false, true, false, false }, four(state.at(t, at)));
}
