//! Bounded mDNS messages (RFC 6762), with the A/AAAA/PTR/SRV/TXT records DNS-SD needs.
//! Extracted from zlktr-xz's net/mdns.zig; independent vectors are preserved in
//! testdata/mdns.txt. docs/spec/mdns.md gives the contract and remaining gaps.
//! No I/O, clock or allocation. Decoded values own their bytes; no input is borrowed.
//! Place Message storage before a network thread starts and call decodeInto there.
//!
//! A name is held as its labels in the wire's form, uncompressed: a length byte and the
//! label, to a zero byte. Names compare without regard to ASCII case, as DNS has it.
const std = @import("std");
const c = @import("constants.zig").mdns;

/// The longest name, in the wire's form.
pub const name_most = c.name_bytes;
/// The longest label.
pub const label_most = c.label_bytes;

/// This codec's receive-buffer bound; not a promise that a link carries this MTU.
pub const datagram_most = c.datagram_bytes;

/// The mDNS groups, IPv4 and IPv6, and their port.
pub const group = c.group;
pub const group6 = c.group6;
pub const port = c.port;

pub const Type = enum(u16) {
    a = 1,
    ptr = 12,
    txt = 16,
    aaaa = 28,
    srv = 33,
    any = 255,
    _,
};

/// The Internet class, and the bit above it: in a question, a unicast reply is asked; in a
/// record, the record replaces what a cache holds under its name and type.
pub const class_in = c.class_in;
pub const class_any = c.class_any;
pub const top_bit = c.top_bit;

/// The flags of a response: a reply, authoritative.
pub const response_flags = c.response_flags;

pub const Error = error{
    /// Bytes that are not a DNS message, or a name or a record cut short or too long.
    Malformed,
    /// A buffer, question/record table or datagram bound was exceeded.
    TooMany,
    /// A name that loops, or points forward.
    BadPointer,
    /// A nonzero OPCODE or RCODE; ignored by mDNS receivers.
    Unsupported,
};

/// An owned, uncompressed wire name. Construct with of or decode; its slices borrow
/// this value until it is changed. ASCII case folding leaves other UTF-8 bytes alone.
pub const Name = struct {
    bytes: [name_most]u8 = undefined,
    len: u16 = 0,

    /// A name from its labels; `error.Malformed` for an empty label, one too long, or a
    /// name too long.
    pub fn of(labels: []const []const u8) Error!Name {
        var n: Name = .{};
        for (labels) |label| {
            if (label.len == 0 or label.len > label_most) return error.Malformed;
            if (@as(usize, n.len) + 1 + label.len + 1 > name_most) return error.Malformed;
            n.bytes[n.len] = @intCast(label.len);
            @memcpy(n.bytes[n.len + 1 ..][0..label.len], label);
            n.len += @intCast(1 + label.len);
        }
        n.bytes[n.len] = 0;
        n.len += 1;
        return n;
    }

    pub fn wire(self: *const Name) []const u8 {
        return self.bytes[0..self.len];
    }

    fn valid(self: *const Name) bool {
        if (self.len == 0 or self.len > name_most) return false;
        var at: usize = 0;
        while (at < self.len) {
            const n = self.bytes[at];
            if (n == 0) return at + 1 == self.len;
            if (n > label_most or at + 1 + n >= self.len) return false;
            at += 1 + @as(usize, n);
        }
        return false;
    }

    /// Whether two names are the same, without regard to ASCII case.
    pub fn eql(a: *const Name, b: *const Name) bool {
        return std.ascii.eqlIgnoreCase(a.wire(), b.wire());
    }

    /// The first label.
    pub fn first(self: *const Name) []const u8 {
        if (self.len < 2) return "";
        return self.bytes[1..][0..self.bytes[0]];
    }

    /// The name less its first label: a service instance's service.
    pub fn parent(self: *const Name) Name {
        var n: Name = .{};
        if (self.len < 2) return self.*;
        const skip = 1 + @as(usize, self.bytes[0]);
        n.len = @intCast(self.len - skip);
        @memcpy(n.bytes[0..n.len], self.bytes[skip..self.len]);
        return n;
    }
};

/// Owned question. class excludes the QU bit; ANY matches Internet-class records too.
pub const Question = struct {
    name: Name,
    type: Type,
    class: u16 = class_in,
    /// A unicast reply is asked (the QU bit).
    unicast: bool = false,

    pub fn isInternet(self: *const Question) bool {
        return self.class == class_in or self.class == class_any;
    }
};

pub const Srv = struct { priority: u16 = 0, weight: u16 = 0, port: u16, target: Name };

pub const Data = union(enum) {
    a: [4]u8,
    /// An IPv6 address. A link-local one names no interface: the receiving socket's
    /// interface is its scope.
    aaaa: [16]u8,
    ptr: Name,
    srv: Srv,
    /// A TXT record's strings as they are on the wire, each a length byte and its bytes;
    /// `txt_most` of them at most.
    txt: Txt,
    /// Structurally valid TXT longer than txt_most. Its bytes are not kept; a service
    /// depending on this record is unusable, but unrelated records remain available.
    txt_oversized,
    /// A type or class this codec does not read: opaque RDATA passed over.
    other,
};

/// The longest TXT data kept.
pub const txt_most = c.txt_bytes;

/// Owned TXT bytes. wire/get return slices borrowing this value, never the datagram.
pub const Txt = struct {
    bytes: [txt_most]u8 = undefined,
    len: u8 = 0,

    /// From `key=value` strings.
    pub fn of(pairs: []const []const u8) Error!Txt {
        var t: Txt = .{};
        for (pairs) |pair| {
            if (pair.len > std.math.maxInt(u8) or @as(usize, t.len) + 1 + pair.len > txt_most) return error.Malformed;
            t.bytes[t.len] = @intCast(pair.len);
            @memcpy(t.bytes[t.len + 1 ..][0..pair.len], pair);
            t.len += @intCast(1 + pair.len);
        }
        return t;
    }

    pub fn wire(self: *const Txt) []const u8 {
        return self.bytes[0..self.len];
    }

    /// First case-insensitive key's value, or null. A bare key gives an empty value.
    /// Even a malformed suffix after a matching key makes the whole TXT unusable.
    pub fn get(self: *const Txt, key: []const u8) ?[]const u8 {
        if (!validTxt(self.wire())) return null;
        var at: usize = 0;
        while (at < self.len) {
            const n = self.bytes[at];
            if (at + 1 + n > self.len) return null;
            const s = self.bytes[at + 1 ..][0..n];
            at += 1 + n;
            const eq = std.mem.indexOfScalar(u8, s, '=') orelse s.len;
            if (std.ascii.eqlIgnoreCase(s[0..eq], key)) return if (eq < s.len) s[eq + 1 ..] else "";
        }
        return null;
    }
};

fn validTxt(bytes: []const u8) bool {
    var at: usize = 0;
    while (at < bytes.len) {
        const end = at + 1 + bytes[at];
        if (end > bytes.len) return false;
        at = end;
    }
    return true;
}

/// DNS record section, in wire order. Query answers are known answers; authority
/// records in probes are not response cache entries.
pub const Section = enum(u8) { answer = 0, authority = 1, additional = 2 };

/// Owned decoded record. Inspect data, not type alone: TXT can be txt_oversized.
/// For supported RR types class excludes the flush bit. For opaque/unknown types
/// class preserves all wire bits and flush is false (e.g. OPT's payload-size field).
pub const Record = struct {
    name: Name,
    type: Type,
    class: u16 = class_in,
    section: Section = .answer,
    /// The record replaces what a cache holds (the cache-flush bit).
    flush: bool = false,
    ttl: u32,
    data: Data,

    pub fn isInternet(self: *const Record) bool {
        return self.class == class_in;
    }
};

/// Owned bounded message storage. Slices borrow this value until the next decode.
/// decodeInto writes directly here; on failure counts and header are zero and no
/// partial message is exposed. Input must not alias this storage. Decoding is bounded
/// by the table capacities, datagram_most and name_most, including pointer traversal.
pub fn Message(comptime capacity: struct { questions: u8, records: u8 }) type {
    return struct {
        const Self = @This();

        id: u16 = 0,
        flags: u16 = 0,
        questions: [capacity.questions]Question = undefined,
        question_count: u8 = 0,
        records: [capacity.records]Record = undefined,
        record_count: u8 = 0,

        pub fn isResponse(self: *const Self) bool {
            return self.flags & top_bit != 0;
        }

        pub fn isTruncated(self: *const Self) bool {
            return self.flags & c.truncated_flag != 0;
        }

        pub fn questionSlice(self: *const Self) []const Question {
            return self.questions[0..self.question_count];
        }

        pub fn recordSlice(self: *const Self) []const Record {
            return self.records[0..self.record_count];
        }

        /// Convenience by-value decoder. Network threads should use decodeInto to
        /// avoid putting an entire message table and its return copy on the stack.
        pub fn decode(bytes: []const u8) Error!Self {
            var m: Self = .{};
            try m.decodeInto(bytes);
            return m;
        }

        /// Replace this message from one complete UDP payload. A DNS TC flag is
        /// preserved; actual byte truncation is an error, not partial success.
        pub fn decodeInto(self: *Self, bytes: []const u8) Error!void {
            self.id = 0;
            self.flags = 0;
            self.question_count = 0;
            self.record_count = 0;
            errdefer {
                self.id = 0;
                self.flags = 0;
                self.question_count = 0;
                self.record_count = 0;
            }
            if (bytes.len < c.header_bytes) return error.Malformed;
            if (bytes.len > datagram_most) return error.TooMany;
            self.id = std.mem.readInt(u16, bytes[0..2], .big);
            self.flags = std.mem.readInt(u16, bytes[2..4], .big);
            if (self.flags & c.unsupported_flags != 0) return error.Unsupported;
            const qd = std.mem.readInt(u16, bytes[4..6], .big);
            const an = std.mem.readInt(u16, bytes[6..8], .big);
            const ns = std.mem.readInt(u16, bytes[8..10], .big);
            const ar = std.mem.readInt(u16, bytes[10..12], .big);
            const rr = @as(u32, an) + ns + ar;
            if (qd > capacity.questions or rr > capacity.records) return error.TooMany;
            var at: usize = c.header_bytes;
            for (self.questions[0..qd]) |*q| {
                try readNameInto(&q.name, bytes, &at, bytes.len);
                if (at + 4 > bytes.len) return error.Malformed;
                q.type = @fromBackingInt(std.mem.readInt(u16, bytes[at..][0..2], .big));
                const wire_class = std.mem.readInt(u16, bytes[at + 2 ..][0..2], .big);
                q.class = wire_class & c.class_mask;
                q.unicast = wire_class & top_bit != 0;
                at += 4;
                self.question_count += 1;
            }
            for (self.records[0..rr], 0..) |*r, i| {
                r.section = if (i < an) .answer else if (i < @as(u32, an) + ns) .authority else .additional;
                try readNameInto(&r.name, bytes, &at, bytes.len);
                if (at + 10 > bytes.len) return error.Malformed;
                r.type = @fromBackingInt(std.mem.readInt(u16, bytes[at..][0..2], .big));
                const wire_class = std.mem.readInt(u16, bytes[at + 2 ..][0..2], .big);
                const conventional = switch (r.type) {
                    .a, .aaaa, .ptr, .srv, .txt => true,
                    .any, _ => false,
                };
                r.class = if (conventional) wire_class & c.class_mask else wire_class;
                r.flush = conventional and wire_class & top_bit != 0;
                r.ttl = std.mem.readInt(u32, bytes[at + 4 ..][0..4], .big);
                const length = std.mem.readInt(u16, bytes[at + 8 ..][0..2], .big);
                at += 10;
                if (at + length > bytes.len) return error.Malformed;
                const end = at + length;
                r.data = .other;
                // A foreign class can have another RDATA layout even for a known
                // type. Keep its metadata without decoding it as an Internet RR.
                if (r.isInternet()) switch (r.type) {
                    .a => {
                        if (length != 4) return error.Malformed;
                        r.data = .{ .a = bytes[at..][0..4].* };
                    },
                    .aaaa => {
                        if (length != 16) return error.Malformed;
                        r.data = .{ .aaaa = bytes[at..][0..16].* };
                    },
                    .ptr => {
                        r.data = .{ .ptr = .{} };
                        var p = at;
                        try readNameInto(&r.data.ptr, bytes, &p, end);
                        if (p != end) return error.Malformed;
                    },
                    .srv => {
                        if (length < 7) return error.Malformed;
                        r.data = .{ .srv = .{
                            .priority = std.mem.readInt(u16, bytes[at..][0..2], .big),
                            .weight = std.mem.readInt(u16, bytes[at + 2 ..][0..2], .big),
                            .port = std.mem.readInt(u16, bytes[at + 4 ..][0..2], .big),
                            .target = .{},
                        } };
                        var p = at + 6;
                        try readNameInto(&r.data.srv.target, bytes, &p, end);
                        if (p != end) return error.Malformed;
                    },
                    .txt => {
                        if (!validTxt(bytes[at..end])) return error.Malformed;
                        if (length > txt_most) {
                            r.data = .txt_oversized;
                        } else {
                            r.data = .{ .txt = .{ .len = @intCast(length) } };
                            @memcpy(r.data.txt.bytes[0..length], bytes[at..end]);
                        }
                    },
                    .any, _ => {},
                };
                at = end;
                self.record_count += 1;
            }
            if (at != bytes.len) return error.Malformed;
        }
    };
}

/// Decode directly into caller storage. The original spelling must end within end;
/// compression may refer to earlier bytes outside that RDATA field. Pointer traversal
/// is bounded by the packet size even for malicious label/pointer cycles.
fn readNameInto(n: *Name, bytes: []const u8, at: *usize, end: usize) Error!void {
    n.len = 0;
    var p = at.*;
    var jumped = false;
    // a pointer only ever goes back, so a name ends within the message's length of jumps
    var limit: usize = bytes.len;
    while (true) {
        const boundary = if (jumped) bytes.len else end;
        if (p >= boundary) return error.Malformed;
        const b = bytes[p];
        if (b & 0xC0 == 0xC0) {
            if (p + 1 >= boundary) return error.Malformed;
            const to = (@as(usize, b & 0x3F) << 8) | bytes[p + 1];
            if (to < c.header_bytes or to >= p) return error.BadPointer;
            if (!jumped) at.* = p + 2;
            jumped = true;
            p = to;
            if (limit == 0) return error.BadPointer;
            limit -= 1;
            continue;
        }
        if (b & 0xC0 != 0) return error.Malformed;
        if (b == 0) {
            if (@as(usize, n.len) + 1 > name_most) return error.Malformed;
            n.bytes[n.len] = 0;
            n.len += 1;
            if (!jumped) at.* = p + 1;
            return;
        }
        if (p + 1 + b > boundary or @as(usize, n.len) + 1 + b + 1 > name_most) return error.Malformed;
        @memcpy(n.bytes[n.len..][0 .. 1 + b], bytes[p..][0 .. 1 + b]);
        n.len += 1 + b;
        p += 1 + b;
    }
}

/// A message written into a buffer: the header, then questions and records in order, names
/// compressed against what is already written. `remembered` is how many name suffixes are
/// kept to point back to. The buffer is borrowed until finish's result is no longer used.
/// Failed question/record calls roll back the visible length and compression table;
/// bytes beyond that length are unspecified. Place large Writer values at the caller.
pub fn Writer(comptime remembered: u8) type {
    return struct {
        const Self = @This();
        const Seen = struct { at: u16, len: u16 };

        buffer: []u8,
        at: usize = c.header_bytes,
        questions: u16 = 0,
        answers: u16 = 0,
        authorities: u16 = 0,
        additionals: u16 = 0,
        last_section: Section = .answer,
        seen: [remembered]Seen = undefined,
        seen_count: u8 = 0,

        pub fn init(buffer: []u8, id: u16, flags: u16) Error!Self {
            if (buffer.len < c.header_bytes) return error.TooMany;
            if (flags & c.unsupported_flags != 0) return error.Unsupported;
            @memset(buffer[0..c.header_bytes], 0);
            std.mem.writeInt(u16, buffer[0..2], id, .big);
            std.mem.writeInt(u16, buffer[2..4], flags, .big);
            return .{ .buffer = buffer[0..@min(buffer.len, datagram_most)] };
        }

        fn room(self: *const Self, n: usize) Error!void {
            if (n > self.buffer.len - self.at) return error.TooMany;
        }

        fn int(self: *Self, comptime T: type, v: T) Error!void {
            try self.room(@sizeOf(T));
            std.mem.writeInt(T, self.buffer[self.at..][0..@sizeOf(T)], v, .big);
            self.at += @sizeOf(T);
        }

        /// The suffix of `name` from `from` as it was written at `seen`, if one was.
        fn find(self: *const Self, suffix: []const u8) ?u16 {
            for (self.seen[0..self.seen_count]) |s| {
                if (s.len != suffix.len) continue;
                var written: Name = .{};
                var p: usize = s.at;
                readNameInto(&written, self.buffer[0..self.at], &p, self.at) catch continue;
                if (std.ascii.eqlIgnoreCase(written.wire(), suffix)) return s.at;
            }
            return null;
        }

        fn name(self: *Self, n: *const Name) Error!void {
            if (!n.valid()) return error.Malformed;
            var i: usize = 0;
            while (i < n.len - 1) {
                const suffix = n.bytes[i..n.len];
                if (self.find(suffix)) |to| return self.int(u16, c.pointer_bits | to);
                if (self.at < c.pointer_limit and self.seen_count < remembered) {
                    self.seen[self.seen_count] = .{ .at = @intCast(self.at), .len = @intCast(suffix.len) };
                    self.seen_count += 1;
                }
                const label = 1 + @as(usize, n.bytes[i]);
                try self.room(label);
                @memcpy(self.buffer[self.at..][0..label], n.bytes[i..][0..label]);
                self.at += label;
                i += label;
            }
            try self.room(1);
            self.buffer[self.at] = 0;
            self.at += 1;
        }

        pub fn question(self: *Self, q: Question) Error!void {
            if (self.answers != 0 or self.authorities != 0 or self.additionals != 0 or q.class > c.class_mask) return error.Malformed;
            const before = self.at;
            const seen_before = self.seen_count;
            errdefer {
                self.at = before;
                self.seen_count = seen_before;
            }
            try self.name(&q.name);
            try self.int(u16, @backingInt(q.type));
            try self.int(u16, q.class | if (q.unicast) top_bit else 0);
            self.questions += 1;
        }

        pub fn record(self: *Self, r: *const Record) Error!void {
            if (@backingInt(r.section) < @backingInt(self.last_section) or r.class > c.class_mask) return error.Malformed;
            const matches = switch (r.data) {
                .a => r.type == .a,
                .aaaa => r.type == .aaaa,
                .ptr => r.type == .ptr,
                .srv => r.type == .srv,
                .txt => |*t| r.type == .txt and validTxt(t.wire()),
                .txt_oversized, .other => false,
            };
            if (!matches or r.class != class_in) return error.Malformed;
            if (r.flush and std.mem.readInt(u16, self.buffer[2..4], .big) & top_bit == 0) return error.Malformed;
            const before = self.at;
            const seen_before = self.seen_count;
            errdefer {
                self.at = before;
                self.seen_count = seen_before;
            }
            try self.name(&r.name);
            try self.int(u16, @backingInt(r.type));
            try self.int(u16, r.class | if (r.flush) top_bit else 0);
            try self.int(u32, r.ttl);
            const length_at = self.at;
            try self.int(u16, 0);
            switch (r.data) {
                .a => |a| {
                    try self.room(4);
                    @memcpy(self.buffer[self.at..][0..4], &a);
                    self.at += 4;
                },
                .aaaa => |a| {
                    try self.room(16);
                    @memcpy(self.buffer[self.at..][0..16], &a);
                    self.at += 16;
                },
                .ptr => |*p| try self.name(p),
                .srv => |*s| {
                    try self.int(u16, s.priority);
                    try self.int(u16, s.weight);
                    try self.int(u16, s.port);
                    try self.name(&s.target);
                },
                .txt => |*t| {
                    try self.room(t.len);
                    @memcpy(self.buffer[self.at..][0..t.len], t.wire());
                    self.at += t.len;
                },
                .txt_oversized, .other => unreachable, // validated before writing
            }
            std.mem.writeInt(u16, self.buffer[length_at..][0..2], @intCast(self.at - length_at - 2), .big);
            switch (r.section) {
                .answer => self.answers += 1,
                .authority => self.authorities += 1,
                .additional => self.additionals += 1,
            }
            self.last_section = r.section;
        }

        /// The message's bytes, its counts written.
        pub fn finish(self: *Self) []const u8 {
            std.mem.writeInt(u16, self.buffer[4..6], self.questions, .big);
            std.mem.writeInt(u16, self.buffer[6..8], self.answers, .big);
            std.mem.writeInt(u16, self.buffer[8..10], self.authorities, .big);
            std.mem.writeInt(u16, self.buffer[10..12], self.additionals, .big);
            return self.buffer[0..self.at];
        }
    };
}

const testing = std.testing;

/// A vector's bytes by its name, from `testdata/mdns.txt`.
fn vector(comptime wanted: []const u8, out: []u8) []const u8 {
    var lines = std.mem.tokenizeScalar(u8, @embedFile("testdata/mdns.txt"), '\n');
    while (lines.next()) |line| {
        if (line[0] == '#') continue;
        const space = std.mem.indexOfScalar(u8, line, ' ').?;
        if (!std.mem.eql(u8, line[0..space], wanted)) continue;
        return std.fmt.hexToBytes(out, line[space + 1 ..]) catch unreachable;
    }
    unreachable;
}

const Small = Message(.{ .questions = 4, .records = 8 });
const service = [_][]const u8{ "_zlktr", "_tcp", "local" };

test "a query for every zlktr service, as another implementation writes it: one question, a PTR of _zlktr._tcp.local; ours writes the same bytes" {
    var buf: [512]u8 = undefined;
    const bytes = vector("query-ptr", &buf);
    const m = try Small.decode(bytes);
    try testing.expect(!m.isResponse());
    try testing.expectEqual(@as(usize, 1), m.questionSlice().len);
    const q = m.questionSlice()[0];
    try testing.expectEqual(Type.ptr, q.type);
    try testing.expect(q.name.eql(&try .of(&service)));

    var out: [512]u8 = undefined;
    var w: Writer(8) = try .init(&out, 0, 0);
    try w.question(.{ .name = try .of(&service), .type = .ptr });
    try testing.expectEqualSlices(u8, bytes, w.finish());
}

test "a desktop's answer, compressed as another implementation writes it: its instance, port, target, TXT's uid, kind and name, and its address" {
    var buf: [512]u8 = undefined;
    const m = try Small.decode(vector("desktop-answer", &buf));
    try testing.expect(m.isResponse());
    const r = m.recordSlice();
    try testing.expectEqual(@as(usize, 4), r.len);
    try testing.expect(r[0].name.eql(&try .of(&service)) and !r[0].flush);
    const instance = r[0].data.ptr;
    try testing.expectEqualStrings("Studio", instance.first());
    try testing.expectEqual(@as(u32, 4500), r[0].ttl);
    try testing.expect(r[1].name.eql(&instance) and r[1].flush);
    try testing.expectEqual(@as(u16, 5640), r[1].data.srv.port);
    try testing.expect(r[1].data.srv.target.eql(&try .of(&.{ "studio-mac", "local" })));
    try testing.expectEqualStrings("fedcba9876543210", r[2].data.txt.get("uid").?);
    try testing.expectEqualStrings("desktop", r[2].data.txt.get("kind").?);
    try testing.expectEqualStrings("Studio", r[2].data.txt.get("name").?);
    try testing.expectEqual(@as(?[]const u8, null), r[2].data.txt.get("port"));
    try testing.expect(r[3].name.eql(&r[1].data.srv.target));
    try testing.expectEqual([4]u8{ 192, 0, 2, 20 }, r[3].data.a);
}

test "the deck's announcement, written by our writer, is the bytes another implementation writes for it: the same records, the same compression" {
    var buf: [512]u8 = undefined;
    const want = vector("deck-announce", &buf);
    const instance: Name = try .of(&.{ "DECK-0123456789abcdef", "_zlktr", "_tcp", "local" });
    const host: Name = try .of(&.{ "deck-0123456789abcdef", "local" });
    var out: [512]u8 = undefined;
    var w: Writer(16) = try .init(&out, 0, response_flags);
    try w.record(&.{ .name = try .of(&service), .type = .ptr, .ttl = 4500, .data = .{ .ptr = instance } });
    try w.record(&.{ .name = instance, .type = .srv, .flush = true, .ttl = 120, .data = .{ .srv = .{ .port = @import("constants.zig").ninep.port, .target = host } } });
    try w.record(&.{ .name = instance, .type = .txt, .flush = true, .ttl = 4500, .data = .{ .txt = try .of(&.{ "uid=0123456789abcdef", "kind=deck", "name=DECK" }) } });
    try w.record(&.{ .name = host, .type = .a, .flush = true, .ttl = 120, .data = .{ .a = .{ 192, 0, 2, 30 } } });
    try testing.expectEqualSlices(u8, want, w.finish());
}

/// 2001:db8::30, from the documentation prefix (RFC 3849).
const doc6: [16]u8 = .{ 0x20, 0x01, 0x0d, 0xb8, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x30 };
/// fe80::1234:5678:9abc:def0, a link-local address with a made-up interface id.
const link6: [16]u8 = .{ 0xfe, 0x80, 0, 0, 0, 0, 0, 0, 0x12, 0x34, 0x56, 0x78, 0x9a, 0xbc, 0xde, 0xf0 };

test "an AAAA record round-trips: written as type 28 with 16 bytes of data, read back the same address, its flush and TTL kept" {
    const host: Name = try .of(&.{ "deck-0123456789abcdef", "local" });
    var out: [512]u8 = undefined;
    var w: Writer(8) = try .init(&out, 0, response_flags);
    try w.record(&.{ .name = host, .type = .aaaa, .flush = true, .ttl = 120, .data = .{ .aaaa = link6 } });
    const bytes = w.finish();
    // the type, the class with flush, the TTL, the length and the data follow the header and the name
    const rr = bytes[c.header_bytes + host.len ..];
    try testing.expectEqualSlices(u8, &.{ 0, 28, 0x80, 1, 0, 0, 0, 120, 0, 16 }, rr[0..10]);
    try testing.expectEqualSlices(u8, &link6, rr[10..26]);
    try testing.expectEqual(@as(usize, 26), rr.len);
    const m = try Small.decode(bytes);
    const r = m.recordSlice()[0];
    try testing.expectEqual(Type.aaaa, r.type);
    try testing.expect(r.isInternet() and r.flush and r.name.eql(&host));
    try testing.expectEqual(@as(u32, 120), r.ttl);
    try testing.expectEqual(link6, r.data.aaaa);
    // written again from what was read: the same bytes
    var again: [512]u8 = undefined;
    var w2: Writer(8) = try .init(&again, 0, response_flags);
    try w2.record(&r);
    try testing.expectEqualSlices(u8, bytes, w2.finish());
    // an AAAA's data under A, or an A's under AAAA, is refused
    try testing.expectError(error.Malformed, w2.record(&.{ .name = host, .type = .a, .ttl = 1, .data = .{ .aaaa = doc6 } }));
    try testing.expectError(error.Malformed, w2.record(&.{ .name = host, .type = .aaaa, .ttl = 1, .data = .{ .a = .{ 192, 0, 2, 30 } } }));
}

test "an AAAA record whose data is not 16 bytes is refused as Malformed, and nothing of the message is exposed" {
    const host: Name = try .of(&.{ "deck-0123456789abcdef", "local" });
    for ([_]u16{ 0, 4, 15, 17 }) |length| {
        var bytes: [128]u8 = @splat(0);
        std.mem.writeInt(u16, bytes[2..4], response_flags, .big);
        std.mem.writeInt(u16, bytes[6..8], 1, .big);
        var at: usize = c.header_bytes;
        @memcpy(bytes[at..][0..host.len], host.wire());
        at += host.len;
        std.mem.writeInt(u16, bytes[at..][0..2], @backingInt(Type.aaaa), .big);
        std.mem.writeInt(u16, bytes[at + 2 ..][0..2], class_in, .big);
        std.mem.writeInt(u32, bytes[at + 4 ..][0..4], 120, .big);
        const length_at = at + 8;
        std.mem.writeInt(u16, bytes[length_at..][0..2], length, .big);
        at += 10;
        const kept = @min(length, 16);
        @memcpy(bytes[at..][0..kept], doc6[0..kept]);
        at += length;
        var m: Small = .{};
        try testing.expectError(error.Malformed, m.decodeInto(bytes[0..at]));
        try testing.expectEqual(@as(usize, 0), m.recordSlice().len);
        try testing.expectEqual(@as(u16, 0), m.flags);
        if (length == 15) {
            // one byte more and the length 16: the same bytes are an address
            std.mem.writeInt(u16, bytes[length_at..][0..2], 16, .big);
            bytes[at] = doc6[15];
            try m.decodeInto(bytes[0 .. at + 1]);
            try testing.expectEqual(doc6, m.records[0].data.aaaa);
        }
    }
}

test "a response carrying an A and two AAAA for one host is read whole: the service, its port and every address" {
    const instance: Name = try .of(&.{ "DECK-0123456789abcdef", "_zlktr", "_tcp", "local" });
    const host: Name = try .of(&.{ "deck-0123456789abcdef", "local" });
    var out: [512]u8 = undefined;
    var w: Writer(16) = try .init(&out, 0, response_flags);
    try w.record(&.{ .name = try .of(&service), .type = .ptr, .ttl = 4500, .data = .{ .ptr = instance } });
    try w.record(&.{ .name = instance, .type = .srv, .flush = true, .ttl = 120, .data = .{ .srv = .{ .port = @import("constants.zig").ninep.port, .target = host } } });
    try w.record(&.{ .name = instance, .type = .txt, .flush = true, .ttl = 4500, .data = .{ .txt = try .of(&.{ "uid=0123456789abcdef", "kind=deck", "name=DECK" }) } });
    try w.record(&.{ .name = host, .type = .a, .flush = true, .ttl = 120, .data = .{ .a = .{ 192, 0, 2, 30 } } });
    try w.record(&.{ .name = host, .type = .aaaa, .flush = true, .ttl = 120, .data = .{ .aaaa = doc6 } });
    try w.record(&.{ .name = host, .type = .aaaa, .flush = true, .ttl = 120, .data = .{ .aaaa = link6 } });
    const m = try Small.decode(w.finish());
    const records = m.recordSlice();
    try testing.expectEqual(@as(usize, 6), records.len);
    try testing.expect(records[0].data.ptr.eql(&records[1].name));
    try testing.expectEqualStrings("deck", records[2].data.txt.get("kind").?);
    const target = records[1].data.srv.target;
    try testing.expectEqual(@as(u16, 5640), records[1].data.srv.port);
    var v4: ?[4]u8 = null;
    var v6: [2][16]u8 = undefined;
    var v6_count: usize = 0;
    for (records) |*r| {
        if (!r.name.eql(&target)) continue;
        switch (r.data) {
            .a => |a| v4 = a,
            .aaaa => |a| {
                v6[v6_count] = a;
                v6_count += 1;
            },
            else => return error.TestUnexpectedResult,
        }
    }
    try testing.expectEqual(@as(?[4]u8, .{ 192, 0, 2, 30 }), v4);
    try testing.expectEqual(@as(usize, 2), v6_count);
    try testing.expectEqual(doc6, v6[0]);
    try testing.expectEqual(link6, v6[1]);
}

test "the IPv6 group is ff02::fb, on the IPv4 group's port" {
    try testing.expectEqual([16]u8{ 0xff, 0x02, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xfb }, group6);
    try testing.expectEqual([4]u8{ 224, 0, 0, 251 }, group);
    try testing.expectEqual(@as(u16, 5353), port);
}

test "a message cut short, a name pointing at itself, a pointer forward: each refused" {
    var buf: [512]u8 = undefined;
    try testing.expectError(error.Malformed, Small.decode(vector("malformed-cut", &buf)));
    try testing.expectError(error.BadPointer, Small.decode(vector("malformed-loop", &buf)));
    try testing.expectError(error.BadPointer, Small.decode(vector("malformed-forward", &buf)));
    // more records than the capacity holds
    try testing.expectError(error.TooMany, Message(.{ .questions = 1, .records = 2 }).decode(vector("desktop-answer", &buf)));
}

test "zero question capacity accepts a response and rejects questions without exposing old records" {
    var bytes: [512]u8 = undefined;
    const Responses = Message(.{ .questions = 0, .records = 4 });
    var m = try Responses.decode(vector("desktop-answer", &bytes));
    try testing.expect(m.isResponse());
    try testing.expectEqual(@as(usize, 0), m.questionSlice().len);
    try testing.expectEqual(@as(usize, 4), m.recordSlice().len);
    try testing.expectEqualStrings("Studio", m.records[2].data.txt.get("name").?);
    try testing.expectError(error.TooMany, m.decodeInto(vector("query-ptr", &bytes)));
    try testing.expectEqual(@as(usize, 0), m.recordSlice().len);
    try testing.expectEqual(@as(usize, 0), m.questionSlice().len);
    try testing.expectEqual(@as(u16, 0), m.id);
    try testing.expectEqual(@as(u16, 0), m.flags);
}

test "zero record capacity accepts a query and rejects records without exposing old questions" {
    var bytes: [512]u8 = undefined;
    const Queries = Message(.{ .questions = 1, .records = 0 });
    var m = try Queries.decode(vector("query-ptr", &bytes));
    try testing.expectEqual(@as(usize, 1), m.questionSlice().len);
    try testing.expectEqual(@as(usize, 0), m.recordSlice().len);
    try testing.expect(m.questions[0].name.eql(&try .of(&service)));
    try testing.expectError(error.TooMany, m.decodeInto(vector("desktop-answer", &bytes)));
    try testing.expectEqual(@as(usize, 0), m.questionSlice().len);
    try testing.expectEqual(@as(usize, 0), m.recordSlice().len);
    try testing.expectEqual(@as(u16, 0), m.id);
    try testing.expectEqual(@as(u16, 0), m.flags);
}

test "zero message capacities accept an empty header and reject every nonempty section" {
    var bytes: [c.header_bytes]u8 = @splat(0);
    std.mem.writeInt(u16, bytes[0..2], 42, .big);
    std.mem.writeInt(u16, bytes[2..4], response_flags, .big);
    const Empty = Message(.{ .questions = 0, .records = 0 });
    var m = try Empty.decode(&bytes);
    try testing.expectEqual(@as(u16, 42), m.id);
    try testing.expect(m.isResponse());
    try testing.expectEqual(@as(usize, 0), m.questionSlice().len);
    try testing.expectEqual(@as(usize, 0), m.recordSlice().len);
    for ([_]usize{ 4, 6, 8, 10 }) |at| {
        std.mem.writeInt(u16, bytes[at..][0..2], 1, .big);
        try testing.expectError(error.TooMany, m.decodeInto(&bytes));
        try testing.expectEqual(@as(u16, 0), m.id);
        try testing.expectEqual(@as(u16, 0), m.flags);
        try testing.expectEqual(@as(usize, 0), m.questionSlice().len);
        try testing.expectEqual(@as(usize, 0), m.recordSlice().len);
        std.mem.writeInt(u16, bytes[at..][0..2], 0, .big);
        try m.decodeInto(&bytes);
    }
}

test "zero writer compression capacity emits repeated names without pointers" {
    var reference: [512]u8 = undefined;
    const one = vector("query-ptr", &reference);
    const body = one[c.header_bytes..];
    var expected: [512]u8 = undefined;
    @memcpy(expected[0..one.len], one);
    @memcpy(expected[one.len..][0..body.len], body);
    std.mem.writeInt(u16, expected[4..6], 2, .big);

    var out: [512]u8 = undefined;
    var w: Writer(0) = try .init(&out, 0, 0);
    const q: Question = .{ .name = try .of(&service), .type = .ptr };
    try w.question(q);
    try w.question(q);
    try testing.expectEqualSlices(u8, expected[0 .. one.len + body.len], w.finish());
}

test "a name's labels: an empty one, or one longer than 63, is refused; the first label and the parent" {
    try testing.expectError(error.Malformed, Name.of(&.{ "a", "", "b" }));
    const long: [64]u8 = @splat('x');
    try testing.expectError(error.Malformed, Name.of(&.{&long}));
    const n: Name = try .of(&.{ "Studio", "_zlktr", "_tcp", "local" });
    try testing.expectEqualStrings("Studio", n.first());
    try testing.expect(n.parent().eql(&try .of(&service)));
    try testing.expect(n.eql(&try .of(&.{ "studio", "_ZLKTR", "_tcp", "LOCAL" })));
}

test "reference query preserves QU, TC, classes and all record sections; writer reproduces it" {
    var bytes: [1024]u8 = undefined;
    const want = vector("sections-query", &bytes);
    var m: Small = .{};
    try m.decodeInto(want);
    try testing.expect(!m.isResponse() and m.isTruncated());
    const q = m.questionSlice()[0];
    try testing.expect(q.unicast and q.isInternet());
    try testing.expectEqual(class_in, q.class);
    const records = m.recordSlice();
    try testing.expectEqual(Section.answer, records[0].section);
    try testing.expectEqual(Section.authority, records[1].section);
    try testing.expectEqual(Section.additional, records[2].section);
    try testing.expectEqual(Section.additional, records[3].section);
    var out: [1024]u8 = undefined;
    var w: Writer(16) = try .init(&out, m.id, m.flags);
    try w.question(q);
    for (records) |*r| {
        try testing.expect(r.isInternet() and !r.flush);
        try w.record(r);
    }
    try testing.expectEqualSlices(u8, want, w.finish());
}

test "decodeInto invalidates an old message and all partial records on a malformed TXT suffix" {
    var bytes: [1024]u8 = undefined;
    var m: Small = .{};
    try m.decodeInto(vector("desktop-answer", &bytes));
    try testing.expect(m.recordSlice().len > 0);
    // The first A record is valid; the following TXT has a valid uid before a
    // malformed final string. Neither record may escape the failed decode.
    try testing.expectError(error.Malformed, m.decodeInto(vector("malformed-txt-tail", &bytes)));
    try testing.expectEqual(@as(usize, 0), m.recordSlice().len);
    try testing.expectEqual(@as(usize, 0), m.questionSlice().len);
    try testing.expectEqual(@as(u16, 0), m.id);
    try testing.expectEqual(@as(u16, 0), m.flags);
    try m.decodeInto(vector("query-ptr", &bytes));
    try testing.expectEqual(@as(usize, 1), m.questionSlice().len);
    try testing.expectEqual(@as(usize, 0), m.recordSlice().len);

    var t: Txt = try .of(&.{ "UID=first", "uid=second", "bare" });
    try testing.expectEqualStrings("first", t.get("uid").?);
    try testing.expectEqualStrings("", t.get("BARE").?);
    t.bytes[t.len] = 5; // an otherwise valid key must not hide a malformed tail
    t.len += 1;
    try testing.expectEqual(@as(?[]const u8, null), t.get("uid"));
}

test "large unrelated TXT is explicitly skipped without losing a service; malformed large TXT fails" {
    var bytes: [2048]u8 = undefined;
    var m: Small = .{};
    try m.decodeInto(vector("answer-large-txt", &bytes));
    const records = m.recordSlice();
    try testing.expectEqual(@as(usize, 5), records.len);
    try testing.expectEqual(Type.txt, records[0].type);
    try testing.expect(records[0].data == .txt_oversized);
    try testing.expectEqualStrings("Studio", records[3].data.txt.get("name").?);
    try testing.expect(records[1].data.ptr.eql(&records[2].name));
    try testing.expect(records[2].data.srv.target.eql(&records[4].name));
    try testing.expectError(error.Malformed, m.decodeInto(vector("malformed-large-txt", &bytes)));
    try testing.expectEqual(@as(usize, 0), m.recordSlice().len);
}

test "foreign classes cannot become Internet records and OPT retains its whole class field" {
    var bytes: [512]u8 = undefined;
    var m: Small = .{};
    try m.decodeInto(vector("answer-foreign-class", &bytes));
    const foreign = &m.records[0];
    try testing.expectEqual(@as(u16, 3), foreign.class);
    try testing.expect(foreign.flush and !foreign.isInternet() and foreign.data == .other);
    try m.decodeInto(vector("answer-opt", &bytes));
    try testing.expectEqual(@as(u16, 0x9000), m.records[0].class);
    try testing.expect(!m.records[0].flush and m.records[0].data == .other);

    const query = vector("query-ptr", &bytes);
    std.mem.writeInt(u16, bytes[query.len - 2 ..][0..2], top_bit | 3, .big);
    try m.decodeInto(query);
    try testing.expect(m.questions[0].unicast and !m.questions[0].isInternet());
    std.mem.writeInt(u16, bytes[query.len - 2 ..][0..2], class_any, .big);
    try m.decodeInto(query);
    try testing.expect(m.questions[0].isInternet());
}

test "unsupported opcode or rcode, trailing bytes and capacity overflow expose no message" {
    var bytes: [datagram_most + 1]u8 = undefined;
    const query = vector("query-ptr", &bytes);
    var m: Small = .{};
    for ([_]u16{ 0x0800, 0x0001 }) |flags| {
        std.mem.writeInt(u16, bytes[2..4], flags, .big);
        try testing.expectError(error.Unsupported, m.decodeInto(query));
        try testing.expectEqual(@as(usize, 0), m.questionSlice().len);
        try testing.expectEqual(@as(u16, 0), m.flags);
    }
    // These bits are ignored on receipt, except TC which the scheduler needs.
    std.mem.writeInt(u16, bytes[2..4], 0x07f0, .big);
    try m.decodeInto(query);
    try testing.expect(m.isTruncated());
    bytes[query.len] = 0;
    try testing.expectError(error.Malformed, m.decodeInto(bytes[0 .. query.len + 1]));
    try testing.expectError(error.TooMany, m.decodeInto(&bytes));
    const answer = vector("desktop-answer", &bytes);
    for ([_]usize{ 4, 6, 8, 10 }) |at| std.mem.writeInt(u16, bytes[at..][0..2], 65535, .big);
    try testing.expectError(error.TooMany, m.decodeInto(answer));
    try testing.expectEqual(@as(usize, 0), m.recordSlice().len);
}

test "the full 256-byte mDNS name is decoded and compressed without narrowing lengths" {
    var bytes: [600]u8 = undefined;
    const want = vector("query-long-name", &bytes);
    var m: Small = .{};
    try m.decodeInto(want);
    try testing.expectEqual(@as(u16, 256), m.questions[0].name.len);
    try testing.expect(m.questions[0].name.eql(&m.questions[1].name));
    const a: [63]u8 = @splat('a');
    const b: [63]u8 = @splat('b');
    const cc: [63]u8 = @splat('c');
    const d: [62]u8 = @splat('d');
    const name = try Name.of(&.{ &a, &b, &cc, &d });
    try testing.expect(name.eql(&m.questions[0].name));
    try testing.expectError(error.Malformed, Name.of(&.{ &a, &b, &cc, &a }));
    var out: [600]u8 = undefined;
    var w: Writer(16) = try .init(&out, 0, 0);
    try w.question(.{ .name = name, .type = .a });
    try w.question(.{ .name = name, .type = .a });
    try testing.expectEqualSlices(u8, want, w.finish());
}

test "a failed write rolls back compression and counts; sections and data types cannot be mislabelled" {
    var bytes: [70]u8 = undefined;
    const name = try Name.of(&service);
    var w: Writer(16) = try .init(&bytes, 0, response_flags);
    try w.question(.{ .name = name, .type = .a });
    const before = w.at;
    const remembered = w.seen_count;
    try testing.expectError(error.TooMany, w.record(&.{
        .name = try .of(&.{ "new-host-with-a-long-label", "local" }),
        .type = .txt,
        .ttl = 120,
        .data = .{ .txt = try .of(&.{"payload=xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx"}) },
    }));
    try testing.expectEqual(before, w.at);
    try testing.expectEqual(remembered, w.seen_count);
    try w.record(&.{ .name = name, .type = .a, .ttl = 120, .data = .{ .a = .{ 192, 0, 2, 1 } } });
    const m = try Small.decode(w.finish());
    try testing.expectEqual(@as(usize, 1), m.recordSlice().len);
    try testing.expectError(error.Malformed, w.question(.{ .name = name, .type = .a }));
    try testing.expectError(error.Malformed, w.record(&.{ .name = name, .type = .txt, .ttl = 1, .data = .{ .a = .{ 192, 0, 2, 1 } } }));

    var out: [512]u8 = undefined;
    var ordered: Writer(8) = try .init(&out, 0, response_flags);
    var r: Record = .{ .name = name, .type = .a, .section = .additional, .ttl = 1, .data = .{ .a = .{ 192, 0, 2, 1 } } };
    try ordered.record(&r);
    r.section = .answer;
    try testing.expectError(error.Malformed, ordered.record(&r));
    r.section = .authority;
    try testing.expectError(error.Malformed, ordered.record(&r));
    try testing.expectEqual(@as(usize, 1), (try Small.decode(ordered.finish())).recordSlice().len);
    var query: Writer(8) = try .init(&out, 0, 0);
    r.flush = true;
    try testing.expectError(error.Malformed, query.record(&r));
    try testing.expectError(error.Malformed, query.question(.{ .name = .{}, .type = .a }));
}

test "every cut of an independent packet fails atomically and decoded values own their data" {
    var bytes: [512]u8 = undefined;
    const packet = vector("desktop-answer", &bytes);
    var m: Small = .{};
    for (0..packet.len) |end| {
        if (m.decodeInto(packet[0..end])) |_| return error.TestUnexpectedResult else |_| {}
        try testing.expectEqual(@as(usize, 0), m.questionSlice().len);
        try testing.expectEqual(@as(usize, 0), m.recordSlice().len);
    }
    try m.decodeInto(packet);
    @memset(&bytes, 0);
    try testing.expectEqualStrings("Studio", m.records[2].data.txt.get("name").?);
    try testing.expect(m.records[0].data.ptr.eql(&m.records[1].name));
}

test "every one-byte mutation of reference query and answer remains bounded and failure exposes nothing" {
    var bytes: [512]u8 = undefined;
    var m: Small = .{};
    inline for (.{ "query-ptr", "desktop-answer" }) |which| {
        const packet = vector(which, &bytes);
        for (0..packet.len) |at| {
            const saved = bytes[at];
            for (0..256) |value| {
                bytes[at] = @intCast(value);
                if (m.decodeInto(packet)) |_| {
                    for (m.questionSlice()) |*q| try testing.expect(q.name.valid());
                    for (m.recordSlice()) |*r| {
                        try testing.expect(r.name.valid());
                        switch (r.data) {
                            .ptr => |*n| try testing.expect(n.valid()),
                            .srv => |*s| try testing.expect(s.target.valid()),
                            .txt => |*t| try testing.expect(validTxt(t.wire())),
                            .a, .aaaa, .txt_oversized, .other => {},
                        }
                    }
                } else |_| {
                    try testing.expectEqual(@as(usize, 0), m.questionSlice().len);
                    try testing.expectEqual(@as(usize, 0), m.recordSlice().len);
                }
            }
            bytes[at] = saved;
        }
    }
}
