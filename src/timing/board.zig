//! The board: a program's clocks side by side, each written by one thread and read by any,
//! with who is master and who follows what, and where each stream is on the audio clock.
//! docs/spec/timing.md, The board.
//!
//! Every value on it is a `Published` one (rt/published.zig): a writer never waits, a read
//! is one attempt, and no beat or tick is ever sent between threads, since a clock says
//! them all.
const std = @import("std");
const units = @import("../units.zig");
const clock = @import("clock.zig");
const relation = @import("relation.zig");
const follow = @import("follow.zig");
const Published = @import("../rt/published.zig").Published;

const Clock = clock.Clock;
const Name = follow.Name;

/// A program places one and does not move it while any thread uses it.
pub fn Board(comptime shape: follow.Shape) type {
    return struct {
        const Self = @This();

        pub const State = follow.Follows(shape).State;
        pub const Audio = relation.Audio(shape.decks);

        /// The global clock, each deck's, Link's, and each MIDI port's in.
        const count = 1 + @as(usize, shape.decks) + @intFromBool(shape.link) + shape.midi_in;

        clocks: [count]Slot(Clock) = @splat(.{}),
        /// The timing thread writes these two.
        state: Slot(State) = .{},
        audio: Slot(Audio) = .{},

        /// Where a clock is published, by the one thread that keeps it: a deck's by the one
        /// that makes its blocks, any other by the timing thread. The program has that
        /// clock: the master is none of its own.
        pub fn writer(self: *Self, name: Name) *Published(Clock) {
            return &self.clocks[index(name).?].value;
        }

        pub fn reader(self: *Self) Reader {
            return .{ .board = self };
        }

        /// One thread's own copy of the board.
        pub const Reader = struct {
            board: *Self,
            state: State = .{},
            audio: ?Audio = null,
            /// Writes met. What was being written is as it was, and is read the next time.
            torn: u32 = 0,
            clocks: [count]?Clock = @splat(null),
            seen: [count]u32 = @splat(0),
            state_seen: u32 = 0,
            audio_seen: u32 = 0,

            /// The board as it stands: one attempt at each value that is another than the
            /// one held. The state first, so that the clock of a deck that it says is master
            /// is never older than that, unless the clock was met as it was written. It is
            /// then the one held before, or none yet, and a follower goes on as it was.
            pub fn refresh(self: *Reader) void {
                if (self.news(State, &self.board.state.value, &self.state_seen)) |s| self.state = s;
                if (self.news(Audio, &self.board.audio.value, &self.audio_seen)) |a| self.audio = a;
                for (&self.board.clocks, &self.clocks, &self.seen) |*from, *mine, *seen| {
                    if (self.news(Clock, &from.value, seen)) |c| mine.* = c;
                }
            }

            /// A clock as last read: null for one that was never read, or that the program
            /// has not. The master's is its deck's, counted on from the one before
            /// it; its bars are the deck's. Whether it is there to follow is `state.there`.
            pub fn clock(self: *const Reader, name: Name) ?Clock {
                if (name != .master) return self.clocks[index(name) orelse return null];
                var c = self.clocks[index(.{ .deck = self.state.master orelse return null }).?] orelse return null;
                c.beat +|= self.state.shift;
                c.bar_from +|= self.state.shift;
                return c;
            }

            fn news(self: *Reader, comptime T: type, from: *Published(T), seen: *u32) ?T {
                var next: T = undefined;
                switch (from.news(seen, &next)) {
                    .none => return null,
                    .read => return next,
                    .torn => {
                        self.torn +%= 1;
                        return null;
                    },
                }
            }
        };

        fn index(name: Name) ?usize {
            const link = 1 + @as(usize, shape.decks);
            return switch (name) {
                .master => null,
                .global => 0,
                .deck => |d| if (d < shape.decks) 1 + @as(usize, d) else null,
                .link => if (shape.link) link else null,
                .midi => |p| if (p < shape.midi_in) link + @intFromBool(shape.link) + p else null,
            };
        }
    };
}

/// A value on lines of its own, so that a clock's writer does not take another's.
fn Slot(comptime T: type) type {
    return struct { value: Published(T) align(std.atomic.cache_line) = .{} };
}

const testing = std.testing;
const Two = Board(.{ .decks = 2, .midi_in = 2, .link = true });
const at_120: units.BeatFrames = 22_050 << 32;

test "a clock is read where it was written, and one never written is none" {
    var board: Two = .{};
    var reader = board.reader();
    const names = [_]Name{ .global, .{ .deck = 0 }, .{ .deck = 1 }, .link, .{ .midi = 0 }, .{ .midi = 1 } };
    for (names) |n| try testing.expectEqual(@as(?Clock, null), reader.clock(n));
    for (names, 0..) |n, i| {
        var c: Clock = .begin(.at(0), at_120);
        c.beat = @intCast(i);
        board.writer(n).publish(&c);
        // nothing is seen until the reader looks
        try testing.expectEqual(@as(?Clock, null), reader.clock(n));
    }
    reader.refresh();
    for (names, 0..) |n, i| try testing.expectEqual(@as(units.Beats, @intCast(i)), reader.clock(n).?.beat);
    for ([_]Name{ .master, .{ .deck = 2 }, .{ .midi = 2 } }) |n| {
        try testing.expectEqual(@as(?Clock, null), reader.clock(n));
    }
    const Least = Board(.{ .decks = 1, .midi_in = 1 });
    var least: Least = .{};
    least.writer(.{ .midi = 0 }).publish(&.begin(.at(0), at_120));
    var few = least.reader();
    few.refresh();
    try testing.expect(few.clock(.{ .midi = 0 }) != null);
    try testing.expectEqual(@as(?Clock, null), few.clock(.link));
    try testing.expectEqual(@as(usize, 3), least.clocks.len);
}

test "the master's clock is its deck's, counted on, with the deck's bars" {
    var board: Two = .{};
    var reader = board.reader();
    var c: Clock = .begin(.at(441), at_120);
    c.beat = 10 * units.beat;
    c.bar_from = 2 * units.beat;
    c.one = .stated;
    board.writer(.{ .deck = 1 }).publish(&c);
    reader.refresh();
    try testing.expectEqual(@as(?Clock, null), reader.clock(.master));
    board.state.value.publish(&.{ .master = 1, .shift = -3 * units.beat });
    reader.refresh();
    const m = reader.clock(.master).?;
    try testing.expectEqual(7 * units.beat, m.beatAt(.at(441)));
    try testing.expectEqual(c.barAt(.at(5_000_000)), m.barAt(.at(5_000_000)));
    try testing.expectEqual(c, reader.clock(.{ .deck = 1 }).?);
    // a deck that is master and whose clock was not read yet has none
    board.state.value.publish(&.{ .master = 0 });
    reader.refresh();
    try testing.expectEqual(@as(?Clock, null), reader.clock(.master));
}

test "a value met as it is written is kept as it was, and read the next time" {
    var board: Two = .{};
    var reader = board.reader();
    var c: Clock = .begin(.at(0), at_120);
    const line: relation.Line = .{ .at = .from(0), .ns = .from(0), .frame_ns = 1 << 32 };
    const first: Two.Audio = .{ .line = line, .streams = @splat(.{ .number = 7, .place = .{ .first = .from(5), .off = 0 } }) };
    board.writer(.global).publish(&c);
    board.writer(.link).publish(&c);
    board.state.value.publish(&.{ .outside = .{ .peers = 1 } });
    board.audio.value.publish(&first);
    reader.refresh();

    // all but Link's are being written, and half done
    const global = board.writer(.global);
    global.gen.close();
    global.value.beat = 99;
    board.state.value.gen.close();
    board.state.value.value.outside.peers = 2;
    board.audio.value.gen.close();
    board.audio.value.value.streams[0].number = 8;
    c.beat = 1;
    board.writer(.link).publish(&c);
    reader.refresh();
    try testing.expectEqual(@as(u32, 3), reader.torn);
    try testing.expectEqual(@as(units.Beats, 0), reader.clock(.global).?.beat);
    try testing.expectEqual(@as(u16, 1), reader.state.outside.peers);
    try testing.expectEqual(@as(u64, 5), reader.audio.?.place(0, 7).?.first.value());
    try testing.expectEqual(@as(units.Beats, 1), reader.clock(.link).?.beat);

    global.gen.open();
    board.state.value.gen.open();
    board.audio.value.gen.open();
    reader.refresh();
    try testing.expectEqual(@as(u32, 3), reader.torn);
    try testing.expectEqual(@as(units.Beats, 99), reader.clock(.global).?.beat);
    try testing.expectEqual(@as(u16, 2), reader.state.outside.peers);
    // the place of a stream's number that is no more is none
    try testing.expectEqual(@as(?relation.StreamPlace, null), reader.audio.?.place(0, 7));
    try testing.expect(reader.audio.?.place(1, 7) != null);
}

test "two readers see the same board, each by its own turns" {
    var board: Two = .{};
    var one = board.reader();
    var other = board.reader();
    const c: Clock = .begin(.at(0), at_120);
    board.writer(.global).publish(&c);
    one.refresh();
    try testing.expect(one.clock(.global) != null and other.clock(.global) == null);
    other.refresh();
    try testing.expectEqual(one.clock(.global), other.clock(.global));
}
