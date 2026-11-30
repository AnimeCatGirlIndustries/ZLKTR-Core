//! What a serving device keeps of pairing: the code a person asked to be shown, the session
//! keys accepted pairings gave, by the client's uid, and what a screen draws of it. The
//! same value on the deck and on the desktop. docs/spec/ninep.md, What a server keeps.
//!
//! `pairing.Shown` judges a response against the code, spends a try for a wrong one, and
//! spends the code when it is accepted, its minute is out or its tries are; this holds
//! that code between the calls, the key an accepted pairing gives, and the view.
//!
//! No I/O, no clock, no random source, no allocation: the caller gives each time and each
//! random number, and holds the value under whatever lock its connections share. The keys
//! are in memory only.
const std = @import("std");
const constants = @import("../constants.zig");
const ids = @import("../ids.zig");
const units = @import("../units.zig");
const cpace = @import("pairing.zig");
const server = @import("server.zig");

const Uid = ids.Uid;
const MonoNs = units.MonoNs;
const Key = cpace.Key;

/// Why a code went away: a client paired by it; its minute ran out; its tries were spent;
/// a person at the device ended it.
pub const Ended = enum { paired, expired, refused, cancelled };

/// What a screen draws of pairing. A value: nothing in it is borrowed.
pub const View = struct {
    /// The code's digits, as values 0 to 9, while it is shown.
    code: ?[constants.ninep.pairing.code_digits]u8 = null,
    /// When the code stops standing, on the caller's clock.
    until: MonoNs = .from(0),
    /// Wrong responses still allowed.
    tries: u8 = 0,
    /// Why the last code went away, and when.
    ended: ?Ended = null,
    ended_at: MonoNs = .from(0),
    /// The last client that paired.
    paired: ?Uid = null,
};

/// A device's pairing, with `keys` session keys kept.
pub fn Pairs(comptime keys: u8) type {
    if (keys == 0) @compileError("pairing keeps at least one key");
    return struct {
        const Self = @This();

        const Kept = struct {
            client: Uid,
            key: Key,
            /// Its place in the order the keys were kept in: the least is the oldest.
            turn: u64,
        };

        shown: ?cpace.Shown = null,
        kept: [keys]?Kept = @splat(null),
        turns: u64 = 0,
        view: View = .{},
        moved: bool = false,

        /// A person asked to pair: a new code from `random`, shown from `now`. A code
        /// already shown is replaced.
        pub fn pair(self: *Self, random: u64, now: MonoNs) void {
            const shown = cpace.Shown.issue(random, now);
            self.shown = shown;
            var digits: [constants.ninep.pairing.code_digits]u8 = undefined;
            for (&digits, shown.code) |*d, c| d.* = c - '0';
            self.view.code = digits;
            self.view.until = shown.expires;
            self.view.tries = shown.tries_left;
            self.view.ended = null;
            self.moved = true;
        }

        /// What has happened to the code shown by `now`: its tries spent, its minute out,
        /// a try spent. Called before the code is used and whenever the view is wanted.
        pub fn settle(self: *Self, now: MonoNs) void {
            const shown = self.shown orelse return;
            if (shown.tries_left == 0) return self.end(.refused, now);
            if (now.value() >= shown.expires.value()) return self.end(.expired, now);
            if (shown.tries_left != self.view.tries) {
                self.view.tries = shown.tries_left;
                self.moved = true;
            }
        }

        /// An accepted pairing's key, for `client`: kept, and the code it was accepted by
        /// gone. A client that pairs again replaces its own key; with every place held,
        /// the key kept longest ago gives way.
        pub fn keep(self: *Self, client: Uid, key: *const Key, now: MonoNs) void {
            const at = for (self.kept, 0..) |k, i| {
                if (k != null and k.?.client == client) break i;
            } else for (self.kept, 0..) |k, i| {
                if (k == null) break i;
            } else oldest: {
                var i: usize = 0;
                for (self.kept, 0..) |k, j| if (k.?.turn < self.kept[i].?.turn) {
                    i = j;
                };
                break :oldest i;
            };
            self.kept[at] = .{ .client = client, .key = key.*, .turn = self.turns };
            self.turns += 1;
            self.view.paired = client;
            self.end(.paired, now);
        }

        /// A copy of the key kept for `client`, if one is.
        pub fn keyFor(self: *const Self, client: Uid) ?Key {
            for (self.kept) |k| if (k) |held| if (held.client == client) return held.key;
            return null;
        }

        /// What the server machine asks for one client's pairing (`server.Pairing`): this
        /// device as `uid`, the code shown, the key kept for the client. The code is
        /// pointed to, for the machine to judge and so spend: valid until this value is
        /// next changed.
        pub fn forServer(self: *Self, uid: Uid, client: Uid, now: MonoNs, random: [48]u8) server.Pairing {
            return .{ .server = uid, .shown = if (self.shown) |*s| s else null, .session = self.keyFor(client), .now = now, .random = random };
        }

        /// The view, once for each change since it was last taken.
        pub fn take(self: *Self) ?View {
            if (!self.moved) return null;
            self.moved = false;
            return self.view;
        }

        /// A person at the device ended the code shown, if one is: a client that answers
        /// it now is refused, as with no code shown.
        pub fn cancel(self: *Self, now: MonoNs) void {
            if (self.shown != null) self.end(.cancelled, now);
        }

        /// Whether a code is shown: its minute is to be watched, by `settle`.
        pub fn showing(self: *const Self) bool {
            return self.shown != null;
        }

        /// The code shown, as its ASCII digits, for a device that prints it.
        pub fn code(self: *const Self) ?cpace.Code {
            return if (self.shown) |s| s.code else null;
        }

        fn end(self: *Self, why: Ended, now: MonoNs) void {
            self.shown = null;
            self.view.code = null;
            self.view.until = .from(0);
            self.view.tries = 0;
            self.view.ended = why;
            self.view.ended_at = now;
            self.moved = true;
        }
    };
}

const testing = std.testing;
const sec = std.time.ns_per_s;
const P = Pairs(4);

fn secs(seconds: u64) MonoNs {
    return .from(seconds * sec);
}

test "a code asked for is shown as its digits for its minute with its tries; its minute out, it is gone, said expired" {
    var p: P = .{};
    try testing.expectEqual(@as(?View, null), p.take());
    p.pair(123_456, secs(10));
    const shown = p.take().?;
    try testing.expectEqual([6]u8{ 1, 2, 3, 4, 5, 6 }, shown.code.?);
    try testing.expectEqualStrings("123456", &p.code().?);
    try testing.expectEqual(10 * sec + constants.ninep.pairing.code_life_ns, shown.until.value());
    try testing.expectEqual(constants.ninep.pairing.code_tries, shown.tries);
    p.settle(secs(69));
    try testing.expectEqual(@as(?View, null), p.take());
    p.settle(secs(70));
    const gone = p.take().?;
    try testing.expectEqual(@as(?[6]u8, null), gone.code);
    try testing.expectEqual(Ended.expired, gone.ended.?);
    try testing.expectEqual(70 * sec, gone.ended_at.value());
    try testing.expect(!p.showing());
    try testing.expectEqual(@as(?cpace.Code, null), p.code());
}

test "a try spent is said; the last spent ends the code, said refused" {
    var p: P = .{};
    p.pair(1, secs(0));
    _ = p.take();
    p.shown.?.tries_left -= 1;
    p.settle(secs(1));
    try testing.expectEqual(constants.ninep.pairing.code_tries - 1, p.take().?.tries);
    p.shown.?.tries_left = 0;
    p.settle(secs(2));
    try testing.expectEqual(Ended.refused, p.take().?.ended.?);
}

test "an accepted pairing's key is kept by the client's uid and the code is gone, said paired; the same client replaces its own" {
    var p: P = .{};
    p.pair(1, secs(0));
    const key: Key = @splat(7);
    p.keep(.from(0xA), &key, secs(5));
    const view = p.take().?;
    try testing.expectEqual(Ended.paired, view.ended.?);
    try testing.expectEqual(Uid.from(0xA), view.paired.?);
    try testing.expectEqual(key, p.keyFor(.from(0xA)).?);
    try testing.expectEqual(@as(?Key, null), p.keyFor(.from(0xB)));
    const again: Key = @splat(8);
    p.keep(.from(0xA), &again, secs(6));
    try testing.expectEqual(again, p.keyFor(.from(0xA)).?);
}

test "a full table gives up the key kept longest ago, not a place: a client that paired again is the newest" {
    var p: P = .{};
    for (0..4) |i| {
        const k: Key = @splat(@intCast(i + 1));
        p.keep(.from(0xA + i), &k, secs(i));
    }
    // the first client pairs again: the oldest is now the second
    const again: Key = @splat(9);
    p.keep(.from(0xA), &again, secs(10));
    const fifth: Key = @splat(5);
    p.keep(.from(0xE), &fifth, secs(11));
    try testing.expectEqual(again, p.keyFor(.from(0xA)).?);
    try testing.expectEqual(@as(?Key, null), p.keyFor(.from(0xB)));
    try testing.expect(p.keyFor(.from(0xC)) != null);
    try testing.expect(p.keyFor(.from(0xD)) != null);
    try testing.expectEqual(fifth, p.keyFor(.from(0xE)).?);
    // and the next gives up the third
    const sixth: Key = @splat(6);
    p.keep(.from(0xF), &sixth, secs(12));
    try testing.expectEqual(@as(?Key, null), p.keyFor(.from(0xC)));
    try testing.expect(p.keyFor(.from(0xD)) != null);
}

test "a code ended at the device is gone at once, said cancelled; with none shown, nothing changes" {
    var p: P = .{};
    p.cancel(secs(1));
    try testing.expectEqual(@as(?View, null), p.take());
    p.pair(1, secs(0));
    _ = p.take();
    p.cancel(secs(3));
    const gone = p.take().?;
    try testing.expectEqual(Ended.cancelled, gone.ended.?);
    try testing.expectEqual(3 * sec, gone.ended_at.value());
    try testing.expectEqual(@as(?[6]u8, null), gone.code);
    try testing.expect(!p.showing());
}

test "what the server machine is given: the code shown to judge, the client's kept key, and neither for a stranger with no code" {
    var p: P = .{};
    const ours: Uid = .from(0x51);
    const random: [48]u8 = @splat(3);
    const none = p.forServer(ours, .from(0xA), secs(0), random);
    try testing.expectEqual(ours, none.server);
    try testing.expectEqual(@as(?*cpace.Shown, null), none.shown);
    try testing.expectEqual(@as(?Key, null), none.session);
    p.pair(1, secs(0));
    const with_code = p.forServer(ours, .from(0xA), secs(1), random);
    try testing.expect(with_code.shown.? == &p.shown.?);
    try testing.expectEqual(secs(1), with_code.now);
    // a try the machine spends through the pointer is this value's own
    with_code.shown.?.tries_left -= 1;
    p.settle(secs(2));
    try testing.expectEqual(constants.ninep.pairing.code_tries - 1, p.take().?.tries);
    const key: Key = @splat(7);
    p.keep(.from(0xA), &key, secs(3));
    const kept = p.forServer(ours, .from(0xA), secs(4), random);
    try testing.expectEqual(@as(?*cpace.Shown, null), kept.shown);
    try testing.expectEqual(key, kept.session.?);
}
