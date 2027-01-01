//! One device's side of discovery on one interface: its own `_zlktr._tcp` records announced
//! and answered, and the other devices that announce one kept while their records live. The
//! same value on the deck and on the desktop. docs/spec/discovery.md, The machine.
//!
//! It is given the time, the interface's address and each datagram received, and gives
//! back the datagrams to send. No I/O, no clock, no random source, no allocation: the
//! platform owns the socket, its join, the interface, and when each call is made. Each call
//! is a bounded amount of work: at most one datagram decoded into storage the value holds,
//! and a scan of the records against each other.
//!
//! The device announces twice, a second apart, when it first has an address and whenever
//! its address changes (RFC 6762, 8.3), and answers a question for its service, its
//! instance or its host. It asks for the service at once, a second later, and then on its
//! period. A device is kept from one datagram that gives its instance's PTR, SRV and TXT and
//! an address of its host, as an answer to a PTR question does, until its records' time to
//! live runs out; a PTR with a time to live of 0 says it is going.
//!
//! The names are made from the uid, so no two devices on a link share one: nothing is
//! probed for (RFC 6762, 8.1).
const std = @import("std");
const constants = @import("constants.zig");
const mdns = @import("mdns.zig");
const ids = @import("ids.zig");
const Text = @import("text.zig").Text;

const Uid = ids.Uid;

/// What a device says it is, in its TXT's `kind`. These are discovery's words, not the
/// stored `DeviceKind`.
pub const Kind = enum {
    desktop,
    deck,
    /// A word this build does not know: shown, never chosen as a desktop.
    other,

    fn word(kind: Kind) []const u8 {
        return @tagName(kind);
    }

    fn of(text: []const u8) Kind {
        if (std.mem.eql(u8, text, "desktop")) return .desktop;
        if (std.mem.eql(u8, text, "deck")) return .deck;
        return .other;
    }
};

/// The longest name kept or announced: the profile's.
pub const name_most = 32;
/// A device's name, held in a value.
pub const Name = Text(name_most);

/// What this device says of itself. A view: `name` and `host_prefix` are copied at `init`.
pub const Announced = struct {
    uid: Uid,
    /// `deck` or `desktop`.
    kind: Kind,
    /// 1 to 32 bytes, as `nameOk` has it.
    name: []const u8,
    /// The host's label is `<host_prefix>-<uid>`: `deck`, `desktop`.
    host_prefix: []const u8,
    /// The TCP listener's port; never 0.
    port: u16,
};

/// A device heard. A value: nothing in it is borrowed.
pub const Peer = struct {
    uid: Uid,
    kind: Kind,
    name: Name,
    /// The first its records give.
    address: [4]u8,
    port: u16,
    /// When its records run out, on the caller's clock.
    until_ns: u64,
};

pub const Shape = struct {
    /// Devices kept.
    peers: u8,
    /// Seconds between questions for the service, after the first two.
    browse_every_s: u32,
    /// What one datagram decoded may hold.
    questions: u8 = 8,
    records: u8 = 16,
};

/// What is next to be done, and when: a datagram to send (`send`), or peers to let go
/// (`expire`).
pub const Due = struct {
    /// On the caller's clock; 0 for now.
    at_ns: u64,
    what: What,

    pub const What = enum {
        /// A question for this device was heard: its records are sent. A caller that
        /// delays its replies delays this one.
        answer,
        announcement,
        /// The question for the service.
        question,
        /// A peer's records run out then.
        expiry,
    };
};

/// Records' times to live, in seconds: RFC 6762's, 120 for those that name the host, 4500
/// for the others (10).
const host_ttl = 120;
const other_ttl = 4500;

/// The service's name: `constants.ninep.service` in `local`.
const service_labels = service: {
    var it = std.mem.splitScalar(u8, constants.ninep.service, '.');
    const first = it.next().?;
    const second = it.next().?;
    break :service [_][]const u8{ first, second, "local" };
};

/// Whether text may be a device's name: 1 to 32 bytes of UTF-8 with no ASCII control
/// character and no DEL.
pub fn nameOk(name: []const u8) bool {
    if (name.len == 0 or name.len > name_most or !std.unicode.utf8ValidateSlice(name)) return false;
    for (name) |c| if (c < 0x20 or c == 0x7f) return false;
    return true;
}

pub fn Discovery(comptime shape: Shape) type {
    if (shape.peers == 0) @compileError("discovery keeps at least one peer");
    return struct {
        const Self = @This();

        uid: Uid,
        kind: Kind,
        port: u16,
        name: Name,
        instance: mdns.Name,
        host: mdns.Name,
        service: mdns.Name,
        /// Where it is reached on the interface; null while it has no address there.
        address: ?[4]u8 = null,
        peers: [shape.peers]?Peer = @splat(null),
        /// Announcements still to make, and when the next is due.
        announce_left: u8 = 0,
        announce_ns: u64 = 0,
        /// When the next question for the service is due, and how many were asked.
        browse_ns: u64 = 0,
        browsed: u32 = 0,
        /// A question for this device was heard: answered at the next `send`.
        asked: bool = false,
        /// The peers changed since `changed` was last asked.
        moved: bool = false,
        /// Where a datagram is decoded: in the value, so nothing large is on a stack. A
        /// failed decode exposes no partial records.
        message: mdns.Message(.{ .questions = shape.questions, .records = shape.records }) = .{},

        /// This device as it announces itself. `BadName` for a name `nameOk` refuses, a
        /// host prefix that is empty or makes a label too long, or a port of 0.
        pub fn init(announced: Announced) error{BadName}!Self {
            if (!nameOk(announced.name) or announced.port == 0) return error.BadName;
            if (announced.host_prefix.len == 0) return error.BadName;
            const hex = announced.uid.text();
            var instance_label: [mdns.label_most]u8 = undefined;
            const instance = std.fmt.bufPrint(&instance_label, "{s}-{s}", .{ announced.name, hex }) catch return error.BadName;
            var host_label: [mdns.label_most]u8 = undefined;
            const host = std.fmt.bufPrint(&host_label, "{s}-{s}", .{ announced.host_prefix, hex }) catch return error.BadName;
            return .{
                .uid = announced.uid,
                .kind = announced.kind,
                .port = announced.port,
                .name = Name.of(announced.name).?, // `nameOk` held it to the longest
                .instance = mdns.Name.of(&.{ instance, service_labels[0], service_labels[1], service_labels[2] }) catch return error.BadName,
                .host = mdns.Name.of(&.{ host, "local" }) catch return error.BadName,
                .service = mdns.Name.of(&service_labels) catch unreachable, // the service's own labels
            };
        }

        /// The interface's address now, null for none. A change is announced again and keeps
        /// the peers; when the address is lost every peer is let go, the browse begins again
        /// at the next one, and nothing is sent until then. A caller that knows the link
        /// itself changed gives null first.
        pub fn addressIs(self: *Self, address: ?[4]u8, now_ns: u64) void {
            if (std.meta.eql(address, self.address)) return;
            const was = self.address;
            self.address = address;
            if (address == null) {
                for (self.peers) |p| if (p != null) {
                    self.moved = true;
                    break;
                };
                self.peers = @splat(null);
                self.asked = false;
                self.announce_left = 0;
                return;
            }
            // where it is reached now is said, twice
            self.announce_left = 2;
            self.announce_ns = now_ns;
            if (was == null) {
                self.browsed = 0;
                self.browse_ns = now_ns;
            }
        }

        /// What is next to be done and when, if anything: one wait covers a datagram to
        /// send and a peer whose records run out.
        pub fn due(self: *const Self) ?Due {
            var next: ?Due = null;
            if (self.address != null) {
                if (self.asked) return .{ .at_ns = 0, .what = .answer };
                if (self.announce_left > 0) next = .{ .at_ns = self.announce_ns, .what = .announcement };
                if (next == null or self.browse_ns < next.?.at_ns) next = .{ .at_ns = self.browse_ns, .what = .question };
            }
            for (self.peers) |p| if (p) |held| {
                if (next == null or held.until_ns < next.?.at_ns) next = .{ .at_ns = held.until_ns, .what = .expiry };
            };
            return next;
        }

        /// The datagram to send now, written into `out`, if one is due: the caller sends it to
        /// the group, and asks again until null. An answer and an announcement are the same
        /// records.
        pub fn send(self: *Self, now_ns: u64, out: []u8) ?[]const u8 {
            if (self.address == null) return null;
            if (self.asked or (self.announce_left > 0 and now_ns >= self.announce_ns)) {
                if (!self.asked) {
                    self.announce_left -= 1;
                    self.announce_ns = now_ns + std.time.ns_per_s;
                }
                self.asked = false;
                return self.announcement(out, false) catch null;
            }
            if (now_ns >= self.browse_ns) {
                self.browsed += 1;
                // at once, a second later, then on the period
                self.browse_ns = now_ns + if (self.browsed == 1) std.time.ns_per_s else @as(u64, shape.browse_every_s) * std.time.ns_per_s;
                var w: mdns.Writer(8) = mdns.Writer(8).init(out, 0, 0) catch return null;
                w.question(.{ .name = self.service, .type = .ptr }) catch return null;
                return w.finish();
            }
            return null;
        }

        /// This device's records, written into `out`: the PTR, the SRV, the TXT, and
        /// its address. With `goodbye`, every time to live is 0:
        /// for the stop. `out` holds 512 bytes for any of them.
        pub fn announcement(self: *const Self, out: []u8, goodbye: bool) mdns.Error![]const u8 {
            const ttl: u32 = if (goodbye) 0 else other_ttl;
            const address_ttl: u32 = if (goodbye) 0 else host_ttl;
            const hex = self.uid.text();
            var uid_pair: [20]u8 = undefined;
            const uid_text = std.fmt.bufPrint(&uid_pair, "uid={s}", .{hex}) catch unreachable;
            var kind_pair: [5 + 8]u8 = undefined;
            const kind_text = std.fmt.bufPrint(&kind_pair, "kind={s}", .{self.kind.word()}) catch unreachable;
            var name_pair: [5 + name_most]u8 = undefined;
            const name_text = std.fmt.bufPrint(&name_pair, "name={s}", .{self.name.slice()}) catch unreachable;
            var w: mdns.Writer(16) = try .init(out, 0, mdns.response_flags);
            try w.record(&.{ .name = self.service, .type = .ptr, .ttl = ttl, .data = .{ .ptr = self.instance } });
            try w.record(&.{ .name = self.instance, .type = .srv, .flush = true, .ttl = address_ttl, .data = .{ .srv = .{ .port = self.port, .target = self.host } } });
            try w.record(&.{ .name = self.instance, .type = .txt, .flush = true, .ttl = ttl, .data = .{ .txt = try .of(&.{ uid_text, kind_text, name_text }) } });
            if (self.address) |a| try w.record(&.{ .name = self.host, .type = .a, .flush = true, .ttl = address_ttl, .data = .{ .a = a } });
            return w.finish();
        }

        /// A datagram heard on the group, at `now_ns`: one the platform has already held to the
        /// interface and, where it can, to a TTL of 255. `bytes` is read during the call. A
        /// malformed datagram changes nothing.
        pub fn heard(self: *Self, bytes: []const u8, now_ns: u64) void {
            self.message.decodeInto(bytes) catch return;
            const m = &self.message;
            if (!m.isResponse()) {
                for (m.questionSlice()) |q| {
                    if (!q.isInternet()) continue;
                    const ours = (q.name.eql(&self.service) and (q.type == .ptr or q.type == .any)) or
                        (q.name.eql(&self.instance) and (q.type == .srv or q.type == .txt or q.type == .any)) or
                        (q.name.eql(&self.host) and (q.type == .a or q.type == .any));
                    if (ours) self.asked = true;
                }
                return;
            }
            const records = m.recordSlice();
            for (records) |*r| {
                if (!usable(r) or r.data != .ptr or !r.name.eql(&self.service)) continue;
                const instance = r.data.ptr;
                if (instance.eql(&self.instance)) continue;
                self.learn(records, &instance, r.ttl, now_ns);
            }
        }

        /// A device from one datagram's records for its instance.
        fn learn(self: *Self, records: []const mdns.Record, instance: *const mdns.Name, ptr_ttl: u32, now_ns: u64) void {
            var srv: ?mdns.Srv = null;
            var txt: ?mdns.Txt = null;
            var ttl: u32 = ptr_ttl;
            for (records) |*r| {
                if (!usable(r) or !r.name.eql(instance)) continue;
                switch (r.data) {
                    .srv => |s| {
                        srv = s;
                        ttl = @min(ttl, r.ttl);
                    },
                    .txt => |t| txt = t,
                    else => {},
                }
            }
            const s = srv orelse return;
            const t = txt orelse return;
            // the profile's TXT: a uid of exactly sixteen hexadecimal digits
            const uid = Uid.parse(t.get("uid") orelse return) orelse return;
            if (uid == self.uid) return;
            if (ptr_ttl == 0) return self.forget(uid);
            if (s.port == 0) return;
            const name = t.get("name") orelse return;
            if (!nameOk(name)) return;
            const address = for (records) |*r| {
                if (usable(r) and r.data == .a and r.name.eql(&s.target)) break r.data.a;
            } else return;
            self.keep(.{
                .uid = uid,
                .kind = .of(t.get("kind") orelse ""),
                .name = Name.of(name).?, // `nameOk` held it to the longest
                .address = address,
                .port = s.port,
                .until_ns = now_ns + @as(u64, ttl) * std.time.ns_per_s,
            });
        }

        fn keep(self: *Self, found: Peer) void {
            const at = for (self.peers, 0..) |p, i| {
                if (p != null and p.?.uid == found.uid) break i;
            } else for (self.peers, 0..) |p, i| {
                if (p == null) break i;
            } else soonest: {
                // full: the one whose records run out first gives way
                var i: usize = 0;
                for (self.peers, 0..) |p, j| if (p.?.until_ns < self.peers[i].?.until_ns) {
                    i = j;
                };
                break :soonest i;
            };
            if (self.peers[at] == null or !same(&self.peers[at].?, &found)) self.moved = true;
            self.peers[at] = found;
        }

        /// Whether two records of a peer say the same of it, its expiry apart: a refresh
        /// is no change.
        fn same(a: *const Peer, b: *const Peer) bool {
            var refreshed = a.*;
            refreshed.until_ns = b.until_ns;
            return std.meta.eql(refreshed, b.*);
        }

        fn forget(self: *Self, uid: Uid) void {
            for (&self.peers) |*p| if (p.* != null and p.*.?.uid == uid) {
                p.* = null;
                self.moved = true;
            };
        }

        fn usable(record: *const mdns.Record) bool {
            return record.isInternet() and record.section != .authority;
        }

        /// Devices whose records ran out by `now_ns`, let go.
        pub fn expire(self: *Self, now_ns: u64) void {
            for (&self.peers) |*p| if (p.* != null and p.*.?.until_ns <= now_ns) {
                p.* = null;
                self.moved = true;
            };
        }

        /// The device of `uid`, if one is kept.
        pub fn peer(self: *const Self, uid: Uid) ?Peer {
            for (self.peers) |p| if (p) |held| if (held.uid == uid) return held;
            return null;
        }

        /// Every place of the table, a device or none.
        pub fn table(self: *const Self) []const ?Peer {
            return &self.peers;
        }

        /// Whether the peers changed since this was last asked.
        pub fn changed(self: *Self) bool {
            defer self.moved = false;
            return self.moved;
        }
    };
}

// ---- tests: a deck's discovery, and the desktop's records as a desktop sends them

const testing = std.testing;
const sec = std.time.ns_per_s;
const browse_every_s = 60;
const D = Discovery(.{ .peers = 4, .browse_every_s = browse_every_s });
const deck_uid: Uid = .from(0x0123_4567_89AB_CDEF);
const desktop_uid: Uid = .from(0xFEDC_BA98_7654_3210);
// a documentation address (RFC 5737)
const deck_address: [4]u8 = .{ 192, 0, 2, 30 };

fn deck() D {
    return D.init(.{ .uid = deck_uid, .kind = .deck, .name = "DECK", .host_prefix = "deck", .port = constants.ninep.port }) catch unreachable;
}

fn query(out: []u8) ![]const u8 {
    var w: mdns.Writer(8) = try .init(out, 0, 0);
    try w.question(.{ .name = try .of(&service_labels), .type = .ptr });
    return w.finish();
}

/// What a desktop's announcement holds, as these tests vary it.
const Desktop = struct {
    goodbye: bool = false,
    section: mdns.Section = .answer,
    uid: []const u8 = "uid=fedcba9876543210",
    kind: []const u8 = "kind=desktop",
    name: []const u8 = "name=Studio",
    port: u16 = constants.ninep.port,
    address: ?[4]u8 = .{ 192, 0, 2, 20 },
};

fn desktopAnswer(out: []u8, d: Desktop) ![]const u8 {
    const instance: mdns.Name = try .of(&.{ "Studio", "_zlktr", "_tcp", "local" });
    const host: mdns.Name = try .of(&.{ "studio", "local" });
    const ttl: u32 = if (d.goodbye) 0 else 4500;
    const address_ttl: u32 = if (d.goodbye) 0 else 120;
    var w: mdns.Writer(16) = try .init(out, 0, mdns.response_flags);
    try w.record(&.{ .name = try .of(&service_labels), .type = .ptr, .section = d.section, .ttl = ttl, .data = .{ .ptr = instance } });
    try w.record(&.{ .name = instance, .type = .srv, .section = d.section, .flush = true, .ttl = address_ttl, .data = .{ .srv = .{ .port = d.port, .target = host } } });
    try w.record(&.{ .name = instance, .type = .txt, .section = d.section, .flush = true, .ttl = ttl, .data = .{ .txt = try .of(&.{ d.uid, d.kind, d.name }) } });
    if (d.address) |a| try w.record(&.{ .name = host, .type = .a, .section = d.section, .flush = true, .ttl = address_ttl, .data = .{ .a = a } });
    return w.finish();
}

const Decoded = mdns.Message(.{ .questions = 2, .records = 8 });

test "with no address nothing is sent; given one, the device announces itself twice a second apart and asks for the service, at once and a second later" {
    var d = deck();
    var out: [512]u8 = undefined;
    try testing.expectEqual(@as(?Due, null), d.due());
    try testing.expectEqual(@as(?[]const u8, null), d.send(0, &out));
    d.addressIs(deck_address, 10 * sec);
    try testing.expectEqual(Due{ .at_ns = 10 * sec, .what = .announcement }, d.due().?);
    const announced = try Decoded.decode(d.send(10 * sec, &out).?);
    try testing.expect(announced.isResponse());
    try testing.expectEqual(@as(usize, 4), announced.recordSlice().len);
    try testing.expectEqualStrings("deck", announced.recordSlice()[2].data.txt.get("kind").?);
    try testing.expectEqualStrings("DECK", announced.recordSlice()[2].data.txt.get("name").?);
    try testing.expectEqual(Due{ .at_ns = 10 * sec, .what = .question }, d.due().?);
    const asking = try Decoded.decode(d.send(10 * sec, &out).?);
    try testing.expectEqual(mdns.Type.ptr, asking.questionSlice()[0].type);
    try testing.expectEqual(@as(?[]const u8, null), d.send(10 * sec + sec / 2, &out));
    try testing.expect(d.send(11 * sec, &out) != null); // the second announcement
    try testing.expect(d.send(11 * sec, &out) != null); // the second question
    try testing.expectEqual(@as(?[]const u8, null), d.send(12 * sec, &out));
    try testing.expectEqual(Due{ .at_ns = 11 * sec + browse_every_s * sec, .what = .question }, d.due().?);
}

test "a question for the service is answered at the next send with the device's records; one for another service is not" {
    var d = deck();
    var out: [512]u8 = undefined;
    d.addressIs(deck_address, 0);
    while (d.send(5 * sec, &out) != null) {}
    var buf: [512]u8 = undefined;
    d.heard(try query(&buf), 6 * sec);
    try testing.expectEqual(Due{ .at_ns = 0, .what = .answer }, d.due().?);
    const answer = try Decoded.decode(d.send(6 * sec, &out).?);
    try testing.expect(answer.isResponse());
    try testing.expectEqual(@as(usize, 4), answer.recordSlice().len);
    var q: [128]u8 = undefined;
    var w: mdns.Writer(8) = try .init(&q, 0, 0);
    try w.question(.{ .name = try .of(&.{ "_other", "_tcp", "local" }), .type = .ptr });
    d.heard(w.finish(), 7 * sec);
    try testing.expect(d.due().?.what != .answer);
    // a question for the host's address is one for this device too
    var host: mdns.Writer(8) = try .init(&q, 0, 0);
    try host.question(.{ .name = d.host, .type = .a });
    d.heard(host.finish(), 8 * sec);
    try testing.expectEqual(Due.What.answer, d.due().?.what);
}

test "losing the address clears the peers; the same address again starts browsing and announcements again" {
    var d = deck();
    var out: [512]u8 = undefined;
    d.addressIs(deck_address, 0);
    while (d.send(0, &out) != null) {}
    while (d.send(sec, &out) != null) {}
    var answer: [512]u8 = undefined;
    d.heard(try desktopAnswer(&answer, .{}), 2 * sec);
    try testing.expect(d.peer(desktop_uid) != null);
    try testing.expect(d.changed());
    try testing.expect(!d.changed());
    d.addressIs(null, 3 * sec);
    try testing.expect(d.changed());
    try testing.expectEqual(@as(?Peer, null), d.peer(desktop_uid));
    try testing.expectEqual(@as(?Due, null), d.due());
    d.addressIs(deck_address, 4 * sec);
    try testing.expect((try Decoded.decode(d.send(4 * sec, &out).?)).isResponse());
    try testing.expect(!(try Decoded.decode(d.send(4 * sec, &out).?)).isResponse());
    try testing.expectEqual(Due{ .at_ns = 5 * sec, .what = .announcement }, d.due().?);
}

test "another address is announced again and keeps the peers; the same one said again is no change" {
    var d = deck();
    var out: [512]u8 = undefined;
    var answer: [512]u8 = undefined;
    d.addressIs(deck_address, 0);
    while (d.send(0, &out) != null) {}
    while (d.send(sec, &out) != null) {}
    d.heard(try desktopAnswer(&answer, .{}), 2 * sec);
    _ = d.changed();
    // a lease renewed to another address
    const other: [4]u8 = .{ 192, 0, 2, 31 };
    d.addressIs(other, 3 * sec);
    try testing.expect(d.peer(desktop_uid) != null);
    try testing.expect(!d.changed());
    try testing.expectEqual(Due{ .at_ns = 3 * sec, .what = .announcement }, d.due().?);
    const announced = try Decoded.decode(d.send(3 * sec, &out).?);
    try testing.expectEqual(other, announced.recordSlice()[3].data.a);
    while (d.send(3 * sec, &out) != null) {}
    const next = d.due();
    d.addressIs(other, 3 * sec + sec / 2);
    try testing.expectEqual(next, d.due());
}

test "a desktop's answer is kept: its uid, kind, name, address and port, until its records run out, which is due" {
    var d = deck();
    var buf: [512]u8 = undefined;
    d.heard(try desktopAnswer(&buf, .{}), 100 * sec);
    const p = d.peer(desktop_uid).?;
    try testing.expectEqual(Kind.desktop, p.kind);
    try testing.expectEqualStrings("Studio", p.name.slice());
    try testing.expectEqual([4]u8{ 192, 0, 2, 20 }, p.address);
    try testing.expectEqual(@as(u16, 5640), p.port);
    try testing.expect(d.changed());
    // heard again with nothing new: its expiry moves and nothing has changed
    d.heard(try desktopAnswer(&buf, .{}), 101 * sec);
    try testing.expect(!d.changed());
    // the SRV's 120 s, the least of its records': with no address of its own, the one
    // thing this device waits for
    try testing.expectEqual(Due{ .at_ns = 221 * sec, .what = .expiry }, d.due().?);
    d.expire(220 * sec);
    try testing.expect(d.peer(p.uid) != null);
    d.expire(221 * sec);
    try testing.expectEqual(@as(?Peer, null), d.peer(p.uid));
    try testing.expect(d.changed());
}

test "a peer heard again with another kind, name, port or address has changed" {
    var d = deck();
    var buf: [512]u8 = undefined;
    d.heard(try desktopAnswer(&buf, .{}), 0);
    try testing.expect(d.changed());
    for ([_]Desktop{ .{ .kind = "kind=deck" }, .{ .name = "name=Studi" }, .{ .port = 5641 }, .{ .address = .{ 192, 0, 2, 21 } } }) |other| {
        d.heard(try desktopAnswer(&buf, other), 0);
        try testing.expect(d.changed());
        d.heard(try desktopAnswer(&buf, .{}), 0);
        try testing.expect(d.changed());
        d.heard(try desktopAnswer(&buf, .{}), 0);
        try testing.expect(!d.changed());
    }
}

test "the device's own announcement heard back is not a peer; a goodbye lets a device go" {
    var d = deck();
    var buf: [512]u8 = undefined;
    d.addressIs(deck_address, 0);
    d.heard(try d.announcement(&buf, false), 0);
    try testing.expectEqual(@as(?Peer, null), d.peer(deck_uid));
    d.heard(try desktopAnswer(&buf, .{}), 0);
    try testing.expect(d.peer(desktop_uid) != null);
    // the same device saying goodbye: its records with a TTL of 0
    d.heard(try desktopAnswer(&buf, .{ .goodbye = true }), 1 * sec);
    try testing.expectEqual(@as(?Peer, null), d.peer(desktop_uid));
    // and this device's own goodbye: every record's time to live 0
    for ((try Decoded.decode(try d.announcement(&buf, true))).recordSlice()) |r| try testing.expectEqual(@as(u32, 0), r.ttl);
}

test "foreign classes and authority records are ignored; a service in the additional section is taken" {
    var d = deck();
    var bytes: [512]u8 = undefined;
    d.heard(try desktopAnswer(&bytes, .{ .section = .authority }), 0);
    try testing.expect(d.peer(desktop_uid) == null);
    const packet = try desktopAnswer(&bytes, .{});
    const service = try mdns.Name.of(&service_labels);
    // The first RR's class follows its uncompressed owner name and type.
    const class_at = constants.mdns.header_bytes + service.len + 2;
    std.mem.writeInt(u16, bytes[class_at..][0..2], 3, .big); // CH, not IN
    d.heard(packet, 0);
    try testing.expect(d.peer(desktop_uid) == null);
    d.heard(try desktopAnswer(&bytes, .{ .section = .additional }), 0);
    try testing.expect(d.peer(desktop_uid) != null);
}

/// An unrelated TXT RR appended to a complete answer. The test controls its raw
/// RDATA so a malformed final string can exercise decode failure atomically.
fn appendTxt(out: []u8, packet_len: usize, data: []const u8) ![]const u8 {
    const owner = try mdns.Name.of(&.{ "_other", "local" });
    var at = packet_len;
    @memcpy(out[at..][0..owner.len], owner.wire());
    at += owner.len;
    std.mem.writeInt(u16, out[at..][0..2], @backingInt(mdns.Type.txt), .big);
    std.mem.writeInt(u16, out[at + 2 ..][0..2], mdns.class_in, .big);
    std.mem.writeInt(u32, out[at + 4 ..][0..4], 120, .big);
    std.mem.writeInt(u16, out[at + 8 ..][0..2], @intCast(data.len), .big);
    at += 10;
    @memcpy(out[at..][0..data.len], data);
    const count = std.mem.readInt(u16, out[6..8], .big);
    std.mem.writeInt(u16, out[6..8], count + 1, .big);
    return out[0 .. at + data.len];
}

test "an unrelated oversized TXT does not hide a desktop; malformed trailing TXT exposes no partial discovery" {
    var d = deck();
    var bytes: [1024]u8 = undefined;
    var text: [257]u8 = undefined;
    text[0] = 255;
    @memset(text[1..256], 'x');
    text[256] = 0;
    var packet = try desktopAnswer(&bytes, .{});
    d.heard(try appendTxt(&bytes, packet.len, &text), 0);
    try testing.expect(d.peer(desktop_uid) != null);
    d.expire(121 * sec);
    try testing.expect(d.peer(desktop_uid) == null);
    packet = try desktopAnswer(&bytes, .{});
    d.heard(try appendTxt(&bytes, packet.len, &.{ 4, 'x' }), 122 * sec);
    try testing.expect(d.peer(desktop_uid) == null);
    try testing.expectEqual(@as(u8, 0), d.message.record_count);
}

test "a desktop whose records give no address is no peer" {
    var d = deck();
    var buf: [512]u8 = undefined;
    d.heard(try desktopAnswer(&buf, .{ .address = null }), 0);
    try testing.expectEqual(@as(?Peer, null), d.peer(desktop_uid));
}

test "a TXT that is not the profile's leaves its instance unusable: a uid not of sixteen digits, no name, a name that is no name; its keys are read whatever their case" {
    var buf: [512]u8 = undefined;
    for ([_]Desktop{
        .{ .uid = "uid=fedcba987654321" },
        .{ .uid = "uid=0fedcba9876543210" },
        .{ .uid = "uid=fedcba98765432zz" },
        .{ .uid = "uid=+edcba9876543210" },
        .{ .uid = "uid=fedc_ba987654321" },
        .{ .uid = "id=fedcba9876543210" },
        .{ .name = "nom=Studio" },
        .{ .name = "name=" },
        .{ .name = "name=a name of more than thirty-two bytes" },
        .{ .name = "name=bell\x07" },
    }) |bad| {
        var d = deck();
        d.heard(try desktopAnswer(&buf, bad), 0);
        try testing.expectEqual(@as(?Peer, null), d.peer(desktop_uid));
        try testing.expect(!d.changed());
    }
    var d = deck();
    d.heard(try desktopAnswer(&buf, .{ .uid = "UID=FEDCBA9876543210", .name = "Name=Studio" }), 0);
    try testing.expectEqualStrings("Studio", d.peer(desktop_uid).?.name.slice());
}

test "what a device may announce: a name, a prefix and a port; each kind says its word" {
    const good: Announced = .{ .uid = deck_uid, .kind = .desktop, .name = "Studio", .host_prefix = "desktop", .port = constants.ninep.port };
    var d = try D.init(good);
    var out: [512]u8 = undefined;
    d.addressIs(deck_address, 0);
    const announced = try Decoded.decode(d.send(0, &out).?);
    try testing.expectEqualStrings("desktop", announced.recordSlice()[2].data.txt.get("kind").?);
    try testing.expectEqualStrings("0123456789abcdef", announced.recordSlice()[2].data.txt.get("uid").?);
    try testing.expect(announced.recordSlice()[1].data.srv.target.eql(&(try mdns.Name.of(&.{ "desktop-0123456789abcdef", "local" }))));
    try testing.expect(announced.recordSlice()[0].data.ptr.eql(&(try mdns.Name.of(&.{ "Studio-0123456789abcdef", "_zlktr", "_tcp", "local" }))));

    var bad = good;
    bad.name = "";
    try testing.expectError(error.BadName, D.init(bad));
    bad = good;
    bad.port = 0;
    try testing.expectError(error.BadName, D.init(bad));
    bad = good;
    bad.host_prefix = "";
    try testing.expectError(error.BadName, D.init(bad));
    bad.host_prefix = "a prefix far too long to leave room for the uid in one label";
    try testing.expectError(error.BadName, D.init(bad));
    try testing.expect(nameOk("Studio B") and !nameOk("") and !nameOk("\xff") and !nameOk("tab\there"));
}

test "a full table gives way to a new device at the place whose records run out first" {
    var d = deck();
    var buf: [512]u8 = undefined;
    const uids = [_][]const u8{ "uid=0000000000000001", "uid=0000000000000002", "uid=0000000000000003", "uid=0000000000000004", "uid=0000000000000005" };
    for (uids[0..4], 0..) |uid, i| d.heard(try desktopAnswer(&buf, .{ .uid = uid }), @as(u64, i) * sec);
    for (1..5) |i| try testing.expect(d.peer(.from(i)) != null);
    d.heard(try desktopAnswer(&buf, .{ .uid = uids[4] }), 10 * sec);
    try testing.expectEqual(@as(?Peer, null), d.peer(.from(1)));
    try testing.expect(d.peer(.from(5)) != null);
}

/// Announcements made apart from this code (tools/discovery_vectors.py), documentation
/// addresses only: what a desktop that builds its records by hand sends.
const vectors = @embedFile("testdata/discovery.txt");

test "the vectors: a desktop's announcement made apart from this code is a peer; its goodbye lets it go; a uid of fifteen digits is no peer" {
    var seen: u32 = 0;
    var lines = std.mem.tokenizeScalar(u8, vectors, '\n');
    while (lines.next()) |line| {
        if (line[0] == '#') continue;
        var fields = std.mem.tokenizeScalar(u8, line, ' ');
        const name = fields.next().?;
        var bytes: [512]u8 = undefined;
        const packet = try std.fmt.hexToBytes(&bytes, fields.next().?);
        var d = deck();
        d.heard(packet, 0);
        const p = d.peer(.from(0x42));
        if (std.mem.eql(u8, name, "desktop-v4")) {
            try testing.expectEqual([4]u8{ 192, 0, 2, 20 }, p.?.address);
            try testing.expectEqualStrings("Studio", p.?.name.slice());
            try testing.expectEqual(@as(u16, 5640), p.?.port);
            try testing.expectEqual(Kind.desktop, p.?.kind);
        } else if (std.mem.eql(u8, name, "desktop-both")) {
            // an AAAA beside the A is a record of a type not read here
            try testing.expectEqual([4]u8{ 192, 0, 2, 20 }, p.?.address);
        } else if (std.mem.eql(u8, name, "desktop-v6")) {
            try testing.expectEqual(@as(?Peer, null), p);
        } else if (std.mem.eql(u8, name, "desktop-goodbye")) {
            try testing.expectEqual(@as(?Peer, null), p);
            // and a device kept before it is let go by it
            var buf: [512]u8 = undefined;
            d.heard(try desktopAnswer(&buf, .{ .uid = "uid=0000000000000042" }), 0);
            try testing.expect(d.peer(.from(0x42)) != null);
            d.heard(packet, sec);
            try testing.expectEqual(@as(?Peer, null), d.peer(.from(0x42)));
        } else if (std.mem.eql(u8, name, "desktop-short-uid")) {
            try testing.expectEqual(@as(?Peer, null), p);
        } else if (std.mem.eql(u8, name, "query-service")) {
            d.addressIs(deck_address, 0);
            var out: [512]u8 = undefined;
            while (d.send(sec, &out) != null) {}
            d.heard(packet, 2 * sec);
            try testing.expectEqual(Due.What.answer, d.due().?.what);
        } else return error.TestUnexpectedResult;
        seen += 1;
    }
    try testing.expectEqual(@as(u32, 6), seen);
}
