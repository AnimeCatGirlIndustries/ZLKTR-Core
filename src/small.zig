//! The small waveforms of a library, together in a file: a head, then a place of one length for
//! each. docs/spec/waveform-sizes.md, "The small ones, together".
//!
//! Nothing here opens a file, allocates or blocks.
const std = @import("std");
const all_constants = @import("constants.zig");
const constants = all_constants.small;
const ids = @import("ids.zig");
const Tinted = @import("model/waveform.zig").Tinted;
const XxHash64 = std.hash.XxHash64;

pub const head_bytes = 32;
/// One waveform, the whole track whatever its length.
pub const Waveform = [all_constants.waveform.small_columns]Tinted;
const body_bytes = @sizeOf(Waveform);
const hash_bytes = 8;
pub const place_bytes = body_bytes + hash_bytes;

/// The file's first bytes.
pub fn head(library: ids.Uid) [head_bytes]u8 {
    var out: [head_bytes]u8 = @splat(0);
    out[0..4].* = constants.mark;
    std.mem.writeInt(u16, out[4..6], constants.form, .little);
    std.mem.writeInt(u16, out[6..8], all_constants.waveform.small_columns, .little);
    std.mem.writeInt(u64, out[8..16], library.value(), .little);
    std.mem.writeInt(u64, out[24..32], XxHash64.hash(constants.seed, out[0..24]), .little);
    return out;
}

/// Whether the file is of this form and that library's. Another's is never read.
pub fn isHead(given: *const [head_bytes]u8, library: ids.Uid) bool {
    return std.mem.eql(u8, given, &head(library));
}

/// Place `number`'s first byte.
pub fn placeAt(number: u32) u64 {
    return head_bytes + @as(u64, number) * place_bytes;
}

/// The whole places in a file of `size` bytes.
pub fn placesIn(size: u64) u32 {
    return @intCast(@min((size -| head_bytes) / place_bytes, constants.places_most));
}

/// A place's bytes: the waveform, and a hash that is of its sound too.
pub fn seal(key: ids.AudioKey, waveform: *const Waveform) [place_bytes]u8 {
    const body = std.mem.asBytes(waveform);
    return body.* ++ hashOf(key, body);
}

/// The waveform in a place, null where the place has not that sound's: one never written, cut
/// short, changed, or another's.
pub fn open(key: ids.AudioKey, place: *const [place_bytes]u8) ?*const Waveform {
    const body = place[0..body_bytes];
    return if (std.mem.eql(u8, place[body_bytes..], &hashOf(key, body))) std.mem.bytesAsValue(Waveform, body) else null;
}

fn hashOf(key: ids.AudioKey, body: *const [body_bytes]u8) [hash_bytes]u8 {
    var hash: XxHash64 = .init(constants.seed);
    var le: [8]u8 = undefined;
    std.mem.writeInt(u64, &le, key.value(), .little);
    hash.update(&le);
    hash.update(body);
    std.mem.writeInt(u64, &le, hash.final(), .little);
    return le;
}

const testing = std.testing;

fn sample() Waveform {
    var is: Waveform = undefined;
    for (std.mem.asBytes(&is), 0..) |*b, i| b.* = @intCast((i * 7 + 3) % 256);
    return is;
}

// the bytes of both are worked out apart from this code, with Python's xxhash
test "a head and a place are the bytes that the page says" {
    const is = head(.from(0x0102_0304_0506_0708));
    try testing.expectEqualSlices(u8, "zlks" ++ "\x01\x00" ++ "\x60\x00" ++ "\x08\x07\x06\x05\x04\x03\x02\x01" ++ "\x00\x00\x00\x00\x00\x00\x00\x00", is[0..24]);
    try testing.expectEqual(0xA87A_B9A5_1A65_438D, std.mem.readInt(u64, is[24..], .little));
    const place = seal(.from(0xFEDC_BA98_7654_3210), &sample());
    for (place[0..body_bytes], 0..) |b, i| try testing.expectEqual(@as(u8, @intCast((i * 7 + 3) % 256)), b);
    try testing.expectEqual(10, sample()[0].value);
    try testing.expectEqual(0xC4D8_2FE3_50FC_6F32, std.mem.readInt(u64, place[body_bytes..], .little));
}

test "a place gives its own sound's waveform alone, and nothing once any bit of it is another" {
    const key: ids.AudioKey = .from(1 << 63 | 9);
    const place = seal(key, &sample());
    try testing.expectEqual(sample(), open(key, &place).?.*);
    try testing.expectEqual(null, open(.from(9), &place));
    for (0..place_bytes * 8) |bit| {
        var bad = place;
        bad[bit / 8] ^= @as(u8, 1) << @intCast(bit % 8);
        try testing.expectEqual(null, open(key, &bad));
    }
    // a file that was grown and not written
    try testing.expectEqual(null, open(key, &@as([place_bytes]u8, @splat(0))));
    try testing.expectEqual(null, open(.from(0), &@as([place_bytes]u8, @splat(0))));
}

test "a head is one library's, and none once any bit of it is another" {
    const good = head(.from(7));
    try testing.expect(isHead(&good, .from(7)));
    try testing.expect(!isHead(&good, .from(8)));
    for (0..head_bytes * 8) |bit| {
        var bad = good;
        bad[bit / 8] ^= @as(u8, 1) << @intCast(bit % 8);
        try testing.expect(!isHead(&bad, .from(7)));
    }
}

test "places lie one after the other behind the head, and a part of one at the end is none" {
    try testing.expectEqual(32, placeAt(0));
    try testing.expectEqual(232, placeAt(1));
    try testing.expectEqual(32 + 200 * (constants.places_most - 1), placeAt(constants.places_most - 1));
    for ([_][2]u64{ .{ 0, 0 }, .{ 31, 0 }, .{ 32, 0 }, .{ 231, 0 }, .{ 232, 1 }, .{ 431, 1 }, .{ 432, 2 }, .{ std.math.maxInt(u64), constants.places_most } }) |is|
        try testing.expectEqual(is[1], placesIn(is[0]));
}
