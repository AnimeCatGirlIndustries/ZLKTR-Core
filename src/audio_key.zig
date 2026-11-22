//! The audio key: what identifies a file's audio. docs/spec/audio-key.md.
//!
//! A hash of the audio region's length and of at most three windows of its bytes as they
//! lie in the file: never decoded audio, so identifying a file costs three short reads and
//! no decoder. It survives a move, a rename and a retag, and tells apart the stems of one
//! set, which are equal in length and often silent at their start.
const std = @import("std");
const constants = @import("constants.zig");
const AudioKey = @import("ids.zig").AudioKey;

pub const window_bytes = constants.audio_key.window_bytes;
const windows = constants.audio_key.windows;

/// Where a file's audio lies: a WAV's data chunk, an AIFF's sound data, a FLAC's frames,
/// an MP3 between its leading and trailing tags. Found by whoever parsed the container.
pub const Region = struct {
    /// The region's first byte, from the file's beginning.
    offset: u64,
    /// Its length in bytes: what is actually present in the file, not what a chunk's
    /// header states. A file cut short has the key of what it holds.
    len: u64,
};

pub const Error = error{
    /// The reader failed.
    ReadFailed,
    /// The file ended inside the region: the region is not this file's.
    Truncated,
};

/// One window to read: `len` bytes at `offset` from the region's beginning.
pub const Window = struct { offset: u64, len: u32 };

/// The windows of a region `len` bytes long, in file order, and how many are in use.
/// They depend on the length alone: not on a frame's size, nor on the container.
///
/// A region no longer than three windows is read whole, in order. A longer one is read
/// at its start, its middle and its end; the middle window begins at `(len - window) / 2`,
/// rounded down.
pub fn plan(len: u64) struct { windows: [windows]Window, count: u8 } {
    var out: [windows]Window = @splat(.{ .offset = 0, .len = 0 });
    if (len <= windows * window_bytes) {
        var count: u8 = 0;
        var at: u64 = 0;
        while (at < len) : (count += 1) {
            const take: u32 = @intCast(@min(len - at, window_bytes));
            out[count] = .{ .offset = at, .len = take };
            at += take;
        }
        return .{ .windows = out, .count = count };
    }
    out[0] = .{ .offset = 0, .len = window_bytes };
    out[1] = .{ .offset = (len - window_bytes) / 2, .len = window_bytes };
    out[2] = .{ .offset = len - window_bytes, .len = window_bytes };
    return .{ .windows = out, .count = windows };
}

/// The key of the audio in `region`.
///
/// `reader` is anything with `readAt(offset: u64, buffer: []u8) error{ReadFailed}!usize`,
/// offsets from the file's beginning, returning how many bytes it gave (fewer than asked
/// only at the file's end). It is called at most three times, each for at most one window;
/// what it does is the caller's: this function itself opens nothing and waits for nothing.
///
/// `scratch` is the caller's, one window long, used during the call and not kept. It is
/// not on this function's stack: a caller with a small stack owns where it lives.
pub fn compute(reader: anytype, region: Region, scratch: *[window_bytes]u8) Error!AudioKey {
    var hash = std.hash.XxHash64.init(constants.audio_key.seed);
    var len_bytes: [8]u8 = undefined;
    std.mem.writeInt(u64, &len_bytes, region.len, .little);
    hash.update(&len_bytes);

    const planned = plan(region.len);
    for (planned.windows[0..planned.count]) |window| {
        const buffer = scratch[0..window.len];
        const got = try reader.readAt(region.offset + window.offset, buffer);
        if (got != buffer.len) return error.Truncated;
        hash.update(buffer);
    }
    return AudioKey.from(hash.final());
}

// ---------------------------------------------------------------------------------------

const testing = std.testing;

/// A file held in memory, as the readers in the programs are shaped.
const Memory = struct {
    bytes: []const u8,
    reads: u32 = 0,

    fn readAt(self: *Memory, offset: u64, buffer: []u8) error{ReadFailed}!usize {
        self.reads += 1;
        if (offset >= self.bytes.len) return 0;
        const n = @min(buffer.len, self.bytes.len - @as(usize, @intCast(offset)));
        @memcpy(buffer[0..n], self.bytes[@intCast(offset)..][0..n]);
        return n;
    }
};

/// Test bytes that differ everywhere: no two windows of a file alike.
fn fill(bytes: []u8, salt: u32) void {
    var x: u32 = 0x9E37_79B9 ^ salt;
    for (bytes) |*b| {
        x ^= x << 13;
        x ^= x >> 17;
        x ^= x << 5;
        b.* = @truncate(x >> 24);
    }
}

fn keyOf(bytes: []const u8, region: Region, reads: ?*u32) !AudioKey {
    const scratch = try testing.allocator.create([window_bytes]u8);
    defer testing.allocator.destroy(scratch);
    var file: Memory = .{ .bytes = bytes };
    defer if (reads) |r| {
        r.* = file.reads;
    };
    return compute(&file, region, scratch);
}

test "the windows of a region: whole when short, start, middle and end when long" {
    const w = window_bytes;
    try testing.expectEqual(@as(u8, 0), plan(0).count);
    const one = plan(100);
    try testing.expectEqual(@as(u8, 1), one.count);
    try testing.expectEqual(Window{ .offset = 0, .len = 100 }, one.windows[0]);
    const short = plan(2 * w + 5);
    try testing.expectEqual(@as(u8, 3), short.count);
    try testing.expectEqual(Window{ .offset = 2 * w, .len = 5 }, short.windows[2]);
    // at exactly three windows the two rules name the same bytes
    const edge = plan(3 * w);
    try testing.expectEqual(Window{ .offset = w, .len = w }, edge.windows[1]);
    try testing.expectEqual(Window{ .offset = 2 * w, .len = w }, edge.windows[2]);
    const long = plan(10 * w + 1);
    try testing.expectEqual(Window{ .offset = 0, .len = w }, long.windows[0]);
    try testing.expectEqual(Window{ .offset = (9 * w + 1) / 2, .len = w }, long.windows[1]);
    try testing.expectEqual(Window{ .offset = 9 * w + 1, .len = w }, long.windows[2]);
}

test "a key is the hash of the length and then the windows, in file order" {
    const w = window_bytes;
    const bytes = try testing.allocator.alloc(u8, 5 * w + 123);
    defer testing.allocator.free(bytes);
    fill(bytes, 1);
    const header = 44;
    const region: Region = .{ .offset = header, .len = bytes.len - header };

    var reference = std.hash.XxHash64.init(0);
    var len_bytes: [8]u8 = undefined;
    std.mem.writeInt(u64, &len_bytes, region.len, .little);
    reference.update(&len_bytes);
    const audio = bytes[header..];
    reference.update(audio[0..w]);
    reference.update(audio[(audio.len - w) / 2 ..][0..w]);
    reference.update(audio[audio.len - w ..]);

    var reads: u32 = 0;
    try testing.expectEqual(AudioKey.from(reference.final()), try keyOf(bytes, region, &reads));
    try testing.expectEqual(@as(u32, 3), reads);
}

test "a key survives a retag and a move, and tells apart stems silent at their start" {
    const w = window_bytes;
    const audio = try testing.allocator.alloc(u8, 4 * w);
    defer testing.allocator.free(audio);
    fill(audio, 2);

    // the same audio behind a longer header is the same key
    const retagged = try testing.allocator.alloc(u8, 1000 + audio.len + 77);
    defer testing.allocator.free(retagged);
    fill(retagged, 3);
    @memcpy(retagged[1000..][0..audio.len], audio);
    const plain = try keyOf(audio, .{ .offset = 0, .len = audio.len }, null);
    try testing.expectEqual(plain, try keyOf(retagged, .{ .offset = 1000, .len = audio.len }, null));

    // two stems of one length, both silent for their first window, differing later
    const stem_a = try testing.allocator.dupe(u8, audio);
    defer testing.allocator.free(stem_a);
    const stem_b = try testing.allocator.dupe(u8, audio);
    defer testing.allocator.free(stem_b);
    @memset(stem_a[0..w], 0);
    @memset(stem_b[0..w], 0);
    stem_b[stem_b.len - 1] ^= 1;
    const key_a = try keyOf(stem_a, .{ .offset = 0, .len = stem_a.len }, null);
    const key_b = try keyOf(stem_b, .{ .offset = 0, .len = stem_b.len }, null);
    try testing.expect(key_a != key_b);
}

test "a region the file does not hold is refused, and an empty one has a key" {
    var bytes: [100]u8 = undefined;
    fill(&bytes, 4);
    try testing.expectError(error.Truncated, keyOf(&bytes, .{ .offset = 50, .len = 51 }, null));
    var reads: u32 = 9;
    const empty = try keyOf(&bytes, .{ .offset = 0, .len = 0 }, &reads);
    try testing.expectEqual(@as(u32, 0), reads);
    try testing.expectEqual(AudioKey.from(std.hash.XxHash64.hash(0, &@as([8]u8, @splat(0)))), empty);
}

// Vectors: fixed inputs and the keys they must always give. A change to any of these is a
// change to the format: every analysis file and every database row is named by a key.
test "vectors" {
    const w = window_bytes;
    const cases = [_]struct { len: usize, offset: usize, key: u64 }{
        .{ .len = 0, .offset = 0, .key = vectors[0] },
        .{ .len = 1, .offset = 0, .key = vectors[1] },
        .{ .len = w, .offset = 7, .key = vectors[2] },
        .{ .len = 3 * w, .offset = 0, .key = vectors[3] },
        .{ .len = 3 * w + 1, .offset = 44, .key = vectors[4] },
        .{ .len = 8 * w + 12_345, .offset = 4_096, .key = vectors[5] },
    };
    for (cases) |case| {
        const bytes = try testing.allocator.alloc(u8, case.offset + case.len);
        defer testing.allocator.free(bytes);
        fill(bytes, @intCast(case.len % 251));
        const key = try keyOf(bytes, .{ .offset = case.offset, .len = case.len }, null);
        testing.expectEqual(case.key, key.value()) catch |e| {
            std.debug.print("len {d} offset {d}: 0x{x:0>16}\n", .{ case.len, case.offset, key.value() });
            return e;
        };
    }
}

const vectors = [_]u64{
    0x34c96acdcadb1bbb,
    0x8b88080de157e8b1,
    0xde1cd96c1479825b,
    0x8c34edafc4f86a79,
    0xfa550a3041a41f64,
    0xee66c310d8d04a0c,
};
