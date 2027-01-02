//! Who is master, and which clock each follower follows. docs/spec/timing.md, The master
//! and who follows.
//!
//! One thread, the timing thread, sees what everyone asks and admits it: a follower follows
//! what the state here says and not what it asked for, so two that ask at once cannot close
//! a circle between them. What is asked is a standing value, asked again every turn, and
//! not a message that could be missed. A turn is a constant amount of work for a program's
//! shape. No clock is read here.
const std = @import("std");
const units = @import("../units.zig");
const clock = @import("clock.zig");

const Beats = units.Beats;
const Clock = clock.Clock;
const Moment = clock.Moment;

/// What a program has, stated when it is compiled.
pub const Shape = struct {
    decks: u8,
    /// Ports a MIDI clock can come in on, and go out on.
    midi_in: u8 = 0,
    midi_out: u8 = 0,
    link: bool = false,
};

/// A clock by its name.
pub const Name = union(enum) {
    /// The clock of whichever deck is master.
    master,
    /// The machine's own.
    global,
    /// The Link session's.
    link,
    /// A deck's own. It can be read, and is no clock to choose: that is `master`.
    deck: u8,
    /// A MIDI clock coming in, by its port.
    midi: u8,
};

/// A clock from outside the machine.
pub const Standing = enum {
    absent,
    there,
    /// It was there and went without an end: a fault, until it is there again.
    lost,
};

/// A follower: the clock it last asked for, and the one it was given. They differ while
/// what it asks is refused, and then it has what it had.
pub const Follower = struct {
    asked: ?Name = null,
    given: ?Name = null,
};

/// What a deck says of itself, as a part of its report.
pub const Deck = struct {
    playing: bool = false,
    /// Its track has beats, from whatever gave them.
    beats: bool = false,
    /// The clock it asks to follow; null with its SYNC off.
    asks: ?Name = null,
    /// How often its MASTER was pressed. Wraps.
    presses: u8 = 0,
};

pub fn Follows(comptime shape: Shape) type {
    comptime std.debug.assert(shape.decks >= 1);
    return struct {
        const Self = @This();

        pub const Asks = struct {
            decks: [shape.decks]Deck = @splat(.{}),
            midi_out: [shape.midi_out]?Name = @splat(null),
            /// What the Link session is given the tempo of.
            link: ?Name = null,
            mixer: ?Name = null,
            outside: Outside = .{},
        };

        /// The clocks from outside, as the timing thread hears them.
        pub const Outside = struct {
            link: Standing = .absent,
            midi: [shape.midi_in]Standing = @splat(.absent),
            /// Other devices in the Link session.
            peers: u16 = 0,
        };

        /// What everyone reads: a value to publish.
        pub const State = struct {
            /// The deck that is master. None until a deck first is; then it stays the
            /// master until another takes it.
            master: ?u8 = null,
            /// The master plays a track with beats, so there is something to follow.
            leads: bool = false,
            /// Someone follows the master: its clock's beat moves only with a clock that it
            /// follows itself.
            followed: bool = false,
            /// Whole beats to add to the master deck's own count for the master's, which so
            /// runs on when the master changes hands.
            shift: Beats = 0,
            decks: [shape.decks]Follower = @splat(.{}),
            midi_out: [shape.midi_out]Follower = @splat(.{}),
            link: Follower = .{},
            mixer: Follower = .{},
            outside: Outside = .{},
            /// Choices refused, and presses of MASTER. They wrap.
            choices_refused: u32 = 0,
            presses_refused: u32 = 0,

            /// Whether there is such a clock to follow now.
            pub fn there(self: *const State, name: Name) bool {
                return switch (name) {
                    .master => self.leads,
                    .global => true,
                    .link => self.outside.link == .there,
                    .deck => |d| d < shape.decks,
                    .midi => |p| p < shape.midi_in and self.outside.midi[p] == .there,
                };
            }

            /// The clock a follower other than a deck follows now: none where it was given
            /// none, or the one given is not there.
            pub fn follows(self: *const State, follower: Follower) ?Name {
                const name = follower.given orelse return null;
                return if (self.there(name)) name else null;
            }

            /// The same for a deck. The master does not follow itself.
            pub fn deckFollows(self: *const State, deck: u8) ?Name {
                const name = self.follows(self.decks[deck]) orelse return null;
                return if (name == .master and self.master == deck) null else name;
            }
        };

        state: State = .{},
        /// Each deck's presses of MASTER as last seen.
        presses: [shape.decks]u8 = @splat(0),

        /// One turn: what is asked and heard, each deck's own clock where it has published
        /// one, and the moment. True when the state is another and is to be published.
        /// Nothing else writes the state.
        pub fn turn(self: *Self, asks: *const Asks, clocks: *const [shape.decks]?Clock, now: Moment) bool {
            const was = self.state;
            self.state.outside = asks.outside;
            // twice: what the first refuses may be let go by one that comes after it
            for ([_]bool{ false, true }) |last| {
                for (&self.state.decks, asks.decks) |*f, d| self.admit(.deck, f, d.asks, last);
                for (&self.state.midi_out, asks.midi_out) |*f, a| self.admit(.midi_out, f, a, last);
                self.admit(.link, &self.state.link, asks.link, last);
                self.admit(.mixer, &self.state.mixer, asks.mixer, last);
            }
            var able: [shape.decks]bool = undefined;
            for (&able, asks.decks, clocks) |*a, d, c| a.* = d.playing and d.beats and usable(c) != null;
            if (self.holder(asks, &able)) |to| self.give(to, clocks, now);
            self.state.leads = if (self.state.master) |m| able[m] else false;
            self.state.followed = self.state.leads and self.anyFollows(asks);
            return !std.meta.eql(was, self.state);
        }

        const Kind = enum { deck, midi_out, link, mixer };

        fn admit(self: *Self, kind: Kind, follower: *Follower, ask: ?Name, last: bool) void {
            if (self.may(kind, ask)) {
                follower.* = .{ .asked = ask, .given = ask };
            } else if (last and !std.meta.eql(follower.asked, ask)) {
                follower.asked = ask;
                self.state.choices_refused +%= 1;
            }
        }

        /// Whether a follower of this kind may be given the clock it asks for. The one
        /// circle there can be is through Link, which both follows and is followed. Any deck
        /// can come to be master, so each counts as the master here, and no change of hands
        /// closes one.
        fn may(self: *const Self, kind: Kind, ask: ?Name) bool {
            const name = ask orelse return true;
            if (kind == .link and !shape.link) return false;
            return switch (name) {
                .master => kind != .link or for (self.state.decks) |d| {
                    if (std.meta.eql(d.given, .link)) break false;
                } else true,
                .global => true,
                .link => shape.link and kind != .link and
                    (kind != .deck or !std.meta.eql(self.state.link.given, .master)),
                .deck => false,
                .midi => |p| p < shape.midi_in,
            };
        }

        /// The deck that is to be master: one whose MASTER was pressed, else the one that is
        /// while it can lead, else the first that can; null where none can, and the one that
        /// is stays. Of two pressed in one turn it is the later deck's.
        fn holder(self: *Self, asks: *const Asks, able: *const [shape.decks]bool) ?u8 {
            var pressed: ?u8 = null;
            for (&self.presses, asks.decks, able, 0..) |*seen, d, can, i| {
                if (d.presses == seen.*) continue;
                seen.* = d.presses;
                if (can) pressed = @intCast(i) else self.state.presses_refused +%= 1;
            }
            if (pressed) |to| return to;
            if (self.state.master) |m| if (able[m]) return m;
            return for (able, 0..) |can, i| {
                if (can) break @intCast(i);
            } else null;
        }

        /// The master goes to `to`. Its beats are `to`'s own, and its count is what it was
        /// to the nearest beat. One that leads no more may have no clock left to count by.
        fn give(self: *Self, to: u8, clocks: *const [shape.decks]?Clock, now: Moment) void {
            const from = self.state.master orelse {
                self.state.master = to;
                return;
            };
            if (from == to) return;
            self.state.master = to;
            const old = usable(clocks[from]) orelse return;
            const count = @as(i128, old.beatAt(now)) + self.state.shift;
            const beats = units.divNearest(count - clocks[to].?.beatAt(now), units.beat);
            self.state.shift = std.math.lossyCast(Beats, beats * units.beat);
        }

        /// A clock that a beat can be asked of.
        fn usable(c: ?Clock) ?Clock {
            return if (c != null and c.?.holds()) c else null;
        }

        /// Whether anyone follows the master and would be moved with it: a deck that plays,
        /// MIDI out, or Link. The mixer is told the beat again, and does not count.
        fn anyFollows(self: *const Self, asks: *const Asks) bool {
            for (self.state.decks, asks.decks, 0..) |f, d, i| {
                if (i != self.state.master.? and d.playing and std.meta.eql(f.given, .master)) return true;
            }
            for (self.state.midi_out) |f| if (std.meta.eql(f.given, .master)) return true;
            return std.meta.eql(self.state.link.given, .master);
        }
    };
}

const testing = std.testing;

/// A player with two decks, a MIDI port each way, and Link.
const Two = Follows(.{ .decks = 2, .midi_in = 1, .midi_out = 1, .link = true });
const plays: Deck = .{ .playing = true, .beats = true };

/// Two clocks that run together at 120 beats a minute, the second 64 beats ahead.
const at_120: units.BeatFrames = 22_050 << 32;
fn together() [2]?Clock {
    var c: [2]?Clock = @splat(Clock.begin(.at(0), at_120));
    c[1].?.beat = 64 * units.beat;
    return c;
}

test "with nothing that plays there is no master, and a choice is given all the same" {
    var f: Two = .{};
    var asks: Two.Asks = .{};
    try testing.expect(!f.turn(&asks, &together(), .at(0)));
    asks.decks[0].asks = .master;
    try testing.expect(f.turn(&asks, &together(), .at(0)));
    try testing.expectEqual(@as(?u8, null), f.state.master);
    try testing.expectEqual(Follower{ .asked = .master, .given = .master }, f.state.decks[0]);
    try testing.expectEqual(@as(?Name, null), f.state.deckFollows(0));
    // a turn with nothing new is nothing to publish
    try testing.expect(!f.turn(&asks, &together(), .at(128)));
}

test "the first deck to play a track with beats is master, and is not put off by the next" {
    var f: Two = .{};
    var asks: Two.Asks = .{};
    // a track with no beats, and one that has them and stands
    asks.decks = .{ .{ .playing = true }, .{ .beats = true } };
    _ = f.turn(&asks, &together(), .at(0));
    try testing.expectEqual(@as(?u8, null), f.state.master);
    // it can only lead by a clock it has published, and one that is a clock
    asks.decks[1] = plays;
    _ = f.turn(&asks, &.{ together()[0], null }, .at(0));
    try testing.expectEqual(@as(?u8, null), f.state.master);
    _ = f.turn(&asks, &.{ together()[0], .{ .tempo = 0, .before = 0, .origin = .at(0) } }, .at(0));
    try testing.expectEqual(@as(?u8, null), f.state.master);
    _ = f.turn(&asks, &together(), .at(0));
    try testing.expectEqual(@as(?u8, 1), f.state.master);
    asks.decks[0] = plays;
    _ = f.turn(&asks, &together(), .at(0));
    try testing.expectEqual(@as(?u8, 1), f.state.master);
    try testing.expect(f.state.leads);
}

test "a master that stops, or has no beats, gives way to one that plays and does not get it back" {
    const stopped: Deck = .{ .beats = true };
    const bare: Deck = .{ .playing = true };
    for ([_]Deck{ stopped, bare }) |no| {
        var f: Two = .{};
        var asks: Two.Asks = .{};
        asks.decks = .{ plays, stopped };
        _ = f.turn(&asks, &together(), .at(0));
        // nobody else plays: it stays master, and leads nobody
        asks.decks[0] = no;
        _ = f.turn(&asks, &together(), .at(0));
        try testing.expectEqual(@as(?u8, 0), f.state.master);
        try testing.expect(!f.state.leads);
        asks.decks[1] = plays;
        _ = f.turn(&asks, &together(), .at(0));
        try testing.expectEqual(@as(?u8, 1), f.state.master);
        try testing.expect(f.state.leads);
        asks.decks[0] = plays;
        _ = f.turn(&asks, &together(), .at(0));
        try testing.expectEqual(@as(?u8, 1), f.state.master);
    }
}

test "MASTER takes it, once a press, and is refused on a deck that cannot lead" {
    var f: Two = .{};
    var asks: Two.Asks = .{};
    asks.decks = .{ plays, plays };
    _ = f.turn(&asks, &together(), .at(0));
    asks.decks[1].presses = 1;
    _ = f.turn(&asks, &together(), .at(0));
    try testing.expectEqual(@as(?u8, 1), f.state.master);
    // the other's press takes it back, and the first one's, still told, does not count again
    asks.decks[0].presses = 1;
    _ = f.turn(&asks, &together(), .at(0));
    try testing.expectEqual(@as(?u8, 0), f.state.master);
    _ = f.turn(&asks, &together(), .at(0));
    try testing.expectEqual(@as(?u8, 0), f.state.master);
    // on the master it changes nothing here
    asks.decks[0].presses = 2;
    try testing.expect(!f.turn(&asks, &together(), .at(0)));
    try testing.expectEqual(@as(u32, 0), f.state.presses_refused);

    asks.decks[1].playing = false;
    asks.decks[1].presses = 2;
    _ = f.turn(&asks, &together(), .at(0));
    try testing.expectEqual(@as(?u8, 0), f.state.master);
    try testing.expectEqual(@as(u32, 1), f.state.presses_refused);
    // and is not kept for when it can
    asks.decks[1].playing = true;
    _ = f.turn(&asks, &together(), .at(0));
    try testing.expectEqual(@as(?u8, 0), f.state.master);
    // both in one turn: the later deck's
    asks.decks[0].presses +%= 1;
    asks.decks[1].presses +%= 1;
    _ = f.turn(&asks, &together(), .at(0));
    try testing.expectEqual(@as(?u8, 1), f.state.master);
    // the count wraps
    asks.decks[0].presses = 255;
    _ = f.turn(&asks, &together(), .at(0));
    asks.decks[1].presses +%= 1;
    _ = f.turn(&asks, &together(), .at(0));
    asks.decks[0].presses = 0;
    _ = f.turn(&asks, &together(), .at(0));
    try testing.expectEqual(@as(?u8, 0), f.state.master);
}

/// The master's beat at a moment, by the state and the decks' clocks.
fn masterBeat(f: *const Two, clocks: [2]?Clock, at: Moment) Beats {
    return clocks[f.state.master.?].?.beatAt(at) + f.state.shift;
}

test "the master's count runs on through ten thousand changes of hands" {
    var f: Two = .{};
    var asks: Two.Asks = .{};
    asks.decks = .{ plays, plays };
    const clocks = together();
    _ = f.turn(&asks, &clocks, .at(0));
    for (0..10_000) |i| {
        asks.decks[(i + 1) % 2].presses +%= 1;
        const now: Moment = .at(i * 777);
        try testing.expect(f.turn(&asks, &clocks, now));
        try testing.expectEqual(@as(?u8, @intCast((i + 1) % 2)), f.state.master);
        // in the beat, so nothing moved at all
        try testing.expectEqual(clocks[0].?.beatAt(now), masterBeat(&f, clocks, now));
    }
}

test "out of the beat the master's beats are the new deck's, and its count the nearest" {
    // the second deck's beat is later than the first's by each of these, in micro-beats
    for ([_]Beats{ 1, 400_000, 499_999, 500_001, 999_999, 7_300_000 }) |late| {
        var f: Two = .{};
        var asks: Two.Asks = .{};
        asks.decks = .{ plays, plays };
        var clocks = together();
        clocks[1].?.beat = -late;
        _ = f.turn(&asks, &clocks, .at(0));
        const now: Moment = .at(1_000_000);
        const was = masterBeat(&f, clocks, now);
        asks.decks[1].presses = 1;
        _ = f.turn(&asks, &clocks, now);
        try testing.expectEqual(@as(Beats, 0), @rem(f.state.shift, units.beat));
        try testing.expect(@abs(masterBeat(&f, clocks, now) - was) <= units.beat / 2);
    }
}

test "a master that stops and has no clock left still gives way, and the count is the next deck's with the shift there was" {
    for ([_]?Clock{ null, .{ .tempo = 0, .before = 0, .origin = .at(0) } }) |none| {
        var f: Two = .{};
        var asks: Two.Asks = .{};
        asks.decks = .{ plays, plays };
        _ = f.turn(&asks, &together(), .at(0));
        asks.decks[1].presses = 1;
        _ = f.turn(&asks, &together(), .at(0));
        try testing.expectEqual(-64 * units.beat, f.state.shift);
        asks.decks[1].playing = false;
        try testing.expect(f.turn(&asks, &.{ together()[0], none }, .at(0)));
        try testing.expectEqual(@as(?u8, 0), f.state.master);
        try testing.expectEqual(-64 * units.beat, f.state.shift);
    }
}

test "the master follows itself never, and another clock where it asks for one" {
    var f: Two = .{};
    var asks: Two.Asks = .{};
    asks.decks = .{ plays, plays };
    for (&asks.decks) |*d| d.asks = .master;
    _ = f.turn(&asks, &together(), .at(0));
    try testing.expectEqual(@as(?Name, null), f.state.deckFollows(0));
    try testing.expectEqual(@as(?Name, .master), f.state.deckFollows(1));
    // its SYNC is on all the while, and has its effect when it gives the master up
    asks.decks[1].presses = 1;
    _ = f.turn(&asks, &together(), .at(0));
    try testing.expectEqual(@as(?Name, .master), f.state.deckFollows(0));
    try testing.expectEqual(@as(?Name, null), f.state.deckFollows(1));
    asks.decks[1].asks = .global;
    _ = f.turn(&asks, &together(), .at(0));
    try testing.expectEqual(@as(?Name, .global), f.state.deckFollows(1));
}

test "who counts as following the master" {
    const Case = struct { asks: Two.Asks, followed: bool };
    const alone: Two.Asks = .{ .decks = .{ plays, .{ .beats = true } } };
    var cases: [7]Case = @splat(.{ .asks = alone, .followed = false });
    // the master's own SYNC; a deck that stands; the mixer, which is told again
    cases[1].asks.decks[0].asks = .master;
    cases[2].asks.decks[1].asks = .master;
    cases[3].asks.mixer = .master;
    cases[4] = .{ .asks = alone, .followed = true };
    cases[4].asks.decks[1] = .{ .playing = true, .asks = .master };
    cases[5] = .{ .asks = alone, .followed = true };
    cases[5].asks.midi_out[0] = .master;
    cases[6] = .{ .asks = alone, .followed = true };
    cases[6].asks.link = .master;
    for (cases) |c| {
        var f: Two = .{};
        _ = f.turn(&c.asks, &together(), .at(0));
        try testing.expectEqual(@as(?u8, 0), f.state.master);
        try testing.expectEqual(c.followed, f.state.followed);
        // a master that stands leads nobody
        var stands = c.asks;
        stands.decks[0].playing = false;
        _ = f.turn(&stands, &together(), .at(0));
        try testing.expectEqual(@as(?u8, 0), f.state.master);
        try testing.expect(!f.state.followed);
    }
}

test "a circle through Link is refused whichever end asks last, counted once, and given when it is gone" {
    // Link follows the master; a deck then asks for Link
    var f: Two = .{};
    var asks: Two.Asks = .{};
    asks.outside.link = .there;
    asks.link = .master;
    asks.decks[1].asks = .global;
    _ = f.turn(&asks, &together(), .at(0));
    asks.decks[1].asks = .link;
    for (0..3) |_| _ = f.turn(&asks, &together(), .at(0));
    // it has what it had
    try testing.expectEqual(Follower{ .asked = .link, .given = .global }, f.state.decks[1]);
    try testing.expectEqual(@as(?Name, .global), f.state.deckFollows(1));
    try testing.expectEqual(@as(u32, 1), f.state.choices_refused);
    // Link lets the master go in the same turn as it is asked: nothing is refused
    asks.link = .global;
    _ = f.turn(&asks, &together(), .at(0));
    try testing.expectEqual(@as(?Name, .link), f.state.deckFollows(1));
    try testing.expectEqual(@as(u32, 1), f.state.choices_refused);

    // nor is a new ask, that the first look refuses and the second gives
    f = .{};
    asks = .{ .link = .master };
    _ = f.turn(&asks, &together(), .at(0));
    asks = .{ .link = .global, .outside = .{ .link = .there } };
    asks.decks[1].asks = .link;
    _ = f.turn(&asks, &together(), .at(0));
    try testing.expectEqual(@as(?Name, .link), f.state.deckFollows(1));
    try testing.expectEqual(@as(u32, 0), f.state.choices_refused);

    // the other way round: a deck follows Link, and Link asks for the master
    asks.link = .master;
    _ = f.turn(&asks, &together(), .at(0));
    try testing.expectEqual(Follower{ .asked = .master, .given = .global }, f.state.link);
    try testing.expectEqual(@as(u32, 1), f.state.choices_refused);
    // the deck lets go, and Link, which comes after it, has it in the same turn
    asks.decks[1].asks = null;
    _ = f.turn(&asks, &together(), .at(0));
    try testing.expectEqual(@as(?Name, .master), f.state.link.given);
    // both at once: one of them, and no circle
    f = .{};
    asks.decks[1].asks = .link;
    _ = f.turn(&asks, &together(), .at(0));
    try testing.expectEqual(@as(?Name, .link), f.state.decks[1].given);
    try testing.expectEqual(@as(?Name, null), f.state.link.given);
    // one deck on Link, and all but Link may have the master
    f = .{};
    asks = .{ .decks = .{ .{ .asks = .link }, .{ .asks = .master } }, .midi_out = .{.master}, .mixer = .master };
    _ = f.turn(&asks, &together(), .at(0));
    try testing.expectEqual(@as(u32, 0), f.state.choices_refused);
    // MIDI out and the mixer follow and are not followed
    f = .{};
    asks = .{ .link = .master, .midi_out = .{.link}, .mixer = .link };
    _ = f.turn(&asks, &together(), .at(0));
    try testing.expectEqual(@as(u32, 0), f.state.choices_refused);
}

test "a clock no one may choose, and one the program has not, are refused" {
    for ([_]Name{ .{ .deck = 0 }, .{ .midi = 1 } }) |no| {
        var f: Two = .{};
        const asks: Two.Asks = .{
            .decks = .{ .{ .asks = no }, .{} },
            .midi_out = .{no},
            .link = no,
            .mixer = no,
        };
        _ = f.turn(&asks, &together(), .at(0));
        try testing.expectEqual(@as(u32, 4), f.state.choices_refused);
        try testing.expectEqual(@as(?Name, null), f.state.decks[0].given);
    }
    var f: Two = .{};
    _ = f.turn(&.{ .link = .link }, &together(), .at(0));
    try testing.expectEqual(@as(u32, 1), f.state.choices_refused);

    const One = Follows(.{ .decks = 1 });
    var one: One = .{};
    _ = one.turn(&.{ .decks = .{.{ .asks = .link }}, .link = .global }, &.{null}, .at(0));
    try testing.expectEqual(@as(u32, 2), one.state.choices_refused);
    try testing.expect(!one.state.there(.link));
    try testing.expect(!one.state.there(.{ .midi = 0 }));
}

test "a clock that is not there, or is lost, is followed by nobody and is chosen still" {
    var f: Two = .{};
    var asks: Two.Asks = .{};
    asks.decks[0].asks = .{ .midi = 0 };
    asks.midi_out[0] = .link;
    _ = f.turn(&asks, &together(), .at(0));
    for ([_]Standing{ .absent, .there, .lost, .there }) |s| {
        const new = s != f.state.outside.link;
        asks.outside = .{ .link = s, .midi = .{s}, .peers = 2 };
        // what was heard is news to publish, and once
        try testing.expectEqual(new or f.state.outside.peers == 0, f.turn(&asks, &together(), .at(0)));
        try testing.expect(!f.turn(&asks, &together(), .at(0)));
        const there = s == .there;
        try testing.expectEqual(if (there) @as(?Name, .{ .midi = 0 }) else null, f.state.deckFollows(0));
        try testing.expectEqual(if (there) @as(?Name, .link) else null, f.state.follows(f.state.midi_out[0]));
        try testing.expectEqual(@as(?Name, .{ .midi = 0 }), f.state.decks[0].given);
    }
    try testing.expectEqual(@as(u32, 0), f.state.choices_refused);
}

test "twenty thousand turns of anything keep the rules" {
    const Three = Follows(.{ .decks = 3, .midi_in = 2, .midi_out = 2, .link = true });
    const names = [_]?Name{ null, .master, .global, .link, .{ .midi = 0 }, .{ .midi = 1 }, .{ .midi = 2 }, .{ .deck = 1 } };
    var prng: std.Random.DefaultPrng = .init(1);
    const r = prng.random();
    var f: Three = .{};
    var asks: Three.Asks = .{};
    var clocks: [3]?Clock = @splat(null);
    for (0..20_000) |i| {
        const d = r.uintLessThan(usize, 3);
        var pressed = false;
        switch (r.uintLessThan(u8, 9)) {
            0 => asks.decks[d].playing = r.boolean(),
            1 => asks.decks[d].beats = r.boolean(),
            2 => {
                asks.decks[d].presses +%= 1;
                pressed = true;
            },
            3 => asks.decks[d].asks = names[r.uintLessThan(usize, names.len)],
            4 => asks.link = names[r.uintLessThan(usize, names.len)],
            5 => asks.midi_out[r.uintLessThan(usize, 2)] = names[r.uintLessThan(usize, names.len)],
            6 => asks.outside.link = r.enumValue(Standing),
            7 => asks.outside.midi[r.uintLessThan(usize, 2)] = r.enumValue(Standing),
            else => {
                clocks[d] = if (r.uintLessThan(u8, 8) == 0) null else Clock.begin(.at(i * 128), at_120 + r.uintLessThan(u64, at_120));
                if (clocks[d]) |*c| c.beat = r.intRangeAtMost(Beats, -(1 << 50), 1 << 50);
            },
        }
        const was = f.state;
        const now: Moment = .at(i * 128);
        try testing.expectEqual(f.turn(&asks, &clocks, now), !std.meta.eql(was, f.state));
        const s = f.state;
        // the same again is nothing
        try testing.expect(!f.turn(&asks, &clocks, now));

        var able: [3]bool = undefined;
        for (&able, asks.decks, clocks) |*a, k, c| a.* = k.playing and k.beats and c != null;
        const any = std.mem.indexOfScalar(bool, &able, true) != null;
        // once there is a master there is one; where any can lead, the master can
        try testing.expect(s.master != null or (was.master == null and !any));
        try testing.expectEqual(any, s.leads);
        if (pressed and able[d]) try testing.expectEqual(@as(?u8, @intCast(d)), s.master);
        if (!pressed) if (was.master) |m| if (able[m]) try testing.expectEqual(was.master, s.master);
        // whole beats, and the count at most half a beat from what it was
        try testing.expectEqual(@as(Beats, 0), @rem(s.shift, units.beat));
        if (was.master) |m| if (clocks[m] != null and s.master != m) {
            const old = clocks[m].?.beatAt(now) + was.shift;
            try testing.expect(@abs(clocks[s.master.?].?.beatAt(now) + s.shift - old) <= units.beat / 2);
        };
        var on_link = false;
        for (s.decks, 0..) |k, n| {
            on_link = on_link or std.meta.eql(k.given, .link);
            try testing.expect(s.master != @as(u8, @intCast(n)) or !std.meta.eql(s.deckFollows(@intCast(n)), .master));
        }
        try testing.expect(!on_link or !std.meta.eql(s.link.given, .master));
    }
}
