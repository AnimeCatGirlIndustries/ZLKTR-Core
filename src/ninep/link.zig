//! A connection as a value: the bytes of one socket on one side, and the machine in the
//! middle. What every program kept for itself around the machines (bytes gathered into
//! whole messages, a message's bytes held until they are sent, a pending request's buffers
//! kept until it is answered) is here once, for the deck and the desktop alike.
//! docs/spec/ninep.md, The link.
//!
//! No I/O, no allocation, no clock. The caller owns the socket and the wait: it receives
//! into `space` and says how much came (`arrived`), sends what `pending` gives and says how
//! much went (`sent`). Neither end ever waits for the other: every call returns at once,
//! and what cannot be done yet is state in the value, never a call that has not returned.
//!
//!   Client   the opening and then the client machine: requests in, results out
//!   Server   the server machine, with as many requests held open as the host answers
//!            later, each in buffers of its own, and their replies sent as they are ready
//!
//! A link is placed once and not moved while it is in use: a read's reply is written where
//! the link holds it, and a host that answers later writes there.
//!
//! Sealed: once a connection's pairing or resume has checked, every message both ways
//! crosses in a record (`seal.zig`), from the attach on. The link adds the record's room to
//! the capacities it gives its machines, so a caller's own prefix and suffix are unchanged,
//! and a caller never sees a record: what it is given and what it hands over are messages.
//! docs/spec/ninep.md, The link; docs/ninep-plan.md, The seal.
const std = @import("std");
const p = @import("protocol.zig");
const header = @import("header.zig");
const client = @import("client.zig");
const server = @import("server.zig");
const opening = @import("opening.zig");
const seal = @import("seal.zig");
const constants = @import("../constants.zig");
const Uid = @import("../ids.zig").Uid;

/// Why a client's session is over.
pub const Ended = union(enum) {
    /// The client machine's end: the socket closed, a late request, bytes that are no 9P.
    session: client.End,
    /// The opening did not make a session: refused, the wrong code, an impostor.
    opening: opening.Failed,
};

/// A capacity with the seal's room added before and after each message.
fn withSeal(comptime Capacity: type, comptime capacity: Capacity) Capacity {
    var sealed = capacity;
    sealed.prefix = capacity.prefix + seal.prefix;
    sealed.suffix = capacity.suffix + seal.suffix;
    return sealed;
}

/// One side's two directions once the connection is keyed: what it sends, what it opens.
const Sealed = struct {
    out: seal.Direction,
    in: seal.Direction,

    fn wipe(self: *Sealed) void {
        self.out.wipe();
        self.in.wipe();
    }
};

/// What arrived, not yet taken: `bytes[from..have]`, whole messages or records and the start
/// of the next. A message taken is a view until `space` is next asked for, which moves what
/// is left to the buffer's start: once a receive at most, never once a message. Under a seal
/// a record is opened in place the first time it is looked at, and its message is a view as
/// a message is.
fn Inbox(comptime msize: u32) type {
    return struct {
        const Self = @This();

        bytes: [msize + seal.overhead]u8 = undefined,
        from: usize = 0,
        have: usize = 0,
        /// The record at `from`, opened and not yet taken: its length, and its message's
        /// length after the record's own length field. Kept as offsets from `from`, so
        /// `space` moving the bytes leaves it right.
        opened: ?struct { record: usize, message: usize } = null,

        fn space(self: *Self) []u8 {
            if (self.from != 0) {
                std.mem.copyForwards(u8, self.bytes[0 .. self.have - self.from], self.bytes[self.from..self.have]);
                self.have -= self.from;
                self.from = 0;
            }
            return self.bytes[self.have..];
        }

        fn arrived(self: *Self, n: usize) void {
            std.debug.assert(self.have + n <= self.bytes.len);
            self.have += n;
        }

        const Whole = union(enum) {
            /// Not a whole message yet.
            none,
            /// A size field that is no message's or record's, or a record that does not open.
            malformed,
            message: []const u8,
        };

        /// The next whole message, not yet taken. With `opener`, what arrives is records: the
        /// next is opened in place once, and its message given each time it is asked for.
        fn whole(self: *Self, opener: ?*seal.Direction) Whole {
            if (self.opened) |o| return .{ .message = self.bytes[self.from + seal.prefix ..][0..o.message] };
            const got = self.bytes[self.from..self.have];
            if (got.len < 4) return .none;
            const direction = opener orelse {
                const size = header.frameSize(got[0..4], msize) catch return .malformed;
                if (got.len < size) return .none;
                return .{ .message = got[0..size] };
            };
            const size = seal.frameSize(got[0..4], msize) catch return .malformed;
            if (got.len < size) return .none;
            const message = direction.open(self.bytes[self.from..][0..size]) catch return .malformed;
            self.opened = .{ .record = size, .message = message.len };
            return .{ .message = message };
        }

        fn take(self: *Self, message: []const u8) void {
            if (self.opened) |o| {
                self.from += o.record;
                self.opened = null;
            } else self.from += message.len;
        }

        fn clear(self: *Self) void {
            self.from = 0;
            self.have = 0;
            self.opened = null;
        }
    };
}

/// One client's side of a connection. `msize` is the most this end asks for and the size
/// of its two buffers.
pub fn Client(comptime capacity: client.Capacity, comptime msize: u32) type {
    comptime std.debug.assert(msize >= constants.ninep.msize_min);
    const Machine = client.Client(withSeal(client.Capacity, capacity));
    return struct {
        const Self = @This();

        pub const Event = union(enum) {
            /// Nothing more until more bytes are sent or arrive.
            none,
            /// The opening made a session: requests may be submitted.
            opened: opening.Session,
            /// A request's result. A stat's text is a view until `space` is next asked for.
            done: struct { token: client.Token, done: client.Done },
            /// The session is over, and every request with it: said once.
            ended: Ended,
        };

        phase: union(enum) {
            /// No socket yet.
            idle,
            opening: opening.Opening,
            session: Machine,
            ended: Ended,
        } = .idle,
        /// The end not yet said through `next`.
        unsaid: bool = false,
        /// What is to be sent: `out[sent_bytes..due]`.
        out: [Machine.outBytes(msize)]u8 = undefined,
        due: usize = 0,
        sent_bytes: usize = 0,
        in: Inbox(msize) = .{},
        /// From the attach on: both directions' keys and counts.
        sealed: ?Sealed = null,

        /// In memory just had: no session, in place, with no buffer touched. Once, before
        /// the first `begin`, which wipes the keys of the session before it; a value made
        /// of its defaults needs none. Never on a link that has had a session: its keys
        /// would be left in the memory.
        pub fn init(self: *Self) void {
            self.phase = .idle;
            self.unsaid = false;
            self.due = 0;
            self.sent_bytes = 0;
            self.in.clear();
            self.sealed = null;
        }

        /// The socket is connected: the opening begins, with what proves this device to the
        /// far one, asking `asked` as the message size, at most the buffers' `msize`. `aname`
        /// and the proof are borrowed until the opening ends.
        pub fn begin(self: *Self, ours: Uid, aname: []const u8, proof: opening.Proof, random: [32]u8, asked: u32) void {
            std.debug.assert(opening.Opening.outBytes(aname.len) + seal.overhead <= self.out.len and asked <= msize);
            self.phase = .{ .opening = .init(ours, asked, aname, proof, random) };
            self.unsaid = false;
            self.due = 0;
            self.sent_bytes = 0;
            self.in.clear();
            self.forgetKeys();
        }

        /// Whether the opening has had its `Tauth` taken and waits for the challenge: the
        /// code a proof points to may be written now, before `next` (`Opening.challenged`).
        pub fn challenged(self: *const Self) bool {
            return switch (self.phase) {
                .opening => |*o| o.challenged(),
                .idle, .session, .ended => false,
            };
        }

        /// A request for the session; `full` or `refused` as the machine says, `full` while
        /// the opening is under way, and `ended` when there is no session to take it.
        pub fn submit(self: *Self, request: client.Request) client.Submit {
            return switch (self.phase) {
                .session => |*machine| machine.submit(request),
                .idle, .opening => .{ .full = .requests },
                .ended => .{ .ended = .closed },
            };
        }

        /// A request is given up: its result never comes, and nothing it borrowed is used.
        pub fn forget(self: *Self, token: client.Token) void {
            switch (self.phase) {
                .session => |*machine| machine.forget(token),
                .idle, .opening, .ended => {},
            }
        }

        /// A request's deadline has passed: it is flushed and the session goes on; asked
        /// again while its flush is unanswered, the far end has stopped answering and the
        /// session ends `late`. During the opening, any token: the opening's deadline passed.
        pub fn late(self: *Self, token: client.Token) void {
            switch (self.phase) {
                .session => |*machine| if (machine.late(token)) |why| self.end(.{ .session = why }),
                .opening => |*o| {
                    o.closed();
                    self.end(.{ .session = .late });
                },
                .idle, .ended => {},
            }
        }

        /// The socket ended or failed.
        pub fn closed(self: *Self) void {
            switch (self.phase) {
                .session => |*machine| machine.closed(),
                .opening => |*o| o.closed(),
                .idle, .ended => return,
            }
            self.end(.{ .session = .closed });
        }

        /// The bytes to send next, or null when none are due. The caller sends from their
        /// start and says how many went.
        pub fn pending(self: *Self) ?[]const u8 {
            if (self.sent_bytes == self.due) {
                self.sent_bytes = 0;
                self.due = 0;
                const sending = switch (self.phase) {
                    // the opening writes at the start of what it is given: the seal's room is
                    // kept before it, as the machine keeps it by its capacity
                    .opening => |*o| o.send(self.out[seal.prefix..]),
                    .session => |*machine| machine.send(&self.out),
                    .idle, .ended => return null,
                };
                switch (sending) {
                    .idle => return null,
                    .ended => |why| {
                        self.end(.{ .session = why });
                        return null;
                    },
                    .message => |m| {
                        // the head is written in `out`; a body that lies elsewhere follows it,
                        // so a sealed message is one record whatever it carries
                        const at = @intFromPtr(m.head.ptr) - @intFromPtr(&self.out);
                        const len = m.head.len + m.body.len;
                        @memcpy(self.out[at + m.head.len ..][0..m.body.len], m.body);
                        if (self.sealed) |*keys| {
                            // sealed as it is made, and a message is made only when the last
                            // is wholly sent: the count follows what crosses
                            const record = keys.out.seal(self.out[at - seal.prefix ..], len) catch {
                                self.end(.{ .session = .malformed });
                                return null;
                            };
                            self.sent_bytes = at - seal.prefix;
                            self.due = self.sent_bytes + record.len;
                        } else {
                            self.sent_bytes = at;
                            self.due = at + len;
                        }
                    },
                }
            }
            return self.out[self.sent_bytes..self.due];
        }

        /// `n` of the bytes `pending` gave were sent.
        pub fn sent(self: *Self, n: usize) void {
            std.debug.assert(self.sent_bytes + n <= self.due);
            self.sent_bytes += n;
        }

        /// Where the next bytes received go. Empty only while whole messages wait to be
        /// taken: take them (`next`) and ask again.
        pub fn space(self: *Self) []u8 {
            return self.in.space();
        }

        /// `n` bytes were received into `space`.
        pub fn arrived(self: *Self, n: usize) void {
            self.in.arrived(n);
        }

        /// What happened: one whole message taken, or the session's end said; `none` when
        /// nothing more can be until bytes go or come.
        pub fn next(self: *Self) Event {
            while (true) {
                if (self.unsaid) {
                    self.unsaid = false;
                    return .{ .ended = self.phase.ended };
                }
                switch (self.phase) {
                    .opening, .session => {},
                    .idle, .ended => return .none,
                }
                const message = switch (self.in.whole(if (self.sealed) |*keys| &keys.in else null)) {
                    .none => return .none,
                    .malformed => {
                        self.end(.{ .session = .malformed });
                        continue;
                    },
                    .message => |m| m,
                };
                self.in.take(message);
                const event = self.give(message);
                if (event != .none) return event;
            }
        }

        /// One whole message handed to the machine of the phase.
        fn give(self: *Self, message: []const u8) Event {
            switch (self.phase) {
                .opening => |*o| switch (o.receive(message)) {
                    .more => {
                        // the confirmation has checked: everything after it is sealed, the
                        // attach first. The opening is still the phase; its keys are the event
                        if (self.sealed == null) if (o.sealing()) |keys| {
                            self.sealed = .{ .out = .init(keys.to_server), .in = .init(keys.to_client) };
                        };
                        return .none;
                    },
                    .session => |session| {
                        self.phase = .{ .session = .init(session.msize) };
                        return .{ .opened = session };
                    },
                    .failed => |why| {
                        self.phase = .{ .ended = .{ .opening = why } };
                        self.forgetKeys();
                        return .{ .ended = .{ .opening = why } };
                    },
                },
                .session => |*machine| switch (machine.receive(message)) {
                    .none => return .none,
                    .done => |d| return .{ .done = .{ .token = d.token, .done = d.done } },
                    .ended => |why| {
                        self.phase = .{ .ended = .{ .session = why } };
                        self.forgetKeys();
                        return .{ .ended = .{ .session = why } };
                    },
                },
                .idle, .ended => return .none,
            }
        }

        /// The session is over, to be said by the next `next`.
        fn end(self: *Self, why: Ended) void {
            if (self.phase == .ended) return;
            self.phase = .{ .ended = why };
            self.unsaid = true;
            self.forgetKeys();
        }

        fn forgetKeys(self: *Self) void {
            if (self.sealed) |*keys| keys.wipe();
            self.sealed = null;
        }
    };
}

/// One server's side of a connection, over the tree `Host` serves. It holds as many
/// requests as the machine does (`capacity.pending`), each with a buffer for its request
/// and one for its reply, so a host may answer any of them later and in any order; `msize`
/// is the most this end offers and the size of each buffer.
///
/// Nothing is queued or grown. While a reply is being sent and no buffers are free, what
/// arrives waits in the socket. While every request is held for the host, the next message
/// is answered from a small buffer kept for that: a flush, a clunk or a version is done,
/// which is how a held request is let go, and anything else is refused `busy`, as the
/// machine refuses what its table has no room for. A client that keeps no more requests
/// outstanding than `capacity.pending` never meets that refusal.
pub fn Server(comptime Host: type, comptime capacity: server.Capacity, comptime msize: u32) type {
    comptime std.debug.assert(msize >= constants.ninep.msize_min);
    comptime std.debug.assert(capacity.pending >= 1);
    const sealed_capacity = withSeal(server.Capacity, capacity);
    const Machine = server.Server(Host, sealed_capacity);
    const held: usize = capacity.pending;
    // a reply to what is never held: an `Rflush`, an `Rclunk`, an `Rversion`, a refusal, a
    // record of pairing's
    const small_bytes = @as(usize, sealed_capacity.prefix) + 128 + sealed_capacity.suffix;
    return struct {
        const Self = @This();

        pub const Done = server.Done(Host.Node);

        const Slot = struct {
            state: enum {
                free,
                /// The host answers later: `token` names it.
                pending,
                /// Its reply waits to be sent, or is being: `len` bytes from `at` of its
                /// reply buffer.
                ready,
            } = .free,
            token: server.Token = .{ .slot = 0, .generation = 0 },
            at: usize = 0,
            len: usize = 0,
        };
        /// The slot answered from the small buffer.
        const spare = held;

        machine: Machine,
        in: Inbox(msize),
        slots: [held + 1]Slot,
        requests: [held][msize]u8,
        replies: [held][Machine.outBytes(msize)]u8,
        small_reply: [small_bytes]u8,
        /// The slots whose replies are ready, in the order they became so.
        order: [held + 1]u16,
        first: usize,
        count: usize,
        /// Bytes sent of the first ready reply.
        sent_bytes: usize,
        dropped: bool,
        /// From the message after the confirmation's read on: both directions' keys.
        sealed: ?Sealed,

        /// For a connection accepted: everything cleared, in place, with no buffer touched.
        /// The value is large (two buffers a request held); it is made where it stays.
        pub fn init(self: *Self) void {
            self.machine = .init(msize);
            self.in.clear();
            for (&self.slots) |*slot| slot.* = .{};
            self.first = 0;
            self.count = 0;
            self.sent_bytes = 0;
            self.dropped = false;
            self.sealed = null;
        }

        /// Where the next bytes received go. Empty while a whole message waits for a
        /// buffer: no receive is asked for until `sent` or `complete` has freed one and
        /// `step` has taken the message.
        pub fn space(self: *Self) []u8 {
            return self.in.space();
        }

        /// `n` bytes were received into `space`.
        pub fn arrived(self: *Self, n: usize) void {
            self.in.arrived(n);
        }

        /// The next whole message that has arrived, not yet handed to the machine: a view,
        /// for a caller that says what a connection does. Null when none is whole. Under the
        /// seal it is the opened message, never the record: its record is opened in place
        /// here if `step` has not yet.
        pub fn peek(self: *Self) ?[]const u8 {
            return switch (self.in.whole(self.opener())) {
                .message => |m| m,
                .none, .malformed => null,
            };
        }

        pub const Step = enum {
            /// Nothing more until bytes come, a reply is sent or the host completes.
            idle,
            /// One message was handed to the machine: ask again, there may be another.
            answered,
            /// The connection is over: close the socket. Every fid was clunked and every
            /// request the host held forgotten.
            drop,
        };

        /// The next whole message that has arrived, if it has a buffer to be answered in,
        /// is handed to the machine: answered at once, or held for the host. One message a
        /// call, so a host sets what it needs fresh for each (the time, random bytes);
        /// asked again while it says `answered`. Called after bytes arrive, after a reply
        /// is sent and after the host completes a request.
        pub fn step(self: *Self, host: *Host) Step {
            if (self.dropped) return .drop;
            const message = switch (self.in.whole(self.opener())) {
                .none => return .idle,
                .malformed => {
                    self.closed(host);
                    return .drop;
                },
                .message => |m| m,
            };
            // a version once sealed would reset what the keys belong to: the client opens a
            // new connection instead
            if (self.sealed != null and message.len > 4 and message[4] == @backingInt(p.Type.tversion)) {
                self.closed(host);
                return .drop;
            }
            const outcome, const index = if (self.free()) |i| full: {
                // the request stays where a host that answers later can still read it
                const request = self.requests[i][0..message.len];
                @memcpy(request, message);
                break :full .{ self.machine.answer(host, request, &self.replies[i]), i };
            } else all_held: {
                // a reply on its way out frees its buffers with nobody's help
                if (self.slots[spare].state != .free) return .idle;
                for (self.slots[0..held]) |slot| {
                    if (slot.state == .ready) return .idle;
                }
                // every request is the host's: the machine's table is as full, so it
                // holds nothing more and answers this at once, from where it lies
                break :all_held .{ self.machine.answer(host, message, &self.small_reply), spare };
            };
            self.in.take(message);
            switch (outcome) {
                .reply => |bytes| self.ready(host, index, bytes),
                .pending => |token| {
                    std.debug.assert(index != spare);
                    self.slots[index].state = .pending;
                    self.slots[index].token = token;
                },
                .drop => self.closed(host),
            }
            // the confirmation's read was answered just now, in the clear: everything after
            // it is sealed. One message a step, so the change falls between two messages
            if (!self.dropped and self.sealed == null) if (self.machine.sealing()) |keys| {
                self.sealed = .{ .out = .init(keys.to_client), .in = .init(keys.to_server) };
            };
            self.reap();
            return if (self.dropped) .drop else .answered;
        }

        /// The host's answer to a request it held. A read's bytes are where the host was
        /// told to put them. Nothing happens for a request since flushed, clunked or reset.
        pub fn complete(self: *Self, host: *Host, token: server.Token, done: Done) void {
            if (self.dropped) return;
            const index = for (self.slots[0..held], 0..) |slot, i| {
                if (slot.state == .pending and slot.token.slot == token.slot and slot.token.generation == token.generation) break i;
            } else return;
            if (self.machine.complete(host, token, done, &self.replies[index])) |bytes| self.ready(host, index, bytes) else self.slots[index].state = .free;
            // a removal clunks its fid, and what else was pending on it is forgotten
            self.reap();
        }

        /// The bytes to send next, or null when no reply is ready.
        pub fn pending(self: *Self) ?[]const u8 {
            if (self.dropped or self.count == 0) return null;
            const index = self.order[self.first];
            const slot = self.slots[index];
            return self.outOf(index)[slot.at..][self.sent_bytes..slot.len];
        }

        /// `n` of the bytes `pending` gave were sent.
        pub fn sent(self: *Self, n: usize) void {
            std.debug.assert(self.count != 0);
            const slot = &self.slots[self.order[self.first]];
            std.debug.assert(self.sent_bytes + n <= slot.len);
            self.sent_bytes += n;
            if (self.sent_bytes != slot.len) return;
            slot.state = .free;
            self.sent_bytes = 0;
            self.first = (self.first + 1) % self.order.len;
            self.count -= 1;
        }

        /// The socket ended or failed, or the far end sent what is no 9P: every request the
        /// host held is forgotten and every fid clunked. Nothing more is sent or taken.
        pub fn closed(self: *Self, host: *Host) void {
            if (self.dropped) return;
            self.machine.reset(host);
            for (&self.slots) |*slot| slot.state = .free;
            self.count = 0;
            self.dropped = true;
            if (self.sealed) |*keys| keys.wipe();
            self.sealed = null;
        }

        /// Requests the host holds, for whoever sizes a wait or says what a connection does.
        pub fn waiting(self: *const Self) usize {
            var n: usize = 0;
            for (self.slots[0..held]) |slot| n += @intFromBool(slot.state == .pending);
            return n;
        }

        fn free(self: *const Self) ?usize {
            for (self.slots[0..held], 0..) |slot, i| if (slot.state == .free) return i;
            return null;
        }

        fn outOf(self: *Self, index: usize) []u8 {
            return if (index == spare) &self.small_reply else &self.replies[index];
        }

        fn opener(self: *Self) ?*seal.Direction {
            return if (self.sealed) |*keys| &keys.in else null;
        }

        /// A reply queued to be sent, sealed as it is queued: replies are sent in the order
        /// they are queued, so the count follows what crosses.
        fn ready(self: *Self, host: *Host, index: usize, bytes: []const u8) void {
            var at = @intFromPtr(bytes.ptr) - @intFromPtr(self.outOf(index).ptr);
            var len = bytes.len;
            if (self.sealed) |*keys| {
                const record = keys.out.seal(self.outOf(index)[at - seal.prefix ..], len) catch {
                    self.closed(host);
                    return;
                };
                at -= seal.prefix;
                len = record.len;
            }
            self.slots[index] = .{
                .state = .ready,
                .at = at,
                .len = len,
            };
            self.order[(self.first + self.count) % self.order.len] = @intCast(index);
            self.count += 1;
        }

        /// A slot whose request the machine no longer holds (flushed, its fid clunked, the
        /// version asked again) is free: no reply is ever sent for it.
        fn reap(self: *Self) void {
            for (self.slots[0..held]) |*slot| {
                if (slot.state == .pending and !self.machine.holds(slot.token)) slot.state = .free;
            }
        }
    };
}

// ---- tests: the two links joined by a socket that carries a few bytes at a time

const testing = std.testing;
const cpace = @import("pairing.zig");
const Refusal = @import("../refusal.zig").Refusal;

const our_uid: Uid = .from(0x5555_6666_7777_8888);
const their_uid: Uid = .from(0x1111_2222_3333_4444);
const small = 64 * 1024;

/// The far end's tree: a root (0) holding `tone.wav` (1), 100,000 bytes that say their own
/// place, and `slow.wav` (2), the same bytes, each of whose reads the host answers later.
const Far = struct {
    pub const Node = u32;

    const length = 100_000;
    const Held = struct { token: server.Token, offset: u64, into: []u8 };

    shown: ?cpace.Shown = null,
    /// A code is shown when a `Tauth` finds none, as a device in development does.
    shows_at_auth: bool = false,
    kept: ?cpace.Key = null,
    held: [4]?Held = @splat(null),
    forgets: u32 = 0,
    clunks: u32 = 0,
    /// Writes taken: their count, their bytes, and whether every byte was the one its
    /// offset says (`byteAt`).
    writes: u32 = 0,
    written: u64 = 0,
    written_right: bool = true,

    fn byteAt(at: u64) u8 {
        return @truncate(at *% 7 +% at / 251);
    }

    fn qid(node: Node) p.Qid {
        return .{ .type = if (node == 0) p.qid_type.dir else p.qid_type.file, .version = 3, .path = node };
    }

    fn fill(offset: u64, into: []u8) u32 {
        if (offset >= length) return 0;
        const n: usize = @intCast(@min(into.len, length - offset));
        for (into[0..n], 0..) |*b, i| b.* = byteAt(offset + i);
        return @intCast(n);
    }

    pub fn attach(_: *Far, _: []const u8, _: server.Peer, _: server.Token) server.Answer(server.Attached(Node)) {
        return .{ .done = .{ .node = 0, .qid = qid(0) } };
    }

    pub fn walk(_: *Far, _: Node, from: Node, names: []const []const u8, qids: *[p.max_walk_names]p.Qid, _: server.Token) server.Answer(server.Walked(Node)) {
        if (names.len == 0) return .{ .done = .{ .count = 0, .node = from } };
        if (from != 0 or names.len != 1) return .{ .refused = .no_such_file };
        const node: Node = if (std.mem.eql(u8, names[0], "tone.wav")) 1 else if (std.mem.eql(u8, names[0], "slow.wav")) 2 else return .{ .refused = .no_such_file };
        qids[0] = qid(node);
        return .{ .done = .{ .count = 1, .node = node } };
    }

    pub fn stat(_: *Far, node: Node, _: []u8, _: server.Token) server.Answer(p.Stat) {
        return .{ .done = .{ .type = 0, .dev = 0, .qid = qid(node), .mode = 0o444, .atime = 0, .mtime = 0, .length = if (node == 0) 0 else length, .name = "", .uid = "", .gid = "", .muid = "" } };
    }

    pub fn open(_: *Far, node: Node, _: u8, _: server.Token) server.Answer(server.Opened(Node)) {
        return .{ .done = .{ .node = node, .qid = qid(node), .iounit = 0 } };
    }

    pub fn create(_: *Far, _: Node, _: []const u8, _: u32, _: u8, _: server.Token) server.Answer(server.Opened(Node)) {
        return .{ .refused = .read_only };
    }

    pub fn read(self: *Far, node: Node, offset: u64, into: []u8, token: server.Token) server.Answer(u32) {
        if (node != 2) return .{ .done = fill(offset, into) };
        for (&self.held) |*h| if (h.* == null) {
            h.* = .{ .token = token, .offset = offset, .into = into };
            return .pending;
        };
        return .{ .refused = .busy };
    }

    pub fn write(self: *Far, _: Node, offset: u64, bytes: []const u8, _: server.Token) server.Answer(u32) {
        self.writes += 1;
        self.written += bytes.len;
        for (bytes, 0..) |b, i| if (b != byteAt(offset + i)) {
            self.written_right = false;
        };
        return .{ .done = @intCast(bytes.len) };
    }

    pub fn remove(_: *Far, _: Node, _: server.Token) server.Answer(void) {
        return .{ .refused = .read_only };
    }

    pub fn wstat(_: *Far, _: Node, _: p.Stat, _: server.Token) server.Answer(void) {
        return .{ .refused = .read_only };
    }

    pub fn clunk(self: *Far, _: Node) void {
        self.clunks += 1;
    }

    pub fn forget(self: *Far, token: server.Token) void {
        self.forgets += 1;
        for (&self.held) |*h| if (h.*) |held| {
            if (held.token.slot == token.slot and held.token.generation == token.generation) h.* = null;
        };
    }

    pub fn pairing(self: *Far, _: Uid) server.Pairing {
        if (self.shows_at_auth and self.shown == null) self.shown = cpace.Shown.issue(123_456, .from(1_000_000_000));
        return .{ .server = their_uid, .shown = self.shown, .session = self.kept, .now = .from(1_000_000_000), .random = @splat(0x5A) };
    }

    pub fn judged(self: *Far, j: server.Judged) bool {
        const shown = if (self.shown) |*s| s else return false;
        if (!j.applyTo(shown)) return false;
        self.kept = j.session.?.*;
        return true;
    }
};

const TestClient = Client(.{ .files = 3, .requests = 4 }, small);

/// A test's two ends; the far end holds `far_pending` requests for its host.
fn RigOf(comptime far_pending: u16) type {
    return struct {
        const Self = @This();
        const TestServer = Server(Far, .{ .fids = 8, .pending = far_pending }, small);

        tree: Far = .{},
        far: TestServer = undefined,
        near: TestClient = undefined,
        /// The most bytes a send or a receive moves.
        piece: usize,
        events: [16]TestClient.Event = undefined,
        count: usize = 0,
        dropped: bool = false,

        fn make(piece: usize) !*Self {
            const rig = try testing.allocator.create(Self);
            rig.* = .{ .piece = piece };
            // both ends in memory that held something else, odd so that an optional left as
            // it was reads as present: `init` sets all either reads
            @memset(std.mem.asBytes(&rig.near), 0xAB);
            @memset(std.mem.asBytes(&rig.far), 0xAB);
            rig.near.init();
            rig.far.init();
            return rig;
        }

        fn destroy(self: *Self) void {
            testing.allocator.destroy(self);
        }

        /// Bytes go each way, a piece at a time, until neither end has more to do.
        fn run(self: *Self) void {
            var moved = true;
            while (moved) {
                moved = false;
                if (self.near.pending()) |bytes| {
                    const into = self.far.space();
                    const n = @min(bytes.len, self.piece, into.len);
                    @memcpy(into[0..n], bytes[0..n]);
                    self.far.arrived(n);
                    self.near.sent(n);
                    moved = moved or n != 0;
                }
                if (self.far.step(&self.tree) == .drop and !self.dropped) {
                    self.dropped = true;
                    self.near.closed();
                }
                if (self.far.pending()) |bytes| {
                    const into = self.near.space();
                    const n = @min(bytes.len, self.piece, into.len);
                    @memcpy(into[0..n], bytes[0..n]);
                    self.near.arrived(n);
                    self.far.sent(n);
                    moved = moved or n != 0;
                }
                while (true) {
                    const event = self.near.next();
                    if (event == .none) break;
                    self.events[self.count] = event;
                    self.count += 1;
                    moved = true;
                }
            }
        }

        /// The one thing the client said since the last look.
        fn said(self: *Self) !TestClient.Event {
            try testing.expectEqual(@as(usize, 1), self.count);
            self.count = 0;
            return self.events[0];
        }

        fn open(self: *Self) !void {
            self.tree.shown = cpace.Shown.issue(123_456, .from(1_000_000_000));
            self.near.begin(our_uid, "", .{ .code = "123456" }, @splat(0x22), small);
            self.run();
            const session = (try self.said()).opened;
            try testing.expectEqual(their_uid, session.server);
            try testing.expectEqual(@as(u32, small), session.msize);
        }

        fn file(self: *Self, path: []const u8) !client.File {
            try testing.expect(self.near.submit(.{ .open = .{ .path = path, .access = .read } }) == .token);
            self.run();
            return (try self.said()).done.done.opened.file;
        }

        /// The far end's host answers the read it holds as `held[which]`.
        fn answer(self: *Self, which: usize) void {
            const held = self.tree.held[which].?;
            self.tree.held[which] = null;
            self.far.complete(&self.tree, held.token, .{ .read = Far.fill(held.offset, held.into) });
        }
    };
}

/// A far end that holds as many requests as the client keeps outstanding.
const Rig = RigOf(4);

test "init in memory that held something else leaves a client with no session, no keys, nothing to send and nothing received" {
    const rig = try Rig.make(small);
    defer rig.destroy();
    try testing.expect(rig.near.phase == .idle);
    try testing.expect(rig.near.sealed == null);
    try testing.expect(!rig.near.unsaid);
    try testing.expectEqual([2]usize{ 0, 0 }, .{ rig.near.due, rig.near.sent_bytes });
    try testing.expectEqual([2]usize{ 0, 0 }, .{ rig.near.in.from, rig.near.in.have });
    try testing.expect(rig.near.in.opened == null);
}

test "a session opened by the code shown and a file read whole, over a socket that gives a few bytes at a time" {
    for ([_]usize{ 7, 1500, small }) |piece| {
        const rig = try Rig.make(piece);
        defer rig.destroy();
        try rig.open();
        const opened = try rig.file("tone.wav");
        // more than a message's worth: asked on across messages by the machine
        const into = try testing.allocator.alloc(u8, Far.length);
        defer testing.allocator.free(into);
        const read = rig.near.submit(.{ .read = .{ .file = opened, .offset = 0, .into = into } }).token;
        rig.run();
        const done = (try rig.said()).done;
        try testing.expectEqual(read, done.token);
        try testing.expectEqual(@as(u32, Far.length), done.done.read);
        for (into, 0..) |b, i| if (b != Far.byteAt(i)) return error.TestUnexpectedResult;
        try testing.expect(rig.near.submit(.{ .close = opened }) == .token);
        rig.run();
        try testing.expect((try rig.said()).done.done == .ok);
        try testing.expectEqual(@as(u32, 1), rig.tree.clunks);
    }
}

test "requests the host holds do not hold the connection: one asked later is answered first, and the held are answered in the order the host finishes" {
    const rig = try Rig.make(1500);
    defer rig.destroy();
    try rig.open();
    const slow = try rig.file("slow.wav");
    const tone = try rig.file("tone.wav");
    var a: [16]u8 = undefined;
    var b: [16]u8 = undefined;
    var c: [16]u8 = undefined;
    const first = rig.near.submit(.{ .read_once = .{ .file = slow, .offset = 0, .into = &a } }).token;
    const second = rig.near.submit(.{ .read_once = .{ .file = slow, .offset = 1000, .into = &b } }).token;
    const quick = rig.near.submit(.{ .read_once = .{ .file = tone, .offset = 2000, .into = &c } }).token;
    rig.run();
    // the two the host holds are held; the one asked after them is answered
    try testing.expectEqual(@as(usize, 2), rig.far.waiting());
    const answered = (try rig.said()).done;
    try testing.expectEqual(quick, answered.token);
    try testing.expectEqual(@as(u32, 16), answered.done.read);
    try testing.expectEqual(Far.byteAt(2000), c[0]);
    // the host finishes the second it took before the first
    rig.answer(1);
    rig.run();
    try testing.expectEqual(second, (try rig.said()).done.token);
    try testing.expectEqual(Far.byteAt(1000), b[0]);
    rig.answer(0);
    rig.run();
    try testing.expectEqual(first, (try rig.said()).done.token);
    try testing.expectEqual(Far.byteAt(0), a[0]);
    try testing.expectEqual(@as(usize, 0), rig.far.waiting());
}

test "with every request held by the host, a flush still gets through and frees one; nothing is lost" {
    const rig = try Rig.make(small);
    defer rig.destroy();
    try rig.open();
    const slow = try rig.file("slow.wav");
    var into: [4][8]u8 = undefined;
    var tokens: [4]client.Token = undefined;
    for (&tokens, 0..) |*t, i| t.* = rig.near.submit(.{ .read_once = .{ .file = slow, .offset = i, .into = &into[i] } }).token;
    rig.run();
    try testing.expectEqual(@as(usize, 4), rig.far.waiting());
    // the client gives one up: its flush is answered from the small buffer, the host is
    // told, and the request's buffers are free again
    rig.near.forget(tokens[3]);
    rig.run();
    try testing.expectEqual(@as(u32, 1), rig.tree.forgets);
    try testing.expectEqual(@as(usize, 3), rig.far.waiting());
    try testing.expectEqual(@as(usize, 0), rig.count);
    // so the next request is taken and answered while the three are still held
    const tone = try rig.file("tone.wav");
    _ = tone;
    for (0..3) |i| rig.answer(i);
    rig.run();
    try testing.expectEqual(@as(usize, 3), rig.count);
    for (rig.events[0..3], tokens[0..3], 0..) |event, token, i| {
        try testing.expectEqual(token, event.done.token);
        try testing.expectEqual(Far.byteAt(i), into[i][0]);
    }
}

test "a far end that holds fewer requests than the client keeps outstanding refuses the rest busy, and goes on" {
    const Tight = RigOf(2);
    const rig = try Tight.make(small);
    defer rig.destroy();
    try rig.open();
    const slow = try rig.file("slow.wav");
    const tone = try rig.file("tone.wav");
    var into: [4][8]u8 = undefined;
    var tokens: [4]client.Token = undefined;
    for (0..3) |i| tokens[i] = rig.near.submit(.{ .read_once = .{ .file = slow, .offset = i, .into = &into[i] } }).token;
    tokens[3] = rig.near.submit(.{ .read_once = .{ .file = tone, .offset = 3, .into = &into[3] } }).token;
    rig.run();
    try testing.expectEqual(@as(usize, 2), rig.far.waiting());
    try testing.expectEqual(@as(usize, 2), rig.count);
    for (rig.events[0..2], tokens[2..4]) |event, token| {
        try testing.expectEqual(token, event.done.token);
        try testing.expectEqual(client.Done{ .refused = .busy }, event.done.done);
    }
    rig.count = 0;
    rig.answer(0);
    rig.answer(1);
    rig.run();
    try testing.expectEqual(@as(usize, 2), rig.count);
    rig.count = 0;
    // with room again, the read refused is asked again and answered
    const again = rig.near.submit(.{ .read_once = .{ .file = tone, .offset = 3, .into = &into[3] } }).token;
    rig.run();
    try testing.expectEqual(again, (try rig.said()).done.token);
    try testing.expectEqual(Far.byteAt(3), into[3][0]);
}

test "a request given up frees what held it at the far end, and its late answer is nothing; the socket's end forgets the rest" {
    const rig = try Rig.make(1500);
    defer rig.destroy();
    try rig.open();
    const slow = try rig.file("slow.wav");
    var into: [8]u8 = @splat('.');
    const given_up = rig.near.submit(.{ .read_once = .{ .file = slow, .offset = 0, .into = &into } }).token;
    rig.run();
    const held = rig.tree.held[0].?;
    rig.near.forget(given_up);
    rig.run();
    try testing.expectEqual(@as(u32, 1), rig.tree.forgets);
    try testing.expectEqual(@as(usize, 0), rig.far.waiting());
    // the host finishes it all the same: nothing is sent, nothing is written
    rig.far.complete(&rig.tree, held.token, .{ .read = 4 });
    rig.run();
    try testing.expectEqual(@as(usize, 0), rig.count);
    try testing.expectEqualStrings("........", &into);

    _ = rig.near.submit(.{ .read_once = .{ .file = slow, .offset = 0, .into = &into } });
    rig.run();
    try testing.expectEqual(@as(usize, 1), rig.far.waiting());
    rig.far.closed(&rig.tree);
    try testing.expectEqual(@as(u32, 2), rig.tree.forgets);
    try testing.expectEqual(@as(usize, 0), rig.far.waiting());
    try testing.expectEqual(Rig.TestServer.Step.drop, rig.far.step(&rig.tree));
    try testing.expectEqual(@as(?[]const u8, null), rig.far.pending());
}

test "bytes that are no message end either side; the client says its end once; the wrong code ends the opening" {
    const rig = try Rig.make(1500);
    defer rig.destroy();
    try rig.open();
    // a size field under a header's length, at the server
    @memcpy(rig.far.space()[0..4], &[_]u8{ 2, 0, 0, 0 });
    rig.far.arrived(4);
    try testing.expectEqual(Rig.TestServer.Step.drop, rig.far.step(&rig.tree));
    // and at the client
    @memcpy(rig.near.space()[0..4], &[_]u8{ 2, 0, 0, 0 });
    rig.near.arrived(4);
    try testing.expectEqual(TestClient.Event{ .ended = .{ .session = .malformed } }, rig.near.next());
    try testing.expectEqual(TestClient.Event.none, rig.near.next());
    try testing.expect(rig.near.submit(.{ .open = .{ .path = "tone.wav", .access = .read } }) == .ended);
    try testing.expectEqual(@as(?[]const u8, null), rig.near.pending());

    const wrong = try Rig.make(1500);
    defer wrong.destroy();
    wrong.tree.shown = cpace.Shown.issue(123_456, .from(1_000_000_000));
    wrong.near.begin(our_uid, "", .{ .code = "654321" }, @splat(0x22), small);
    wrong.run();
    try testing.expectEqual(Ended{ .opening = .{ .refused = .not_paired } }, (try wrong.said()).ended);
}

test "a code shown only at the Tauth is written into the proof once the opening says it is challenged" {
    const rig = try Rig.make(small);
    defer rig.destroy();
    rig.tree.shows_at_auth = true;
    var typed: [6]u8 = "000000".*;
    rig.near.begin(our_uid, "", .{ .code = &typed }, @splat(0x22), small);
    try testing.expect(!rig.near.challenged());
    // the version and the Tauth, a message at a time, until the challenge is the next to come
    while (!rig.near.challenged()) {
        const bytes = rig.near.pending().?;
        @memcpy(rig.far.space()[0..bytes.len], bytes);
        rig.far.arrived(bytes.len);
        rig.near.sent(bytes.len);
        try testing.expectEqual(Rig.TestServer.Step.answered, rig.far.step(&rig.tree));
        const reply = rig.far.pending().?;
        @memcpy(rig.near.space()[0..reply.len], reply);
        rig.near.arrived(reply.len);
        rig.far.sent(reply.len);
        try testing.expectEqual(TestClient.Event.none, rig.near.next());
    }
    // the far end showed its code at the Tauth, and a person types it now
    try testing.expect(rig.tree.shown != null);
    typed = "123456".*;
    rig.run();
    try testing.expect((try rig.said()) == .opened);
}

test "a request past its deadline is flushed and the session goes on; late again with its flush unanswered, the session ends" {
    const rig = try Rig.make(1500);
    defer rig.destroy();
    try rig.open();
    const tone = try rig.file("tone.wav");
    var page: [512]u8 = undefined;
    const asked = rig.near.submit(.{ .read = .{ .file = tone, .offset = 0, .into = &page } }).token;
    // sent, and the far end never given it: no reply will come
    rig.near.sent(rig.near.pending().?.len);
    rig.near.late(asked);
    try testing.expectEqual(TestClient.Event.none, rig.near.next());
    rig.near.late(asked);
    try testing.expectEqual(TestClient.Event{ .ended = .{ .session = .late } }, rig.near.next());
}

test "after the confirmation every message crosses sealed, under the session's keys, the count following each direction" {
    const rig = try Rig.make(small);
    defer rig.destroy();
    try rig.open();
    // both ends keyed alike: the attach and the auth fid's clunk went sealed, two records
    // each way
    const keys = rig.far.machine.sealing().?;
    try testing.expectEqual(@as(u64, 2), rig.near.sealed.?.out.count);
    try testing.expectEqual(@as(u64, 2), rig.far.sealed.?.in.count);
    try testing.expectEqual(@as(u64, 2), rig.far.sealed.?.out.count);
    try testing.expectEqual(@as(u64, 2), rig.near.sealed.?.in.count);

    try testing.expect(rig.near.submit(.{ .open = .{ .path = "tone.wav", .access = .read } }) == .token);
    const bytes = rig.near.pending().?;
    // not a 9P message: its first four bytes are the record's length, the message's and the tag's
    try testing.expectEqual(@as(usize, std.mem.readInt(u32, bytes[0..4], .little)) + 4, bytes.len);
    try testing.expectError(error.Malformed, @import("codec.zig").decode(bytes, small));
    // it opens only under the client's key at the next count, to the walk the open began with
    var wrong: [256]u8 = undefined;
    @memcpy(wrong[0..bytes.len], bytes);
    var other: seal.Direction = .{ .key = keys.to_server, .count = 3 };
    try testing.expectError(error.Forged, other.open(wrong[0..bytes.len]));
    // a failed open loses what the record held, so the right one opens a copy of its own
    var copy: [256]u8 = undefined;
    @memcpy(copy[0..bytes.len], bytes);
    var opener: seal.Direction = .{ .key = keys.to_server, .count = 2 };
    const message = try opener.open(copy[0..bytes.len]);
    try testing.expect((try @import("codec.zig").decode(message, small)).message == .twalk);
    // the far end's peek gives the opened message, not the record
    @memcpy(rig.far.space()[0..bytes.len], bytes);
    rig.far.arrived(bytes.len);
    rig.near.sent(bytes.len);
    try testing.expect((try @import("codec.zig").decode(rig.far.peek().?, small)).message == .twalk);
    rig.run();
    try testing.expect((try rig.said()).done.done == .opened);
}

test "a sealed record changed on the way ends the connection, at either end" {
    // to the server
    {
        const rig = try Rig.make(small);
        defer rig.destroy();
        try rig.open();
        try testing.expect(rig.near.submit(.{ .open = .{ .path = "tone.wav", .access = .read } }) == .token);
        const bytes = rig.near.pending().?;
        const into = rig.far.space();
        @memcpy(into[0..bytes.len], bytes);
        into[9] ^= 0x01;
        rig.far.arrived(bytes.len);
        try testing.expectEqual(Rig.TestServer.Step.drop, rig.far.step(&rig.tree));
    }
    // to the client
    {
        const rig = try Rig.make(small);
        defer rig.destroy();
        try rig.open();
        try testing.expect(rig.near.submit(.{ .open = .{ .path = "tone.wav", .access = .read } }) == .token);
        const bytes = rig.near.pending().?;
        @memcpy(rig.far.space()[0..bytes.len], bytes);
        rig.far.arrived(bytes.len);
        rig.near.sent(bytes.len);
        try testing.expectEqual(Rig.TestServer.Step.answered, rig.far.step(&rig.tree));
        const reply = rig.far.pending().?;
        const into = rig.near.space();
        @memcpy(into[0..reply.len], reply);
        into[reply.len - 1] ^= 0x80;
        rig.near.arrived(reply.len);
        try testing.expectEqual(TestClient.Event{ .ended = .{ .session = .malformed } }, rig.near.next());
    }
}

test "a message in the clear after the confirmation, and a version sealed, end the connection" {
    const codec = @import("codec.zig");
    {
        const rig = try Rig.make(small);
        defer rig.destroy();
        try rig.open();
        var clear: [64]u8 = undefined;
        const bytes = try codec.encode(&clear, small, 1, .{ .tclunk = .{ .fid = 0 } });
        @memcpy(rig.far.space()[0..bytes.len], bytes);
        rig.far.arrived(bytes.len);
        try testing.expectEqual(Rig.TestServer.Step.drop, rig.far.step(&rig.tree));
    }
    {
        const rig = try Rig.make(small);
        defer rig.destroy();
        try rig.open();
        // a version, sealed as the client would seal its next message
        var record: [64]u8 = undefined;
        const message = try codec.encode(record[seal.prefix..], small, p.no_tag, .{ .tversion = .{ .msize = small, .version = "9P2000" } });
        var sealer: seal.Direction = .{ .key = rig.far.machine.sealing().?.to_server, .count = rig.near.sealed.?.out.count };
        const sealed = try sealer.seal(&record, message.len);
        @memcpy(rig.far.space()[0..sealed.len], sealed);
        rig.far.arrived(sealed.len);
        try testing.expectEqual(Rig.TestServer.Step.drop, rig.far.step(&rig.tree));
    }
}

test "a session opened by a kept key is sealed too, and its keys are not the pairing's" {
    const rig = try Rig.make(1500);
    defer rig.destroy();
    try rig.open();
    const paired = rig.far.machine.sealing().?;
    const key = rig.tree.kept.?;
    // a new connection: the far end keeps its key for this client and shows no code
    rig.far.closed(&rig.tree);
    rig.far.init();
    rig.dropped = false;
    rig.tree.shown = null;
    rig.near.begin(our_uid, "", .{ .session = &key }, @splat(0x23), small);
    rig.run();
    try testing.expect((try rig.said()) == .opened);
    const resumed = rig.far.machine.sealing().?;
    try testing.expect(!std.mem.eql(u8, &paired.to_server, &resumed.to_server));
    const tone = try rig.file("tone.wav");
    var page: [24_576]u8 = undefined;
    try testing.expect(rig.near.submit(.{ .read = .{ .file = tone, .offset = 0, .into = &page } }) == .token);
    rig.run();
    try testing.expectEqual(@as(u32, page.len), (try rig.said()).done.done.read);
    for (page, 0..) |b, i| if (b != Far.byteAt(i)) return error.TestUnexpectedResult;
}

test "a write as large as a message, and one larger, crosses sealed, a few bytes at a time" {
    for ([_]usize{ 1500, small }) |piece| {
        const rig = try Rig.make(piece);
        defer rig.destroy();
        try rig.open();
        try testing.expect(rig.near.submit(.{ .open = .{ .path = "tone.wav", .access = .write } }) == .token);
        rig.run();
        const file = (try rig.said()).done.done.opened.file;
        // the most one Twrite carries: its message is exactly the agreed size, its record 20 more
        const most = header.maxWrite(small);
        const bytes = try testing.allocator.alloc(u8, most + 1);
        defer testing.allocator.free(bytes);
        for (bytes, 0..) |*b, i| b.* = Far.byteAt(i);
        try testing.expect(rig.near.submit(.{ .write = .{ .file = file, .offset = 0, .bytes = bytes[0..most] } }) == .token);
        rig.run();
        try testing.expectEqual(client.Done{ .wrote = most }, (try rig.said()).done.done);
        try testing.expectEqual(@as(u32, 1), rig.tree.writes);
        // one byte more: two messages, one after the other
        try testing.expect(rig.near.submit(.{ .write = .{ .file = file, .offset = 0, .bytes = bytes } }) == .token);
        rig.run();
        try testing.expectEqual(client.Done{ .wrote = most + 1 }, (try rig.said()).done.done);
        try testing.expectEqual(@as(u32, 3), rig.tree.writes);
        try testing.expectEqual(@as(u64, 2 * most + 1), rig.tree.written);
        try testing.expect(rig.tree.written_right);
    }
}
