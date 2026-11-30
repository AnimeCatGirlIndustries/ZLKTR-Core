//! Pairing: what `Tauth`'s file carries. docs/spec/ninep.md, Pairing.
//!
//! The serving device shows a code; the person types it on the device that wants access.
//! The two run CPace, the balanced PAKE of draft-irtf-cfrg-cpace-21, over ristretto255
//! with SHA-512, the server as initiator: each sends an ephemeral point on a generator
//! derived from the code, and both reach the same key only if they used the same code. A
//! recorder learns nothing to guess the code with offline, and an attacker in the middle
//! gets one guess a run. Each side then proves it holds the key with a tag (the draft's
//! confirmation, both ways), and both keep a session key, with which a connection made
//! again resumes without the code: a resume makes a fresh exchange of its own on the base
//! point, its tags under the kept key over both uids and both points, so a key learned
//! later opens no connection recorded before. Either way one key schedule gives the
//! connection's seal keys and its binding. docs/ninep-plan.md, The handshake and keying.
//!
//! Pure: the random bits, the time and every buffer are the caller's.
const std = @import("std");
const constants = @import("../constants.zig");
const Uid = @import("../ids.zig").Uid;
const MonoNs = @import("../units.zig").MonoNs;

const Sha512 = std.crypto.hash.sha2.Sha512;
const HmacSha512 = std.crypto.auth.hmac.sha2.HmacSha512;
const HkdfSha512 = std.crypto.kdf.hkdf.HkdfSha512;
const Ristretto255 = std.crypto.ecc.Ristretto255;

/// A point as it crosses: ristretto255's encoding.
pub const Public = [Ristretto255.encoded_length]u8;
/// An ephemeral scalar's source: 32 random bytes the caller draws for one run and drops.
pub const Random = [32]u8;
/// The session id: the server's fresh nonce for one run.
pub const Sid = [16]u8;
/// A confirmation tag: HMAC-SHA512.
pub const Tag = [HmacSha512.mac_length]u8;
/// The session key both ends keep in memory after a pairing.
pub const Key = [Sha512.digest_length]u8;
pub const Code = [constants.ninep.pairing.code_digits]u8;
/// A connection's binding: worked out alike at both ends from the exchange that keyed it,
/// never sent and never kept past the connection, so that something signed over it means
/// nothing on any other connection.
pub const Binding = [32]u8;

/// What the key schedule gives a connection, at both ends alike. A value; the caller wipes
/// it when the connection ends.
pub const Keys = struct {
    /// The seal's key for what the client sends.
    to_server: [32]u8,
    /// And for what the server sends.
    to_client: [32]u8,
    binding: Binding,
};

/// The first byte of what crosses the auth file. A number is never renumbered or used
/// again: a retired kind is named, so the newer end can say a build differs.
pub const Kind = enum(u8) {
    /// Retired: a challenge with the code's point alone.
    retired_challenge = 1,
    /// A response that pairs with the code.
    by_code = 2,
    /// Retired: a resume that made no exchange of its own.
    retired_by_session = 3,
    /// The server's answer to a response that checked.
    confirmed = 4,
    /// The challenge: the code's point, or zero, and the resume's point.
    challenge = 5,
    // 6: kept for the parked venue response (docs/spec/ninep.md, Parked).
    /// A response that resumes with a kept key, with a point of its own.
    by_session = 7,

    pub fn fromNumber(number: u8) ?Kind {
        return std.enums.fromInt(Kind, number);
    }

    /// Whether a record's first byte is a kind an earlier build sent: the build at the other
    /// end differs.
    pub fn retired(number: u8) bool {
        const kind = fromNumber(number) orelse return false;
        return switch (kind) {
            .retired_challenge, .retired_by_session => true,
            .by_code, .confirmed, .challenge, .by_session => false,
        };
    }
};

/// kind[1] server uid[8] sid[16] Ya[32] Yr[32].
pub const challenge_bytes = 1 + 8 + 16 + 32 + 32;
/// kind[1] Yb[32] tag[64].
pub const response_bytes = 1 + 32 + 64;
/// kind[1] tag[64].
pub const confirmation_bytes = 1 + 64;

/// What the server writes first. `public` is the code's point, all zero when no code is
/// shown; `resume_point` is the resume's, on the base point, always there. A value.
pub const Challenge = struct {
    server: Uid,
    sid: Sid,
    public: Public,
    resume_point: Public,

    pub fn encode(self: Challenge, out: *[challenge_bytes]u8) void {
        out[0] = @backingInt(Kind.challenge);
        std.mem.writeInt(u64, out[1..9], self.server.value(), .little);
        out[9..25].* = self.sid;
        out[25..57].* = self.public;
        out[57..89].* = self.resume_point;
    }

    /// `Malformed` for anything that is not this build's challenge. An earlier build's is
    /// shorter: the caller tells it by its first byte, with `Kind.retired`.
    pub fn decode(bytes: *const [challenge_bytes]u8) error{Malformed}!Challenge {
        if (Kind.fromNumber(bytes[0]) != .challenge) return error.Malformed;
        return .{ .server = .from(std.mem.readInt(u64, bytes[1..9], .little)), .sid = bytes[9..25].*, .public = bytes[25..57].*, .resume_point = bytes[57..89].* };
    }

    fn codeShown(self: Challenge) bool {
        return !std.mem.allEqual(u8, &self.public, 0);
    }
};

/// What the client writes back. A value.
pub const Response = struct {
    kind: Kind,
    public: Public,
    tag: Tag,

    pub fn encode(self: Response, out: *[response_bytes]u8) void {
        out[0] = @backingInt(self.kind);
        out[1..33].* = self.public;
        out[33..97].* = self.tag;
    }

    /// `Retired` for an earlier build's resume, so the server can say the builds differ;
    /// `Malformed` for anything else that is no response.
    pub fn decode(bytes: *const [response_bytes]u8) error{ Malformed, Retired }!Response {
        if (Kind.retired(bytes[0])) return error.Retired;
        const kind = Kind.fromNumber(bytes[0]) orelse return error.Malformed;
        if (kind != .by_code and kind != .by_session) return error.Malformed;
        return .{ .kind = kind, .public = bytes[1..33].*, .tag = bytes[33..97].* };
    }
};

/// What the server writes last, for the client to check. A value.
pub const Confirmation = struct {
    tag: Tag,

    pub fn encode(self: Confirmation, out: *[confirmation_bytes]u8) void {
        out[0] = @backingInt(Kind.confirmed);
        out[1..65].* = self.tag;
    }

    pub fn decode(bytes: *const [confirmation_bytes]u8) error{Malformed}!Confirmation {
        if (Kind.fromNumber(bytes[0]) != .confirmed) return error.Malformed;
        return .{ .tag = bytes[1..65].* };
    }
};

/// The code to show, from random bits the caller draws: `code_digits` decimal digits.
/// The bias of taking 64 bits modulo a million is below one part in 10^13.
pub fn codeFrom(random: u64) Code {
    var code: Code = undefined;
    var n = random % std.math.pow(u64, 10, code.len);
    var i: usize = code.len;
    while (i > 0) {
        i -= 1;
        code[i] = '0' + @as(u8, @intCast(n % 10));
        n /= 10;
    }
    return code;
}

/// A code the server shows, and what is left of it. A value.
///
/// Issued only when a person asks at the serving device, never because of a request on
/// the network: otherwise anyone could put codes on the screen, or replace the one a
/// person is typing. Every `Tauth` while it is shown is offered it.
pub const Shown = struct {
    code: Code,
    expires: MonoNs,
    tries_left: u8,

    /// A new code from random bits the caller draws, shown from `now`.
    pub fn issue(random: u64, now: MonoNs) Shown {
        return .{
            .code = codeFrom(random),
            .expires = now.after(constants.ninep.pairing.code_life_ns),
            .tries_left = constants.ninep.pairing.code_tries,
        };
    }

    pub const Verdict = union(enum) {
        /// The response checked: the session key to keep for this client, the
        /// confirmation to write, and the connection's keys. It stands only once `apply`
        /// has spent the code for it.
        accepted: struct { session: Key, confirmation: Confirmation, keys: Keys },
        /// It did not: `apply` takes a try for it.
        wrong,
        /// The code as it was judged is already spent, by use, time or tries: only a
        /// person at the device shows another. Nothing is left to apply.
        spent,
    };

    /// Judges a `.by_code` response to `offer` at `now`, against this code as it is.
    /// Changes nothing: it may be asked of a copy, on any thread, and what it comes to is
    /// applied to the code itself by `apply`, by whoever holds the code. Anything but a
    /// response that checks costs a try there, the last try spends the code, and so does
    /// acceptance.
    ///
    /// The server's tag is given only here, after the client's has checked. The order is
    /// ours (the draft's confirmation has none) and must not change: a server that sent
    /// its tag first would let anyone take one from each `Tauth` and test guesses of the
    /// code against it offline, without answering and so without costing a try.
    pub fn judge(self: *const Shown, offer: Offer, response: Response, now: MonoNs) Verdict {
        if (self.tries_left == 0 or now.value() >= self.expires.value()) return .spent;
        if (response.kind == .by_code and offer.challenge.codeShown()) {
            if (scalarMultVfy(offer.scalar, response.public)) |k| {
                const run = Run.of(offer.challenge, k, response.public);
                if (std.crypto.timing_safe.eql(Tag, run.tagB(), response.tag)) {
                    return .{ .accepted = .{ .session = run.session(), .confirmation = .{ .tag = run.tagA() }, .keys = schedule(&run.isk, &transcriptHash(offer.challenge, response)) } };
                }
            } else |_| {}
        }
        return .wrong;
    }

    /// Applies a judging to the code itself: `against` is the code as it was judged (a
    /// copy, as the server machine holds one from its offer), `right` whether the response
    /// checked. Called by whoever holds the code, under whatever guards it, so judgings of
    /// several connections are applied one at a time. A response that did not check costs
    /// a try; one that did spends the code, and true says it stands. False when it does
    /// not: this is no longer the code that was judged (another was shown since), or it
    /// was spent meanwhile, by another connection's acceptance, its tries or its time. A
    /// code is accepted once.
    pub fn apply(self: *Shown, against: *const Shown, right: bool, now: MonoNs) bool {
        if (!self.same(against)) return false;
        if (self.tries_left == 0 or now.value() >= self.expires.value()) return false;
        if (!right) {
            self.tries_left -= 1;
            return false;
        }
        self.tries_left = 0;
        return true;
    }

    /// Whether two values are one showing of a code: its digits and its minute. The
    /// tries apart, which is what changes while it stands.
    pub fn same(self: *const Shown, other: *const Shown) bool {
        return std.mem.eql(u8, &self.code, &other.code) and self.expires.value() == other.expires.value();
    }
};

/// The server's side of one `Tauth`: the challenge it sent and the scalars behind its
/// points. A value, dropped after the run.
pub const Offer = struct {
    challenge: Challenge,
    client: Uid,
    scalar: [32]u8,
    resume_scalar: [32]u8,

    /// An offer to `client` (its uid, from `Tauth`'s uname). With a code shown, its point
    /// is on the code's generator; with none, it is zero and only a resume can answer. The
    /// resume's point is always made, on the base point, from a scalar of its own derived
    /// from `random` under a label. `sid` and `random` are random bytes the caller draws;
    /// `BadRandom` when `random` masks to a zero scalar, which only a failed random source
    /// gives.
    ///
    /// Each offer costs a scalar multiplication, and one more while a code is shown, and
    /// anyone on the network can ask for one with a `Tauth`: the caller bounds the offers
    /// it holds outstanding.
    pub fn make(shown: ?*const Shown, server: Uid, client: Uid, sid: Sid, random: Random) error{BadRandom}!Offer {
        const y = sampleScalar(random);
        if (std.mem.allEqual(u8, &y, 0)) return error.BadRandom;
        const yr = resumeScalar(random);
        var public: Public = @splat(0);
        if (shown) |s| public = try scalarMult(y, generator(&s.code, &channel(server, client), &sid));
        const resume_point = try scalarMult(yr, Ristretto255.basePoint);
        return .{ .challenge = .{ .server = server, .sid = sid, .public = public, .resume_point = resume_point }, .client = client, .scalar = y, .resume_scalar = yr };
    }

    /// Answers a `.by_session` response under the session key held for this client: the
    /// confirmation to write and the connection's keys, or null when it does not check.
    /// The client's tag is judged before anything of the server's is worked out or given.
    pub fn resumeWith(self: Offer, session: *const Key, response: Response) ?struct { confirmation: Confirmation, keys: Keys } {
        if (response.kind != .by_session) return null;
        const t = resumeTranscript(self.challenge.server, self.client, &self.challenge.sid, &self.challenge.resume_point, &response.public);
        if (!std.crypto.timing_safe.eql(Tag, resumeTag(session, "client", &t), response.tag)) return null;
        const e = scalarMultVfy(self.resume_scalar, response.public) catch return null;
        return .{
            .confirmation = .{ .tag = resumeTag(session, "server", &t) },
            .keys = schedule(&resumedSecret(session, &e), &transcriptHash(self.challenge, response)),
        };
    }
};

/// What the client holds between its response and the server's confirmation.
pub const Pending = struct {
    session: Key,
    expect: Tag,
    keys: Keys,

    /// The session key to keep and the connection's keys, once the server's confirmation
    /// shows it holds the same: null when it does not, and the client is talking to
    /// something that never saw the code, or holds another key.
    pub fn confirm(self: Pending, confirmation: Confirmation) ?struct { session: Key, keys: Keys } {
        if (!std.crypto.timing_safe.eql(Tag, self.expect, confirmation.tag)) return null;
        return .{ .session = self.session, .keys = self.keys };
    }
};

pub const PairError = error{
    /// What was typed is not `code_digits` decimal digits.
    NotACode,
    /// The challenge carries no point: no code is shown on the serving device.
    NoCodeShown,
    /// The server's point is not one: an encoding that does not decode, or the identity.
    Refused,
    /// `random` masks to a zero scalar, which only a failed random source gives.
    BadRandom,
};

/// The client's side of a pairing: its response under the typed code, and what to hold
/// until the confirmation. `random` is random bytes the caller draws.
///
/// The client's tag goes before it has seen the server's, so something posing as the
/// server gets one guess of the code each time a person types it there: bounded by the
/// person, not by a counter.
pub fn pair(typed: []const u8, challenge: Challenge, client: Uid, random: Random) PairError!struct { response: Response, pending: Pending } {
    if (typed.len != constants.ninep.pairing.code_digits) return error.NotACode;
    for (typed) |c| if (c < '0' or c > '9') return error.NotACode;
    if (!challenge.codeShown()) return error.NoCodeShown;
    const y = sampleScalar(random);
    const yb = try scalarMult(y, generator(typed, &channel(challenge.server, client), &challenge.sid));
    const k = scalarMultVfy(y, challenge.public) catch return error.Refused;
    const run = Run.of(challenge, k, yb);
    const response: Response = .{ .kind = .by_code, .public = yb, .tag = run.tagB() };
    return .{
        .response = response,
        .pending = .{ .session = run.session(), .expect = run.tagA(), .keys = schedule(&run.isk, &transcriptHash(challenge, response)) },
    };
}

pub const ResumeError = error{
    /// The server's resume point is not one: an encoding that does not decode, or the
    /// identity.
    Refused,
    /// `random` masks to a zero scalar, which only a failed random source gives.
    BadRandom,
};

/// The client's resume under a session key from an earlier pairing, as `client`: a point
/// of its own on the base point and a tag under the key over both uids and both points;
/// what to hold until the confirmation. `random` is random bytes the caller draws.
pub fn @"resume"(session: *const Key, challenge: Challenge, client: Uid, random: Random) ResumeError!struct { response: Response, pending: Pending } {
    const yc = sampleScalar(random);
    const point = try scalarMult(yc, Ristretto255.basePoint);
    const e = scalarMultVfy(yc, challenge.resume_point) catch return error.Refused;
    const t = resumeTranscript(challenge.server, client, &challenge.sid, &challenge.resume_point, &point);
    const response: Response = .{ .kind = .by_session, .public = point, .tag = resumeTag(session, "client", &t) };
    return .{
        .response = response,
        .pending = .{
            .session = session.*,
            .expect = resumeTag(session, "server", &t),
            .keys = schedule(&resumedSecret(session, &e), &transcriptHash(challenge, response)),
        },
    };
}

// CPace, draft-irtf-cfrg-cpace-21, for ristretto255 and SHA-512 (its section 8.3), the
// server as initiator A and the client as responder B, in initiator-responder mode.

const dsi = "CPaceRistretto255";
/// SHA-512's input block: the generator string is padded to fill one.
const s_in_bytes = 128;
/// The associated data of each side: none; both uids are in the channel identifier.
const ad_a = "";
const ad_b = "";

/// The channel identifier: a label and both parties' uids, as lv_cat.
const channel_label = "zlktr 9P2000 pairing";
const channel_bytes = 1 + channel_label.len + 1 + 8 + 1 + 8;

fn channel(server: Uid, client: Uid) [channel_bytes]u8 {
    var cat: Cat(channel_bytes) = .{};
    cat.lv(channel_label);
    cat.lv(&std.mem.toBytes(std.mem.nativeToLittle(u64, server.value())));
    cat.lv(&std.mem.toBytes(std.mem.nativeToLittle(u64, client.value())));
    std.debug.assert(cat.len == channel_bytes);
    return cat.bytes;
}

/// The draft's sample_scalar: 32 random bytes with the bits above the group's 252
/// cleared, read little-endian.
fn sampleScalar(random: Random) [32]u8 {
    var y = random;
    y[31] &= 0x0F;
    return y;
}

/// calculate_generator: the generator string hashed to 64 bytes and mapped to the group
/// by ristretto255's one-way map.
fn generator(prs: []const u8, ci: []const u8, sid: []const u8) Ristretto255 {
    var h: [Sha512.digest_length]u8 = undefined;
    Sha512.hash(generatorString(prs, ci, sid).slice(), &h, .{});
    return Ristretto255.fromUniform(h);
}

/// lv_cat(DSI, PRS, zero_bytes(len_zpad), CI, sid), the zero field long enough that DSI,
/// PRS and it fill one SHA-512 block.
fn generatorString(prs: []const u8, ci: []const u8, sid: []const u8) Cat(256) {
    const zpad = @max(0, @as(isize, s_in_bytes) - @as(isize, @intCast(prependLenBytes(prs.len) + prs.len)) - @as(isize, @intCast(prependLenBytes(dsi.len) + dsi.len)) - 1);
    var cat: Cat(256) = .{};
    cat.lv(dsi);
    cat.lv(prs);
    cat.lvZeros(@intCast(zpad));
    cat.lv(ci);
    cat.lv(sid);
    return cat;
}

/// `BadRandom` when the scalar is zero, which only a random source that failed gives:
/// the masked scalar is below the group's order, so any other gives a point.
fn scalarMult(y: [32]u8, g: Ristretto255) error{BadRandom}!Public {
    if (std.mem.allEqual(u8, &y, 0)) return error.BadRandom;
    return (g.mul(y) catch return error.BadRandom).toBytes();
}

/// scalar_mult_vfy: the point decoded and multiplied; `Identity` for an encoding that does
/// not decode, or a result that is the identity, as the draft's abort.
fn scalarMultVfy(y: [32]u8, x: Public) error{Identity}!Public {
    const point = Ristretto255.fromBytes(x) catch return error.Identity;
    const k = (point.mul(y) catch return error.Identity).toBytes();
    if (std.mem.allEqual(u8, &k, 0)) return error.Identity;
    return k;
}

/// One run's secrets, from K and both points.
const Run = struct {
    isk: [Sha512.digest_length]u8,
    ya: Public,
    yb: Public,
    sid: Sid,

    fn of(challenge: Challenge, k: Public, yb: Public) Run {
        return .{ .isk = isk(&challenge.sid, &k, &challenge.public, ad_a, &yb, ad_b), .ya = challenge.public, .yb = yb, .sid = challenge.sid };
    }

    /// The draft's confirmation (section 10.4): a MAC key from the sid and ISK, and each
    /// side's tag over its own point and associated data.
    fn macKey(self: Run) [Sha512.digest_length]u8 {
        var h = Sha512.init(.{});
        h.update("CPaceMac");
        h.update(&self.sid);
        h.update(&self.isk);
        return h.finalResult();
    }

    fn tagA(self: Run) Tag {
        return tagOver(&self.macKey(), &self.ya, ad_a);
    }

    fn tagB(self: Run) Tag {
        return tagOver(&self.macKey(), &self.yb, ad_b);
    }

    /// What both ends keep: a hash of ISK under a label of ours.
    fn session(self: Run) Key {
        var h = Sha512.init(.{});
        h.update("zlktr 9P2000 session");
        h.update(&self.isk);
        return h.finalResult();
    }
};

/// ISK = H(lv_cat(DSI || "_ISK", sid, K) || transcript_ir(Ya, ADa, Yb, ADb)).
fn isk(sid: []const u8, k: []const u8, ya: []const u8, ada: []const u8, yb: []const u8, adb: []const u8) [Sha512.digest_length]u8 {
    var cat: Cat(256) = .{};
    cat.lv(dsi ++ "_ISK");
    cat.lv(sid);
    cat.lv(k);
    cat.lv(ya);
    cat.lv(ada);
    cat.lv(yb);
    cat.lv(adb);
    var out: [Sha512.digest_length]u8 = undefined;
    Sha512.hash(cat.slice(), &out, .{});
    return out;
}

fn tagOver(key: []const u8, y: []const u8, ad: []const u8) Tag {
    var cat: Cat(128) = .{};
    cat.lv(y);
    cat.lv(ad);
    var out: Tag = undefined;
    HmacSha512.create(&out, cat.slice(), key);
    return out;
}

/// The resume's transcript: lv_cat of a label, the server's uid, the client's, the sid, the
/// server's point and the client's. Both uids are in it, so a tag made for one pair of
/// devices, or one reflected back to its maker, does not check for another.
const resume_label = "zlktr 9P2000 resume";
const resume_transcript_bytes = 1 + resume_label.len + 1 + 8 + 1 + 8 + 1 + 16 + 1 + 32 + 1 + 32;

fn resumeTranscript(server: Uid, client: Uid, sid: *const Sid, server_point: *const Public, client_point: *const Public) [resume_transcript_bytes]u8 {
    var cat: Cat(resume_transcript_bytes) = .{};
    cat.lv(resume_label);
    cat.lv(&std.mem.toBytes(std.mem.nativeToLittle(u64, server.value())));
    cat.lv(&std.mem.toBytes(std.mem.nativeToLittle(u64, client.value())));
    cat.lv(sid);
    cat.lv(server_point);
    cat.lv(client_point);
    std.debug.assert(cat.len == resume_transcript_bytes);
    return cat.bytes;
}

/// A resume's tag: HMAC-SHA512 under the kept key over a label naming the side and the
/// transcript.
fn resumeTag(session: *const Key, comptime side: []const u8, transcript: *const [resume_transcript_bytes]u8) Tag {
    var h = HmacSha512.init(session);
    h.update("zlktr 9P2000 resume " ++ side);
    h.update(transcript);
    var out: Tag = undefined;
    h.final(&out);
    return out;
}

/// The resume's scalar, apart from the code's: SHA-512 of a label and the offer's random
/// bytes, its first 32 bytes masked as the draft's sample_scalar.
fn resumeScalar(random: Random) [32]u8 {
    var h = Sha512.init(.{});
    h.update("zlktr 9P2000 resume scalar");
    h.update(&random);
    return sampleScalar(h.finalResult()[0..32].*);
}

/// What a resume keys a connection from: the kept key and the exchange's point.
fn resumedSecret(session: *const Key, e: *const Public) [Sha512.digest_length + 32]u8 {
    return session.* ++ e.*;
}

/// SHA-512 of the challenge's record and the response's, as they crossed.
fn transcriptHash(challenge: Challenge, response: Response) [Sha512.digest_length]u8 {
    var c: [challenge_bytes]u8 = undefined;
    challenge.encode(&c);
    var r: [response_bytes]u8 = undefined;
    response.encode(&r);
    var h = Sha512.init(.{});
    h.update(&c);
    h.update(&r);
    return h.finalResult();
}

/// The key schedule, for a pairing and a resume alike: HKDF-SHA512, extracted from the
/// exchange's secret under a label of ours, expanded under a label for each output and the
/// transcript's hash.
fn schedule(secret: []const u8, transcript: *const [Sha512.digest_length]u8) Keys {
    const prk = HkdfSha512.extract("zlktr 9P2000 keys", secret);
    return .{
        .to_server = expand(&prk, "zlktr 9P2000 to server", transcript),
        .to_client = expand(&prk, "zlktr 9P2000 to client", transcript),
        .binding = expand(&prk, "zlktr 9P2000 binding", transcript),
    };
}

fn expand(prk: *const [HkdfSha512.prk_length]u8, comptime label: []const u8, transcript: *const [Sha512.digest_length]u8) [32]u8 {
    var info: [label.len + Sha512.digest_length]u8 = undefined;
    @memcpy(info[0..label.len], label);
    @memcpy(info[label.len..], transcript);
    var out: [32]u8 = undefined;
    HkdfSha512.expand(&out, &info, prk.*);
    return out;
}

/// LEB128's length for `n`.
fn prependLenBytes(n: usize) usize {
    var bytes: usize = 1;
    var v = n >> 7;
    while (v != 0) : (v >>= 7) bytes += 1;
    return bytes;
}

/// lv_cat into a fixed buffer: each field after its LEB128 length. Overflow is a bug of
/// this file's (every field it adds is of a size known here), so it is checked by assert.
fn Cat(comptime capacity: usize) type {
    return struct {
        bytes: [capacity]u8 = undefined,
        len: usize = 0,

        fn slice(self: *const @This()) []const u8 {
            return self.bytes[0..self.len];
        }

        fn prependLen(self: *@This(), n: usize) void {
            var v = n;
            while (true) {
                std.debug.assert(self.len < capacity);
                const byte: u8 = @intCast(v & 0x7F);
                v >>= 7;
                self.bytes[self.len] = if (v != 0) byte | 0x80 else byte;
                self.len += 1;
                if (v == 0) break;
            }
        }

        fn lv(self: *@This(), data: []const u8) void {
            self.prependLen(data.len);
            std.debug.assert(data.len <= capacity - self.len);
            @memcpy(self.bytes[self.len..][0..data.len], data);
            self.len += data.len;
        }

        fn lvZeros(self: *@This(), n: usize) void {
            self.prependLen(n);
            std.debug.assert(n <= capacity - self.len);
            @memset(self.bytes[self.len..][0..n], 0);
            self.len += n;
        }
    };
}

const testing = std.testing;

fn hex(comptime text: []const u8) [text.len / 2]u8 {
    var out: [text.len / 2]u8 = undefined;
    _ = std.fmt.hexToBytes(&out, text) catch unreachable;
    return out;
}

test "lv_cat and prepend_len, as the draft's A.1 and A.2 vectors" {
    var a: Cat(256) = .{};
    a.lv("");
    try testing.expectEqualSlices(u8, &hex("00"), a.slice());
    var b: Cat(256) = .{};
    b.lv("1234");
    try testing.expectEqualSlices(u8, &hex("0431323334"), b.slice());
    var c: Cat(256) = .{};
    var ramp: [128]u8 = undefined;
    for (&ramp, 0..) |*x, i| x.* = @intCast(i);
    c.lv(&ramp);
    try testing.expectEqualSlices(u8, &hex("8001"), c.slice()[0..2]);
    try testing.expectEqual(@as(usize, 130), c.len);
    var d: Cat(256) = .{};
    d.lv("1234");
    d.lv("5");
    d.lv("");
    d.lv("678");
    try testing.expectEqualSlices(u8, &hex("043132333401350003363738"), d.slice());
}

// draft-irtf-cfrg-cpace-21, B.3: ristretto255, SHA-512, initiator-responder.
const v_prs = "Password";
const v_ci = hex("0b415f696e69746961746f720b425f726573706f6e646572");
const v_sid = hex("7e4b4791d6a8ef019b936c79fb7f2c57");
const v_ya = hex("da3d23700a9e5699258aef94dc060dfda5ebb61f02a5ea77fad53f4ff0976d08");
const v_yb = hex("d2316b454718c35362d83d69df6320f38578ed5984651435e2949762d900b80d");

test "the generator: its string, its hash and its point, as the draft's B.3 vectors" {
    // The draft's 100 bytes of zero padding.
    const zeros_hex: [200]u8 = @splat('0');
    const s = generatorString(v_prs, &v_ci, &v_sid);
    try testing.expectEqualSlices(u8, &hex("11435061636552697374726574746f3235350850617373776f726464" ++ zeros_hex ++ "180b415f696e69746961746f720b425f726573706f6e646572107e4b4791d6a8ef019b936c79fb7f2c57"), s.slice());
    var h: [64]u8 = undefined;
    Sha512.hash(s.slice(), &h, .{});
    try testing.expectEqualSlices(u8, &hex("da6d3ddc8802fca9058755ffd3ebde08a9c2c74945901a258482a288b6663af06bf645c93cd1c51512307199c80e84908916d983b34af77205f90851a657ee27"), &h);
    try testing.expectEqualSlices(u8, &hex("222b6b195fe84b1652badb6f6a3ae3d24341e7306967f0b8115b40d5698c7e56"), &generator(v_prs, &v_ci, &v_sid).toBytes());
}

test "both points, K and ISK, as the draft's B.3 vectors" {
    const g = generator(v_prs, &v_ci, &v_sid);
    const ya = try scalarMult(v_ya, g);
    const yb = try scalarMult(v_yb, g);
    try testing.expectEqualSlices(u8, &hex("d6bac480f2c386c394efc7c47adb9925dcd2630b64f240c50f8d0eec482b9157"), &ya);
    try testing.expectEqualSlices(u8, &hex("3ea7e0b19560d7c0b0f5734f63b955286dfa8232b5ebe63324e2d9e7433f7258"), &yb);
    const ka = try scalarMultVfy(v_ya, yb);
    const kb = try scalarMultVfy(v_yb, ya);
    try testing.expectEqualSlices(u8, &ka, &kb);
    try testing.expectEqualSlices(u8, &hex("80b69a8a76457ab6a4d7f887a4bf6b55a2f80ac19c333f917a05fc9887c8b40f"), &ka);
    try testing.expectEqualSlices(u8, &hex("b69effbf61b51d56401c0f65601abe428de8206feaaf0e32198896dcae7b35cd2b38950a39dfd5d4a79164614c2984f7daa460b588c1e80c3fa2068af7900447"), &isk(&v_sid, &ka, &ya, "ADa", &yb, "ADb"));
}

test "points the draft says give the identity are refused (B.3.11)" {
    const s = hex("7cd0e075fa7955ba52c02759a6c90dbbfc10e6d40aea8d283e407d88cf538a05");
    try testing.expectError(error.Identity, scalarMultVfy(s, hex("2b3c6b8c4f3800e7aef6864025b4ed79bd599117e427c41bd47d93d654b4a51c")));
    // Y_i2: the identity's own encoding.
    try testing.expectError(error.Identity, scalarMultVfy(s, @splat(0)));
}

test "the scalar multiplication of B.3.10" {
    const s = hex("7cd0e075fa7955ba52c02759a6c90dbbfc10e6d40aea8d283e407d88cf538a05");
    try testing.expectEqualSlices(u8, &hex("7c13645fe790a468f62c39beb7388e541d8405d1ade69d1778c5fe3e7f6b600e"), &try scalarMultVfy(s, hex("2c3c6b8c4f3800e7aef6864025b4ed79bd599117e427c41bd47d93d654b4a51c")));
}

const t0: MonoNs = .from(1_000_000_000);
const server_uid: Uid = .from(0x1111_2222_3333_4444);
const client_uid: Uid = .from(0x5555_6666_7777_8888);

test "a code is six digits, zero-padded" {
    try testing.expectEqualStrings("000042", &codeFrom(42));
    try testing.expectEqualStrings("999999", &codeFrom(999_999));
    try testing.expectEqualStrings("000000", &codeFrom(1_000_000));
}

test "the code typed on the client pairs once; both confirm and hold the same session key" {
    var shown = Shown.issue(123_456, t0);
    const offer = try Offer.make(&shown, server_uid, client_uid, @splat(0xA5), @splat(0x11));
    const client = try pair("123456", offer.challenge, client_uid, @splat(0x22));
    const judged = shown;
    const verdict = judged.judge(offer, client.response, t0.after(1));
    try testing.expect(shown.apply(&judged, true, t0.after(1)));
    const confirmed = client.pending.confirm(verdict.accepted.confirmation) orelse return error.TestUnexpectedResult;
    try testing.expectEqualSlices(u8, &confirmed.session, &verdict.accepted.session);
    // both ends hold the same connection keys, and the two directions differ
    try testing.expectEqual(verdict.accepted.keys, confirmed.keys);
    try testing.expect(!std.mem.eql(u8, &confirmed.keys.to_server, &confirmed.keys.to_client));
    // the code is spent: judged again it gives nothing, and a second acceptance judged
    // against the copy from before does not stand
    try testing.expectEqual(Shown.Verdict.spent, shown.judge(offer, client.response, t0.after(2)));
    try testing.expect(!shown.apply(&judged, true, t0.after(2)));
}

test "a session key resumes, both ways confirmed; another key does not" {
    var shown = Shown.issue(1, t0);
    const first_offer = try Offer.make(&shown, server_uid, client_uid, @splat(1), @splat(2));
    const client = try pair("000001", first_offer.challenge, client_uid, @splat(3));
    const server_session = shown.judge(first_offer, client.response, t0).accepted.session;

    const again = try Offer.make(null, server_uid, client_uid, @splat(4), @splat(5));
    const r = try @"resume"(&client.pending.session, again.challenge, client_uid, @splat(6));
    const accepted = again.resumeWith(&server_session, r.response) orelse return error.TestUnexpectedResult;
    const confirmed = r.pending.confirm(accepted.confirmation) orelse return error.TestUnexpectedResult;
    try testing.expectEqual(accepted.keys, confirmed.keys);
    try testing.expectEqualSlices(u8, &server_session, &confirmed.session);
    var other: Key = server_session;
    other[0] ^= 1;
    try testing.expect(again.resumeWith(&other, r.response) == null);
}

test "a resume and its connection keys, as the vectors made apart from this code" {
    var lines = std.mem.tokenizeScalar(u8, @embedFile("testdata/resume.txt"), '\n');
    var seen: usize = 0;
    while (lines.next()) |line| {
        if (!std.mem.startsWith(u8, line, "resume ")) continue;
        var f = std.mem.tokenizeScalar(u8, line["resume ".len..], ' ');
        var key: Key = undefined;
        _ = try std.fmt.hexToBytes(&key, f.next().?);
        const server: Uid = .from(try std.fmt.parseInt(u64, f.next().?, 16));
        const client: Uid = .from(try std.fmt.parseInt(u64, f.next().?, 16));
        var sid: Sid = undefined;
        _ = try std.fmt.hexToBytes(&sid, f.next().?);
        var random_s: Random = undefined;
        _ = try std.fmt.hexToBytes(&random_s, f.next().?);
        var random_c: Random = undefined;
        _ = try std.fmt.hexToBytes(&random_c, f.next().?);
        var want_challenge: [challenge_bytes]u8 = undefined;
        _ = try std.fmt.hexToBytes(&want_challenge, f.next().?);
        var want_response: [response_bytes]u8 = undefined;
        _ = try std.fmt.hexToBytes(&want_response, f.next().?);
        var want_confirmation: [confirmation_bytes]u8 = undefined;
        _ = try std.fmt.hexToBytes(&want_confirmation, f.next().?);
        var want: Keys = undefined;
        _ = try std.fmt.hexToBytes(&want.to_server, f.next().?);
        _ = try std.fmt.hexToBytes(&want.to_client, f.next().?);
        _ = try std.fmt.hexToBytes(&want.binding, f.next().?);

        const offer = try Offer.make(null, server, client, sid, random_s);
        var c: [challenge_bytes]u8 = undefined;
        offer.challenge.encode(&c);
        try testing.expectEqualSlices(u8, &want_challenge, &c);
        const r = try @"resume"(&key, offer.challenge, client, random_c);
        var rb: [response_bytes]u8 = undefined;
        r.response.encode(&rb);
        try testing.expectEqualSlices(u8, &want_response, &rb);
        const accepted = offer.resumeWith(&key, r.response) orelse return error.TestUnexpectedResult;
        var cb: [confirmation_bytes]u8 = undefined;
        accepted.confirmation.encode(&cb);
        try testing.expectEqualSlices(u8, &want_confirmation, &cb);
        try testing.expectEqual(want, accepted.keys);
        try testing.expectEqual(want, (r.pending.confirm(accepted.confirmation) orelse return error.TestUnexpectedResult).keys);
        seen += 1;
    }
    try testing.expectEqual(@as(usize, 2), seen);
}

test "a resume's tags name both devices: a reflected challenge, another client's, and a moved point do not check" {
    const key: Key = @splat(0x33);
    const offer = try Offer.make(null, server_uid, client_uid, @splat(4), @splat(5));
    // reflected: the server's own challenge answered in the server's name, as a device
    // holding one key both ways would answer its own
    const reflected = try @"resume"(&key, offer.challenge, server_uid, @splat(6));
    try testing.expect(offer.resumeWith(&key, reflected.response) == null);
    // another client's resume of this challenge, under the same key
    const other = try @"resume"(&key, offer.challenge, .from(1), @splat(6));
    try testing.expect(offer.resumeWith(&key, other.response) == null);
    // a point changed on the way
    var moved = (try @"resume"(&key, offer.challenge, client_uid, @splat(6))).response;
    moved.public[0] ^= 1;
    try testing.expect(offer.resumeWith(&key, moved) == null);
    // and the server's own point changed on the way: the client's tag no longer checks
    var changed = offer.challenge;
    changed.resume_point = (try Offer.make(null, server_uid, client_uid, @splat(4), @splat(9))).challenge.resume_point;
    const answered = try @"resume"(&key, changed, client_uid, @splat(6));
    try testing.expect(offer.resumeWith(&key, answered.response) == null);
}

test "two resumes under one kept key make different connection keys" {
    const key: Key = @splat(0x33);
    const first = try Offer.make(null, server_uid, client_uid, @splat(4), @splat(5));
    const second = try Offer.make(null, server_uid, client_uid, @splat(7), @splat(8));
    const a = first.resumeWith(&key, (try @"resume"(&key, first.challenge, client_uid, @splat(6))).response).?;
    const b = second.resumeWith(&key, (try @"resume"(&key, second.challenge, client_uid, @splat(9))).response).?;
    try testing.expect(!std.mem.eql(u8, &a.keys.to_server, &b.keys.to_server));
    try testing.expect(!std.mem.eql(u8, &a.keys.binding, &b.keys.binding));
}

test "a resume refuses a server point that is no point, and a random source of zeros" {
    const key: Key = @splat(0x33);
    var offer = try Offer.make(null, server_uid, client_uid, @splat(4), @splat(5));
    try testing.expectError(error.BadRandom, @"resume"(&key, offer.challenge, client_uid, @splat(0)));
    offer.challenge.resume_point = @splat(0);
    try testing.expectError(error.Refused, @"resume"(&key, offer.challenge, client_uid, @splat(6)));
}

test "a retired kind is named, so the newer end can say the builds differ" {
    try testing.expect(Kind.retired(1));
    try testing.expect(Kind.retired(3));
    try testing.expect(!Kind.retired(@backingInt(Kind.challenge)));
    try testing.expect(!Kind.retired(9));
    var r: [response_bytes]u8 = @splat(0);
    r[0] = 3;
    try testing.expectError(error.Retired, Response.decode(&r));
}

test "the record kinds keep their numbers" {
    try testing.expectEqual(@as(u8, 1), @backingInt(Kind.retired_challenge));
    try testing.expectEqual(@as(u8, 2), @backingInt(Kind.by_code));
    try testing.expectEqual(@as(u8, 3), @backingInt(Kind.retired_by_session));
    try testing.expectEqual(@as(u8, 4), @backingInt(Kind.confirmed));
    try testing.expectEqual(@as(u8, 5), @backingInt(Kind.challenge));
    try testing.expectEqual(@as(u8, 7), @backingInt(Kind.by_session));
}

test "a wrong code costs a try and the client sees no confirmation; the third spends it; so does time" {
    var shown = Shown.issue(111_111, t0);
    const offer = try Offer.make(&shown, server_uid, client_uid, @splat(7), @splat(8));
    const wrong = try pair("222222", offer.challenge, client_uid, @splat(9));
    for (0..constants.ninep.pairing.code_tries) |_| {
        const judged = shown;
        try testing.expectEqual(Shown.Verdict.wrong, judged.judge(offer, wrong.response, t0));
        try testing.expect(!shown.apply(&judged, false, t0));
    }
    try testing.expectEqual(@as(u8, 0), shown.tries_left);
    const right = try pair("111111", offer.challenge, client_uid, @splat(9));
    try testing.expectEqual(Shown.Verdict.spent, shown.judge(offer, right.response, t0));

    var late = Shown.issue(111_111, t0);
    try testing.expectEqual(Shown.Verdict.spent, late.judge(offer, right.response, t0.after(constants.ninep.pairing.code_life_ns)));
}

test "judgings of one code by several connections are applied one at a time: no try is lost, and it is accepted once" {
    var shown = Shown.issue(111_111, t0);
    const offer_a = try Offer.make(&shown, server_uid, client_uid, @splat(7), @splat(8));
    const offer_b = try Offer.make(&shown, server_uid, .from(2), @splat(9), @splat(10));
    // two connections judge wrong responses against copies taken before either is applied
    const wrong_a = try pair("222222", offer_a.challenge, client_uid, @splat(11));
    const wrong_b = try pair("333333", offer_b.challenge, .from(2), @splat(12));
    const copy_a = shown;
    const copy_b = shown;
    try testing.expectEqual(Shown.Verdict.wrong, copy_a.judge(offer_a, wrong_a.response, t0));
    try testing.expectEqual(Shown.Verdict.wrong, copy_b.judge(offer_b, wrong_b.response, t0));
    try testing.expect(!shown.apply(&copy_a, false, t0));
    try testing.expect(!shown.apply(&copy_b, false, t0));
    try testing.expectEqual(constants.ninep.pairing.code_tries - 2, shown.tries_left);
    // both then answer rightly, each judged against its copy: the first applied stands,
    // the second does not
    const right_a = try pair("111111", offer_a.challenge, client_uid, @splat(13));
    const right_b = try pair("111111", offer_b.challenge, .from(2), @splat(14));
    try testing.expect(copy_a.judge(offer_a, right_a.response, t0) == .accepted);
    try testing.expect(copy_b.judge(offer_b, right_b.response, t0) == .accepted);
    try testing.expect(shown.apply(&copy_b, true, t0));
    try testing.expect(!shown.apply(&copy_a, true, t0));
}

test "a judging is not applied to another code, or past the code's minute" {
    var shown = Shown.issue(111_111, t0);
    const judged = shown;
    // a person asked for another code meanwhile
    shown = Shown.issue(222_222, t0.after(1));
    try testing.expect(!shown.apply(&judged, true, t0.after(1)));
    try testing.expect(!shown.apply(&judged, false, t0.after(1)));
    try testing.expectEqual(constants.ninep.pairing.code_tries, shown.tries_left);
    // the same digits shown again later are another showing
    var again = Shown.issue(111_111, t0.after(5));
    try testing.expect(!again.apply(&judged, true, t0.after(5)));
    // its minute out between the judging and its application
    var late = Shown.issue(111_111, t0);
    const before = late;
    try testing.expect(!late.apply(&before, true, t0.after(constants.ninep.pairing.code_life_ns)));
}

test "a client that reached something without the code sees its confirmation refused" {
    var shown = Shown.issue(424_242, t0);
    const offer = try Offer.make(&shown, server_uid, client_uid, @splat(1), @splat(2));
    const client = try pair("424242", offer.challenge, client_uid, @splat(3));
    var forged: Confirmation = .{ .tag = client.pending.expect };
    forged.tag[0] ^= 1;
    try testing.expect(client.pending.confirm(forged) == null);
}

test "a response for another client, a point changed, or the identity does not pair" {
    var shown = Shown.issue(314_159, t0);
    const offer = try Offer.make(&shown, server_uid, client_uid, @splat(1), @splat(2));
    const other_client = try pair("314159", offer.challenge, .from(1), @splat(3));
    try testing.expectEqual(Shown.Verdict.wrong, shown.judge(offer, other_client.response, t0));
    var moved = (try pair("314159", offer.challenge, client_uid, @splat(3))).response;
    moved.public[0] ^= 1;
    try testing.expectEqual(Shown.Verdict.wrong, shown.judge(offer, moved, t0));
    var identity = (try pair("314159", offer.challenge, client_uid, @splat(3))).response;
    identity.public = @splat(0);
    try testing.expectEqual(Shown.Verdict.wrong, shown.judge(offer, identity, t0));
}

test "with no code shown, pairing is refused before anything is sent; a bad code is not a code" {
    const offer = try Offer.make(null, server_uid, client_uid, @splat(1), @splat(2));
    try testing.expectError(error.NoCodeShown, pair("123456", offer.challenge, client_uid, @splat(3)));
    var shown = Shown.issue(1, t0);
    const with_code = try Offer.make(&shown, server_uid, client_uid, @splat(1), @splat(2));
    try testing.expectError(error.NotACode, pair("12345", with_code.challenge, client_uid, @splat(3)));
    try testing.expectError(error.NotACode, pair("12345a", with_code.challenge, client_uid, @splat(3)));
    var bad = with_code.challenge;
    bad.public = hex("2b3c6b8c4f3800e7aef6864025b4ed79bd599117e427c41bd47d93d654b4a51c");
    try testing.expectError(error.Refused, pair("000001", bad, client_uid, @splat(3)));
}

test "the three records go to bytes and back; a wrong kind is malformed" {
    var shown = Shown.issue(271_828, t0);
    const offer = try Offer.make(&shown, server_uid, client_uid, @splat(1), @splat(2));
    var c: [challenge_bytes]u8 = undefined;
    offer.challenge.encode(&c);
    try testing.expectEqual(offer.challenge, try Challenge.decode(&c));
    const client = try pair("271828", offer.challenge, client_uid, @splat(3));
    var r: [response_bytes]u8 = undefined;
    client.response.encode(&r);
    try testing.expectEqual(client.response, try Response.decode(&r));
    const conf: Confirmation = .{ .tag = client.pending.expect };
    var k: [confirmation_bytes]u8 = undefined;
    conf.encode(&k);
    try testing.expectEqual(conf, try Confirmation.decode(&k));
    r[0] = @backingInt(Kind.confirmed);
    try testing.expectError(error.Malformed, Response.decode(&r));
    c[0] = 9;
    try testing.expectError(error.Malformed, Challenge.decode(&c));
    k[0] = @backingInt(Kind.challenge);
    try testing.expectError(error.Malformed, Confirmation.decode(&k));
}

test "a random source that failed and gave zeros is an error, never a stop" {
    var shown = Shown.issue(1, t0);
    try testing.expectError(error.BadRandom, Offer.make(&shown, server_uid, client_uid, @splat(1), @splat(0)));
    const offer = try Offer.make(&shown, server_uid, client_uid, @splat(1), @splat(2));
    try testing.expectError(error.BadRandom, pair("000001", offer.challenge, client_uid, @splat(0)));
    // Only the bits above 252 set: they are masked away, leaving zero.
    var high: Random = @splat(0);
    high[31] = 0xF0;
    try testing.expectError(error.BadRandom, pair("000001", offer.challenge, client_uid, high));
}
