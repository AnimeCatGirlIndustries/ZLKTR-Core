//! One device's side of discovery on one interface: its own `_zlktr._tcp` records announced
//! and answered, and the other devices that announce one kept while their records live. The
//! same value on the deck and on the desktop. docs/spec/discovery.md, The machine.
//!
//! It is given the time, the interface's addresses and each datagram received, and gives
//! back the datagrams to send. No I/O, no clock, no random source, no allocation: the
//! platform owns the sockets, one a family, their joins, the interface, and when each call
//! is made. Each call is a bounded amount of work: at most one datagram decoded into
//! storage the value holds, and a scan of the records against each other.
//!
//! The device announces twice, a second apart, when it first has an address and whenever
//! its addresses change (RFC 6762, 8.3), and answers a question for its service, its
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

/// What this device says of itself. A view: `name` and `host_prefix` are copied at `init`.
pub const Announced = struct {
    uid: Uid,
    /// `deck` or `desktop`.
    kind: Kind,
    /// 1 to 32 bytes, as `nameOk` has it.
    name: []const u8,
    /// The host's label is `<host_prefix>-<uid>`: `deck`, `desktop`.
    host_prefix: []const u8,
    /// The TCP listener's port, the same for each family's listener; never 0.
    port: u16,
};

/// The addresses this device is reached at on the interface, each absent or present. Only
/// an address that can be sent from now is given: a new IPv6 address is tentative for about
/// a second, while the kernel looks for a duplicate, and is absent until then.
pub const Addresses = struct {
    v4: ?[4]u8 = null,
    /// The link-local address (`fe80::/10`).
    v6_link: ?[16]u8 = null,
    /// One that is not link-local, when there is one: the caller's choice, and a stable
    /// address, never a temporary one.
    v6_other: ?[16]u8 = null,

    pub fn none(a: Addresses) bool {
        return a.v4 == null and a.v6_link == null and a.v6_other == null;
    }
};

/// A device heard. A value: nothing in it is borrowed.
pub const Peer = struct {
    uid: Uid,
    kind: Kind,
    name: [name_most]u8 = undefined,
    name_len: u8 = 0,
    /// At least one is present. Of several IPv6 addresses the link-local one is kept; it
    /// is reached only on the interface of the machine that heard it, whose index is the
    /// caller's to give as the address's scope.
    address4: ?[4]u8 = null,
    address6: ?[16]u8 = null,
    port: u16,
    /// When its records run out, on the caller's clock.
    until_ns: u64,

    pub fn nameText(self: *const Peer) []const u8 {
        return self.name[0..self.name_len];
    }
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
        name: [name_most]u8,
        name_len: u8,
        instance: mdns.Name,
        host: mdns.Name,
        service: mdns.Name,
        addresses: Addresses = .{},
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
            var hex: [16]u8 = undefined;
            _ = std.fmt.bufPrint(&hex, "{x:0>16}", .{announced.uid.value()}) catch unreachable; // sixteen digits
            var instance_label: [mdns.label_most]u8 = undefined;
            const instance = std.fmt.bufPrint(&instance_label, "{s}-{s}", .{ announced.name, hex }) catch return error.BadName;
            var host_label: [mdns.label_most]u8 = undefined;
            const host = std.fmt.bufPrint(&host_label, "{s}-{s}", .{ announced.host_prefix, hex }) catch return error.BadName;
            var self: Self = .{
                .uid = announced.uid,
                .kind = announced.kind,
                .port = announced.port,
                .name = undefined,
                .name_len = @intCast(announced.name.len),
                .instance = mdns.Name.of(&.{ instance, service_labels[0], service_labels[1], service_labels[2] }) catch return error.BadName,
                .host = mdns.Name.of(&.{ host, "local" }) catch return error.BadName,
                .service = mdns.Name.of(&service_labels) catch unreachable, // the service's own labels
            };
            @memcpy(self.name[0..announced.name.len], announced.name);
            return self;
        }

        /// The interface's addresses now. Any change is announced again. Every peer is let
        /// go, and the browse begun again, when every address is lost or the link-local
        /// IPv6 address becomes another: a candidate belongs to the link it was heard on.
        /// A change of the IPv4 address or of the other IPv6 address alone keeps the peers.
        /// A caller that knows the link itself changed gives no addresses first. With none,
        /// nothing is sent.
        pub fn addressesAre(self: *Self, addresses: Addresses, now_ns: u64) void {
            if (std.meta.eql(addresses, self.addresses)) return;
            const was = self.addresses;
            self.addresses = addresses;
            const another_link = was.v6_link != null and addresses.v6_link != null and !std.mem.eql(u8, &was.v6_link.?, &addresses.v6_link.?);
            if (addresses.none() or another_link) {
                for (self.peers) |p| if (p != null) {
                    self.moved = true;
                    break;
                };
                self.peers = @splat(null);
                self.asked = false;
            }
            if (addresses.none()) {
                self.announce_left = 0;
                self.browsed = 0;
                return;
            }
            // what is reached now is said, twice
            self.announce_left = 2;
            self.announce_ns = now_ns;
            if (was.none() or another_link) {
                self.browsed = 0;
                self.browse_ns = now_ns;
            }
        }

        /// What is next to be done and when, if anything: one wait covers a datagram to
        /// send and a peer whose records run out.
        pub fn due(self: *const Self) ?Due {
            var next: ?Due = null;
            if (!self.addresses.none()) {
                if (self.asked) return .{ .at_ns = 0, .what = .answer };
                if (self.announce_left > 0) next = .{ .at_ns = self.announce_ns, .what = .announcement };
                if (next == null or self.browse_ns < next.?.at_ns) next = .{ .at_ns = self.browse_ns, .what = .question };
            }
            for (self.peers) |p| if (p) |held| {
                if (next == null or held.until_ns < next.?.at_ns) next = .{ .at_ns = held.until_ns, .what = .expiry };
            };
            return next;
        }

        /// The datagram to send now, written into `out`, if one is due: the caller sends it
        /// to each group it has joined, and asks again until null. An answer and an
        /// announcement are the same records.
        pub fn send(self: *Self, now_ns: u64, out: []u8) ?[]const u8 {
            if (self.addresses.none()) return null;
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

        /// This device's records, written into `out`: the PTR, the SRV, the TXT, and an
        /// address record for each address it has. With `goodbye`, every time to live is 0:
        /// for the stop. `out` holds 512 bytes for any of them.
        pub fn announcement(self: *const Self, out: []u8, goodbye: bool) mdns.Error![]const u8 {
            const ttl: u32 = if (goodbye) 0 else other_ttl;
            const address_ttl: u32 = if (goodbye) 0 else host_ttl;
            var hex: [16]u8 = undefined;
            _ = std.fmt.bufPrint(&hex, "{x:0>16}", .{self.uid.value()}) catch unreachable;
            var uid_pair: [20]u8 = undefined;
            const uid_text = std.fmt.bufPrint(&uid_pair, "uid={s}", .{hex}) catch unreachable;
            var kind_pair: [5 + 8]u8 = undefined;
            const kind_text = std.fmt.bufPrint(&kind_pair, "kind={s}", .{self.kind.word()}) catch unreachable;
            var name_pair: [5 + name_most]u8 = undefined;
            const name_text = std.fmt.bufPrint(&name_pair, "name={s}", .{self.name[0..self.name_len]}) catch unreachable;
            var w: mdns.Writer(16) = try .init(out, 0, mdns.response_flags);
            try w.record(&.{ .name = self.service, .type = .ptr, .ttl = ttl, .data = .{ .ptr = self.instance } });
            try w.record(&.{ .name = self.instance, .type = .srv, .flush = true, .ttl = address_ttl, .data = .{ .srv = .{ .port = self.port, .target = self.host } } });
            try w.record(&.{ .name = self.instance, .type = .txt, .flush = true, .ttl = ttl, .data = .{ .txt = try .of(&.{ uid_text, kind_text, name_text }) } });
            if (self.addresses.v4) |a| try w.record(&.{ .name = self.host, .type = .a, .flush = true, .ttl = address_ttl, .data = .{ .a = a } });
            if (self.addresses.v6_link) |a| try w.record(&.{ .name = self.host, .type = .aaaa, .flush = true, .ttl = address_ttl, .data = .{ .aaaa = a } });
            if (self.addresses.v6_other) |a| try w.record(&.{ .name = self.host, .type = .aaaa, .flush = true, .ttl = address_ttl, .data = .{ .aaaa = a } });
            return w.finish();
        }

        /// A datagram heard on either group, at `now_ns`: one the platform has already
        /// held to the interface and, where it can, to a hop limit or TTL of 255. `bytes`
        /// is read during the call. A malformed datagram changes nothing.
        pub fn heard(self: *Self, bytes: []const u8, now_ns: u64) void {
            self.message.decodeInto(bytes) catch return;
            const m = &self.message;
            if (!m.isResponse()) {
                for (m.questionSlice()) |q| {
                    if (!q.isInternet()) continue;
                    const ours = (q.name.eql(&self.service) and (q.type == .ptr or q.type == .any)) or
                        (q.name.eql(&self.instance) and (q.type == .srv or q.type == .txt or q.type == .any)) or
                        (q.name.eql(&self.host) and (q.type == .a or q.type == .aaaa or q.type == .any));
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
            const uid_text = t.get("uid") orelse return;
            if (uid_text.len != 16) return;
            const uid: Uid = .from(std.fmt.parseInt(u64, uid_text, 16) catch return);
            if (uid == self.uid) return;
            if (ptr_ttl == 0) return self.forget(uid);
            if (s.port == 0) return;
            const name = t.get("name") orelse return;
            if (!nameOk(name)) return;
            var device: Peer = .{
                .uid = uid,
                .kind = .of(t.get("kind") orelse ""),
                .port = s.port,
                .until_ns = now_ns + @as(u64, ttl) * std.time.ns_per_s,
            };
            for (records) |*r| {
                if (!usable(r) or !r.name.eql(&s.target)) continue;
                switch (r.data) {
                    .a => |a| if (device.address4 == null) {
                        device.address4 = a;
                    },
                    // the link-local one of several: it is there with no router
                    .aaaa => |a| if (device.address6 == null or (linkLocal(&a) and !linkLocal(&device.address6.?))) {
                        device.address6 = a;
                    },
                    else => {},
                }
            }
            if (device.address4 == null and device.address6 == null) return;
            device.name_len = @intCast(name.len);
            @memcpy(device.name[0..name.len], name);
            self.keep(device);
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
            return a.uid == b.uid and a.kind == b.kind and a.port == b.port and
                std.mem.eql(u8, a.nameText(), b.nameText()) and
                std.meta.eql(a.address4, b.address4) and std.meta.eql(a.address6, b.address6);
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

/// Whether an IPv6 address is link-local (`fe80::/10`).
pub fn linkLocal(address: *const [16]u8) bool {
    return address[0] == 0xfe and address[1] & 0xc0 == 0x80;
}

// ---- tests: a deck's discovery, and the desktop's records as a desktop sends them

const testing = std.testing;
const sec = std.time.ns_per_s;
const browse_every_s = 60;
const D = Discovery(.{ .peers = 4, .browse_every_s = browse_every_s });
const deck_uid: Uid = .from(0x0123_4567_89AB_CDEF);
const desktop_uid: Uid = .from(0xFEDC_BA98_7654_3210);
// documentation addresses (RFC 5737, RFC 3849) and made-up link-local ones
const deck_address: [4]u8 = .{ 192, 0, 2, 30 };
const deck_link: [16]u8 = .{ 0xfe, 0x80, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x30 };
const desktop_link: [16]u8 = .{ 0xfe, 0x80, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x20 };
const desktop_routable: [16]u8 = .{ 0x20, 0x01, 0x0d, 0xb8, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x20 };

fn deck() D {
    return D.init(.{ .uid = deck_uid, .kind = .deck, .name = "DECK", .host_prefix = "deck", .port = 564 }) catch unreachable;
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
    name: []const u8 = "name=Studio",
    v4: bool = true,
    link: bool = false,
    routable: bool = false,
    /// The routable AAAA before the link-local one.
    routable_first: bool = false,
};

fn desktopAnswer(out: []u8, d: Desktop) ![]const u8 {
    const instance: mdns.Name = try .of(&.{ "Studio", "_zlktr", "_tcp", "local" });
    const host: mdns.Name = try .of(&.{ "studio", "local" });
    const ttl: u32 = if (d.goodbye) 0 else 4500;
    const address_ttl: u32 = if (d.goodbye) 0 else 120;
    var w: mdns.Writer(16) = try .init(out, 0, mdns.response_flags);
    try w.record(&.{ .name = try .of(&service_labels), .type = .ptr, .section = d.section, .ttl = ttl, .data = .{ .ptr = instance } });
    try w.record(&.{ .name = instance, .type = .srv, .section = d.section, .flush = true, .ttl = address_ttl, .data = .{ .srv = .{ .port = 5640, .target = host } } });
    try w.record(&.{ .name = instance, .type = .txt, .section = d.section, .flush = true, .ttl = ttl, .data = .{ .txt = try .of(&.{ d.uid, "kind=desktop", d.name }) } });
    if (d.v4) try w.record(&.{ .name = host, .type = .a, .section = d.section, .flush = true, .ttl = address_ttl, .data = .{ .a = .{ 192, 0, 2, 20 } } });
    if (d.routable and d.routable_first) try w.record(&.{ .name = host, .type = .aaaa, .section = d.section, .flush = true, .ttl = address_ttl, .data = .{ .aaaa = desktop_routable } });
    if (d.link) try w.record(&.{ .name = host, .type = .aaaa, .section = d.section, .flush = true, .ttl = address_ttl, .data = .{ .aaaa = desktop_link } });
    if (d.routable and !d.routable_first) try w.record(&.{ .name = host, .type = .aaaa, .section = d.section, .flush = true, .ttl = address_ttl, .data = .{ .aaaa = desktop_routable } });
    return w.finish();
}

const Decoded = mdns.Message(.{ .questions = 2, .records = 8 });

test "with no address nothing is sent; given one, the device announces itself twice a second apart and asks for the service, at once and a second later" {
    var d = deck();
    var out: [512]u8 = undefined;
    try testing.expectEqual(@as(?Due, null), d.due());
    try testing.expectEqual(@as(?[]const u8, null), d.send(0, &out));
    d.addressesAre(.{ .v4 = deck_address }, 10 * sec);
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
    d.addressesAre(.{ .v4 = deck_address }, 0);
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
    // a question for the host's IPv6 address is one for this device too
    var w6: mdns.Writer(8) = try .init(&q, 0, 0);
    try w6.question(.{ .name = d.host, .type = .aaaa });
    d.heard(w6.finish(), 8 * sec);
    try testing.expectEqual(Due.What.answer, d.due().?.what);
}

test "losing every address clears the peers; the same address again starts browsing and announcements again" {
    var d = deck();
    var out: [512]u8 = undefined;
    d.addressesAre(.{ .v4 = deck_address }, 0);
    while (d.send(0, &out) != null) {}
    while (d.send(sec, &out) != null) {}
    var answer: [512]u8 = undefined;
    d.heard(try desktopAnswer(&answer, .{}), 2 * sec);
    try testing.expect(d.peer(desktop_uid) != null);
    try testing.expect(d.changed());
    try testing.expect(!d.changed());
    d.addressesAre(.{}, 3 * sec);
    try testing.expect(d.changed());
    try testing.expectEqual(@as(?Peer, null), d.peer(desktop_uid));
    try testing.expectEqual(@as(?Due, null), d.due());
    d.addressesAre(.{ .v4 = deck_address }, 4 * sec);
    try testing.expect((try Decoded.decode(d.send(4 * sec, &out).?)).isResponse());
    try testing.expect(!(try Decoded.decode(d.send(4 * sec, &out).?)).isResponse());
    try testing.expectEqual(Due{ .at_ns = 5 * sec, .what = .announcement }, d.due().?);
}

test "a change of the IPv4 or the routable IPv6 address is announced again and keeps the peers; another link-local address is another link, and they go" {
    var d = deck();
    var out: [512]u8 = undefined;
    var answer: [512]u8 = undefined;
    d.addressesAre(.{ .v4 = deck_address, .v6_link = deck_link }, 0);
    while (d.send(0, &out) != null) {}
    while (d.send(sec, &out) != null) {}
    d.heard(try desktopAnswer(&answer, .{}), 2 * sec);
    _ = d.changed();
    // a lease renewed to another address; a routable address that appears, and changes
    for ([_]Addresses{
        .{ .v4 = .{ 192, 0, 2, 31 }, .v6_link = deck_link },
        .{ .v4 = .{ 192, 0, 2, 31 }, .v6_link = deck_link, .v6_other = desktop_routable },
        .{ .v6_link = deck_link, .v6_other = desktop_routable },
    }, 3..) |addresses, second| {
        // a time is sixty-four bits whatever the machine's word is
        const at = @as(u64, second) * sec;
        d.addressesAre(addresses, at);
        try testing.expect(d.peer(desktop_uid) != null);
        try testing.expect(!d.changed());
        try testing.expectEqual(Due{ .at_ns = at, .what = .announcement }, d.due().?);
        while (d.send(at, &out) != null) {}
    }
    // the same addresses said again are no change
    d.addressesAre(.{ .v6_link = deck_link, .v6_other = desktop_routable }, 6 * sec);
    try testing.expectEqual(@as(u64, 6 * sec), d.due().?.at_ns);
    var other = deck_link;
    other[15] = 0x31;
    d.addressesAre(.{ .v6_link = other, .v6_other = desktop_routable }, 7 * sec);
    try testing.expectEqual(@as(?Peer, null), d.peer(desktop_uid));
    try testing.expect(d.changed());
}

test "a desktop's answer is kept: its uid, kind, name, address and port, until its records run out, which is due" {
    var d = deck();
    var buf: [512]u8 = undefined;
    d.heard(try desktopAnswer(&buf, .{}), 100 * sec);
    const p = d.peer(desktop_uid).?;
    try testing.expectEqual(Kind.desktop, p.kind);
    try testing.expectEqualStrings("Studio", p.nameText());
    try testing.expectEqual(@as(?[4]u8, .{ 192, 0, 2, 20 }), p.address4);
    try testing.expectEqual(@as(?[16]u8, null), p.address6);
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

test "the device's own announcement heard back is not a peer; a goodbye lets a device go" {
    var d = deck();
    var buf: [512]u8 = undefined;
    d.addressesAre(.{ .v4 = deck_address }, 0);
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

test "both families: the announcement carries an address record for each address; a peer keeps an address of each, the link-local one of several" {
    var d = deck();
    var out: [512]u8 = undefined;
    d.addressesAre(.{ .v4 = deck_address, .v6_link = deck_link, .v6_other = desktop_routable }, 0);
    const announced = try Decoded.decode(d.send(0, &out).?);
    const records = announced.recordSlice();
    try testing.expectEqual(@as(usize, 6), records.len);
    try testing.expectEqual(deck_address, records[3].data.a);
    try testing.expectEqual(deck_link, records[4].data.aaaa);
    try testing.expectEqual(desktop_routable, records[5].data.aaaa);
    for (records[3..]) |r| try testing.expect(r.name.eql(&d.host) and r.flush and r.ttl == 120);

    // IPv6 alone is an announcement: a device on a cable before IPv4 has an address
    var alone = deck();
    alone.addressesAre(.{ .v6_link = deck_link }, 0);
    const six = try Decoded.decode(alone.send(0, &out).?);
    try testing.expectEqual(@as(usize, 4), six.recordSlice().len);
    try testing.expectEqual(mdns.Type.aaaa, six.recordSlice()[3].type);

    var buf: [512]u8 = undefined;
    // a desktop with every address, whichever AAAA comes first
    for ([_]bool{ false, true }) |routable_first| {
        var hears = deck();
        hears.heard(try desktopAnswer(&buf, .{ .link = true, .routable = true, .routable_first = routable_first }), 0);
        const p = hears.peer(desktop_uid).?;
        try testing.expectEqual(@as(?[4]u8, .{ 192, 0, 2, 20 }), p.address4);
        try testing.expectEqual(@as(?[16]u8, desktop_link), p.address6);
    }
    // one with IPv6 alone, link-local or routable
    var hears = deck();
    hears.heard(try desktopAnswer(&buf, .{ .v4 = false, .link = true }), 0);
    try testing.expectEqual(@as(?[4]u8, null), hears.peer(desktop_uid).?.address4);
    try testing.expectEqual(@as(?[16]u8, desktop_link), hears.peer(desktop_uid).?.address6);
    hears.heard(try desktopAnswer(&buf, .{ .v4 = false, .routable = true }), sec);
    try testing.expectEqual(@as(?[16]u8, desktop_routable), hears.peer(desktop_uid).?.address6);
    // heard on the other group with another family: the same peer, by its uid, as last said
    hears.heard(try desktopAnswer(&buf, .{ .link = true }), 2 * sec);
    var kept: usize = 0;
    for (hears.table()) |p| kept += @intFromBool(p != null);
    try testing.expectEqual(@as(usize, 1), kept);
    try testing.expect(hears.peer(desktop_uid).?.address4 != null);
    // and with no address at all it is no peer
    var none = deck();
    none.heard(try desktopAnswer(&buf, .{ .v4 = false }), 0);
    try testing.expectEqual(@as(?Peer, null), none.peer(desktop_uid));
}

test "a TXT that is not the profile's leaves its instance unusable: a uid not of sixteen digits, no name, a name that is no name; its keys are read whatever their case" {
    var buf: [512]u8 = undefined;
    for ([_]Desktop{
        .{ .uid = "uid=fedcba987654321" },
        .{ .uid = "uid=0fedcba9876543210" },
        .{ .uid = "uid=fedcba98765432zz" },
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
    try testing.expectEqualStrings("Studio", d.peer(desktop_uid).?.nameText());
}

test "what a device may announce: a name, a prefix and a port; each kind says its word" {
    const good: Announced = .{ .uid = deck_uid, .kind = .desktop, .name = "Studio", .host_prefix = "desktop", .port = 5640 };
    var d = try D.init(good);
    var out: [512]u8 = undefined;
    d.addressesAre(.{ .v4 = deck_address }, 0);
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
    try testing.expect(linkLocal(&deck_link) and !linkLocal(&desktop_routable));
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

test "the vectors: a desktop's announcement made apart from this code is a peer, with each family's address; its goodbye lets it go; a uid of fifteen digits is no peer" {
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
            try testing.expectEqual(@as(?[4]u8, .{ 192, 0, 2, 20 }), p.?.address4);
            try testing.expectEqual(@as(?[16]u8, null), p.?.address6);
            try testing.expectEqualStrings("Studio", p.?.nameText());
            try testing.expectEqual(@as(u16, 5640), p.?.port);
            try testing.expectEqual(Kind.desktop, p.?.kind);
        } else if (std.mem.eql(u8, name, "desktop-both")) {
            try testing.expectEqual(@as(?[4]u8, .{ 192, 0, 2, 20 }), p.?.address4);
            try testing.expectEqual(@as(?[16]u8, desktop_link), p.?.address6);
        } else if (std.mem.eql(u8, name, "desktop-v6")) {
            try testing.expectEqual(@as(?[4]u8, null), p.?.address4);
            try testing.expectEqual(@as(?[16]u8, desktop_link), p.?.address6);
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
            d.addressesAre(.{ .v4 = deck_address }, 0);
            var out: [512]u8 = undefined;
            while (d.send(sec, &out) != null) {}
            d.heard(packet, 2 * sec);
            try testing.expectEqual(Due.What.answer, d.due().?.what);
        } else return error.TestUnexpectedResult;
        seen += 1;
    }
    try testing.expectEqual(@as(u32, 6), seen);
}
