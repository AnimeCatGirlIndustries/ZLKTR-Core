//! Whole messages of 9P2000 to bytes and back. docs/spec/ninep.md.
//!
//! No I/O, no allocation, no state between calls. `decode` makes a view into the bytes it
//! is handed; `encode` writes into the caller's buffer. Each is one pass over the message,
//! so its work is bounded by the message's length, which is bounded by `msize`.
const std = @import("std");
const p = @import("protocol.zig");

pub const DecodeError = error{
    /// The bytes are not one message of 9P2000 within `msize`: a size that disagrees with
    /// the bytes or exceeds `msize`, an unknown type, a field that runs past the end,
    /// bytes left over, a walk of more than sixteen names, a stat whose own size disagrees
    /// with its fields, or text that is not UTF-8 or holds a zero byte. The refusal's word
    /// is `malformed`.
    Malformed,
};

pub const EncodeError = error{
    /// The buffer is too short, or the message would exceed `msize`.
    NoSpace,
    /// The message cannot be written: a string longer than 65,535 bytes, a stat longer
    /// than 65,535, or text that is not 9P's (`textOk`): what a reader refuses is not written.
    Malformed,
};

/// A decoded message and its tag. A view into the decoded bytes.
pub const Decoded = struct { tag: u16, message: p.Message };

/// The one message in `bytes`, which must be the whole of it: its size field equals
/// `bytes.len`, and that is at most `msize`. The result's text and data are slices of
/// `bytes`, valid while `bytes` is unchanged.
pub fn decode(bytes: []const u8, msize: u32) DecodeError!Decoded {
    if (bytes.len < p.header_bytes or bytes.len > msize) return error.Malformed;
    var r: Reader = .{ .bytes = bytes };
    const size = try r.int(u32);
    if (size != bytes.len) return error.Malformed;
    const ty = p.Type.fromNumber(try r.int(u8)) orelse return error.Malformed;
    const tag = try r.int(u16);
    const message: p.Message = switch (ty) {
        .tversion => .{ .tversion = .{ .msize = try r.int(u32), .version = try r.string() } },
        .rversion => .{ .rversion = .{ .msize = try r.int(u32), .version = try r.string() } },
        .tauth => .{ .tauth = .{ .afid = try r.int(u32), .uname = try r.string(), .aname = try r.string() } },
        .rauth => .{ .rauth = .{ .aqid = try r.qid() } },
        .tattach => .{ .tattach = .{ .fid = try r.int(u32), .afid = try r.int(u32), .uname = try r.string(), .aname = try r.string() } },
        .rattach => .{ .rattach = .{ .qid = try r.qid() } },
        .rerror => .{ .rerror = .{ .ename = try r.string() } },
        .tflush => .{ .tflush = .{ .oldtag = try r.int(u16) } },
        .rflush => .rflush,
        .twalk => walk: {
            const fid = try r.int(u32);
            const newfid = try r.int(u32);
            const count = try r.int(u16);
            if (count > p.max_walk_names) return error.Malformed;
            var names: [p.max_walk_names][]const u8 = @splat("");
            for (names[0..count]) |*name| name.* = try r.string();
            break :walk .{ .twalk = .{ .fid = fid, .newfid = newfid, .count = @intCast(count), .names = names } };
        },
        .rwalk => walk: {
            const count = try r.int(u16);
            if (count > p.max_walk_names) return error.Malformed;
            var qids: [p.max_walk_names]p.Qid = @splat(.{ .type = 0, .version = 0, .path = 0 });
            for (qids[0..count]) |*q| q.* = try r.qid();
            break :walk .{ .rwalk = .{ .count = @intCast(count), .qids = qids } };
        },
        .topen => .{ .topen = .{ .fid = try r.int(u32), .mode = try r.int(u8) } },
        .ropen => .{ .ropen = .{ .qid = try r.qid(), .iounit = try r.int(u32) } },
        .tcreate => .{ .tcreate = .{ .fid = try r.int(u32), .name = try r.string(), .perm = try r.int(u32), .mode = try r.int(u8) } },
        .rcreate => .{ .rcreate = .{ .qid = try r.qid(), .iounit = try r.int(u32) } },
        .tread => .{ .tread = .{ .fid = try r.int(u32), .offset = try r.int(u64), .count = try r.int(u32) } },
        .rread => .{ .rread = .{ .data = try r.counted() } },
        .twrite => .{ .twrite = .{ .fid = try r.int(u32), .offset = try r.int(u64), .data = try r.counted() } },
        .rwrite => .{ .rwrite = .{ .count = try r.int(u32) } },
        .tclunk => .{ .tclunk = .{ .fid = try r.int(u32) } },
        .rclunk => .rclunk,
        .tremove => .{ .tremove = .{ .fid = try r.int(u32) } },
        .rremove => .rremove,
        .tstat => .{ .tstat = .{ .fid = try r.int(u32) } },
        .rstat => .{ .rstat = .{ .stat = try r.statField() } },
        .twstat => .{ .twstat = .{ .fid = try r.int(u32), .stat = try r.statField() } },
        .rwstat => .rwstat,
    };
    if (r.at != bytes.len) return error.Malformed;
    return .{ .tag = tag, .message = message };
}

/// `message` with `tag`, written whole into the start of `buffer`; the bytes written. A
/// message longer than `msize` or than `buffer` is `NoSpace`, and what was written of it
/// means nothing. The strings are copied; nothing is kept.
pub fn encode(buffer: []u8, msize: u32, tag: u16, message: p.Message) EncodeError![]u8 {
    var w: Writer = .{ .bytes = buffer[0..@min(buffer.len, msize)] };
    try w.int(u32, 0); // the size, written last
    try w.int(u8, @backingInt(std.meta.activeTag(message)));
    try w.int(u16, tag);
    switch (message) {
        .tversion, .rversion => |m| {
            try w.int(u32, m.msize);
            try w.string(m.version);
        },
        .tauth => |m| {
            try w.int(u32, m.afid);
            try w.string(m.uname);
            try w.string(m.aname);
        },
        .rauth => |m| try w.qid(m.aqid),
        .tattach => |m| {
            try w.int(u32, m.fid);
            try w.int(u32, m.afid);
            try w.string(m.uname);
            try w.string(m.aname);
        },
        .rattach => |m| try w.qid(m.qid),
        .rerror => |m| try w.string(m.ename),
        .tflush => |m| try w.int(u16, m.oldtag),
        .rflush, .rclunk, .rremove, .rwstat => {},
        .twalk => |m| {
            if (m.count > p.max_walk_names) return error.Malformed;
            try w.int(u32, m.fid);
            try w.int(u32, m.newfid);
            try w.int(u16, m.count);
            for (m.slice()) |name| try w.string(name);
        },
        .rwalk => |m| {
            if (m.count > p.max_walk_names) return error.Malformed;
            try w.int(u16, m.count);
            for (m.slice()) |q| try w.qid(q);
        },
        .topen => |m| {
            try w.int(u32, m.fid);
            try w.int(u8, m.mode);
        },
        .ropen, .rcreate => |m| {
            try w.qid(m.qid);
            try w.int(u32, m.iounit);
        },
        .tcreate => |m| {
            try w.int(u32, m.fid);
            try w.string(m.name);
            try w.int(u32, m.perm);
            try w.int(u8, m.mode);
        },
        .tread => |m| {
            try w.int(u32, m.fid);
            try w.int(u64, m.offset);
            try w.int(u32, m.count);
        },
        .rread => |m| try w.counted(m.data),
        .twrite => |m| {
            try w.int(u32, m.fid);
            try w.int(u64, m.offset);
            try w.counted(m.data);
        },
        .rwrite => |m| try w.int(u32, m.count),
        .tclunk, .tremove, .tstat => |m| try w.int(u32, m.fid),
        .rstat => |m| try w.statField(m.stat),
        .twstat => |m| {
            try w.int(u32, m.fid);
            try w.statField(m.stat);
        },
    }
    std.mem.writeInt(u32, w.bytes[0..4], @intCast(w.at), .little);
    return w.bytes[0..w.at];
}

/// One stat entry as a directory's read carries them, its own size[2] first, written at
/// the start of `buffer`; the bytes written. `NoSpace` for a buffer too short, `Malformed`
/// for text that is not 9P's (`textOk`) or an entry over 65,535 bytes.
pub fn encodeStat(buffer: []u8, stat: p.Stat) EncodeError![]u8 {
    var w: Writer = .{ .bytes = buffer };
    try w.statEntry(stat);
    return buffer[0..w.at];
}

/// The stat entry at the start of `bytes`, as a directory's read carries them, and how many
/// bytes it took: a client walks a directory's data entry by entry. The stat's text is a
/// view into `bytes`, valid while `bytes` is unchanged.
pub fn decodeStat(bytes: []const u8) DecodeError!struct { stat: p.Stat, len: usize } {
    var r: Reader = .{ .bytes = bytes };
    const stat = try r.statEntry();
    return .{ .stat = stat, .len = r.at };
}

/// What a read of a directory gives from `offset`: the longest run of whole stat entries of
/// `listing` that fits in `room`. `offset` is where an earlier read ended (or 0), as 9P
/// asks of a directory's read; an entry is given whole or not at all. Empty at the end
/// alone: `Malformed` for an offset that is neither an entry's start nor the end, when the
/// next entry is larger than `room`, and where `listing`, as far as it is looked at, is not
/// whole entries as `encodeStat` wrote them.
pub fn wholeStats(listing: []const u8, offset: u64, room: usize) error{Malformed}![]const u8 {
    var from: usize = 0;
    while (from < offset) from += try entryLen(listing[from..]);
    if (from != offset) return error.Malformed;
    var end = from;
    while (end < listing.len) {
        const n = try entryLen(listing[end..]);
        if (n > room - (end - from)) break;
        end += n;
    }
    if (end == from and from != listing.len) return error.Malformed;
    return listing[from..end];
}

/// The bytes of the entry `bytes` begins with, by its own size.
fn entryLen(bytes: []const u8) error{Malformed}!usize {
    if (bytes.len < 2) return error.Malformed;
    const n = 2 + @as(usize, std.mem.readInt(u16, bytes[0..2], .little));
    return if (n > bytes.len) error.Malformed else n;
}

/// A cursor over a message's bytes. Every read is checked against the end.
const Reader = struct {
    bytes: []const u8,
    at: usize = 0,

    fn take(self: *Reader, n: usize) DecodeError![]const u8 {
        if (n > self.bytes.len - self.at) return error.Malformed;
        defer self.at += n;
        return self.bytes[self.at..][0..n];
    }

    fn int(self: *Reader, comptime T: type) DecodeError!T {
        const n = @sizeOf(T);
        return std.mem.readInt(T, (try self.take(n))[0..n], .little);
    }

    fn string(self: *Reader) DecodeError![]const u8 {
        const text = try self.take(try self.int(u16));
        if (!textOk(text)) return error.Malformed;
        return text;
    }

    /// count[4] and that many bytes: an `Rread`'s or `Twrite`'s data.
    fn counted(self: *Reader) DecodeError![]const u8 {
        return self.take(try self.int(u32));
    }

    fn qid(self: *Reader) DecodeError!p.Qid {
        return .{ .type = try self.int(u8), .version = try self.int(u32), .path = try self.int(u64) };
    }

    /// n[2] and a stat entry of n bytes, whose own size[2] is n - 2.
    /// n[2] and a stat entry of n bytes, as `Rstat` and `Twstat` carry one.
    fn statField(self: *Reader) DecodeError!p.Stat {
        const n = try self.int(u16);
        if (n > self.bytes.len - self.at) return error.Malformed;
        const start = self.at;
        const stat = try self.statEntry();
        if (self.at - start != n) return error.Malformed;
        return stat;
    }

    /// A stat entry: its own size[2], then that many bytes of fields.
    fn statEntry(self: *Reader) DecodeError!p.Stat {
        const size = try self.int(u16);
        if (size > self.bytes.len - self.at) return error.Malformed;
        const end = self.at + size;
        const stat: p.Stat = .{
            .type = try self.int(u16),
            .dev = try self.int(u32),
            .qid = try self.qid(),
            .mode = try self.int(u32),
            .atime = try self.int(u32),
            .mtime = try self.int(u32),
            .length = try self.int(u64),
            .name = try self.string(),
            .uid = try self.string(),
            .gid = try self.string(),
            .muid = try self.string(),
        };
        if (self.at != end) return error.Malformed;
        return stat;
    }
};

/// A cursor over the caller's buffer. Every write is checked against the end.
const Writer = struct {
    bytes: []u8,
    at: usize = 0,

    fn put(self: *Writer, src: []const u8) EncodeError!void {
        if (src.len > self.bytes.len - self.at) return error.NoSpace;
        @memcpy(self.bytes[self.at..][0..src.len], src);
        self.at += src.len;
    }

    fn int(self: *Writer, comptime T: type, value: T) EncodeError!void {
        var b: [@sizeOf(T)]u8 = undefined;
        std.mem.writeInt(T, &b, value, .little);
        try self.put(&b);
    }

    fn string(self: *Writer, text: []const u8) EncodeError!void {
        if (text.len > std.math.maxInt(u16) or !textOk(text)) return error.Malformed;
        try self.int(u16, @intCast(text.len));
        try self.put(text);
    }

    fn counted(self: *Writer, data: []const u8) EncodeError!void {
        if (data.len > std.math.maxInt(u32)) return error.NoSpace;
        try self.int(u32, @intCast(data.len));
        try self.put(data);
    }

    fn qid(self: *Writer, q: p.Qid) EncodeError!void {
        try self.int(u8, q.type);
        try self.int(u32, q.version);
        try self.int(u64, q.path);
    }

    /// n[2] and the stat entry, as `Rstat` and `Twstat` carry one.
    fn statField(self: *Writer, stat: p.Stat) EncodeError!void {
        const n = stat.encodedBytes();
        if (n > std.math.maxInt(u16)) return error.Malformed;
        try self.int(u16, @intCast(n));
        try self.statEntry(stat);
    }

    /// A stat entry: its own size[2], then its fields.
    fn statEntry(self: *Writer, stat: p.Stat) EncodeError!void {
        const n = stat.encodedBytes();
        if (n > std.math.maxInt(u16)) return error.Malformed;
        try self.int(u16, @intCast(n - 2));
        try self.int(u16, stat.type);
        try self.int(u32, stat.dev);
        try self.qid(stat.qid);
        try self.int(u32, stat.mode);
        try self.int(u32, stat.atime);
        try self.int(u32, stat.mtime);
        try self.int(u64, stat.length);
        try self.string(stat.name);
        try self.string(stat.uid);
        try self.string(stat.gid);
        try self.string(stat.muid);
    }
};

/// Whether `text` may be a string of a message, read or written: UTF-8, with no zero byte
/// (intro(5)). One pass.
pub fn textOk(text: []const u8) bool {
    return std.mem.indexOfScalar(u8, text, 0) == null and std.unicode.utf8ValidateSlice(text);
}

const testing = std.testing;
const big = 64 * 1024;

fn roundTrip(tag: u16, message: p.Message) !void {
    var buffer: [512]u8 = undefined;
    const bytes = try encode(&buffer, big, tag, message);
    const back = try decode(bytes, big);
    try testing.expectEqual(tag, back.tag);
    var again: [512]u8 = undefined;
    try testing.expectEqualSlices(u8, bytes, try encode(&again, big, back.tag, back.message));
}

test "Tversion is laid out as intro(5) says, byte for byte" {
    // size[4]=19 type=100 tag=NOTAG msize[4]=8192 version[s]="9P2000"
    const expected = [_]u8{ 19, 0, 0, 0, 100, 0xFF, 0xFF, 0x00, 0x20, 0, 0, 6, 0 } ++ "9P2000".*;
    var buffer: [64]u8 = undefined;
    const bytes = try encode(&buffer, big, p.no_tag, .{ .tversion = .{ .msize = 8192, .version = "9P2000" } });
    try testing.expectEqualSlices(u8, &expected, bytes);
    const back = try decode(&expected, big);
    try testing.expectEqual(@as(u32, 8192), back.message.tversion.msize);
    try testing.expectEqualStrings("9P2000", back.message.tversion.version);
}

test "Tread and Rread, byte for byte; the data is a view into the message" {
    // size=23 type=116 tag=1 fid=5 offset=0x0102030405060708 count=24576
    const tread = [_]u8{ 23, 0, 0, 0, 116, 1, 0, 5, 0, 0, 0, 8, 7, 6, 5, 4, 3, 2, 1, 0x00, 0x60, 0, 0 };
    var buffer: [64]u8 = undefined;
    try testing.expectEqualSlices(u8, &tread, try encode(&buffer, big, 1, .{ .tread = .{ .fid = 5, .offset = 0x0102030405060708, .count = 24576 } }));
    const rread = [_]u8{ 14, 0, 0, 0, 117, 1, 0, 3, 0, 0, 0, 'a', 'b', 'c' };
    const back = try decode(&rread, big);
    try testing.expectEqualStrings("abc", back.message.rread.data);
    try testing.expect(back.message.rread.data.ptr == rread[11..].ptr);
}

/// One of every message, with text and data to mutate.
fn samples() ![29]p.Message {
    const q: p.Qid = .{ .type = p.qid_type.dir, .version = 7, .path = 0x1122334455667788 };
    const stat: p.Stat = .{ .type = 1, .dev = 2, .qid = q, .mode = p.dm.dir | 0o755, .atime = 3, .mtime = 4, .length = 5, .name = "lib", .uid = "deck", .gid = "deck", .muid = "" };
    return .{
        .{ .tversion = .{ .msize = 65536, .version = "9P2000" } },
        .{ .rversion = .{ .msize = 65536, .version = "9P2000" } },
        .{ .tauth = .{ .afid = 1, .uname = "uid", .aname = "" } },
        .{ .rauth = .{ .aqid = q } },
        .{ .tattach = .{ .fid = 0, .afid = p.no_fid, .uname = "uid", .aname = "lib" } },
        .{ .rattach = .{ .qid = q } },
        .{ .rerror = .{ .ename = "not_paired" } },
        .{ .tflush = .{ .oldtag = 3 } },
        .rflush,
        .{ .twalk = try p.Twalk.init(0, 1, &.{ "lib", "ab12", "audio", "Ä track.wav" }) },
        .{ .twalk = try p.Twalk.init(0, 1, &.{}) },
        .{ .rwalk = try p.Rwalk.init(&.{ q, q }) },
        .{ .topen = .{ .fid = 1, .mode = p.open_mode.read } },
        .{ .ropen = .{ .qid = q, .iounit = 0 } },
        .{ .tcreate = .{ .fid = 1, .name = "x", .perm = 0o644, .mode = p.open_mode.write } },
        .{ .rcreate = .{ .qid = q, .iounit = 8192 } },
        .{ .tread = .{ .fid = 1, .offset = 0, .count = 100 } },
        .{ .rread = .{ .data = "bytes" } },
        .{ .rread = .{ .data = "" } },
        .{ .twrite = .{ .fid = 1, .offset = 9, .data = "chunk" } },
        .{ .rwrite = .{ .count = 5 } },
        .{ .tclunk = .{ .fid = 1 } },
        .rclunk,
        .{ .tremove = .{ .fid = 1 } },
        .rremove,
        .{ .tstat = .{ .fid = 1 } },
        .{ .rstat = .{ .stat = stat } },
        .{ .twstat = .{ .fid = 1, .stat = p.Stat.unchanged } },
        .rwstat,
    };
}

test "every message goes to bytes and back unchanged" {
    const messages = try samples();
    for (messages, 0..) |m, i| try roundTrip(@intCast(i), m);
}

test "bytes mutated from valid messages decode to a message or Malformed, and a message decoded encodes back to the same bytes" {
    // Seeded and bounded: 4,096 rounds over every sample. Each round takes one valid
    // message and flips bytes, cuts it short or lengthens it, sets its size field to the
    // new length so the decoder looks past the header, and decodes it from a slice of
    // exactly that length: a read past the end is a safety failure in a safe build.
    const messages = try samples();
    var encoded: [messages.len][512]u8 = undefined;
    var lengths: [messages.len]usize = undefined;
    for (messages, 0..) |m, i| lengths[i] = (try encode(&encoded[i], big, @intCast(i), m)).len;
    var prng = std.Random.DefaultPrng.init(0x9b2000);
    const random = prng.random();
    var decoded_count: usize = 0;
    for (0..4096) |round| {
        const i = round % messages.len;
        var bytes: [600]u8 = undefined;
        var len = lengths[i];
        @memcpy(bytes[0..len], encoded[i][0..len]);
        switch (random.uintLessThan(u8, 3)) {
            0 => for (0..1 + random.uintLessThan(u8, 4)) |_| {
                bytes[random.uintLessThan(usize, len)] = random.int(u8);
            },
            1 => len = p.header_bytes + random.uintLessThan(usize, len - p.header_bytes + 1),
            else => {
                const extra = 1 + random.uintLessThan(usize, 64);
                random.bytes(bytes[len..][0..extra]);
                len += extra;
            },
        }
        if (random.boolean()) std.mem.writeInt(u32, bytes[0..4], @intCast(len), .little);
        const exact = try testing.allocator.dupe(u8, bytes[0..len]);
        defer testing.allocator.free(exact);
        const back = decode(exact, big) catch |err| switch (err) {
            error.Malformed => continue,
        };
        decoded_count += 1;
        var again: [600]u8 = undefined;
        try testing.expectEqualSlices(u8, exact, try encode(&again, big, back.tag, back.message));
    }
    try testing.expect(decoded_count > 0);
}

test "a size that disagrees with the bytes, or exceeds msize, is malformed" {
    var buffer: [64]u8 = undefined;
    const bytes = try encode(&buffer, big, 1, .{ .tclunk = .{ .fid = 9 } });
    try testing.expectError(error.Malformed, decode(bytes[0 .. bytes.len - 1], big));
    try testing.expectError(error.Malformed, decode(bytes, @intCast(bytes.len - 1)));
    var longer: [64]u8 = undefined;
    @memcpy(longer[0..bytes.len], bytes);
    longer[bytes.len] = 0;
    try testing.expectError(error.Malformed, decode(longer[0 .. bytes.len + 1], big));
    try testing.expectError(error.Malformed, decode(bytes[0..6], big));
}

test "Terror, an unknown type, a walk of seventeen, and bad text are malformed" {
    try testing.expectError(error.Malformed, decode(&[_]u8{ 9, 0, 0, 0, 106, 1, 0, 0, 0 }, big));
    try testing.expectError(error.Malformed, decode(&[_]u8{ 7, 0, 0, 0, 200, 1, 0 }, big));
    // Twalk fid=0 newfid=1 nwname=17
    try testing.expectError(error.Malformed, decode(&[_]u8{ 17, 0, 0, 0, 110, 1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 17, 0 }, big));
    // Rerror whose text is not UTF-8, and one with a zero byte
    try testing.expectError(error.Malformed, decode(&[_]u8{ 10, 0, 0, 0, 107, 1, 0, 1, 0, 0xFF }, big));
    try testing.expectError(error.Malformed, decode(&[_]u8{ 10, 0, 0, 0, 107, 1, 0, 1, 0, 0 }, big));
}

test "a string that runs past the end, and a count that runs past it, are malformed" {
    try testing.expectError(error.Malformed, decode(&[_]u8{ 10, 0, 0, 0, 107, 1, 0, 5, 0, 'a' }, big));
    try testing.expectError(error.Malformed, decode(&[_]u8{ 12, 0, 0, 0, 117, 1, 0, 0xFF, 0xFF, 0xFF, 0xFF, 0 }, big));
}

test "a stat whose own size disagrees with its fields is malformed" {
    const q: p.Qid = .{ .type = 0, .version = 0, .path = 0 };
    const stat: p.Stat = .{ .type = 0, .dev = 0, .qid = q, .mode = 0, .atime = 0, .mtime = 0, .length = 0, .name = "a", .uid = "", .gid = "", .muid = "" };
    var buffer: [128]u8 = undefined;
    const bytes = try encode(&buffer, big, 1, .{ .rstat = .{ .stat = stat } });
    var bad: [128]u8 = undefined;
    @memcpy(bad[0..bytes.len], bytes);
    bad[9] +%= 1; // the entry's own size, after size[4] type[1] tag[2] n[2]
    try testing.expectError(error.Malformed, decode(bad[0..bytes.len], big));
}

test "a message that does not fit the buffer or msize is NoSpace; text with a zero byte is refused" {
    var small: [10]u8 = undefined;
    try testing.expectError(error.NoSpace, encode(&small, big, 1, .{ .rerror = .{ .ename = "unsupported_rate" } }));
    var buffer: [64]u8 = undefined;
    try testing.expectError(error.NoSpace, encode(&buffer, 10, 1, .{ .rerror = .{ .ename = "unsupported_rate" } }));
    try testing.expectError(error.Malformed, encode(&buffer, big, 1, .{ .rerror = .{ .ename = "a\x00b" } }));
}

/// Reference vectors: what plan9port's `9p` client and its ramfs exchanged, recorded by
/// tools/ninep_record.py. docs/spec/ninep.md, How it is checked.
const plan9port = [_][]const u8{
    @embedFile("testdata/plan9port/001.txt"),
    @embedFile("testdata/plan9port/002.txt"),
    @embedFile("testdata/plan9port/003.txt"),
    @embedFile("testdata/plan9port/004.txt"),
    @embedFile("testdata/plan9port/005.txt"),
    @embedFile("testdata/plan9port/006.txt"),
    @embedFile("testdata/plan9port/007.txt"),
    @embedFile("testdata/plan9port/008.txt"),
    @embedFile("testdata/plan9port/009.txt"),
    @embedFile("testdata/plan9port/010.txt"),
};

test "every message plan9port's client and server exchanged decodes, encodes back to its bytes, and answers its request" {
    var messages: usize = 0;
    var bytes_buffer: [16 * 1024]u8 = undefined;
    var again: [16 * 1024]u8 = undefined;
    for (plan9port) |transcript| {
        // The requests still unanswered: their tags and types.
        var pending: [16]struct { tag: u16, type: p.Type } = undefined;
        var outstanding: usize = 0;
        var lines = std.mem.tokenizeScalar(u8, transcript, '\n');
        while (lines.next()) |line| {
            if (line[0] == '#') continue;
            const from_client = line[0] == 'T';
            const bytes = try std.fmt.hexToBytes(&bytes_buffer, line[2..]);
            const decoded = try decode(bytes, big);
            try testing.expectEqualSlices(u8, bytes, try encode(&again, big, decoded.tag, decoded.message));
            const ty = std.meta.activeTag(decoded.message);
            try testing.expectEqual(from_client, @backingInt(ty) % 2 == 0);
            if (from_client) {
                pending[outstanding] = .{ .tag = decoded.tag, .type = ty };
                outstanding += 1;
            } else {
                const i = for (pending[0..outstanding], 0..) |q, i| {
                    if (q.tag == decoded.tag) break i;
                } else return error.TestUnexpectedResult;
                if (ty != .rerror) try testing.expectEqual(@backingInt(pending[i].type) + 1, @backingInt(ty));
                pending[i] = pending[outstanding - 1];
                outstanding -= 1;
            }
            messages += 1;
        }
        try testing.expectEqual(@as(usize, 0), outstanding);
    }
    try testing.expectEqual(@as(usize, 158), messages);
}

test "a directory read from plan9port's ramfs decodes entry by entry, each encoding back to its bytes" {
    var lines = std.mem.tokenizeScalar(u8, plan9port[4], '\n'); // 005.txt: 9p ls -l /
    var buffer: [16 * 1024]u8 = undefined;
    var again: [512]u8 = undefined;
    var entries: usize = 0;
    while (lines.next()) |line| {
        if (line[0] != 'R') continue;
        const decoded = try decode(try std.fmt.hexToBytes(&buffer, line[2..]), big);
        if (decoded.message != .rread) continue;
        var data = decoded.message.rread.data;
        while (data.len != 0) {
            const entry = try decodeStat(data);
            try testing.expectEqualSlices(u8, data[0..entry.len], try encodeStat(&again, entry.stat));
            data = data[entry.len..];
            entries += 1;
        }
    }
    // the root holds `file` and `hello` (the recorder's commands)
    try testing.expectEqual(@as(usize, 2), entries);
}

test "a stat entry cut short or with a size that runs past its bytes is malformed" {
    var buffer: [128]u8 = undefined;
    const stat: p.Stat = .{ .type = 0, .dev = 0, .qid = .{ .type = 0, .version = 0, .path = 0 }, .mode = 0, .atime = 0, .mtime = 0, .length = 0, .name = "a", .uid = "", .gid = "", .muid = "" };
    const bytes = try encodeStat(&buffer, stat);
    try testing.expectError(error.Malformed, decodeStat(bytes[0 .. bytes.len - 1]));
    try testing.expectEqual(bytes.len, (try decodeStat(bytes)).len);
}

test "a directory's read gives whole entries that fit, from where the last ended" {
    var listing: [256]u8 = undefined;
    const stat: p.Stat = .{ .type = 0, .dev = 0, .qid = .{ .type = p.qid_type.file, .version = 3, .path = 9 }, .mode = 0o444, .atime = 0, .mtime = 0, .length = 1234, .name = "a.wav", .uid = "", .gid = "", .muid = "" };
    const one = (try encodeStat(&listing, stat)).len;
    const two = one + (try encodeStat(listing[one..], stat)).len;
    try std.testing.expectEqual(two, (try wholeStats(listing[0..two], 0, 4096)).len);
    // room for one and most of the next: one
    try std.testing.expectEqual(one, (try wholeStats(listing[0..two], 0, two - 1)).len);
    try std.testing.expectEqualSlices(u8, listing[one..two], try wholeStats(listing[0..two], one, 4096));
    // the end, whatever the room, and a directory with nothing in it
    try std.testing.expectEqual(@as(usize, 0), (try wholeStats(listing[0..two], two, 0)).len);
    try std.testing.expectEqual(@as(usize, 0), (try wholeStats(listing[0..0], 0, 4096)).len);
}

test "a directory's read with no room for the next entry, from inside one or from past the end is malformed: nothing is the end alone" {
    var listing: [256]u8 = undefined;
    const stat: p.Stat = .{ .type = 0, .dev = 0, .qid = .{ .type = p.qid_type.file, .version = 3, .path = 9 }, .mode = 0o444, .atime = 0, .mtime = 0, .length = 1234, .name = "a.wav", .uid = "", .gid = "", .muid = "" };
    const one = (try encodeStat(&listing, stat)).len;
    const two = one + (try encodeStat(listing[one..], stat)).len;
    for ([_]struct { offset: u64, room: usize }{
        .{ .offset = 0, .room = one - 1 },
        .{ .offset = one, .room = 0 },
        .{ .offset = 1, .room = 4096 },
        .{ .offset = one - 1, .room = 4096 },
        .{ .offset = two - 1, .room = 4096 },
        .{ .offset = two + 1, .room = 4096 },
        .{ .offset = 1 << 40, .room = 4096 },
    }) |case| try std.testing.expectError(error.Malformed, wholeStats(listing[0..two], case.offset, case.room));
    // a listing cut inside an entry, in its bytes or in its size, whatever is whole before it
    for ([_]usize{ two - 1, one + 2, one + 1 }) |cut| {
        try std.testing.expectError(error.Malformed, wholeStats(listing[0..cut], 0, 4096));
        try std.testing.expectError(error.Malformed, wholeStats(listing[0..cut], one, 4096));
    }
}
