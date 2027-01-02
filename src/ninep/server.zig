//! One connection of a 9P server: whole messages in, replies out, the same machine on the
//! deck and on the desktop. docs/spec/ninep-server.md.
//!
//! No I/O, no allocation, no clock, no random of its own. The caller owns the socket and
//! the thread; the tree is served through `Host`, a type chosen at compile time, and a
//! host may answer any request later, with the machine's token.
const std = @import("std");
const p = @import("protocol.zig");
const codec = @import("codec.zig");
const header = @import("header.zig");
/// Pairing's records and their checks (CPace); a host's own function is `pairing`.
const cpace = @import("pairing.zig");
const constants = @import("../constants.zig");
const Refusal = @import("../refusal.zig").Refusal;
const Uid = @import("../ids.zig").Uid;
const MonoNs = @import("../units.zig").MonoNs;

pub const Capacity = struct {
    /// Fids one connection may hold, the auth fid included.
    fids: u16,
    /// Requests answered later, at once: each holds its tag, and the caller holds its
    /// receive and reply buffers.
    pending: u16,
    /// Bytes the caller keeps before each reply for the seal's header.
    prefix: u16 = 0,
    /// And after it, for the seal's tag.
    suffix: u16 = 0,
};

/// A pending request's name: `slot` indexes the machine's pending table, `generation`
/// counts the slot's reuse. A value.
pub const Token = struct { slot: u16, generation: u16 };

/// What a host answers: at once, a refusal, or later through `complete`.
pub fn Answer(comptime T: type) type {
    return union(enum) { done: T, refused: Refusal, pending };
}

pub fn Attached(comptime Node: type) type {
    return struct { node: Node, qid: p.Qid };
}

/// `count` names walked, their qids in the array the machine gave; `node` the last.
pub fn Walked(comptime Node: type) type {
    return struct { count: u8, node: Node };
}

/// An open or a create: the value the fid holds from then on, its qid and iounit.
pub fn Opened(comptime Node: type) type {
    return struct { node: Node, qid: p.Qid, iounit: u32 };
}

/// A pending request's answer, one case a kind; a create completes as `opened`.
pub fn Done(comptime Node: type) type {
    return union(enum) {
        attached: Attached(Node),
        walked: Walked(Node),
        stat: p.Stat,
        opened: Opened(Node),
        read: u32,
        written: u32,
        removed,
        wstat,
        refused: Refusal,
    };
}

/// The peer a connection's pairing or resume proved: its uid, how, and the connection's
/// binding, handed to the host at `attach`, which keeps it with what it attached. A value.
pub const Peer = struct {
    client: Uid,
    proved: Proved,
    /// Worked out alike at both ends from the exchange that keyed the connection, never
    /// sent: what something to be signed over this connection alone is signed over.
    binding: cpace.Binding,

    pub const Proved = enum {
        /// By the code a person read off this device's screen.
        code,
        /// By a session key from an earlier pairing.
        session,
    };
};

/// What pairing needs from outside, for one client. A value: nothing in it points into
/// the host, so the host may answer under a lock it then lets go.
pub const Pairing = struct {
    /// This device's uid.
    server: Uid,
    /// A copy of the code a person asked to be shown, as it stands, or null. An offer is
    /// made on it; what a response judged against it comes to goes back by `judged`.
    shown: ?cpace.Shown,
    /// A copy of the session key held for the client, or null.
    session: ?cpace.Key,
    now: MonoNs,
    /// Fresh random bytes: an offer's sid, then its scalar.
    random: [48]u8,
};

/// What a response by the code came to, for the host to apply to its own code under its
/// own lock (`Host.judged`): the machine judged a copy, and the code may have changed
/// since, on another connection.
pub const Judged = struct {
    client: Uid,
    /// The code the offer was made on and the response judged against, as `pairing` gave
    /// it at the `Tauth`.
    against: cpace.Shown,
    now: MonoNs,
    /// The session key to keep for the client when the response checked; null when it
    /// did not, which costs the code a try.
    session: ?*const cpace.Key,

    /// What a host with its code in hand does: a try taken, or the code spent. True when
    /// an acceptance stands; the host then keeps `session` for `client`.
    pub fn applyTo(self: Judged, shown: *cpace.Shown) bool {
        return shown.apply(&self.against, self.session != null, self.now);
    }
};

pub const Outcome = union(enum) {
    /// Send these bytes, a slice of `out`.
    reply: []u8,
    /// Nothing to send yet: keep `in` and `out` for this token until it completes or is
    /// forgotten.
    pending: Token,
    /// Close the connection, then `reset`: bytes that are no message of 9P2000, a reply
    /// from the client, or a tag in flight used again.
    drop,
};

pub fn Server(comptime Host: type, comptime capacity: Capacity) type {
    return struct {
        const Self = @This();
        const Node = Host.Node;

        const FidState = enum { free, walked, open_read, open_write, open_rdwr, auth };
        const Fid = struct {
            state: FidState = .free,
            id: u32 = 0,
            node: Node = undefined,
            root: Node = undefined,
        };
        const Kind = enum { attach, walk, stat, open, create, read, write, remove, wstat };
        const Slot = struct {
            used: bool = false,
            generation: u16 = 0,
            tag: u16 = 0,
            kind: Kind = .attach,
            fid: u32 = 0,
            newfid: u32 = 0,
            names: u8 = 0,
            mode: u8 = 0,
            qids: [p.max_walk_names]p.Qid = undefined,
        };
        const AuthStage = enum { none, offered, accepted };
        const Auth = struct {
            stage: AuthStage = .none,
            fid: u32 = 0,
            client: Uid = .from(0),
            offer: cpace.Offer = undefined,
            /// The code the offer was made on, as the host gave it then; null with none.
            shown: ?cpace.Shown = null,
            confirmation: cpace.Confirmation = undefined,
            proved: Peer.Proved = .code,
        };

        ours: u32,
        msize: u32 = 0,
        fids: [capacity.fids]Fid = @splat(.{}),
        slots: [capacity.pending]Slot = @splat(.{}),
        auth: Auth = .{},
        /// The connection's keys, from the pairing or resume that checked; they outlive the
        /// auth fid, and go with the version. Wiped by `reset`.
        keyed: ?cpace.Keys = null,
        /// The client has read the confirmation: every message after it is sealed.
        sealed: bool = false,

        pub fn init(ours_msize: u32) Self {
            return .{ .ours = ours_msize };
        }

        /// Answers the one whole message in `in`, writing any reply into `out`, which
        /// holds `capacity.prefix` bytes, the reply and `capacity.suffix` bytes: at least
        /// `outBytes(ours)` for every reply to fit. An `out` too short for even a refusal is
        /// the caller's fault and answers `.drop`. For a pending request the caller keeps
        /// `in` and `out` until `complete` or `forget`. Changes only `self`, and the host
        /// through its calls.
        pub fn answer(self: *Self, host: *Host, in: []const u8, out: []u8) Outcome {
            if (!fits(out)) return .drop;
            const limit = self.sizeLimit();
            const request = codec.decode(in, limit) catch return .drop;
            const tag = request.tag;
            for (self.slots) |s| if (s.used and s.tag == tag) return .drop;
            const area = replyArea(out);
            const agreed = self.msize != 0;
            switch (request.message) {
                .rversion, .rauth, .rattach, .rerror, .rflush, .rwalk, .ropen, .rcreate, .rread, .rwrite, .rclunk, .rremove, .rstat, .rwstat => return .drop,
                .tversion => |v| return self.reply(area, tag, self.version(host, v)),
                else => if (!agreed) return self.refuse(area, tag, .unsupported_version),
            }
            return switch (request.message) {
                .tauth => |m| self.tauth(host, area, tag, m),
                .tattach => |m| self.tattach(host, area, tag, m),
                .tflush => |m| self.tflush(host, area, tag, m.oldtag),
                .twalk => |*m| self.twalk(host, area, tag, m),
                .topen => |m| self.topen(host, area, tag, m),
                .tcreate => |m| self.tcreate(host, area, tag, m),
                .tread => |m| self.tread(host, area, tag, m),
                .twrite => |m| self.twrite(host, area, tag, m),
                .tclunk => |m| self.tclunk(host, area, tag, m.fid),
                .tremove => |m| self.tremove(host, area, tag, m.fid),
                .tstat => |m| self.tstat(host, area, tag, m.fid),
                .twstat => |m| self.twstat(host, area, tag, m),
                else => unreachable, // answered above
            };
        }

        /// Finishes a pending request with the host's answer, writing its reply into the
        /// `out` kept for it; the reply's bytes, or null for a token flushed or reset,
        /// which sends nothing. A `done` of another kind than the request's is the host's
        /// fault and is answered `malformed`.
        pub fn complete(self: *Self, host: *Host, token: Token, done: Done(Node), out: []u8) ?[]u8 {
            if (token.slot >= capacity.pending) return null;
            // the same `out` that `answer` was given for this request, which fitted then
            if (!fits(out)) return null;
            const slot = &self.slots[token.slot];
            if (!slot.used or slot.generation != token.generation) return null;
            const kept = slot.*;
            slot.used = false;
            const area = replyArea(out);
            return switch (self.finish(host, area, kept, done)) {
                .reply => |bytes| bytes,
                .pending, .drop => unreachable, // finish only replies
            };
        }

        /// Whether a request is still held for the host: false once it is completed,
        /// flushed, its fid clunked, or the connection reset. Whoever keeps a pending
        /// request's buffers frees them when this is false.
        pub fn holds(self: *const Self, token: Token) bool {
            if (token.slot >= capacity.pending) return false;
            const slot = &self.slots[token.slot];
            return slot.used and slot.generation == token.generation;
        }

        /// For a dropped connection: every pending request forgotten, every fid clunked,
        /// the version forgotten.
        pub fn reset(self: *Self, host: *Host) void {
            for (&self.slots, 0..) |*s, i| if (s.used) {
                host.forget(.{ .slot = @intCast(i), .generation = s.generation });
                s.used = false;
            };
            for (&self.fids) |*f| {
                switch (f.state) {
                    .free => {},
                    .auth => {},
                    .walked, .open_read, .open_write, .open_rdwr => host.clunk(f.node),
                }
                f.state = .free;
            }
            self.auth = .{};
            if (self.keyed) |*k| std.crypto.secureZero(u8, std.mem.asBytes(k));
            self.keyed = null;
            self.sealed = false;
            self.msize = 0;
        }

        /// The connection's keys once the client has read the confirmation, for the link to
        /// seal with from the next message on; null before. The confirmation's own reply is
        /// not sealed: the client checks it before it seals. The same keys the client's
        /// opening gives.
        pub fn sealing(self: *const Self) ?cpace.Keys {
            return if (self.sealed) self.keyed else null;
        }

        // ---- the version, and pairing

        fn sizeLimit(self: *const Self) u32 {
            return if (self.msize == 0) self.ours else self.msize;
        }

        fn version(self: *Self, host: *Host, v: p.Version) p.Message {
            self.reset(host);
            const unknown: p.Message = .{ .rversion = .{ .msize = @min(v.msize, self.ours), .version = "unknown" } };
            if (!std.mem.startsWith(u8, v.version, constants.ninep.version)) return unknown;
            const msize = header.negotiate(v.msize, self.ours) orelse return unknown;
            self.msize = msize;
            return .{ .rversion = .{ .msize = msize, .version = constants.ninep.version } };
        }

        fn tauth(self: *Self, host: *Host, area: []u8, tag: u16, m: p.Tauth) Outcome {
            const client = Uid.parse(m.uname) orelse return self.refuse(area, tag, .malformed);
            if (self.find(m.afid) != null) return self.refuse(area, tag, .fid_in_use);
            if (self.auth.stage != .none) return self.refuse(area, tag, .busy);
            // a connection is sealed by its first proof: a second one's keys would be in no use,
            // and their binding not this connection's
            if (self.sealed) return self.refuse(area, tag, .busy);
            const free = self.freeFid() orelse return self.refuse(area, tag, .out_of_memory);
            const outside = host.pairing(client);
            // a client in this device's own name is no peer: no key or code of this
            // device's is another's. Refused before an offer costs a scalar
            // multiplication. Hygiene, not the guard against a reflected resume, whose
            // reflector claims the peer's uid; that guard is the opening's
            if (client == outside.server) return self.refuse(area, tag, .not_paired);
            // a random source that gave zeros is the host's fault, not a full table: the
            // host should raise it as a fault of its own
            const offer = cpace.Offer.make(if (outside.shown) |*s| s else null, outside.server, client, outside.random[0..16].*, outside.random[16..48].*) catch
                return self.refuse(area, tag, .read_failed);
            free.* = .{ .state = .auth, .id = m.afid };
            self.auth = .{ .stage = .offered, .fid = m.afid, .client = client, .offer = offer, .shown = outside.shown };
            return self.reply(area, tag, .{ .rauth = .{ .aqid = .{ .type = p.qid_type.auth, .version = 0, .path = m.afid } } });
        }

        fn authRead(self: *Self, area: []u8, tag: u16, count: u32) Outcome {
            var record: [@max(cpace.challenge_bytes, cpace.confirmation_bytes)]u8 = undefined;
            const bytes: []const u8 = switch (self.auth.stage) {
                .none => unreachable, // an auth fid exists only with an offer
                .offered => blk: {
                    self.auth.offer.challenge.encode(record[0..cpace.challenge_bytes]);
                    break :blk record[0..cpace.challenge_bytes];
                },
                .accepted => blk: {
                    self.auth.confirmation.encode(record[0..cpace.confirmation_bytes]);
                    break :blk record[0..cpace.confirmation_bytes];
                },
            };
            if (count < bytes.len) return self.refuse(area, tag, .malformed);
            if (self.auth.stage == .accepted) self.sealed = true;
            return self.reply(area, tag, .{ .rread = .{ .data = bytes } });
        }

        fn authWrite(self: *Self, host: *Host, area: []u8, tag: u16, data: []const u8) Outcome {
            if (self.auth.stage != .offered) return self.refuse(area, tag, .not_paired);
            if (data.len != cpace.response_bytes) return self.refuse(area, tag, .malformed);
            const response = cpace.Response.decode(data[0..cpace.response_bytes]) catch return self.refuse(area, tag, .malformed);
            const outside = host.pairing(self.auth.client);
            switch (response.kind) {
                .by_code => {
                    // judged against the code the offer was made on, a copy; what it
                    // comes to is the host's to apply to its own code, which another
                    // connection may have spent or a person replaced since
                    const against = self.auth.shown orelse return self.refuse(area, tag, .not_paired);
                    switch (against.judge(self.auth.offer, response, outside.now)) {
                        .accepted => |a| {
                            if (!host.judged(.{ .client = self.auth.client, .against = against, .now = outside.now, .session = &a.session }))
                                return self.refuse(area, tag, .not_paired);
                            self.auth.confirmation = a.confirmation;
                            self.auth.proved = .code;
                            self.keyed = a.keys;
                        },
                        .wrong => {
                            _ = host.judged(.{ .client = self.auth.client, .against = against, .now = outside.now, .session = null });
                            return self.refuse(area, tag, .not_paired);
                        },
                        .spent => return self.refuse(area, tag, .not_paired),
                    }
                },
                .by_session => {
                    const session = outside.session orelse return self.refuse(area, tag, .not_paired);
                    const accepted = self.auth.offer.resumeWith(&session, response) orelse return self.refuse(area, tag, .not_paired);
                    self.auth.confirmation = accepted.confirmation;
                    self.auth.proved = .session;
                    self.keyed = accepted.keys;
                },
                .challenge, .confirmed => unreachable, // Response.decode refuses them
            }
            self.auth.stage = .accepted;
            return self.reply(area, tag, .{ .rwrite = .{ .count = @intCast(data.len) } });
        }

        // ---- the tree

        fn tattach(self: *Self, host: *Host, area: []u8, tag: u16, m: p.Tattach) Outcome {
            if (self.find(m.fid) != null) return self.refuse(area, tag, .fid_in_use);
            if (m.afid == p.no_fid or self.auth.stage != .accepted or self.auth.fid != m.afid) return self.refuse(area, tag, .not_paired);
            // sealed from the confirmation's read: an attach without it would be a session in the clear
            if (!self.sealed) return self.refuse(area, tag, .not_paired);
            if (self.freeFidCount() == 0) return self.refuse(area, tag, .out_of_memory);
            const slot = self.reserve(tag, .attach, m.fid) orelse return self.refuse(area, tag, .busy);
            const peer: Peer = .{ .client = self.auth.client, .proved = self.auth.proved, .binding = self.keyed.?.binding }; // accepted, so keyed
            return self.after(host, area, slot, host.attach(m.aname, peer, self.tokenOf(slot)));
        }

        fn tflush(self: *Self, host: *Host, area: []u8, tag: u16, oldtag: u16) Outcome {
            for (&self.slots, 0..) |*s, i| if (s.used and s.tag == oldtag) {
                host.forget(.{ .slot = @intCast(i), .generation = s.generation });
                s.used = false;
            };
            return self.reply(area, tag, .rflush);
        }

        fn twalk(self: *Self, host: *Host, area: []u8, tag: u16, m: *const p.Twalk) Outcome {
            const from = self.find(m.fid) orelse return self.refuse(area, tag, .unknown_fid);
            if (from.state != .walked) return self.refuse(area, tag, .fid_in_use);
            if (m.newfid != m.fid) {
                if (self.find(m.newfid) != null) return self.refuse(area, tag, .fid_in_use);
                if (self.freeFidCount() == 0) return self.refuse(area, tag, .out_of_memory);
            }
            const index = self.reserve(tag, .walk, m.fid) orelse return self.refuse(area, tag, .busy);
            const slot = &self.slots[index];
            slot.newfid = m.newfid;
            slot.names = m.count;
            return self.after(host, area, index, host.walk(from.root, from.node, m.slice(), &slot.qids, self.tokenOf(index)));
        }

        fn topen(self: *Self, host: *Host, area: []u8, tag: u16, m: p.Topen) Outcome {
            const fid = self.find(m.fid) orelse return self.refuse(area, tag, .unknown_fid);
            if (fid.state != .walked) return self.refuse(area, tag, .fid_in_use);
            const index = self.reserve(tag, .open, m.fid) orelse return self.refuse(area, tag, .busy);
            self.slots[index].mode = m.mode;
            return self.after(host, area, index, host.open(fid.node, m.mode, self.tokenOf(index)));
        }

        fn tcreate(self: *Self, host: *Host, area: []u8, tag: u16, m: p.Tcreate) Outcome {
            const fid = self.find(m.fid) orelse return self.refuse(area, tag, .unknown_fid);
            if (fid.state != .walked) return self.refuse(area, tag, .fid_in_use);
            const index = self.reserve(tag, .create, m.fid) orelse return self.refuse(area, tag, .busy);
            self.slots[index].mode = m.mode;
            return self.after(host, area, index, host.create(fid.node, m.name, m.perm, m.mode, self.tokenOf(index)));
        }

        fn tread(self: *Self, host: *Host, area: []u8, tag: u16, m: p.Tread) Outcome {
            const fid = self.find(m.fid) orelse return self.refuse(area, tag, .unknown_fid);
            switch (fid.state) {
                .auth => return self.authRead(area, tag, m.count),
                .open_read, .open_rdwr => {},
                .walked, .open_write => return self.refuse(area, tag, .not_open),
                .free => unreachable, // find returns held fids
            }
            const count = @min(m.count, header.maxRead(self.msize), area.len -| p.rread_header_bytes);
            const index = self.reserve(tag, .read, m.fid) orelse return self.refuse(area, tag, .busy);
            const into = area[p.rread_header_bytes..][0..count];
            return self.after(host, area, index, host.read(fid.node, m.offset, into, self.tokenOf(index)));
        }

        fn twrite(self: *Self, host: *Host, area: []u8, tag: u16, m: p.Twrite) Outcome {
            const fid = self.find(m.fid) orelse return self.refuse(area, tag, .unknown_fid);
            switch (fid.state) {
                .auth => return self.authWrite(host, area, tag, m.data),
                .open_write, .open_rdwr => {},
                .walked, .open_read => return self.refuse(area, tag, .not_open),
                .free => unreachable,
            }
            const index = self.reserve(tag, .write, m.fid) orelse return self.refuse(area, tag, .busy);
            return self.after(host, area, index, host.write(fid.node, m.offset, m.data, self.tokenOf(index)));
        }

        fn tclunk(self: *Self, host: *Host, area: []u8, tag: u16, id: u32) Outcome {
            const fid = self.find(id) orelse return self.refuse(area, tag, .unknown_fid);
            self.release(host, fid);
            return self.reply(area, tag, .rclunk);
        }

        fn tremove(self: *Self, host: *Host, area: []u8, tag: u16, id: u32) Outcome {
            const fid = self.find(id) orelse return self.refuse(area, tag, .unknown_fid);
            if (fid.state == .auth) {
                self.release(host, fid);
                return self.refuse(area, tag, .read_only);
            }
            const index = self.reserve(tag, .remove, id) orelse return self.refuse(area, tag, .busy);
            return self.after(host, area, index, host.remove(fid.node, self.tokenOf(index)));
        }

        fn tstat(self: *Self, host: *Host, area: []u8, tag: u16, id: u32) Outcome {
            const fid = self.find(id) orelse return self.refuse(area, tag, .unknown_fid);
            if (fid.state == .auth) return self.refuse(area, tag, .not_paired);
            const index = self.reserve(tag, .stat, id) orelse return self.refuse(area, tag, .busy);
            return self.after(host, area, index, host.stat(fid.node, statText(area), self.tokenOf(index)));
        }

        fn twstat(self: *Self, host: *Host, area: []u8, tag: u16, m: p.Twstat) Outcome {
            const fid = self.find(m.fid) orelse return self.refuse(area, tag, .unknown_fid);
            if (fid.state == .auth) return self.refuse(area, tag, .not_paired);
            const index = self.reserve(tag, .wstat, m.fid) orelse return self.refuse(area, tag, .busy);
            return self.after(host, area, index, host.wstat(fid.node, m.stat, self.tokenOf(index)));
        }

        /// What follows a host's answer to a reserved request.
        fn after(self: *Self, host: *Host, area: []u8, index: u16, answered: anytype) Outcome {
            const kept = self.slots[index];
            switch (answered) {
                .pending => return .{ .pending = self.tokenOf(index) },
                .refused => |r| {
                    self.slots[index].used = false;
                    return self.finish(host, area, kept, .{ .refused = r });
                },
                .done => |d| {
                    self.slots[index].used = false;
                    return self.finish(host, area, kept, wrap(kept.kind, d));
                },
            }
        }

        /// A request's reply from its answer, and what the answer changes in the fid table.
        fn finish(self: *Self, host: *Host, area: []u8, slot: Slot, done: Done(Node)) Outcome {
            const tag = slot.tag;
            if (done == .refused) {
                // a remove clunks its fid whether it removed or not
                if (slot.kind == .remove) if (self.find(slot.fid)) |f| self.release(host, f);
                return self.refuse(area, tag, done.refused);
            }
            if (!matches(slot.kind, done)) return self.refuse(area, tag, .malformed);
            switch (done) {
                .attached => |a| {
                    const fid = self.freeFid() orelse return self.refuse(area, tag, .out_of_memory);
                    fid.* = .{ .state = .walked, .id = slot.fid, .node = a.node, .root = a.node };
                    return self.reply(area, tag, .{ .rattach = .{ .qid = a.qid } });
                },
                .walked => |w| {
                    if (w.count > slot.names) return self.refuse(area, tag, .malformed);
                    if (slot.names > 0 and w.count == 0) return self.refuse(area, tag, .no_such_file);
                    if (w.count == slot.names) {
                        const from = self.find(slot.fid) orelse return self.refuse(area, tag, .unknown_fid);
                        const root = from.root;
                        const target = if (slot.newfid == slot.fid) from else self.freeFid() orelse return self.refuse(area, tag, .out_of_memory);
                        // a fid walked in place leaves the node it held: the host is told,
                        // as at a clunk, unless the walk came back to the same node
                        if (target == from and !std.meta.eql(from.node, w.node)) host.clunk(from.node);
                        target.* = .{ .state = .walked, .id = slot.newfid, .node = w.node, .root = root };
                    }
                    const walked = p.Rwalk.init(slot.qids[0..w.count]) catch unreachable; // count is at most the names, at most sixteen
                    return self.reply(area, tag, .{ .rwalk = walked });
                },
                .opened => |o| {
                    const fid = self.find(slot.fid) orelse return self.refuse(area, tag, .unknown_fid);
                    fid.node = o.node;
                    fid.state = switch (slot.mode & 3) {
                        p.open_mode.read, p.open_mode.exec => .open_read,
                        p.open_mode.write => .open_write,
                        else => .open_rdwr,
                    };
                    const reply_msg: p.Message = if (slot.kind == .create) .{ .rcreate = .{ .qid = o.qid, .iounit = o.iounit } } else .{ .ropen = .{ .qid = o.qid, .iounit = o.iounit } };
                    return self.reply(area, tag, reply_msg);
                },
                .read => |n| {
                    const count = @min(n, area.len -| p.rread_header_bytes, header.maxRead(self.msize));
                    header.encodeRreadHeader(area[0..p.rread_header_bytes], self.msize, tag, count) catch return self.refuse(area, tag, .malformed);
                    return .{ .reply = area[0 .. p.rread_header_bytes + count] };
                },
                .written => |n| return self.reply(area, tag, .{ .rwrite = .{ .count = n } }),
                .stat => |st| return self.reply(area, tag, .{ .rstat = .{ .stat = st } }),
                .removed => {
                    if (self.find(slot.fid)) |f| self.release(host, f);
                    return self.reply(area, tag, .rremove);
                },
                .wstat => return self.reply(area, tag, .rwstat),
                .refused => unreachable, // answered first
            }
        }

        // ---- tables

        fn find(self: *Self, id: u32) ?*Fid {
            for (&self.fids) |*f| if (f.state != .free and f.id == id) return f;
            return null;
        }

        fn freeFid(self: *Self) ?*Fid {
            for (&self.fids) |*f| if (f.state == .free) return f;
            return null;
        }

        fn freeFidCount(self: *const Self) usize {
            var n: usize = 0;
            for (self.fids) |f| n += @intFromBool(f.state == .free);
            return n;
        }

        /// A fid clunked: the host told for a node, the pairing ended for the auth fid, and
        /// any request still pending on it forgotten (9P has no reply to give it).
        fn release(self: *Self, host: *Host, fid: *Fid) void {
            switch (fid.state) {
                .free => {},
                .auth => self.auth = .{},
                .walked, .open_read, .open_write, .open_rdwr => host.clunk(fid.node),
            }
            for (&self.slots, 0..) |*s, i| if (s.used and (s.fid == fid.id or s.newfid == fid.id)) {
                host.forget(.{ .slot = @intCast(i), .generation = s.generation });
                s.used = false;
            };
            fid.state = .free;
        }

        fn reserve(self: *Self, tag: u16, kind: Kind, fid: u32) ?u16 {
            for (&self.slots, 0..) |*s, i| if (!s.used) {
                s.* = .{ .used = true, .generation = s.generation +% 1, .tag = tag, .kind = kind, .fid = fid, .newfid = fid };
                return @intCast(i);
            };
            return null;
        }

        fn tokenOf(self: *const Self, index: u16) Token {
            return .{ .slot = index, .generation = self.slots[index].generation };
        }

        // ---- replies

        fn reply(self: *const Self, area: []u8, tag: u16, message: p.Message) Outcome {
            if (codec.encode(area, self.sizeLimit(), tag, message)) |bytes| return .{ .reply = bytes } else |_| {}
            // a host's answer that cannot be written (text that is not 9P's, a stat over
            // the space): the request is refused, which fits every area `fits` let in and
            // every agreed size (constants.ninep.msize_min)
            const bytes = codec.encode(area, @max(self.sizeLimit(), least_reply), tag, .{ .rerror = .{ .ename = Refusal.malformed.word() } }) catch unreachable;
            return .{ .reply = bytes };
        }

        fn refuse(self: *const Self, area: []u8, tag: u16, refusal: Refusal) Outcome {
            return self.reply(area, tag, .{ .rerror = .{ .ename = refusal.word() } });
        }

        /// The bytes `out` should hold for every reply at a message size of `msize`.
        pub fn outBytes(msize: u32) usize {
            return capacity.prefix + @as(usize, msize) + capacity.suffix;
        }

        /// The least `out` the machine can answer in at all: a refusal with the longest
        /// word. Anything a reply needs beyond it, a read is cut to and a stat that does
        /// not fit is refused.
        const least_reply = p.header_bytes + 2 + Refusal.max_word_bytes;

        fn fits(out: []const u8) bool {
            return out.len >= capacity.prefix + capacity.suffix + least_reply;
        }

        fn replyArea(out: []u8) []u8 {
            return out[capacity.prefix .. out.len - capacity.suffix];
        }

        /// Where a host writes a stat's text: the reply area's second half less the stat's
        /// own fields, so the reply, written from the start, never reaches it.
        fn statText(area: []u8) []u8 {
            const half = area.len / 2;
            return area[half..][0..half -| (p.header_bytes + 2 + p.stat_fixed_bytes)];
        }

        fn matches(kind: Kind, done: Done(Node)) bool {
            return switch (done) {
                .attached => kind == .attach,
                .walked => kind == .walk,
                .stat => kind == .stat,
                .opened => kind == .open or kind == .create,
                .read => kind == .read,
                .written => kind == .write,
                .removed => kind == .remove,
                .wstat => kind == .wstat,
                .refused => true,
            };
        }

        /// A host's immediate answer as the `Done` of its request's kind.
        fn wrap(kind: Kind, d: anytype) Done(Node) {
            const D = @TypeOf(d);
            if (D == Attached(Node)) return .{ .attached = d };
            if (D == Walked(Node)) return .{ .walked = d };
            if (D == p.Stat) return .{ .stat = d };
            if (D == Opened(Node)) return .{ .opened = d };
            if (D == u32) return if (kind == .read) .{ .read = d } else .{ .written = d };
            if (D == void) return if (kind == .remove) .removed else .wstat;
            @compileError("a host's answer of an unknown type");
        }
    };
}

// ---- tests: a tree in memory, a client made of the codec and pairing

const testing = std.testing;
const big = 64 * 1024;

/// A tree of three nodes: the root (0), the file `a` (1) holding "hello", the directory
/// `dir` (2), and `b` (3) in it. Reads may be made to wait.
const TestHost = struct {
    pub const Node = u32;
    shown: ?cpace.Shown = null,
    judgings: u32 = 0,
    kept: ?cpace.Key = null,
    now: MonoNs = .from(1_000_000_000),
    pending_reads: bool = false,
    clunks: u32 = 0,
    forgets: u32 = 0,
    last_token: ?Token = null,
    zero_random: bool = false,
    peer: ?Peer = null,

    fn qid(node: Node) p.Qid {
        return .{ .type = if (node == 0 or node == 2) p.qid_type.dir else p.qid_type.file, .version = 0, .path = node };
    }

    pub fn attach(self: *TestHost, aname: []const u8, peer: Peer, _: Token) Answer(Attached(Node)) {
        if (aname.len != 0) return .{ .refused = .no_such_library };
        self.peer = peer;
        return .{ .done = .{ .node = 0, .qid = qid(0) } };
    }

    pub fn walk(_: *TestHost, root: Node, from: Node, names: []const []const u8, qids: *[p.max_walk_names]p.Qid, _: Token) Answer(Walked(Node)) {
        var at = from;
        for (names, 0..) |name, i| {
            const next: ?Node = if (std.mem.eql(u8, name, "..")) (if (at == root) root else if (at == 3) 2 else 0) else switch (at) {
                0 => if (std.mem.eql(u8, name, "a")) 1 else if (std.mem.eql(u8, name, "dir")) 2 else null,
                2 => if (std.mem.eql(u8, name, "b")) 3 else null,
                else => return if (i == 0) .{ .refused = .not_a_directory } else .{ .done = .{ .count = @intCast(i), .node = at } },
            };
            at = next orelse return if (i == 0) .{ .refused = .no_such_file } else .{ .done = .{ .count = @intCast(i), .node = at } };
            qids[i] = qid(at);
        }
        return .{ .done = .{ .count = @intCast(names.len), .node = at } };
    }

    pub fn stat(_: *TestHost, node: Node, text: []u8, _: Token) Answer(p.Stat) {
        const name = "a";
        @memcpy(text[0..name.len], name);
        return .{ .done = .{ .type = 0, .dev = 0, .qid = qid(node), .mode = 0o444, .atime = 0, .mtime = 0, .length = 5, .name = text[0..name.len], .uid = "", .gid = "", .muid = "" } };
    }

    pub fn open(_: *TestHost, node: Node, _: u8, _: Token) Answer(Opened(Node)) {
        return .{ .done = .{ .node = node + 100, .qid = qid(node), .iounit = 0 } };
    }

    pub fn create(_: *TestHost, _: Node, _: []const u8, _: u32, _: u8, _: Token) Answer(Opened(Node)) {
        return .{ .refused = .read_only };
    }

    pub fn read(self: *TestHost, node: Node, offset: u64, into: []u8, token: Token) Answer(u32) {
        if (self.pending_reads) {
            self.last_token = token;
            return .pending;
        }
        if (node != 101) return .{ .refused = .read_failed };
        const content = "hello";
        if (offset >= content.len) return .{ .done = 0 };
        const at: usize = @intCast(offset); // below content.len, so it fits on every target
        const n = @min(into.len, content.len - at);
        @memcpy(into[0..n], content[at..][0..n]);
        return .{ .done = @intCast(n) };
    }

    pub fn write(_: *TestHost, _: Node, _: u64, bytes: []const u8, _: Token) Answer(u32) {
        return .{ .done = @intCast(bytes.len) };
    }

    pub fn remove(_: *TestHost, _: Node, _: Token) Answer(void) {
        return .{ .refused = .read_only };
    }

    pub fn wstat(_: *TestHost, _: Node, _: p.Stat, _: Token) Answer(void) {
        return .{ .refused = .read_only };
    }

    pub fn clunk(self: *TestHost, _: Node) void {
        self.clunks += 1;
    }

    pub fn forget(self: *TestHost, _: Token) void {
        self.forgets += 1;
    }

    pub fn pairing(self: *TestHost, _: Uid) Pairing {
        return .{
            .server = .from(0x1111_2222_3333_4444),
            .shown = self.shown,
            .session = self.kept,
            .now = self.now,
            .random = if (self.zero_random) @splat(0) else @splat(0x5A),
        };
    }

    pub fn judged(self: *TestHost, j: Judged) bool {
        self.judgings += 1;
        const shown = if (self.shown) |*s| s else return false;
        if (!j.applyTo(shown)) return false;
        self.kept = j.session.?.*;
        return true;
    }
};

const TestServer = Server(TestHost, .{ .fids = 4, .pending = 2 });
const client_uid: Uid = .from(0x5555_6666_7777_8888);
const client_uname = "5555666677778888";

/// A test's connection: the server, its host, and buffers.
const Rig = struct {
    host: TestHost = .{},
    server: TestServer = .init(big),
    in: [big]u8 = undefined,
    out: [big]u8 = undefined,

    fn send(self: *Rig, tag: u16, message: p.Message) !Outcome {
        const bytes = try codec.encode(&self.in, big, tag, message);
        return self.server.answer(&self.host, bytes, &self.out);
    }

    fn ask(self: *Rig, tag: u16, message: p.Message) !p.Message {
        const outcome = try self.send(tag, message);
        const decoded = try codec.decode(outcome.reply, big);
        try testing.expectEqual(tag, decoded.tag);
        return decoded.message;
    }

    fn refusedWith(self: *Rig, tag: u16, message: p.Message, word: []const u8) !void {
        try testing.expectEqualStrings(word, (try self.ask(tag, message)).rerror.ename);
    }

    /// Version, pairing by the code shown, attach as fid 0.
    fn attached(self: *Rig) !void {
        _ = try self.ask(p.no_tag, .{ .tversion = .{ .msize = big, .version = "9P2000" } });
        self.host.shown = cpace.Shown.issue(123_456, self.host.now);
        _ = try self.ask(1, .{ .tauth = .{ .afid = 9, .uname = client_uname, .aname = "" } });
        const challenge_bytes = (try self.ask(2, .{ .tread = .{ .fid = 9, .offset = 0, .count = 100 } })).rread.data;
        const challenge = try cpace.Challenge.decode(challenge_bytes[0..cpace.challenge_bytes]);
        const client = try cpace.pair("123456", challenge, client_uid, @splat(0x22));
        var response: [cpace.response_bytes]u8 = undefined;
        client.response.encode(&response);
        _ = (try self.ask(3, .{ .twrite = .{ .fid = 9, .offset = 0, .data = &response } })).rwrite;
        const confirmation_bytes = (try self.ask(4, .{ .tread = .{ .fid = 9, .offset = 0, .count = 100 } })).rread.data;
        const confirmation = try cpace.Confirmation.decode(confirmation_bytes[0..cpace.confirmation_bytes]);
        const confirmed = client.pending.confirm(confirmation) orelse return error.TestUnexpectedResult;
        _ = (try self.ask(5, .{ .tattach = .{ .fid = 0, .afid = 9, .uname = client_uname, .aname = "" } })).rattach;
        // the host is told the client the pairing proved, and the connection's binding,
        // which the client worked out alike; both ends hold the same keys
        try testing.expectEqual(client_uid, self.host.peer.?.client);
        try testing.expectEqual(Peer.Proved.code, self.host.peer.?.proved);
        try testing.expectEqualSlices(u8, &confirmed.keys.binding, &self.host.peer.?.binding);
        try testing.expectEqual(confirmed.keys, self.server.sealing().?);
    }
};

test "a client pairs with the code shown, attaches, walks, opens, reads and clunks" {
    var rig: Rig = .{};
    try rig.attached();
    try testing.expect(rig.host.kept != null);
    const walked = (try rig.ask(6, .{ .twalk = try p.Twalk.init(0, 1, &.{"a"}) })).rwalk;
    try testing.expectEqual(@as(u8, 1), walked.count);
    try testing.expectEqual(@as(u64, 1), walked.qids[0].path);
    _ = (try rig.ask(7, .{ .topen = .{ .fid = 1, .mode = p.open_mode.read } })).ropen;
    try testing.expectEqualStrings("hello", (try rig.ask(8, .{ .tread = .{ .fid = 1, .offset = 0, .count = 100 } })).rread.data);
    try testing.expectEqualStrings("llo", (try rig.ask(9, .{ .tread = .{ .fid = 1, .offset = 2, .count = 100 } })).rread.data);
    _ = (try rig.ask(10, .{ .tclunk = .{ .fid = 1 } })).rclunk;
    try testing.expectEqual(@as(u32, 1), rig.host.clunks);
    try rig.refusedWith(11, .{ .tread = .{ .fid = 1, .offset = 0, .count = 1 } }, "unknown_fid");
}

/// One connection among several of one host: its machine and its buffers.
const Connection = struct {
    server: TestServer = .init(big),
    in: [big]u8 = undefined,
    out: [big]u8 = undefined,

    fn ask(self: *Connection, host: *TestHost, tag: u16, message: p.Message) !p.Message {
        const bytes = try codec.encode(&self.in, big, tag, message);
        const outcome = self.server.answer(host, bytes, &self.out);
        return (try codec.decode(outcome.reply, big)).message;
    }

    /// The version, a `Tauth` in `uname` and its challenge read.
    fn offered(self: *Connection, host: *TestHost, uname: []const u8) !cpace.Challenge {
        _ = try self.ask(host, p.no_tag, .{ .tversion = .{ .msize = big, .version = "9P2000" } });
        _ = (try self.ask(host, 1, .{ .tauth = .{ .afid = 9, .uname = uname, .aname = "" } })).rauth;
        const bytes = (try self.ask(host, 2, .{ .tread = .{ .fid = 9, .offset = 0, .count = 100 } })).rread.data;
        return cpace.Challenge.decode(bytes[0..cpace.challenge_bytes]);
    }

    /// The client's response by `code` written to the auth fid: what the server said.
    fn answered(self: *Connection, host: *TestHost, code: []const u8, challenge: cpace.Challenge, client: Uid) !p.Message {
        const made = try cpace.pair(code, challenge, client, @splat(0x33));
        var response: [cpace.response_bytes]u8 = undefined;
        made.response.encode(&response);
        return self.ask(host, 3, .{ .twrite = .{ .fid = 9, .offset = 0, .data = &response } });
    }
};

test "two connections answer one code: each is judged against a copy and the host applies both, so no try is lost and the code is accepted once" {
    var host: TestHost = .{};
    host.shown = cpace.Shown.issue(123_456, host.now);
    const other_uid: Uid = .from(2);
    var a: Connection = .{};
    var b: Connection = .{};
    // both hold an offer on the code before either answers
    const challenge_a = try a.offered(&host, client_uname);
    const challenge_b = try b.offered(&host, "0000000000000002");
    try testing.expectEqualStrings("not_paired", (try a.answered(&host, "222222", challenge_a, client_uid)).rerror.ename);
    try testing.expectEqualStrings("not_paired", (try b.answered(&host, "333333", challenge_b, other_uid)).rerror.ename);
    try testing.expectEqual(constants.ninep.pairing.code_tries - 2, host.shown.?.tries_left);
    // both then answer rightly: the first is accepted and its key kept, the second is
    // refused, the code having been spent since its offer
    _ = (try a.answered(&host, "123456", challenge_a, client_uid)).rwrite;
    const kept = host.kept.?;
    try testing.expectEqualStrings("not_paired", (try b.answered(&host, "123456", challenge_b, other_uid)).rerror.ename);
    try testing.expectEqual(kept, host.kept.?);
    try testing.expectEqual(@as(u32, 4), host.judgings);
    // the accepted connection reads its confirmation and has its keys; the other has none
    _ = (try a.ask(&host, 5, .{ .tread = .{ .fid = 9, .offset = 0, .count = 100 } })).rread;
    try testing.expect(a.server.sealing() != null);
    try testing.expectEqual(@as(?cpace.Keys, null), b.server.sealing());
    // and the refused connection cannot attach
    try testing.expectEqualStrings("not_paired", (try b.ask(&host, 4, .{ .tattach = .{ .fid = 0, .afid = 9, .uname = "0000000000000002", .aname = "" } })).rerror.ename);
}

test "a code spent, cancelled or replaced between the offer and the response is refused, though the response is right: nothing is kept" {
    var host: TestHost = .{};
    // spent since, as by another connection's tries
    host.shown = cpace.Shown.issue(123_456, host.now);
    var spent: Connection = .{};
    const challenge_spent = try spent.offered(&host, client_uname);
    host.shown.?.tries_left = 0;
    try testing.expectEqualStrings("not_paired", (try spent.answered(&host, "123456", challenge_spent, client_uid)).rerror.ename);
    // cancelled since
    host.shown = cpace.Shown.issue(123_456, host.now);
    var cancelled: Connection = .{};
    const challenge_cancelled = try cancelled.offered(&host, client_uname);
    host.shown = null;
    try testing.expectEqualStrings("not_paired", (try cancelled.answered(&host, "123456", challenge_cancelled, client_uid)).rerror.ename);
    // another shown since: the old code, though typed rightly, pairs nothing and costs
    // the new one no try
    host.shown = cpace.Shown.issue(123_456, host.now);
    var replaced: Connection = .{};
    const challenge_replaced = try replaced.offered(&host, client_uname);
    host.shown = cpace.Shown.issue(654_321, host.now.after(1));
    try testing.expectEqualStrings("not_paired", (try replaced.answered(&host, "123456", challenge_replaced, client_uid)).rerror.ename);
    try testing.expectEqual(constants.ninep.pairing.code_tries, host.shown.?.tries_left);
    // its minute out since
    host.shown = cpace.Shown.issue(123_456, host.now);
    var late: Connection = .{};
    const challenge_late = try late.offered(&host, client_uname);
    host.now = host.now.after(constants.ninep.pairing.code_life_ns);
    try testing.expectEqualStrings("not_paired", (try late.answered(&host, "123456", challenge_late, client_uid)).rerror.ename);
    try testing.expectEqual(@as(?cpace.Key, null), host.kept);
    try testing.expectEqual(@as(?cpace.Keys, null), late.server.sealing());
}

test "an attach without a pairing, and a uname that is no uid, are refused" {
    var rig: Rig = .{};
    _ = try rig.ask(p.no_tag, .{ .tversion = .{ .msize = big, .version = "9P2000" } });
    try rig.refusedWith(1, .{ .tattach = .{ .fid = 0, .afid = p.no_fid, .uname = client_uname, .aname = "" } }, "not_paired");
    try rig.refusedWith(2, .{ .tauth = .{ .afid = 9, .uname = "invalid-user", .aname = "" } }, "malformed");
    // sixteen places that are not all digits: a sign, a separator
    try rig.refusedWith(2, .{ .tauth = .{ .afid = 9, .uname = "+555666677778888", .aname = "" } }, "malformed");
    try rig.refusedWith(2, .{ .tauth = .{ .afid = 9, .uname = "5555_66667777888", .aname = "" } }, "malformed");
    rig.host.shown = cpace.Shown.issue(1, rig.host.now);
    _ = try rig.ask(3, .{ .tauth = .{ .afid = 9, .uname = client_uname, .aname = "" } });
    try rig.refusedWith(4, .{ .tattach = .{ .fid = 0, .afid = 9, .uname = client_uname, .aname = "" } }, "not_paired");
}

test "an attach before the confirmation is read is refused: its session would not be sealed" {
    var rig: Rig = .{};
    _ = try rig.ask(p.no_tag, .{ .tversion = .{ .msize = big, .version = "9P2000" } });
    rig.host.shown = cpace.Shown.issue(123_456, rig.host.now);
    _ = try rig.ask(1, .{ .tauth = .{ .afid = 9, .uname = client_uname, .aname = "" } });
    const challenge = (try rig.ask(2, .{ .tread = .{ .fid = 9, .offset = 0, .count = 100 } })).rread.data;
    const pair = try cpace.pair("123456", try cpace.Challenge.decode(challenge[0..cpace.challenge_bytes]), client_uid, @splat(0x22));
    var response: [cpace.response_bytes]u8 = undefined;
    pair.response.encode(&response);
    _ = (try rig.ask(3, .{ .twrite = .{ .fid = 9, .offset = 0, .data = &response } })).rwrite;

    const attach: p.Message = .{ .tattach = .{ .fid = 0, .afid = 9, .uname = client_uname, .aname = "" } };
    try rig.refusedWith(4, attach, "not_paired");
    try testing.expect(rig.server.sealing() == null);
    _ = (try rig.ask(5, .{ .tread = .{ .fid = 9, .offset = 0, .count = 100 } })).rread;
    try testing.expect(rig.server.sealing() != null);
    _ = (try rig.ask(6, attach)).rattach;
}

test "a version asked again after the confirmation's read wants a proof of its own" {
    var rig: Rig = .{};
    try rig.attached();
    _ = (try rig.ask(p.no_tag, .{ .tversion = .{ .msize = big, .version = "9P2000" } })).rversion;
    try testing.expect(rig.server.sealing() == null);
    try rig.refusedWith(6, .{ .tattach = .{ .fid = 0, .afid = 9, .uname = client_uname, .aname = "" } }, "not_paired");
    _ = (try rig.ask(7, .{ .tauth = .{ .afid = 9, .uname = client_uname, .aname = "" } })).rauth;
}

test "a sealed connection takes no second proof: its binding would not be of the keys in use" {
    var rig: Rig = .{};
    try rig.attached();
    const keys = rig.server.sealing().?;
    _ = (try rig.ask(6, .{ .tclunk = .{ .fid = 9 } })).rclunk;
    try rig.refusedWith(7, .{ .tauth = .{ .afid = 9, .uname = client_uname, .aname = "" } }, "busy");
    try testing.expectEqual(keys, rig.server.sealing().?);
}

test "a Tauth in the server's own name is refused before a challenge is offered" {
    var rig: Rig = .{};
    _ = try rig.ask(p.no_tag, .{ .tversion = .{ .msize = big, .version = "9P2000" } });
    rig.host.shown = cpace.Shown.issue(123_456, rig.host.now);
    rig.host.kept = @splat(9);
    try rig.refusedWith(1, .{ .tauth = .{ .afid = 9, .uname = "1111222233334444", .aname = "" } }, "not_paired");
    // no auth fid was taken and no pairing is held: the client's own name is then offered
    _ = (try rig.ask(2, .{ .tauth = .{ .afid = 9, .uname = client_uname, .aname = "" } })).rauth;
    try testing.expectEqual(@as(u8, constants.ninep.pairing.code_tries), rig.host.shown.?.tries_left);
}

test "a wrong code is refused and costs the shown code a try" {
    var rig: Rig = .{};
    _ = try rig.ask(p.no_tag, .{ .tversion = .{ .msize = big, .version = "9P2000" } });
    rig.host.shown = cpace.Shown.issue(123_456, rig.host.now);
    _ = try rig.ask(1, .{ .tauth = .{ .afid = 9, .uname = client_uname, .aname = "" } });
    const challenge_bytes = (try rig.ask(2, .{ .tread = .{ .fid = 9, .offset = 0, .count = 100 } })).rread.data;
    const challenge = try cpace.Challenge.decode(challenge_bytes[0..cpace.challenge_bytes]);
    const wrong = try cpace.pair("654321", challenge, client_uid, @splat(0x22));
    var response: [cpace.response_bytes]u8 = undefined;
    wrong.response.encode(&response);
    try rig.refusedWith(3, .{ .twrite = .{ .fid = 9, .offset = 0, .data = &response } }, "not_paired");
    try testing.expectEqual(@as(u8, constants.ninep.pairing.code_tries - 1), rig.host.shown.?.tries_left);
}

test "a session key resumes without a code" {
    var rig: Rig = .{};
    try rig.attached();
    const key = rig.host.kept.?;
    rig.host.shown = null;
    rig.server.reset(&rig.host);
    _ = try rig.ask(p.no_tag, .{ .tversion = .{ .msize = big, .version = "9P2000" } });
    _ = try rig.ask(1, .{ .tauth = .{ .afid = 9, .uname = client_uname, .aname = "" } });
    const challenge_bytes = (try rig.ask(2, .{ .tread = .{ .fid = 9, .offset = 0, .count = 100 } })).rread.data;
    const challenge = try cpace.Challenge.decode(challenge_bytes[0..cpace.challenge_bytes]);
    const r = try cpace.@"resume"(&key, challenge, client_uid, @splat(0x23));
    var response: [cpace.response_bytes]u8 = undefined;
    r.response.encode(&response);
    _ = (try rig.ask(3, .{ .twrite = .{ .fid = 9, .offset = 0, .data = &response } })).rwrite;
    const confirmation_bytes = (try rig.ask(4, .{ .tread = .{ .fid = 9, .offset = 0, .count = 100 } })).rread.data;
    const confirmed = r.pending.confirm(try cpace.Confirmation.decode(confirmation_bytes[0..cpace.confirmation_bytes])) orelse return error.TestUnexpectedResult;
    _ = (try rig.ask(5, .{ .tattach = .{ .fid = 0, .afid = 9, .uname = client_uname, .aname = "" } })).rattach;
    try testing.expectEqual(Peer.Proved.session, rig.host.peer.?.proved);
    try testing.expectEqual(confirmed.keys, rig.server.sealing().?);
    // a version forgets the keys with everything else
    _ = try rig.ask(p.no_tag, .{ .tversion = .{ .msize = big, .version = "9P2000" } });
    try testing.expectEqual(@as(?cpace.Keys, null), rig.server.sealing());
}

test "a record that is no response, by its length or its kind, is refused as malformed and costs no try; the right one after it is accepted" {
    var host: TestHost = .{};
    host.shown = cpace.Shown.issue(123_456, host.now);
    var a: Connection = .{};
    const challenge = try a.offered(&host, client_uname);
    var record: [cpace.response_bytes + 1]u8 = @splat(0);
    for ([_]struct { usize, u8 }{ .{ 0, 0 }, .{ cpace.response_bytes - 1, 2 }, .{ cpace.response_bytes + 1, 2 }, .{ cpace.response_bytes, 3 }, .{ cpace.response_bytes, 4 }, .{ cpace.response_bytes, 5 } }) |case| {
        record[0] = case[1];
        const said = try a.ask(&host, 3, .{ .twrite = .{ .fid = 9, .offset = 0, .data = record[0..case[0]] } });
        try testing.expectEqualStrings("malformed", said.rerror.ename);
        try testing.expectEqual(constants.ninep.pairing.code_tries, host.shown.?.tries_left);
    }
    try testing.expect(try a.answered(&host, "123456", challenge, client_uid) == .rwrite);
}

test "a walk: in full, stopped part way, refused at its first name, a clone, and .. at the root" {
    var rig: Rig = .{};
    try rig.attached();
    try testing.expectEqual(@as(u8, 2), (try rig.ask(6, .{ .twalk = try p.Twalk.init(0, 1, &.{ "dir", "b" }) })).rwalk.count);
    const part = (try rig.ask(7, .{ .twalk = try p.Twalk.init(0, 2, &.{ "dir", "nope" }) })).rwalk;
    try testing.expectEqual(@as(u8, 1), part.count);
    try rig.refusedWith(8, .{ .twalk = try p.Twalk.init(0, 2, &.{"nope"}) }, "no_such_file");
    try rig.refusedWith(9, .{ .twalk = try p.Twalk.init(1, 2, &.{"x"}) }, "not_a_directory");
    try testing.expectEqual(@as(u8, 0), (try rig.ask(10, .{ .twalk = try p.Twalk.init(0, 2, &.{}) })).rwalk.count);
    _ = (try rig.ask(13, .{ .tclunk = .{ .fid = 2 } })).rclunk; // the table holds four
    const up = (try rig.ask(11, .{ .twalk = try p.Twalk.init(0, 3, &.{ "..", ".." }) })).rwalk;
    try testing.expectEqual(@as(u64, 0), up.qids[1].path);
    try rig.refusedWith(12, .{ .twalk = try p.Twalk.init(0, 1, &.{"a"}) }, "fid_in_use");
}

test "a fid walked in place leaves its node, and the host is told once; a walk of no names tells nothing" {
    var rig: Rig = .{};
    try rig.attached();
    _ = try rig.ask(6, .{ .twalk = try p.Twalk.init(0, 1, &.{"dir"}) });
    try testing.expectEqual(@as(u32, 0), rig.host.clunks);
    _ = try rig.ask(7, .{ .twalk = try p.Twalk.init(1, 1, &.{"b"}) });
    try testing.expectEqual(@as(u32, 1), rig.host.clunks);
    _ = try rig.ask(8, .{ .twalk = try p.Twalk.init(1, 1, &.{}) });
    try testing.expectEqual(@as(u32, 1), rig.host.clunks);
    _ = try rig.ask(9, .{ .tclunk = .{ .fid = 1 } });
    try testing.expectEqual(@as(u32, 2), rig.host.clunks);
}

test "a read answered later completes into the kept buffer; one flushed is never sent" {
    var rig: Rig = .{};
    try rig.attached();
    _ = try rig.ask(6, .{ .twalk = try p.Twalk.init(0, 1, &.{"a"}) });
    _ = try rig.ask(7, .{ .topen = .{ .fid = 1, .mode = p.open_mode.read } });
    rig.host.pending_reads = true;
    const outcome = try rig.send(8, .{ .tread = .{ .fid = 1, .offset = 0, .count = 100 } });
    const token = outcome.pending;
    // the host fills the reply's payload in place, then completes
    @memcpy(rig.out[p.rread_header_bytes..][0..3], "abc");
    const bytes = rig.server.complete(&rig.host, token, .{ .read = 3 }, &rig.out).?;
    const decoded = try codec.decode(bytes, big);
    try testing.expectEqual(@as(u16, 8), decoded.tag);
    try testing.expectEqualStrings("abc", decoded.message.rread.data);
    try testing.expectEqual(@as(?[]u8, null), rig.server.complete(&rig.host, token, .{ .read = 3 }, &rig.out));

    const second = (try rig.send(9, .{ .tread = .{ .fid = 1, .offset = 0, .count = 100 } })).pending;
    _ = (try rig.ask(10, .{ .tflush = .{ .oldtag = 9 } })).rflush;
    try testing.expectEqual(@as(u32, 1), rig.host.forgets);
    try testing.expectEqual(@as(?[]u8, null), rig.server.complete(&rig.host, second, .{ .read = 1 }, &rig.out));
}

test "a tag in flight used again drops the connection; a completion of the wrong kind is malformed" {
    var rig: Rig = .{};
    try rig.attached();
    _ = try rig.ask(6, .{ .twalk = try p.Twalk.init(0, 1, &.{"a"}) });
    _ = try rig.ask(7, .{ .topen = .{ .fid = 1, .mode = p.open_mode.read } });
    rig.host.pending_reads = true;
    const token = (try rig.send(8, .{ .tread = .{ .fid = 1, .offset = 0, .count = 100 } })).pending;
    try testing.expect(try rig.send(8, .{ .tclunk = .{ .fid = 0 } }) == .drop);
    const bytes = rig.server.complete(&rig.host, token, .{ .written = 3 }, &rig.out).?;
    try testing.expectEqualStrings("malformed", (try codec.decode(bytes, big)).message.rerror.ename);
}

test "full tables: a fid over the capacity is out_of_memory, a request with no pending slot busy" {
    var rig: Rig = .{};
    try rig.attached(); // fids 0 and the auth fid 9 held
    _ = try rig.ask(6, .{ .twalk = try p.Twalk.init(0, 1, &.{"a"}) });
    _ = try rig.ask(7, .{ .twalk = try p.Twalk.init(0, 2, &.{"dir"}) });
    try rig.refusedWith(8, .{ .twalk = try p.Twalk.init(0, 3, &.{"dir"}) }, "out_of_memory");
    _ = try rig.ask(9, .{ .topen = .{ .fid = 1, .mode = p.open_mode.read } });
    rig.host.pending_reads = true;
    _ = (try rig.send(10, .{ .tread = .{ .fid = 1, .offset = 0, .count = 1 } })).pending;
    _ = (try rig.send(11, .{ .tread = .{ .fid = 1, .offset = 1, .count = 1 } })).pending;
    try rig.refusedWith(12, .{ .tread = .{ .fid = 1, .offset = 2, .count = 1 } }, "busy");
}

test "Tversion and reset forget what is pending and clunk every fid" {
    var rig: Rig = .{};
    try rig.attached();
    _ = try rig.ask(6, .{ .twalk = try p.Twalk.init(0, 1, &.{"a"}) });
    _ = try rig.ask(7, .{ .topen = .{ .fid = 1, .mode = p.open_mode.read } });
    rig.host.pending_reads = true;
    const token = (try rig.send(8, .{ .tread = .{ .fid = 1, .offset = 0, .count = 1 } })).pending;
    _ = (try rig.ask(p.no_tag, .{ .tversion = .{ .msize = big, .version = "9P2000" } })).rversion;
    try testing.expectEqual(@as(u32, 1), rig.host.forgets);
    try testing.expectEqual(@as(u32, 2), rig.host.clunks);
    try testing.expectEqual(@as(?[]u8, null), rig.server.complete(&rig.host, token, .{ .read = 1 }, &rig.out));
    try rig.refusedWith(9, .{ .tread = .{ .fid = 1, .offset = 0, .count = 1 } }, "unknown_fid");
}

test "a read on a fid not opened, a stat, and a refused remove that still clunks" {
    var rig: Rig = .{};
    try rig.attached();
    _ = try rig.ask(6, .{ .twalk = try p.Twalk.init(0, 1, &.{"a"}) });
    try rig.refusedWith(7, .{ .tread = .{ .fid = 1, .offset = 0, .count = 1 } }, "not_open");
    const st = (try rig.ask(8, .{ .tstat = .{ .fid = 1 } })).rstat.stat;
    try testing.expectEqualStrings("a", st.name);
    try testing.expectEqual(@as(u64, 5), st.length);
    try rig.refusedWith(9, .{ .tremove = .{ .fid = 1 } }, "read_only");
    try rig.refusedWith(10, .{ .tstat = .{ .fid = 1 } }, "unknown_fid");
}

test "a reply from the client and bytes that are no message drop the connection" {
    var rig: Rig = .{};
    try testing.expect(try rig.send(1, .rclunk) == .drop);
    try testing.expect(rig.server.answer(&rig.host, &.{ 9, 0, 0, 0, 106, 1, 0, 0, 0 }, &rig.out) == .drop);
}

test "an out too short for a refusal drops; a random source of zeros is read_failed" {
    var rig: Rig = .{};
    const bytes = try codec.encode(&rig.in, big, p.no_tag, .{ .tversion = .{ .msize = big, .version = "9P2000" } });
    var tiny: [8]u8 = undefined;
    try testing.expect(rig.server.answer(&rig.host, bytes, &tiny) == .drop);
    _ = try rig.ask(p.no_tag, .{ .tversion = .{ .msize = big, .version = "9P2000" } });
    rig.host.zero_random = true;
    rig.host.shown = cpace.Shown.issue(1, rig.host.now);
    try rig.refusedWith(1, .{ .tauth = .{ .afid = 9, .uname = client_uname, .aname = "" } }, "read_failed");
}
