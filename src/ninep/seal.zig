//! A sealed record: one whole 9P message under ChaCha20-Poly1305, as every message crosses
//! once a connection's pairing or resume has checked. docs/spec/ninep.md, The seal.
//!
//!   length[4]   little endian: what follows, the message and the tag
//!   message     sealed under the direction's key; the nonce is four zero bytes and the
//!               direction's count of records as eight bytes little endian; the length's
//!               four bytes are the associated data
//!   tag[16]
//!
//! Sealed and opened in place: a machine keeps `prefix` bytes before each message and
//! `suffix` after it, so a record is the message's own bytes with its length and tag beside
//! them. No I/O, no allocation, no clock. A call is one pass over one message.
const std = @import("std");
const p = @import("protocol.zig");
const Aead = std.crypto.aead.chacha_poly.ChaCha20Poly1305;

/// One direction's key: 32 bytes from the connection's key schedule.
pub const Key = [Aead.key_length]u8;
pub const length_bytes = 4;
pub const tag_bytes = Aead.tag_length;
/// The room a machine keeps before a message, for the length.
pub const prefix = length_bytes;
/// And after it, for the tag.
pub const suffix = tag_bytes;
/// A record's bytes beyond its message's.
pub const overhead = prefix + suffix;

pub const OpenError = error{
    /// The record does not open under this direction's key at its next count: changed,
    /// cut, replayed, reordered, or sealed under another key. The connection ends.
    Forged,
    /// The direction has sealed or opened its last record: its count is spent. Never met in
    /// use (it is 2^64 - 1 records); the connection ends rather than use a nonce twice.
    Exhausted,
};

/// One direction's state: its key and how many records it has sealed or opened, which is
/// the next record's nonce. Placed: copied, two ends of a direction would use one nonce
/// twice. The caller wipes it when the connection ends.
pub const Direction = struct {
    key: Key,
    count: u64 = 0,

    pub fn init(key: Key) Direction {
        return .{ .key = key };
    }

    /// Seals the message lying at `record[prefix..][0..message_len]` in place: its length
    /// is written before it and its tag after, and the record's bytes, `message_len +
    /// overhead` long, are returned. `NoSpace`, with nothing changed, when `record` is
    /// shorter than that or the message is longer than a record's length can say: the
    /// caller's sizing, never a stop. Changes `self` and `record`.
    pub fn seal(self: *Direction, record: []u8, message_len: usize) error{ Exhausted, NoSpace }![]u8 {
        if (message_len > std.math.maxInt(u32) - tag_bytes or record.len < message_len + overhead) return error.NoSpace;
        if (self.count == std.math.maxInt(u64)) return error.Exhausted;
        const length: u32 = @intCast(message_len + tag_bytes); // held to a u32 above
        std.mem.writeInt(u32, record[0..length_bytes], length, .little);
        const message = record[prefix..][0..message_len];
        const tag = record[prefix + message_len ..][0..tag_bytes];
        Aead.encrypt(message, tag, message, record[0..length_bytes], self.nonce(), self.key);
        self.count += 1;
        return record[0 .. message_len + overhead];
    }

    /// Opens one whole record in place, from its length field to its tag, and returns the
    /// message, a view into `record` valid while it is unchanged. On an error what `record`
    /// held is lost, and the count is not moved. Changes `self` and `record`.
    pub fn open(self: *Direction, record: []u8) OpenError![]u8 {
        if (self.count == std.math.maxInt(u64)) return error.Exhausted;
        if (record.len < overhead) return error.Forged;
        const length = std.mem.readInt(u32, record[0..length_bytes], .little);
        if (length != record.len - length_bytes) return error.Forged;
        const message_len = record.len - overhead;
        const message = record[prefix..][0..message_len];
        const tag = record[prefix + message_len ..][0..tag_bytes].*;
        Aead.decrypt(message, message, tag, record[0..length_bytes], self.nonce(), self.key) catch return error.Forged;
        self.count += 1;
        return message;
    }

    /// The key forgotten: zeroed where it lies.
    pub fn wipe(self: *Direction) void {
        std.crypto.secureZero(u8, &self.key);
        self.count = 0;
    }

    fn nonce(self: *const Direction) [Aead.nonce_length]u8 {
        var n: [Aead.nonce_length]u8 = @splat(0);
        std.mem.writeInt(u64, n[4..12], self.count, .little);
        return n;
    }
};

/// A record's whole length from its first four bytes, for a reader that takes records
/// whole: it then reads `size - 4` more bytes. `Malformed` when it cannot hold a 9P
/// message's header and a tag, or would carry a message over `msize`, before anything more
/// is read.
pub fn frameSize(first: *const [length_bytes]u8, msize: u32) error{Malformed}!u32 {
    const length = std.mem.readInt(u32, first, .little);
    if (length < p.header_bytes + tag_bytes or length > @as(u64, msize) + tag_bytes) return error.Malformed;
    return length + length_bytes;
}

// ---- tests

const testing = std.testing;

/// Hexadecimal text as bytes, held in a fixed array.
fn Hex(comptime max: usize) type {
    return struct {
        bytes: [max]u8 = undefined,
        len: usize = 0,

        fn slice(self: *const @This()) []const u8 {
            return self.bytes[0..self.len];
        }
    };
}

fn hex(comptime max: usize, text: []const u8) !Hex(max) {
    var out: Hex(max) = .{ .len = text.len / 2 };
    if (out.len > max) return error.TestUnexpectedResult;
    _ = try std.fmt.hexToBytes(out.bytes[0..out.len], text);
    return out;
}

test "the AEAD is RFC 8439's, by its own vector" {
    var lines = std.mem.tokenizeScalar(u8, @embedFile("testdata/seal.txt"), '\n');
    var seen = false;
    while (lines.next()) |line| {
        if (!std.mem.startsWith(u8, line, "aead ")) continue;
        var f = std.mem.tokenizeScalar(u8, line["aead ".len..], ' ');
        const key = try hex(32, f.next().?);
        const nonce = try hex(12, f.next().?);
        const aad = try hex(16, f.next().?);
        const plain = try hex(256, f.next().?);
        const cipher = try hex(256, f.next().?);
        const tag = try hex(16, f.next().?);
        var out: [256]u8 = undefined;
        var got: [16]u8 = undefined;
        Aead.encrypt(out[0..plain.len], &got, plain.slice(), aad.slice(), nonce.slice()[0..12].*, key.slice()[0..32].*);
        try testing.expectEqualSlices(u8, cipher.slice(), out[0..plain.len]);
        try testing.expectEqualSlices(u8, tag.slice(), &got);
        seen = true;
    }
    try testing.expect(seen);
}

test "records sealed and opened as the vectors made apart from this code" {
    var lines = std.mem.tokenizeScalar(u8, @embedFile("testdata/seal.txt"), '\n');
    var seen: usize = 0;
    while (lines.next()) |line| {
        if (!std.mem.startsWith(u8, line, "record ")) continue;
        var f = std.mem.tokenizeScalar(u8, line["record ".len..], ' ');
        const key = try hex(32, f.next().?);
        const count = try std.fmt.parseInt(u64, f.next().?, 10);
        const message = try hex(64, f.next().?);
        const expected = try hex(96, f.next().?);

        var sealer: Direction = .{ .key = key.slice()[0..32].*, .count = count };
        var buffer: [96]u8 = undefined;
        @memcpy(buffer[prefix..][0..message.len], message.slice());
        const record = try sealer.seal(&buffer, message.len);
        try testing.expectEqualSlices(u8, expected.slice(), record);
        try testing.expectEqual(count + 1, sealer.count);

        var opener: Direction = .{ .key = key.slice()[0..32].*, .count = count };
        var copy: [96]u8 = undefined;
        @memcpy(copy[0..record.len], record);
        try testing.expectEqual(@as(u32, @intCast(record.len)), try frameSize(copy[0..4], 64 * 1024));
        try testing.expectEqualSlices(u8, message.slice(), try opener.open(copy[0..record.len]));
        seen += 1;
    }
    try testing.expectEqual(@as(usize, 4), seen);
}

/// Two ends of one direction, and a record of `message` sealed by the first.
fn sealedPair(message: []const u8, buffer: []u8) !struct { sealer: Direction, opener: Direction, record: []u8 } {
    const key: Key = @splat(0x42);
    var sealer: Direction = .init(key);
    @memcpy(buffer[prefix..][0..message.len], message);
    const record = try sealer.seal(buffer, message.len);
    return .{ .sealer = sealer, .opener = .init(key), .record = record };
}

const tclunk = [_]u8{ 0x0b, 0, 0, 0, 0x78, 1, 0, 3, 0, 0, 0 };

test "a record changed anywhere, or cut, does not open, and the count does not move" {
    var buffer: [64]u8 = undefined;
    const pair = try sealedPair(&tclunk, &buffer);
    for (0..pair.record.len) |at| {
        var changed: [64]u8 = undefined;
        @memcpy(changed[0..pair.record.len], pair.record);
        changed[at] ^= 0x01;
        var opener = pair.opener;
        try testing.expectError(error.Forged, opener.open(changed[0..pair.record.len]));
        try testing.expectEqual(@as(u64, 0), opener.count);
    }
    var opener = pair.opener;
    var cut: [64]u8 = undefined;
    @memcpy(cut[0 .. pair.record.len - 1], pair.record[0 .. pair.record.len - 1]);
    try testing.expectError(error.Forged, opener.open(cut[0 .. pair.record.len - 1]));
    try testing.expectError(error.Forged, opener.open(cut[0..3]));
}

test "a record replayed, or two taken out of order, does not open" {
    const key: Key = @splat(0x42);
    var sealer: Direction = .init(key);
    var first: [64]u8 = undefined;
    var second: [64]u8 = undefined;
    @memcpy(first[prefix..][0..tclunk.len], &tclunk);
    @memcpy(second[prefix..][0..tclunk.len], &tclunk);
    const a = try sealer.seal(&first, tclunk.len);
    const b = try sealer.seal(&second, tclunk.len);
    // the same message twice seals to two records
    try testing.expect(!std.mem.eql(u8, a, b));

    var keep: [64]u8 = undefined;
    @memcpy(keep[0..a.len], a);
    var opener: Direction = .init(key);
    // the second before the first
    var early: [64]u8 = undefined;
    @memcpy(early[0..b.len], b);
    try testing.expectError(error.Forged, opener.open(early[0..b.len]));
    // the first, then the first again
    _ = try opener.open(a);
    try testing.expectError(error.Forged, opener.open(keep[0..a.len]));
}

test "a record under the other direction's key does not open" {
    var buffer: [64]u8 = undefined;
    const pair = try sealedPair(&tclunk, &buffer);
    var other: Direction = .init(@splat(0x43));
    try testing.expectError(error.Forged, other.open(pair.record));
}

test "a record buffer too short is NoSpace, with nothing changed" {
    var buffer: [64]u8 = undefined;
    @memcpy(buffer[prefix..][0..tclunk.len], &tclunk);
    var sealer: Direction = .init(@splat(1));
    try testing.expectError(error.NoSpace, sealer.seal(buffer[0 .. tclunk.len + overhead - 1], tclunk.len));
    try testing.expectEqual(@as(u64, 0), sealer.count);
    try testing.expectEqualSlices(u8, &tclunk, buffer[prefix..][0..tclunk.len]);
    _ = try sealer.seal(buffer[0 .. tclunk.len + overhead], tclunk.len);
}

test "a spent count seals and opens nothing" {
    var buffer: [64]u8 = undefined;
    @memcpy(buffer[prefix..][0..tclunk.len], &tclunk);
    var spent: Direction = .{ .key = @splat(1), .count = std.math.maxInt(u64) };
    try testing.expectError(error.Exhausted, spent.seal(&buffer, tclunk.len));
    try testing.expectError(error.Exhausted, spent.open(buffer[0 .. tclunk.len + overhead]));
}

test "a record's frame: room for a header and a tag, and no message over msize" {
    const msize: u32 = 64 * 1024;
    var first: [4]u8 = undefined;
    std.mem.writeInt(u32, &first, msize + tag_bytes, .little);
    try testing.expectEqual(msize + overhead, try frameSize(&first, msize));
    std.mem.writeInt(u32, &first, msize + tag_bytes + 1, .little);
    try testing.expectError(error.Malformed, frameSize(&first, msize));
    std.mem.writeInt(u32, &first, p.header_bytes + tag_bytes - 1, .little);
    try testing.expectError(error.Malformed, frameSize(&first, msize));
}

test "a page seals and opens in place, and a wiped key is zero" {
    const page = 24_576;
    const buffer = try testing.allocator.alloc(u8, page + overhead);
    defer testing.allocator.free(buffer);
    for (buffer[prefix..][0..page], 0..) |*b, i| b.* = @truncate(i *% 7);
    var sealer: Direction = .init(@splat(9));
    const record = try sealer.seal(buffer, page);
    try testing.expectEqual(@as(usize, page + overhead), record.len);
    var opener: Direction = .init(@splat(9));
    const message = try opener.open(record);
    try testing.expectEqual(@intFromPtr(&buffer[prefix]), @intFromPtr(message.ptr));
    for (message, 0..) |b, i| if (b != @as(u8, @truncate(i *% 7))) return error.TestUnexpectedResult;
    opener.wipe();
    try testing.expect(std.mem.allEqual(u8, &opener.key, 0));
}
