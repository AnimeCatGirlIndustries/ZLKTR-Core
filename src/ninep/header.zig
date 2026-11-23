//! A message's header apart from its payload, and the negotiated message size.
//! docs/spec/ninep.md, Reading a payload into its place.
//!
//! A reader of a stream takes a message's first bytes into its own buffer and decides
//! from them where the rest goes: an `Rread`'s data straight into the page that asked for
//! it, a `Twrite`'s into the chunk the disk thread will take. The payload is never the
//! codec's to touch. Each function here is a fixed amount of work on a fixed-size array.
const std = @import("std");
const p = @import("protocol.zig");
const constants = @import("../constants.zig");

pub const Error = error{
    /// Not a header of 9P2000 within `msize`, or not of the type asked. The word is
    /// `malformed`.
    Malformed,
};

/// What every message begins with. A value.
pub const Header = struct {
    /// The whole message's length, header included: between `header_bytes` and `msize`.
    size: u32,
    type: p.Type,
    tag: u16,
};

/// The header in a message's first seven bytes. How many bytes follow is
/// `size - header_bytes`.
pub fn decodeHeader(bytes: *const [p.header_bytes]u8, msize: u32) Error!Header {
    const size = std.mem.readInt(u32, bytes[0..4], .little);
    if (size < p.header_bytes or size > msize) return error.Malformed;
    const ty = p.Type.fromNumber(bytes[4]) orelse return error.Malformed;
    return .{ .size = size, .type = ty, .tag = std.mem.readInt(u16, bytes[5..7], .little) };
}

/// A message's whole length from its first four bytes, for a reader of a stream that
/// takes a message whole: it then reads `size - 4` more bytes. `Malformed` under a
/// header's length or over `msize`, before anything more is read.
pub fn frameSize(first: *const [4]u8, msize: u32) Error!u32 {
    const n = std.mem.readInt(u32, first, .little);
    if (n < p.header_bytes or n > msize) return error.Malformed;
    return n;
}

/// What a reply to a `Tread` begins with.
pub const ReadReply = union(enum) {
    /// `count` bytes of data follow.
    rread: struct { tag: u16, count: u32 },
    /// An `Rerror`: `size - rread_header_bytes` bytes follow; the whole message decodes
    /// with `codec.decode` once they are read.
    rerror: Header,
};

/// The first eleven bytes of a reply to a `Tread`. Read eleven bytes only where every
/// `Rerror` is at least that long (each one a zlktr device sends is: `min_rerror_bytes`),
/// or decode the first seven with `decodeHeader` and branch. Any other type is
/// `Malformed`.
pub fn decodeReadReply(bytes: *const [p.rread_header_bytes]u8, msize: u32) Error!ReadReply {
    const header = try decodeHeader(bytes[0..p.header_bytes], msize);
    switch (header.type) {
        .rread => {
            const count = std.mem.readInt(u32, bytes[7..11], .little);
            if (count != header.size - p.rread_header_bytes) return error.Malformed;
            return .{ .rread = .{ .tag = header.tag, .count = count } };
        },
        .rerror => {
            if (header.size < p.rread_header_bytes) return error.Malformed;
            return .{ .rerror = header };
        },
        else => return error.Malformed,
    }
}

/// A `Twrite`'s first twenty-three bytes: everything but its data, which is `count`
/// bytes long.
pub fn decodeTwriteHeader(bytes: *const [p.twrite_header_bytes]u8, msize: u32) Error!struct { tag: u16, fid: u32, offset: u64, count: u32 } {
    const header = try decodeHeader(bytes[0..p.header_bytes], msize);
    if (header.type != .twrite) return error.Malformed;
    const count = std.mem.readInt(u32, bytes[19..23], .little);
    if (count != header.size - p.twrite_header_bytes) return error.Malformed;
    return .{
        .tag = header.tag,
        .fid = std.mem.readInt(u32, bytes[7..11], .little),
        .offset = std.mem.readInt(u64, bytes[11..19], .little),
        .count = count,
    };
}

/// An `Rread`'s header for `count` bytes of data that the caller sends from where they
/// lie. `NoSpace` when the message would exceed `msize`.
pub fn encodeRreadHeader(out: *[p.rread_header_bytes]u8, msize: u32, tag: u16, count: u32) error{NoSpace}!void {
    if (count > maxRead(msize)) return error.NoSpace;
    std.mem.writeInt(u32, out[0..4], p.rread_header_bytes + count, .little);
    out[4] = @backingInt(p.Type.rread);
    std.mem.writeInt(u16, out[5..7], tag, .little);
    std.mem.writeInt(u32, out[7..11], count, .little);
}

/// A `Twrite`'s header for `count` bytes of data that the caller sends from where they
/// lie. `NoSpace` when the message would exceed `msize`.
pub fn encodeTwriteHeader(out: *[p.twrite_header_bytes]u8, msize: u32, tag: u16, fid: u32, offset: u64, count: u32) error{NoSpace}!void {
    if (count > maxWrite(msize)) return error.NoSpace;
    std.mem.writeInt(u32, out[0..4], p.twrite_header_bytes + count, .little);
    out[4] = @backingInt(p.Type.twrite);
    std.mem.writeInt(u16, out[5..7], tag, .little);
    std.mem.writeInt(u32, out[7..11], fid, .little);
    std.mem.writeInt(u64, out[11..19], offset, .little);
    std.mem.writeInt(u32, out[19..23], count, .little);
}

/// The message size both ends use: the lesser of what the other end said (`theirs`) and
/// the most this end allows (`ours`), or null when that is below
/// `constants.ninep.msize_min` and the connection is refused.
pub fn negotiate(theirs: u32, ours: u32) ?u32 {
    const msize = @min(theirs, ours);
    return if (msize < constants.ninep.msize_min) null else msize;
}

/// The most data one `Rread` carries at `msize`: what a `Tread` may ask for.
pub fn maxRead(msize: u32) u32 {
    return msize -| p.rread_header_bytes;
}

/// The most data one `Twrite` carries at `msize`.
pub fn maxWrite(msize: u32) u32 {
    return msize -| p.twrite_header_bytes;
}

/// The shortest `Rerror` a zlktr device sends: its header and the shortest refusal word.
pub const min_rerror_bytes = p.header_bytes + 2 + shortest: {
    const Refusal = @import("../refusal.zig").Refusal;
    var n: usize = std.math.maxInt(usize);
    for (std.meta.fieldNames(Refusal)) |name| n = @min(n, name.len);
    break :shortest n;
};

const testing = std.testing;
const codec = @import("codec.zig");
const big = 64 * 1024;

test "a header decoded alone agrees with the whole message" {
    var buffer: [64]u8 = undefined;
    const bytes = try codec.encode(&buffer, big, 42, .{ .tclunk = .{ .fid = 3 } });
    const header = try decodeHeader(bytes[0..7], big);
    try testing.expectEqual(Header{ .size = @intCast(bytes.len), .type = .tclunk, .tag = 42 }, header);
    try testing.expectError(error.Malformed, decodeHeader(bytes[0..7], @intCast(bytes.len - 1)));
    try testing.expectError(error.Malformed, decodeHeader(&.{ 6, 0, 0, 0, 100, 0, 0 }, big));
    try testing.expectError(error.Malformed, decodeHeader(&.{ 9, 0, 0, 0, 106, 0, 0 }, big));
}

test "a message's size from its first four bytes, held to a header's length and the message size" {
    var buffer: [64]u8 = undefined;
    const bytes = try codec.encode(&buffer, big, 42, .{ .tclunk = .{ .fid = 3 } });
    try testing.expectEqual(@as(u32, @intCast(bytes.len)), try frameSize(bytes[0..4], big));
    try testing.expectError(error.Malformed, frameSize(bytes[0..4], @intCast(bytes.len - 1)));
    try testing.expectError(error.Malformed, frameSize(&.{ 6, 0, 0, 0 }, big));
}

test "an Rread's header, encoded alone, is the whole message's first eleven bytes" {
    const page = "page bytes";
    var whole: [64]u8 = undefined;
    const bytes = try codec.encode(&whole, big, 7, .{ .rread = .{ .data = page } });
    var head: [p.rread_header_bytes]u8 = undefined;
    try encodeRreadHeader(&head, big, 7, page.len);
    try testing.expectEqualSlices(u8, bytes[0..11], &head);
    const decoded = (try decodeReadReply(&head, big)).rread;
    try testing.expectEqual(@as(u16, 7), decoded.tag);
    try testing.expectEqual(@as(u32, page.len), decoded.count);
}

test "a Twrite's header, encoded alone, is the whole message's first twenty-three bytes" {
    const chunk = "chunk";
    var whole: [64]u8 = undefined;
    const bytes = try codec.encode(&whole, big, 2, .{ .twrite = .{ .fid = 4, .offset = 1 << 33, .data = chunk } });
    var head: [p.twrite_header_bytes]u8 = undefined;
    try encodeTwriteHeader(&head, big, 2, 4, 1 << 33, chunk.len);
    try testing.expectEqualSlices(u8, bytes[0..23], &head);
    const decoded = try decodeTwriteHeader(&head, big);
    try testing.expectEqual(@as(u32, 4), decoded.fid);
    try testing.expectEqual(@as(u64, 1 << 33), decoded.offset);
    try testing.expectEqual(@as(u32, chunk.len), decoded.count);
}

test "an Rerror in an Rread's place is told apart; a count that disagrees with the size is malformed" {
    var buffer: [64]u8 = undefined;
    const err = try codec.encode(&buffer, big, 7, .{ .rerror = .{ .ename = "read_failed" } });
    const reply = try decodeReadReply(err[0..11], big);
    try testing.expectEqual(@as(u32, @intCast(err.len)), reply.rerror.size);
    try testing.expectEqualStrings("read_failed", (try codec.decode(err, big)).message.rerror.ename);
    const clunk = try codec.encode(&buffer, big, 7, .{ .rwrite = .{ .count = 1 } });
    try testing.expectError(error.Malformed, decodeReadReply(clunk[0..11], big));
    var head: [p.rread_header_bytes]u8 = undefined;
    try encodeRreadHeader(&head, big, 7, 10);
    head[7] = 11;
    try testing.expectError(error.Malformed, decodeReadReply(&head, big));
}

test "a page of the arena and its header fit the least message size" {
    try testing.expect(24_576 <= maxRead(constants.ninep.msize_min));
    var head: [p.rread_header_bytes]u8 = undefined;
    try testing.expectError(error.NoSpace, encodeRreadHeader(&head, constants.ninep.msize_min, 1, maxRead(constants.ninep.msize_min) + 1));
}

test "the message size is the lesser of the two, and never below the least" {
    try testing.expectEqual(@as(?u32, 65536), negotiate(1024 * 1024, 65536));
    try testing.expectEqual(@as(?u32, 40000), negotiate(40000, 65536));
    try testing.expectEqual(@as(?u32, null), negotiate(8192, 65536));
}

test "every Rerror a zlktr device sends is at least as long as an Rread's header" {
    try testing.expect(min_rerror_bytes >= p.rread_header_bytes);
}
