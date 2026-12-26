//! A message's size and an `Rread`'s header apart from the payload, and the negotiated
//! message size. docs/spec/ninep.md, A header apart from its payload.
//!
//! A reader of a stream takes a message's first four bytes and learns from them how many
//! more to receive. A sender of an `Rread` writes the header alone, and the data go from
//! where they lie. Each function here is a fixed amount of work on a fixed-size
//! array.
const std = @import("std");
const p = @import("protocol.zig");
const constants = @import("../constants.zig");

pub const Error = error{
    /// Not a message's length within `msize`. The word is `malformed`.
    Malformed,
};

/// A message's whole length from its first four bytes, for a reader of a stream that
/// takes a message whole: it then reads `size - 4` more bytes. `Malformed` under a
/// header's length or over `msize`, before anything more is read.
pub fn frameSize(first: *const [4]u8, msize: u32) Error!u32 {
    const n = std.mem.readInt(u32, first, .little);
    if (n < p.header_bytes or n > msize) return error.Malformed;
    return n;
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
