//! One outgoing connection's life, from the connect to the socket's close: what it waits
//! for, when it is given up, whether who answered is who was asked for, and when it may be
//! tried again. The same value on the deck and on the desktop. docs/spec/ninep.md,
//! Reaching a peer.
//!
//! No I/O, no clock, no log, no allocation: the caller gives each time, does what it is
//! told, and says what came of it. The socket and the session are the caller's.
const std = @import("std");
const ids = @import("../ids.zig");
const units = @import("../units.zig");

const Uid = ids.Uid;
const MonoNs = units.MonoNs;

pub const Times = struct {
    /// What the connect and the session's opening may take together.
    open_ns: u64,
    /// From the socket's close to the next try.
    again_ns: u64,
};

/// Why a connection is over: the first cause, whatever followed from it. What the link
/// itself said of a session's end is the caller's to keep.
pub const Why = enum {
    /// It was never made: nobody took the connect, or the caller had no socket for it.
    no_answer,
    /// Not opened within `Times.open_ns`.
    late,
    /// The caller stopped.
    stopped,
    /// Another device than the one asked for answered.
    another,
    /// The session ended of itself.
    ended,
};

pub const State = enum {
    /// No connection.
    idle,
    /// The connect is under way.
    connecting,
    /// The connect was given up: its result is still to come.
    cancelling,
    /// Connected: the session is being opened.
    opening,
    /// The session is open, with the peer asked for.
    present,
    /// The session was told to end: its end is still to come.
    ending,
    /// Only the socket is left, to be closed once nothing of it is in flight.
    leaving,
};

/// What giving up asks of the caller: said once.
pub const GiveUp = enum { nothing, cancel_connect, end_session };

pub const Reach = struct {
    state: State = .idle,
    /// Who must answer; null for a pairing, whose peer is known by its answer.
    peer: ?Uid = null,
    times: Times = .{ .open_ns = 0, .again_ns = 0 },
    /// When the connect and the opening are given up.
    by: MonoNs = .from(0),
    /// When the next connection may begin.
    again: MonoNs = .from(0),
    why: Why = .ended,
    stopped: bool = false,

    /// Whether a connection may begin: none is held, the wait since the last is over, and
    /// the caller has not stopped.
    pub fn ready(self: *const Reach, now: MonoNs) bool {
        return self.state == .idle and !self.stopped and now.value() >= self.again.value();
    }

    /// A connection to `peer` begins: the caller connects its socket. Only when `ready`.
    pub fn begin(self: *Reach, peer: ?Uid, now: MonoNs, times: Times) void {
        std.debug.assert(self.ready(now));
        self.* = .{ .state = .connecting, .peer = peer, .times = times, .by = now.after(times.open_ns) };
    }

    /// The connect's result. `open`: the caller begins the session's opening. `close`: it
    /// closes the socket and says `closed`. A connect that succeeds after it was given up
    /// is closed.
    pub fn connected(self: *Reach, ok: bool) enum { open, close } {
        switch (self.state) {
            .connecting => if (ok) {
                self.state = .opening;
                return .open;
            } else self.leave(.no_answer),
            .cancelling => self.state = .leaving,
            else => unreachable, // one result a connect
        }
        return .close;
    }

    /// The session opened, and `server` proved itself. `end`: it is not who was asked for,
    /// and the caller ends the session before it asks anything. `nothing`: it was given up
    /// already, and its end is on its way.
    pub fn opened(self: *Reach, server: Uid) enum { present, end, nothing } {
        switch (self.state) {
            .opening => {},
            .ending => return .nothing,
            else => unreachable, // a session opens once, after its connect
        }
        if (self.peer) |asked| if (asked != server) {
            self.state = .ending;
            self.why = .another;
            return .end;
        };
        self.peer = server;
        self.state = .present;
        return .present;
    }

    /// The session is over, whoever ended it: the caller closes the socket once nothing of
    /// it is in flight.
    pub fn ended(self: *Reach) void {
        switch (self.state) {
            .opening, .present => self.leave(.ended),
            .ending => self.state = .leaving,
            else => unreachable, // a session ends once
        }
    }

    /// What the time asks: the connect or the opening given up, once, at its deadline.
    pub fn due(self: *Reach, now: MonoNs) GiveUp {
        return switch (self.state) {
            .connecting, .opening => if (now.value() >= self.by.value()) self.giveUp(.late) else .nothing,
            else => .nothing,
        };
    }

    /// The caller stops: whatever is held is given up, once, and no connection is `ready`
    /// again.
    pub fn stop(self: *Reach) GiveUp {
        self.stopped = true;
        return switch (self.state) {
            .connecting, .opening, .present => self.giveUp(.stopped),
            else => .nothing,
        };
    }

    /// The socket is closed, or there never was one. Why the connection is over; the next
    /// may begin `Times.again_ns` from now.
    pub fn closed(self: *Reach, now: MonoNs) Why {
        std.debug.assert(self.state == .leaving);
        self.state = .idle;
        self.peer = null;
        self.again = now.after(self.times.again_ns);
        return self.why;
    }

    /// The next time this value is worth asking again: the deadline while it is reached,
    /// the end of the wait while it is not over. Null while idle means `ready` at this same
    /// `now`, or stopped. So a caller about to sleep asks `ready` and this with one `now`,
    /// after any `closed`: asked with a later one, a wait that ended between the two is
    /// lost, and nothing wakes the caller for its next try.
    pub fn wake(self: *const Reach, now: MonoNs) ?MonoNs {
        return switch (self.state) {
            .connecting, .opening => self.by,
            .idle => if (!self.stopped and now.value() < self.again.value()) self.again else null,
            .cancelling, .present, .ending, .leaving => null,
        };
    }

    fn giveUp(self: *Reach, why: Why) GiveUp {
        const connecting = self.state == .connecting;
        self.state = if (connecting) .cancelling else .ending;
        self.why = why;
        return if (connecting) .cancel_connect else .end_session;
    }

    fn leave(self: *Reach, why: Why) void {
        self.state = .leaving;
        self.why = why;
    }
};

const testing = std.testing;

const theirs: Uid = .from(0xA);
const other: Uid = .from(0xB);
const limits: Times = .{ .open_ns = 50, .again_ns = 30 };

fn at(ns: u64) MonoNs {
    return .from(ns);
}

/// A reach begun at 100, so due at 150, and brought to `state`.
fn reached(state: State) Reach {
    var r: Reach = .{};
    if (state == .idle) return r;
    r.begin(theirs, at(100), limits);
    switch (state) {
        .idle => unreachable,
        .connecting => {},
        .cancelling => _ = r.due(at(150)),
        .opening, .present, .ending => {
            _ = r.connected(true);
            if (state == .present) _ = r.opened(theirs);
            if (state == .ending) _ = r.due(at(150));
        },
        .leaving => _ = r.connected(false),
    }
    std.debug.assert(r.state == state);
    return r;
}

test "a peer that answers is present, with no deadline left; its session's end leaves the socket, and the next try waits" {
    var r: Reach = .{};
    try testing.expect(r.ready(at(0)));
    r.begin(theirs, at(100), limits);
    try testing.expect(!r.ready(at(100)));
    try testing.expectEqual(.open, r.connected(true));
    try testing.expectEqual(.present, r.opened(theirs));
    try testing.expectEqual(GiveUp.nothing, r.due(at(1_000)));
    r.ended();
    try testing.expectEqual(State.leaving, r.state);
    try testing.expectEqual(Why.ended, r.closed(at(1_000)));
    try testing.expect(!r.ready(at(1_029)));
    try testing.expect(r.ready(at(1_030)));
}

test "a pairing takes whoever answers, and says who" {
    var r: Reach = .{};
    r.begin(null, at(0), limits);
    _ = r.connected(true);
    try testing.expectEqual(.present, r.opened(other));
    try testing.expectEqual(other, r.peer.?);
}

test "another device than the one asked for: the session is ended, and that is why" {
    var r = reached(.opening);
    try testing.expectEqual(.end, r.opened(other));
    try testing.expectEqual(GiveUp.nothing, r.due(at(1_000)));
    r.ended();
    try testing.expectEqual(Why.another, r.closed(at(1_000)));
}

test "a connect that fails, and a socket that could not be made, wait as any other" {
    var r = reached(.connecting);
    try testing.expectEqual(.close, r.connected(false));
    try testing.expectEqual(Why.no_answer, r.closed(at(110)));
    try testing.expect(!r.ready(at(139)));
    try testing.expect(r.ready(at(140)));
}

test "a connect is given up at its deadline and once; one that succeeds after that is closed, as late" {
    for ([_]bool{ true, false }) |succeeds| {
        var r = reached(.connecting);
        try testing.expectEqual(GiveUp.nothing, r.due(at(149)));
        try testing.expectEqual(GiveUp.cancel_connect, r.due(at(150)));
        try testing.expectEqual(GiveUp.nothing, r.due(at(151)));
        try testing.expectEqual(GiveUp.nothing, r.stop());
        try testing.expectEqual(.close, r.connected(succeeds));
        try testing.expectEqual(Why.late, r.closed(at(152)));
    }
}

test "an opening is given up at the connect's own deadline and once; one that opens just after asks nothing" {
    for ([_]bool{ true, false }) |opens| {
        var r = reached(.opening);
        try testing.expectEqual(GiveUp.nothing, r.due(at(149)));
        try testing.expectEqual(GiveUp.end_session, r.due(at(150)));
        try testing.expectEqual(GiveUp.nothing, r.due(at(151)));
        if (opens) try testing.expectEqual(.nothing, r.opened(theirs));
        try testing.expectEqual(State.ending, r.state);
        r.ended();
        try testing.expectEqual(Why.late, r.closed(at(152)));
    }
}

test "a session that ends while it is opened says so, not that it was late" {
    var r = reached(.opening);
    r.ended();
    try testing.expectEqual(GiveUp.nothing, r.due(at(150)));
    try testing.expectEqual(Why.ended, r.closed(at(150)));
}

test "a stop gives up what is held once, keeps an earlier reason, and nothing is ready after it" {
    const Case = struct { State, GiveUp, Why };
    for ([_]Case{
        .{ .connecting, .cancel_connect, .stopped },
        .{ .cancelling, .nothing, .late },
        .{ .opening, .end_session, .stopped },
        .{ .present, .end_session, .stopped },
        .{ .ending, .nothing, .late },
        .{ .leaving, .nothing, .no_answer },
    }) |case| {
        const state, const asked, const why = case;
        var r = reached(state);
        try testing.expectEqual(asked, r.stop());
        try testing.expectEqual(GiveUp.nothing, r.stop());
        // what was given up may have succeeded meanwhile: it is not used
        switch (r.state) {
            .cancelling => try testing.expectEqual(.close, r.connected(true)),
            .ending => {
                if (state == .opening) try testing.expectEqual(.nothing, r.opened(theirs));
                r.ended();
            },
            else => {},
        }
        try testing.expectEqual(why, r.closed(at(200)));
        try testing.expect(!r.ready(at(10_000)));
        try testing.expectEqual(@as(?MonoNs, null), r.wake(at(200)));
    }
    var idle = reached(.idle);
    try testing.expectEqual(GiveUp.nothing, idle.stop());
    try testing.expect(!idle.ready(at(10_000)));
}

test "the time to wake at: the deadline while it is reached, the wait's end until it is over, and none when nobody is there to reach" {
    try testing.expectEqual(at(150), reached(.connecting).wake(at(100)).?);
    try testing.expectEqual(at(150), reached(.opening).wake(at(100)).?);
    for ([_]State{ .idle, .cancelling, .present, .ending, .leaving }) |state| {
        try testing.expectEqual(@as(?MonoNs, null), reached(state).wake(at(100)));
    }
    var r = reached(.leaving);
    _ = r.closed(at(200));
    try testing.expectEqual(at(230), r.wake(at(229)).?);
    try testing.expect(r.ready(at(230)));
    try testing.expectEqual(@as(?MonoNs, null), r.wake(at(230)));
}

test "while no connection is held, one time asked of both either is ready or says when it will be" {
    var r = reached(.leaving);
    _ = r.closed(at(200));
    for ([_]u64{ 200, 229, 230, 231 }) |ns| {
        try testing.expect(r.ready(at(ns)) != (r.wake(at(ns)) != null));
    }
    // no wait at all: ready at the time it was closed
    var once: Reach = .{};
    once.begin(theirs, at(100), .{ .open_ns = 50, .again_ns = 0 });
    _ = once.connected(false);
    _ = once.closed(at(110));
    try testing.expect(once.ready(at(110)));
}

test "a second connection of one value has its own peer, deadline and reason" {
    var r = reached(.cancelling);
    _ = r.connected(false);
    try testing.expectEqual(Why.late, r.closed(at(160)));
    r.begin(other, at(190), limits);
    try testing.expectEqual(at(240), r.wake(at(190)).?);
    try testing.expectEqual(GiveUp.nothing, r.due(at(239)));
    try testing.expectEqual(.open, r.connected(true));
    try testing.expectEqual(.present, r.opened(other));
    r.ended();
    try testing.expectEqual(Why.ended, r.closed(at(300)));
}
