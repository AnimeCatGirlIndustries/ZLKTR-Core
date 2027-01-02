//! What makes a 9P session, as a machine of its own: the version agreed, `Tauth` carrying
//! CPace by a code or by a kept session key, the root attached, the auth fid clunked.
//! docs/spec/ninep.md, The opening.
//!
//! Apart from the client so that the handshake can be thought again
//! without the client changing: it gives the agreed message size and the session key, and the
//! client is told the size alone.
//!
//! No I/O, no allocation, no clock, no random of its own: its random bytes are handed in.
//! One message at a time, each sent when the one before has answered. Each call is a fixed
//! amount of work; the `receive` that takes the challenge is the longest, a hash to the
//! group and two scalar multiplications for a pairing.
const std = @import("std");
const p = @import("protocol.zig");
const codec = @import("codec.zig");
const cpace = @import("pairing.zig");
const client = @import("client.zig");
const constants = @import("../constants.zig");
const Refusal = @import("../refusal.zig").Refusal;
const Uid = @import("../ids.zig").Uid;

/// What shows the server this device may attach. A view: the code's text, or the key, is
/// borrowed until the opening has ended.
pub const Proof = union(enum) {
    /// What a person typed, read off the serving device's screen: pairs.
    code: []const u8,
    /// A key kept from an earlier pairing: resumes.
    session: *const cpace.Key,
};

/// A session made. A value: `msize` is for `Client.init`; `key` is the caller's to
/// keep in memory for a resume, and never to store; `keys` are the connection's, its seal's
/// and its binding, wiped when it ends.
pub const Session = struct {
    msize: u32,
    key: cpace.Key,
    root: p.Qid,
    keys: cpace.Keys,
};

/// Why no session was made. A value.
pub const Failed = union(enum) {
    /// As the client's: bytes that are no message, a reply of another type or tag than
    /// its request's, a record of pairing's that is not one, an `out` too short.
    ended: client.End,
    /// The server's word: `not_paired` for a wrong code or a key it does not hold, `busy`,
    /// `no_such_library`. Null for a word this build does not know.
    refused: ?Refusal,
    /// It does not speak 9P2000, or offers a message size below the least or above what was
    /// asked.
    version,
    /// No code is shown on the serving device.
    no_code_shown,
    /// What was typed is not six digits.
    not_a_code,
    /// The random bytes handed in mask to a zero scalar, which only a failed source gives.
    bad_random,
    /// The confirmation does not check: what answered never saw the code, or holds
    /// another key. Or the challenge names this device itself: its own server's,
    /// reflected; refused before a response is sent.
    impostor,
    /// Another device than the one asked for answered: no response was sent, so its code is
    /// not tried and it keeps no key.
    another,
};

pub const Opened = union(enum) {
    /// Another message is due.
    more,
    session: Session,
    failed: Failed,
};

/// The fid the opening authenticates through, clunked before the session is given: a
/// session holds the root and nothing else.
const auth_fid: u32 = 1;
/// Every message but `Tversion` goes under one tag: one is outstanding at a time.
const tag: u16 = 0;

pub const Opening = struct {
    const Stage = enum { version, auth, challenge, response, confirmation, attach, clunk };

    uname: [16]u8,
    ours: Uid,
    theirs: Uid,
    ask: u32,
    aname: []const u8,
    proof: Proof,
    random: cpace.Random,

    stage: Stage = .version,
    /// The stage's message waits to be sent; else its reply is awaited.
    due: bool = true,
    result: ?Opened = null,
    msize: u32 = 0,
    response: [cpace.response_bytes]u8 = undefined,
    pending: cpace.Pending = undefined,
    key: cpace.Key = undefined,
    keys: cpace.Keys = undefined,
    root: p.Qid = .{ .type = 0, .version = 0, .path = 0 },

    /// An opening as `ours`, this device, with `theirs`, the device that must answer: a
    /// device's uid, never a library's or a drive's, which are names to attach. It asks a
    /// message size of `msize` and attaches `aname` (empty for the device's tree, a library's
    /// uid as text for its directory). `random` is 32 fresh random bytes: a pairing's scalar,
    /// or a resume's. `aname` and the proof are borrowed until the opening has ended.
    pub fn init(ours: Uid, theirs: Uid, msize: u32, aname: []const u8, proof: Proof, random: cpace.Random) Opening {
        return .{ .uname = ours.text(), .ours = ours, .theirs = theirs, .ask = msize, .aname = aname, .proof = proof, .random = random };
    }

    /// The next message, written at the start of `out`, when one is due; `.idle` while a
    /// reply is awaited and once the opening has ended. A message returned is taken as
    /// sent. `out` holds at least `out_bytes`; shorter, the opening fails.
    pub fn send(self: *Opening, out: []u8) client.Sending {
        if (self.result) |r| switch (r) {
            .failed => |f| switch (f) {
                .ended => |e| return .{ .ended = e },
                .refused, .version, .no_code_shown, .not_a_code, .bad_random, .impostor, .another => return .idle,
            },
            .more, .session => return .idle,
        };
        if (!self.due) return .idle;
        const message: p.Message = switch (self.stage) {
            .version => .{ .tversion = .{ .msize = self.ask, .version = constants.ninep.version } },
            .auth => .{ .tauth = .{ .afid = auth_fid, .uname = &self.uname, .aname = self.aname } },
            .challenge => .{ .tread = .{ .fid = auth_fid, .offset = 0, .count = cpace.challenge_bytes } },
            .response => .{ .twrite = .{ .fid = auth_fid, .offset = 0, .data = &self.response } },
            .confirmation => .{ .tread = .{ .fid = auth_fid, .offset = 0, .count = cpace.confirmation_bytes } },
            .attach => .{ .tattach = .{ .fid = client.root_fid, .afid = auth_fid, .uname = &self.uname, .aname = self.aname } },
            .clunk => .{ .tclunk = .{ .fid = auth_fid } },
        };
        const bytes = codec.encode(out, self.limit(), if (self.stage == .version) p.no_tag else tag, message) catch {
            _ = self.fail(.{ .ended = .short_buffer });
            return .{ .ended = .short_buffer };
        };
        self.due = false;
        return .{ .message = .{ .head = bytes, .body = &.{} } };
    }

    /// The bytes `out` should hold for any message of an opening whose `aname` is at most
    /// `aname_bytes` long: the longest is the attach.
    pub fn outBytes(aname_bytes: usize) usize {
        return @max(p.header_bytes + 4 + 4 + 2 + 16 + 2 + aname_bytes, p.twrite_header_bytes + cpace.response_bytes);
    }

    /// Takes one whole message. `.more` when another message is due, `.session` when the
    /// opening is done, `.failed` with why; once ended, the same answer again. `message`
    /// is read during the call and not kept.
    pub fn receive(self: *Opening, message: []const u8) Opened {
        if (self.result) |r| return r;
        if (self.due) return self.fail(.{ .ended = .unknown_tag }); // a reply to nothing sent
        const decoded = codec.decode(message, self.limit()) catch return self.fail(.{ .ended = .malformed });
        if (decoded.tag != if (self.stage == .version) p.no_tag else tag) return self.fail(.{ .ended = .unknown_tag });
        const reply = decoded.message;
        if (reply == .rerror) {
            // a clunk frees its fid whether it is refused or not
            if (self.stage == .clunk) return self.finish();
            return self.fail(.{ .refused = Refusal.fromWord(reply.rerror.ename) });
        }
        switch (self.stage) {
            .version => {
                if (reply != .rversion) return self.fail(.{ .ended = .malformed });
                const v = reply.rversion;
                if (!std.mem.eql(u8, v.version, constants.ninep.version)) return self.fail(.version);
                if (v.msize > self.ask or v.msize < constants.ninep.msize_min) return self.fail(.version);
                self.msize = v.msize;
                return self.next(.auth);
            },
            .auth => {
                if (reply != .rauth) return self.fail(.{ .ended = .malformed });
                return self.next(.challenge);
            },
            .challenge => {
                if (reply != .rread) return self.fail(.{ .ended = .malformed });
                if (reply.rread.data.len != cpace.challenge_bytes) return self.fail(.{ .ended = .malformed });
                const challenge = cpace.Challenge.decode(reply.rread.data[0..cpace.challenge_bytes]) catch return self.fail(.{ .ended = .malformed });
                // a challenge naming this device is its own server's, reflected: a device
                // that holds one key as a server and as a client would answer its own
                // challenge, and the tag would let whoever reflected it in as the peer
                if (challenge.server == self.ours) return self.fail(.impostor);
                // the uid is a claim until the confirmation checks: this turns away a device
                // reached by mistake, not one that claims the uid and shows the code typed
                if (challenge.server != self.theirs) return self.fail(.another);
                const answer: cpace.Response = switch (self.proof) {
                    .code => |typed| answer: {
                        const made = cpace.pair(typed, challenge, self.ours, self.random) catch |err| return self.fail(switch (err) {
                            error.NotACode => .not_a_code,
                            error.NoCodeShown => .no_code_shown,
                            error.Refused => .{ .ended = .malformed }, // the server's point is no point
                            error.BadRandom => .bad_random,
                        });
                        self.pending = made.pending;
                        break :answer made.response;
                    },
                    .session => |key| answer: {
                        const made = cpace.@"resume"(key, challenge, self.ours, self.random) catch |err| return self.fail(switch (err) {
                            error.Refused => .{ .ended = .malformed }, // the server's point is no point
                            error.BadRandom => .bad_random,
                        });
                        self.pending = made.pending;
                        break :answer made.response;
                    },
                };
                answer.encode(&self.response);
                return self.next(.response);
            },
            .response => {
                if (reply != .rwrite or reply.rwrite.count != cpace.response_bytes) return self.fail(.{ .ended = .malformed });
                return self.next(.confirmation);
            },
            .confirmation => {
                if (reply != .rread or reply.rread.data.len != cpace.confirmation_bytes) return self.fail(.{ .ended = .malformed });
                const confirmation = cpace.Confirmation.decode(reply.rread.data[0..cpace.confirmation_bytes]) catch return self.fail(.{ .ended = .malformed });
                // checked before the attach is sent: nothing more goes to what never saw
                // the code
                const confirmed = self.pending.confirm(confirmation) orelse return self.fail(.impostor);
                self.key = confirmed.session;
                self.keys = confirmed.keys;
                return self.next(.attach);
            },
            .attach => {
                if (reply != .rattach) return self.fail(.{ .ended = .malformed });
                self.root = reply.rattach.qid;
                return self.next(.clunk);
            },
            .clunk => {
                if (reply != .rclunk) return self.fail(.{ .ended = .malformed });
                return self.finish();
            },
        }
    }

    /// The connection's keys once the confirmation has checked, for the link to seal with
    /// from the next message on (the attach); null before, and after a failure.
    pub fn sealing(self: *const Opening) ?cpace.Keys {
        if (self.result) |r| return switch (r) {
            .session => |s| s.keys,
            .more, .failed => null,
        };
        return switch (self.stage) {
            .attach, .clunk => self.keys,
            .version, .auth, .challenge, .response, .confirmation => null,
        };
    }

    /// The caller's socket ended or failed, or its deadline for the opening passed.
    pub fn closed(self: *Opening) void {
        if (self.result == null) _ = self.fail(.{ .ended = .closed });
    }

    /// The size a message is held to: what was asked until a size is agreed.
    fn limit(self: *const Opening) u32 {
        return if (self.msize == 0) self.ask else self.msize;
    }

    fn next(self: *Opening, stage: Stage) Opened {
        self.stage = stage;
        self.due = true;
        return .more;
    }

    fn finish(self: *Opening) Opened {
        self.result = .{ .session = .{ .msize = self.msize, .key = self.key, .root = self.root, .keys = self.keys } };
        return self.result.?;
    }

    fn fail(self: *Opening, why: Failed) Opened {
        self.result = .{ .failed = why };
        return self.result.?;
    }
};

// ---- tests: the server's machine as the far end

const testing = std.testing;
const server = @import("server.zig");
const big = 64 * 1024;
const our_uid: Uid = .from(0x5555_6666_7777_8888);
const their_uid: Uid = .from(0x1111_2222_3333_4444);

/// The far end's tree: a root (0) holding the file `a` (1, "hello"), and a code that may
/// be shown.
const Far = struct {
    pub const Node = u32;
    shown: ?cpace.Shown = null,
    kept: ?cpace.Key = null,
    peer: ?server.Peer = null,

    fn qid(node: Node) p.Qid {
        return .{ .type = if (node == 0) p.qid_type.dir else p.qid_type.file, .version = 0, .path = node };
    }

    pub fn attach(self: *Far, aname: []const u8, peer: server.Peer, _: server.Token) server.Answer(server.Attached(Node)) {
        if (aname.len != 0) return .{ .refused = .no_such_library };
        self.peer = peer;
        return .{ .done = .{ .node = 0, .qid = qid(0) } };
    }

    pub fn walk(_: *Far, _: Node, from: Node, names: []const []const u8, qids: *[p.max_walk_names]p.Qid, _: server.Token) server.Answer(server.Walked(Node)) {
        if (names.len == 0) return .{ .done = .{ .count = 0, .node = from } };
        if (from != 0 or names.len != 1 or !std.mem.eql(u8, names[0], "a")) return .{ .refused = .no_such_file };
        qids[0] = qid(1);
        return .{ .done = .{ .count = 1, .node = 1 } };
    }

    pub fn stat(_: *Far, node: Node, _: []u8, _: server.Token) server.Answer(p.Stat) {
        return .{ .done = .{ .type = 0, .dev = 0, .qid = qid(node), .mode = 0o444, .atime = 0, .mtime = 0, .length = 5, .name = "", .uid = "", .gid = "", .muid = "" } };
    }

    pub fn open(_: *Far, node: Node, _: u8, _: server.Token) server.Answer(server.Opened(Node)) {
        return .{ .done = .{ .node = node, .qid = qid(node), .iounit = 0 } };
    }

    pub fn create(_: *Far, _: Node, _: []const u8, _: u32, _: u8, _: server.Token) server.Answer(server.Opened(Node)) {
        return .{ .refused = .read_only };
    }

    pub fn read(_: *Far, _: Node, offset: u64, into: []u8, _: server.Token) server.Answer(u32) {
        const content = "hello";
        if (offset >= content.len) return .{ .done = 0 };
        const at: usize = @intCast(offset);
        const n = @min(into.len, content.len - at);
        @memcpy(into[0..n], content[at..][0..n]);
        return .{ .done = @intCast(n) };
    }

    pub fn write(_: *Far, _: Node, _: u64, _: []const u8, _: server.Token) server.Answer(u32) {
        return .{ .refused = .read_only };
    }

    pub fn remove(_: *Far, _: Node, _: server.Token) server.Answer(void) {
        return .{ .refused = .read_only };
    }

    pub fn wstat(_: *Far, _: Node, _: p.Stat, _: server.Token) server.Answer(void) {
        return .{ .refused = .read_only };
    }

    pub fn clunk(_: *Far, _: Node) void {}
    pub fn forget(_: *Far, _: server.Token) void {}

    pub fn pairing(self: *Far, _: Uid) server.Pairing {
        return .{ .server = their_uid, .shown = self.shown, .session = self.kept, .now = .from(1_000_000_000), .random = @splat(0x5A) };
    }

    pub fn judged(self: *Far, j: server.Judged) bool {
        const shown = if (self.shown) |*s| s else return false;
        if (!j.applyTo(shown)) return false;
        self.kept = j.session.?.*;
        return true;
    }
};

const FarServer = server.Server(Far, .{ .fids = 4, .pending = 2 });

/// An opening and its far end, with each end's buffers.
const Rig = struct {
    tree: Far = .{},
    far: FarServer = .init(big),
    out: [512]u8 = undefined,
    reply: [big]u8 = undefined,
    sent: u32 = 0,

    fn make() !*Rig {
        const rig = try testing.allocator.create(Rig);
        rig.* = .{};
        return rig;
    }

    fn destroy(self: *Rig) void {
        testing.allocator.destroy(self);
    }

    fn show(self: *Rig, code: u64) void {
        self.tree.shown = cpace.Shown.issue(code, .from(1_000_000_000));
    }

    /// Messages go back and forth until the opening has ended.
    fn run(self: *Rig, opening: *Opening) Opened {
        while (true) switch (opening.send(&self.out)) {
            .idle, .ended => return opening.result.?,
            .message => |m| {
                self.sent += 1;
                switch (opening.receive(self.far.answer(&self.tree, m.head, &self.reply).reply)) {
                    .more => {},
                    .session, .failed => return opening.result.?,
                }
            },
        };
    }
};

test "a code typed pairs, the root is attached and the auth fid clunked; the client then reads through the session" {
    const rig = try Rig.make();
    defer rig.destroy();
    rig.show(123_456);
    var opening: Opening = .init(our_uid, their_uid, big, "", .{ .code = "123456" }, @splat(0x22));
    const session = rig.run(&opening).session;
    try testing.expectEqual(@as(u32, 7), rig.sent);
    try testing.expectEqual(@as(u32, big), session.msize);
    try testing.expectEqualSlices(u8, &rig.tree.kept.?, &session.key);
    try testing.expectEqual(@as(u8, p.qid_type.dir), session.root.type);
    try testing.expectEqual(server.Peer{ .client = our_uid, .proved = .code, .binding = session.keys.binding }, rig.tree.peer.?);
    // the server's machine holds the keys the opening gave: one connection, keyed alike
    try testing.expectEqual(session.keys, rig.far.sealing().?);
    // ended, it says the same again and sends nothing
    try testing.expect(opening.send(&rig.out) == .idle);
    try testing.expect(opening.receive(&.{}) == .session);

    // the session holds the root and nothing else: the client's first file takes the
    // fid the auth fid had
    const Reader = client.Client(.{ .files = 1, .requests = 1 });
    var reader: Reader = .init(session.msize);
    const out = try testing.allocator.alloc(u8, Reader.outBytes(session.msize));
    defer testing.allocator.free(out);
    _ = reader.submit(.{ .open = .{ .path = "a", .access = .read } });
    var file: ?client.File = null;
    while (file == null) {
        const event = reader.receive(rig.far.answer(&rig.tree, reader.send(out).message.head, &rig.reply).reply);
        if (event == .done) file = event.done.done.opened.file;
    }
    var into: [8]u8 = undefined;
    _ = reader.submit(.{ .read_once = .{ .file = file.?, .offset = 0, .into = &into } });
    const event = reader.receive(rig.far.answer(&rig.tree, reader.send(out).message.head, &rig.reply).reply);
    try testing.expectEqual(@as(u32, 5), event.done.done.read);
    try testing.expectEqualStrings("hello", into[0..5]);
}

test "a kept key resumes with no code shown; a key the server does not hold is refused" {
    const rig = try Rig.make();
    defer rig.destroy();
    rig.show(123_456);
    var first: Opening = .init(our_uid, their_uid, big, "", .{ .code = "123456" }, @splat(0x22));
    const key = rig.run(&first).session.key;

    rig.tree.shown = null;
    rig.far.reset(&rig.tree);
    var again: Opening = .init(our_uid, their_uid, big, "", .{ .session = &key }, @splat(0x24));
    const session = rig.run(&again).session;
    try testing.expectEqualSlices(u8, &key, &session.key);
    try testing.expectEqual(server.Peer.Proved.session, rig.tree.peer.?.proved);

    rig.far.reset(&rig.tree);
    const other: cpace.Key = @splat(7);
    var wrong: Opening = .init(our_uid, their_uid, big, "", .{ .session = &other }, @splat(0x24));
    try testing.expectEqual(Failed{ .refused = .not_paired }, rig.run(&wrong).failed);
}

test "a wrong code is refused and costs a try; no code shown, and what is no code, fail before a response is sent" {
    const rig = try Rig.make();
    defer rig.destroy();
    rig.show(123_456);
    var wrong: Opening = .init(our_uid, their_uid, big, "", .{ .code = "654321" }, @splat(0x22));
    try testing.expectEqual(Failed{ .refused = .not_paired }, rig.run(&wrong).failed);
    try testing.expectEqual(@as(u8, constants.ninep.pairing.code_tries - 1), rig.tree.shown.?.tries_left);

    rig.far.reset(&rig.tree);
    rig.sent = 0;
    var typo: Opening = .init(our_uid, their_uid, big, "", .{ .code = "12345x" }, @splat(0x22));
    try testing.expect(rig.run(&typo).failed == .not_a_code);
    try testing.expectEqual(@as(u32, 3), rig.sent); // the version, the auth, the challenge's read
    try testing.expectEqual(@as(u8, constants.ninep.pairing.code_tries - 1), rig.tree.shown.?.tries_left);

    rig.far.reset(&rig.tree);
    var zero: Opening = .init(our_uid, their_uid, big, "", .{ .code = "123456" }, @splat(0));
    try testing.expect(rig.run(&zero).failed == .bad_random);

    rig.far.reset(&rig.tree);
    rig.tree.shown = null;
    var unshown: Opening = .init(our_uid, their_uid, big, "", .{ .code = "123456" }, @splat(0x22));
    try testing.expect(rig.run(&unshown).failed == .no_code_shown);
}

test "a version that is not 9P2000, a message size out of bounds, and a name the server does not attach" {
    const rig = try Rig.make();
    defer rig.destroy();
    // asked below the least: the server answers a version it calls unknown
    var small: Opening = .init(our_uid, their_uid, 8192, "", .{ .code = "123456" }, @splat(0x22));
    try testing.expect(rig.run(&small).failed == .version);

    // a server that offers more than was asked, or less than the least
    var reply: [64]u8 = undefined;
    for ([_]u32{ big + 1, constants.ninep.msize_min - 1 }) |msize| {
        var opening: Opening = .init(our_uid, their_uid, big, "", .{ .code = "123456" }, @splat(0x22));
        _ = opening.send(&rig.out);
        const bytes = try codec.encode(&reply, big, p.no_tag, .{ .rversion = .{ .msize = msize, .version = "9P2000" } });
        try testing.expect(opening.receive(bytes).failed == .version);
    }

    rig.far.reset(&rig.tree);
    rig.show(123_456);
    var library: Opening = .init(our_uid, their_uid, big, "no such library", .{ .code = "123456" }, @splat(0x22));
    try testing.expectEqual(Failed{ .refused = .no_such_library }, rig.run(&library).failed);
}

test "a challenge naming this device is its own server's, reflected: refused before a response is sent" {
    const rig = try Rig.make();
    defer rig.destroy();
    // the attack: whoever stands between asks this device's own server for a challenge,
    // in the name of the peer it holds a key with, and hands it to this device's client. It
    // is refused whoever was asked for, even this device itself
    const key: cpace.Key = @splat(9);
    rig.tree.kept = key;
    for ([_]Uid{ their_uid, our_uid }) |theirs| {
        rig.far.reset(&rig.tree);
        var opening: Opening = .init(our_uid, theirs, big, "", .{ .session = &key }, @splat(0x24));
        // the version and the auth go to a server as they are
        for (0..2) |_| try testing.expect(opening.receive(rig.far.answer(&rig.tree, opening.send(&rig.out).message.head, &rig.reply).reply) == .more);
        _ = opening.send(&rig.out); // the challenge's read
        const reflected: cpace.Challenge = .{ .server = our_uid, .sid = @splat(1), .public = @splat(0), .resume_point = (try cpace.Offer.make(null, our_uid, our_uid, @splat(1), @splat(2))).challenge.resume_point };
        var record: [cpace.challenge_bytes]u8 = undefined;
        reflected.encode(&record);
        var reply: [128]u8 = undefined;
        const bytes = try codec.encode(&reply, big, tag, .{ .rread = .{ .data = &record } });
        try testing.expect(opening.receive(bytes).failed == .impostor);
        try testing.expect(opening.send(&rig.out) == .idle); // no response, so no tag, was made
    }
}

test "another device than the one asked for is refused before a response is sent: its code is neither tried nor spent, and no key is kept" {
    const rig = try Rig.make();
    defer rig.destroy();
    const key: cpace.Key = @splat(9);
    // the very code it shows, and a key it holds too
    for ([_]Proof{ .{ .code = "123456" }, .{ .session = &key } }) |proof| {
        rig.show(123_456);
        rig.tree.kept = if (proof == .session) key else null;
        rig.far.reset(&rig.tree);
        rig.sent = 0;
        var opening: Opening = .init(our_uid, .from(0x77), big, "", proof, @splat(0x22));
        try testing.expect(rig.run(&opening).failed == .another);
        try testing.expectEqual(3, rig.sent); // the version, the auth, the challenge's read
        try testing.expect(opening.send(&rig.out) == .idle);
        try testing.expectEqual(constants.ninep.pairing.code_tries, rig.tree.shown.?.tries_left);
        try testing.expectEqual(if (proof == .session) key else null, rig.tree.kept);
        // and the device itself opens by the same
        rig.far.reset(&rig.tree);
        var asked: Opening = .init(our_uid, their_uid, big, "", proof, @splat(0x22));
        try testing.expect(rig.run(&asked) == .session);
    }
}

test "a challenge of another length, or whose first byte is another kind, ends the opening as malformed" {
    const rig = try Rig.make();
    defer rig.destroy();
    const key: cpace.Key = @splat(9);
    rig.tree.kept = key;
    // a challenge that is right, and it with its length or its first byte changed
    const right = (try cpace.Offer.make(null, their_uid, our_uid, @splat(1), @splat(2))).challenge;
    for ([_]struct { usize, u8 }{ .{ cpace.challenge_bytes, 5 }, .{ 0, 5 }, .{ cpace.challenge_bytes - 1, 5 }, .{ cpace.challenge_bytes + 1, 5 }, .{ cpace.challenge_bytes, 1 }, .{ cpace.challenge_bytes, 7 } }, 0..) |case, n| {
        rig.far.reset(&rig.tree);
        var opening: Opening = .init(our_uid, their_uid, big, "", .{ .session = &key }, @splat(0x24));
        for (0..2) |_| try testing.expect(opening.receive(rig.far.answer(&rig.tree, opening.send(&rig.out).message.head, &rig.reply).reply) == .more);
        _ = opening.send(&rig.out); // the challenge's read
        var record: [cpace.challenge_bytes + 1]u8 = @splat(0);
        right.encode(record[0..cpace.challenge_bytes]);
        record[0] = case[1];
        var reply: [128]u8 = undefined;
        const bytes = try codec.encode(&reply, big, tag, .{ .rread = .{ .data = record[0..case[0]] } });
        const opened = opening.receive(bytes);
        if (n == 0) {
            try testing.expect(opened == .more);
            continue;
        }
        try testing.expectEqual(Failed{ .ended = .malformed }, opened.failed);
        try testing.expect(opening.send(&rig.out) == .ended); // no response was made
    }
}

test "a confirmation that does not check is an impostor's, and no attach is sent" {
    const rig = try Rig.make();
    defer rig.destroy();
    rig.show(123_456);
    var opening: Opening = .init(our_uid, their_uid, big, "", .{ .code = "123456" }, @splat(0x22));
    // the version, the auth, the challenge and the response go to the server as they are
    for (0..4) |_| try testing.expect(opening.receive(rig.far.answer(&rig.tree, opening.send(&rig.out).message.head, &rig.reply).reply) == .more);
    _ = opening.send(&rig.out);
    const forged: cpace.Confirmation = .{ .tag = @splat(0) };
    var record: [cpace.confirmation_bytes]u8 = undefined;
    forged.encode(&record);
    var reply: [128]u8 = undefined;
    const bytes = try codec.encode(&reply, big, tag, .{ .rread = .{ .data = &record } });
    try testing.expect(opening.receive(bytes).failed == .impostor);
    try testing.expect(opening.send(&rig.out) == .idle);
}

test "what ends an opening: bytes that are no message, another tag, another type, a reply to nothing, a short buffer, the socket" {
    var out: [512]u8 = undefined;
    var reply: [64]u8 = undefined;
    const proof: Proof = .{ .code = "123456" };

    var junk: Opening = .init(our_uid, their_uid, big, "", proof, @splat(0x22));
    _ = junk.send(&out);
    try testing.expectEqual(Failed{ .ended = .malformed }, junk.receive(&.{ 9, 0, 0, 0, 106, 0, 0, 0, 0 }).failed);
    try testing.expect(junk.send(&out) == .ended);

    var tagged: Opening = .init(our_uid, their_uid, big, "", proof, @splat(0x22));
    _ = tagged.send(&out);
    try testing.expectEqual(Failed{ .ended = .unknown_tag }, tagged.receive(try codec.encode(&reply, big, 3, .{ .rversion = .{ .msize = big, .version = "9P2000" } })).failed);

    var typed: Opening = .init(our_uid, their_uid, big, "", proof, @splat(0x22));
    _ = typed.send(&out);
    try testing.expectEqual(Failed{ .ended = .malformed }, typed.receive(try codec.encode(&reply, big, p.no_tag, .rclunk)).failed);

    var unasked: Opening = .init(our_uid, their_uid, big, "", proof, @splat(0x22));
    try testing.expectEqual(Failed{ .ended = .unknown_tag }, unasked.receive(try codec.encode(&reply, big, p.no_tag, .{ .rversion = .{ .msize = big, .version = "9P2000" } })).failed);

    var short: Opening = .init(our_uid, their_uid, big, "", proof, @splat(0x22));
    try testing.expect(short.send(out[0..8]) == .ended);
    try testing.expectEqual(Failed{ .ended = .short_buffer }, short.result.?.failed);

    var gone: Opening = .init(our_uid, their_uid, big, "", proof, @splat(0x22));
    _ = gone.send(&out);
    gone.closed();
    try testing.expectEqual(Failed{ .ended = .closed }, gone.receive(&.{}).failed);
}

test "an opening's messages fit the buffer it asks for" {
    const rig = try Rig.make();
    defer rig.destroy();
    rig.show(123_456);
    const aname = "0123456789abcdef";
    var opening: Opening = .init(our_uid, their_uid, big, aname, .{ .code = "123456" }, @splat(0x22));
    const out = try testing.allocator.alloc(u8, Opening.outBytes(aname.len));
    defer testing.allocator.free(out);
    // every message up to the attach, which the server refuses for its name
    while (true) switch (opening.send(out)) {
        .idle => break,
        .ended => return error.TestUnexpectedResult,
        .message => |m| if (opening.receive(rig.far.answer(&rig.tree, m.head, &rig.reply).reply) != .more) break,
    };
    try testing.expectEqual(Failed{ .refused = .no_such_library }, opening.result.?.failed);
}
