//! A pack: the file that keeps what can be made again from a track's sound, as entries each
//! with its own check. docs/spec/pack.md has the bytes.
//!
//! Nothing here opens a file, waits or allocates: bytes in, values out. A slice that is given
//! back points into what the caller gave, and lives as long.
const std = @import("std");
const constants = @import("constants.zig").pack;
const AudioKey = @import("ids.zig").AudioKey;
const XxHash64 = std.hash.XxHash64;

pub const block_bytes = constants.block_bytes;
pub const body_bytes_most = constants.body_bytes_most;

const hash_bytes = 8;
/// The head up to its check, and up to the hashes.
const checked_bytes = 40;
const fixed_bytes = checked_bytes + hash_bytes;
const part_bit: u8 = 1;
/// The longest head with its hashes.
pub const head_bytes_most = fixed_bytes + hash_bytes * (body_bytes_most / block_bytes);
/// Room for the longest head as `Entry.of` makes it, to the block where its body begins.
pub const head_room = std.mem.alignForward(u32, head_bytes_most, block_bytes);

/// What an entry's body is. A number is never given twice.
pub const Kind = enum(u16) {
    /// The waveform's rows: docs/spec/waveform-sizes.md.
    rows = 1,
    /// The whole track's waveform in its columns: the same.
    whole = 2,
    _,

    /// Whether it is counted in frames, so that a rate of 0 is no rate.
    fn timed(self: Kind) bool {
        return switch (self) {
            .rows, .whole => true,
            _ => false,
        };
    }
};

pub const What = struct {
    kind: Kind,
    /// The body's form: the kind's own number.
    form: u16,
    /// What made it. A reader does not ask.
    method: u16,
    /// The body is a part of what its form has, as a player makes it.
    part: bool = false,
    /// What the entry is counted in. 0 for a kind that is not of a track's sound.
    rate_hz: u32,
    key: AudioKey,
    /// The track's, at that rate.
    frames: u64,
    /// The file's own samples, at its own rate, that are left out at its start.
    skip: u32,
};

pub const Error = error{
    /// Other bytes than an entry begins with.
    NotAnEntry,
    /// A whole entry, of a layout or with a bit that this build does not know.
    AnotherLayout,
    /// A value out of its bounds, or a check that does not hold.
    Malformed,
    /// Fewer bytes were given than the head has.
    CutShort,
};

/// Where an entry's parts lie, from its first byte, by its body's length alone.
pub const Layout = struct {
    /// The head with its hashes.
    head_bytes: u32,
    body_at: u32,
    /// The whole entry, to the end of its last block.
    entry_bytes: u32,

    /// `body_bytes` is at most `body_bytes_most`.
    pub fn of(body_bytes: u32) Layout {
        std.debug.assert(body_bytes <= body_bytes_most);
        const head = fixed_bytes + hash_bytes * blocksOf(body_bytes);
        const at = if (head + body_bytes <= block_bytes) head else std.mem.alignForward(u32, head, block_bytes);
        return .{
            .head_bytes = head,
            .body_at = at,
            .entry_bytes = std.mem.alignForward(u32, at + body_bytes, block_bytes),
        };
    }
};

fn blocksOf(body_bytes: u32) u32 {
    return std.math.divCeil(u32, body_bytes, block_bytes) catch unreachable;
}

/// An entry's head, read and checked. `hashes` points into the bytes it was read from.
pub const Head = struct {
    what: What,
    body_bytes: u32,
    hashes: []const u8,

    /// How many bytes the head has with its hashes, from its first ones. It is not checked:
    /// what comes back is at most `head_bytes_most`, whatever the bytes say.
    pub fn bytes(first: []const u8) Error!u32 {
        if (first.len < fixed_bytes) return error.CutShort;
        if (!std.mem.eql(u8, first[0..4], &constants.mark)) return error.NotAnEntry;
        const body = std.mem.readInt(u32, first[36..40], .little);
        if (body > body_bytes_most) return error.Malformed;
        return Layout.of(body).head_bytes;
    }

    /// The head at the start of `given`, which has all of it and may go on behind it.
    pub fn read(given: []const u8) Error!Head {
        const len = try bytes(given);
        if (given.len < len) return error.CutShort;
        const head = given[0..len];
        const hashes = head[fixed_bytes..];
        if (std.mem.readInt(u64, head[checked_bytes..fixed_bytes], .little) != check(head[0..checked_bytes], hashes))
            return error.Malformed;
        // behind the check, so that a damaged head is never taken for a newer program's
        if (head[4] != constants.layout or head[5] & ~part_bit != 0) return error.AnotherLayout;
        const kind: Kind = @fromBackingInt(std.mem.readInt(u16, head[6..8], .little));
        const rate_hz = std.mem.readInt(u32, head[12..16], .little);
        if (rate_hz == 0 and kind.timed()) return error.Malformed;
        return .{
            .what = .{
                .kind = kind,
                .form = std.mem.readInt(u16, head[8..10], .little),
                .method = std.mem.readInt(u16, head[10..12], .little),
                .part = head[5] & part_bit != 0,
                .rate_hz = rate_hz,
                .key = .from(std.mem.readInt(u64, head[16..24], .little)),
                .frames = std.mem.readInt(u64, head[24..32], .little),
                .skip = std.mem.readInt(u32, head[32..36], .little),
            },
            .body_bytes = std.mem.readInt(u32, head[36..40], .little),
            .hashes = hashes,
        };
    }

    /// Whether it is the one that was asked for.
    pub fn is(self: Head, key: AudioKey, kind: Kind, form: u16) bool {
        return self.what.key == key and self.what.kind == kind and self.what.form == form;
    }

    pub fn layout(self: Head) Layout {
        return .of(self.body_bytes);
    }

    pub fn blocks(self: Head) u32 {
        return blocksOf(self.body_bytes);
    }

    /// How long block `number` is: `block_bytes`, and the last one what is left. 0 past it.
    pub fn blockBytes(self: Head, number: u32) u32 {
        if (number >= self.blocks()) return 0;
        return @min(self.body_bytes - number * block_bytes, block_bytes);
    }

    /// Whether `block` is this body's block `number`, whole and as it was written.
    pub fn passes(self: Head, number: u32, block: []const u8) bool {
        if (number >= self.blocks() or block.len != self.blockBytes(number)) return false;
        const kept = std.mem.readInt(u64, self.hashes[number * hash_bytes ..][0..hash_bytes], .little);
        return kept == hashOf(block);
    }
};

/// An entry to be written: its bytes one after the other, each part ending where the next
/// begins. `head` has the zeros up to the body, and `tail` those to the end of the last block.
pub const Entry = struct {
    head: []const u8,
    body: []const u8,
    tail: []const u8,

    /// `body` is at most `body_bytes_most` long, and `what.rate_hz` is not 0 for a waveform.
    /// `head` is the caller's room.
    pub fn of(what: What, body: []const u8, head: *[head_room]u8) Entry {
        std.debug.assert(what.rate_hz != 0 or !what.kind.timed());
        const lies: Layout = .of(@intCast(body.len));
        const out = head[0..lies.body_at];
        @memset(out, 0);
        @memcpy(out[0..4], &constants.mark);
        out[4] = constants.layout;
        out[5] = if (what.part) part_bit else 0;
        std.mem.writeInt(u16, out[6..8], @backingInt(what.kind), .little);
        std.mem.writeInt(u16, out[8..10], what.form, .little);
        std.mem.writeInt(u16, out[10..12], what.method, .little);
        std.mem.writeInt(u32, out[12..16], what.rate_hz, .little);
        std.mem.writeInt(u64, out[16..24], what.key.value(), .little);
        std.mem.writeInt(u64, out[24..32], what.frames, .little);
        std.mem.writeInt(u32, out[32..36], what.skip, .little);
        std.mem.writeInt(u32, out[36..40], @intCast(body.len), .little);
        const hashes = out[fixed_bytes..lies.head_bytes];
        for (0..blocksOf(@intCast(body.len))) |i| {
            const from = i * block_bytes;
            const block = body[from..@min(from + block_bytes, body.len)];
            std.mem.writeInt(u64, hashes[i * hash_bytes ..][0..hash_bytes], hashOf(block), .little);
        }
        std.mem.writeInt(u64, out[checked_bytes..fixed_bytes], check(out[0..checked_bytes], hashes), .little);
        return .{ .head = out, .body = body, .tail = zeros[0 .. lies.entry_bytes - lies.body_at - body.len] };
    }

    pub fn len(self: Entry) u32 {
        return @intCast(self.head.len + self.body.len + self.tail.len);
    }
};

const zeros: [block_bytes]u8 = @splat(0);

fn check(before: *const [checked_bytes]u8, hashes: []const u8) u64 {
    var hash: XxHash64 = .init(constants.seed);
    hash.update(before);
    hash.update(hashes);
    return hash.final();
}

fn hashOf(block: []const u8) u64 {
    return XxHash64.hash(constants.seed, block);
}

pub const Place = struct {
    /// The entry's first byte in the pack.
    at: u32,
    /// The size that the file is to have before the entry is written: as it is, or grown.
    size: u32,
};

/// Where an entry of `entry_bytes` goes in a pack of `size` bytes whose last entry that is
/// named ends at `end`. Both are as the drive says, and may be anything. Null when the pack is
/// full: it goes to the next one.
pub fn place(end: u64, size: u64, entry_bytes: u32) ?Place {
    if (end > constants.pack_bytes or size > constants.pack_bytes) return null;
    const at = std.mem.alignForward(u64, end, block_bytes);
    const to = at + entry_bytes;
    if (to > constants.pack_bytes) return null;
    return .{
        .at = @intCast(at),
        .size = @intCast(if (to > size) std.mem.alignForward(u64, to, constants.grow_bytes) else size),
    };
}

comptime {
    std.debug.assert(constants.pack_bytes % constants.grow_bytes == 0);
    std.debug.assert(Layout.of(body_bytes_most).entry_bytes <= constants.grow_bytes);
}

// ---------------------------------------------------------------------------------------

const testing = std.testing;

fn fill(body: []u8) void {
    for (body, 0..) |*b, i| b.* = @truncate(i *% 31 +% (i >> 8) *% 7 +% (i >> 16) *% 13 +% 5);
}

/// The entry's bytes as they lie in a pack.
fn lay(entry: Entry, out: []u8) []u8 {
    var at: usize = 0;
    for ([_][]const u8{ entry.head, entry.body, entry.tail }) |part| {
        @memcpy(out[at..][0..part.len], part);
        at += part.len;
    }
    return out[0..at];
}

const sample: What = .{
    .kind = .rows,
    .form = 1,
    .method = 1,
    .rate_hz = 44_100,
    .key = .from(0x0123_4567_89AB_CDEF),
    .frames = 13_230_000,
    .skip = 1105,
};

test "an entry is written as the vectors have it, and read back" {
    const body_room = try testing.allocator.alloc(u8, body_bytes_most);
    defer testing.allocator.free(body_room);
    fill(body_room);
    const room = try testing.allocator.alloc(u8, head_room + body_bytes_most);
    defer testing.allocator.free(room);
    const head_room_held = try testing.allocator.create([head_room]u8);
    defer testing.allocator.destroy(head_room_held);

    var lines = std.mem.tokenizeScalar(u8, @embedFile("testdata/pack.txt"), '\n');
    var cases: u32 = 0;
    while (lines.next()) |line| {
        if (line[0] == '#') continue;
        var f = std.mem.tokenizeScalar(u8, line, ' ');
        const what: What = .{
            .kind = @fromBackingInt(try std.fmt.parseInt(u16, f.next().?, 10)),
            .form = try std.fmt.parseInt(u16, f.next().?, 10),
            .method = try std.fmt.parseInt(u16, f.next().?, 10),
            .part = (try std.fmt.parseInt(u1, f.next().?, 10)) == 1,
            .rate_hz = try std.fmt.parseInt(u32, f.next().?, 10),
            .key = .from(try std.fmt.parseInt(u64, f.next().?, 16)),
            .frames = try std.fmt.parseInt(u64, f.next().?, 10),
            .skip = try std.fmt.parseInt(u32, f.next().?, 10),
        };
        const body = body_room[0..try std.fmt.parseInt(u32, f.next().?, 10)];
        const entry_bytes = try std.fmt.parseInt(u32, f.next().?, 10);
        var expected: [head_bytes_most]u8 = undefined;
        const head = try std.fmt.hexToBytes(&expected, f.next().?);
        const whole_hash = try std.fmt.parseInt(u64, f.next().?, 16);

        const entry: Entry = .of(what, body, head_room_held);
        const whole = lay(entry, room);
        try testing.expectEqualSlices(u8, head, whole[0..head.len]);
        try testing.expectEqual(entry_bytes, entry.len());
        try testing.expectEqual(entry_bytes, whole.len);
        try testing.expectEqual(whole_hash, XxHash64.hash(0, whole));

        // the first block says how much more to read
        try testing.expectEqual(head.len, try Head.bytes(whole[0..block_bytes]));
        const back = try Head.read(whole);
        try testing.expectEqual(what, back.what);
        try testing.expect(back.is(what.key, what.kind, what.form));
        try testing.expectEqual(body.len, back.body_bytes);
        try testing.expectEqual(entry_bytes, back.layout().entry_bytes);
        var seen: usize = 0;
        for (0..back.blocks()) |i| {
            const n: u32 = @intCast(i);
            const block = whole[back.layout().body_at + seen ..][0..back.blockBytes(n)];
            try testing.expect(back.passes(n, block));
            try testing.expectEqualSlices(u8, body[seen..][0..block.len], block);
            seen += block.len;
        }
        try testing.expectEqual(body.len, seen);
        try testing.expectEqual(@as(u32, 0), back.blockBytes(back.blocks()));
        try testing.expect(!back.passes(back.blocks(), &.{}));
        cases += 1;
    }
    try testing.expectEqual(@as(u32, 17), cases);
}

test "the longest body has the longest head, and both lie on blocks" {
    const lies: Layout = .of(body_bytes_most);
    try testing.expectEqual(head_bytes_most, lies.head_bytes);
    try testing.expectEqual(head_room, lies.body_at);
    try testing.expectEqual(head_room + body_bytes_most, lies.entry_bytes);
}

test "a bit changed in the head fails the head, and one in the body its own block alone" {
    var body: [2 * block_bytes + 100]u8 = undefined;
    fill(&body);
    var head_held: [head_room]u8 = undefined;
    var room: [4 * block_bytes]u8 = undefined;
    const whole = lay(.of(sample, &body, &head_held), &room);
    const good = try Head.read(whole);
    const lies = good.layout();
    for (0..lies.head_bytes * 8) |bit| {
        const at = bit / 8;
        const mask = @as(u8, 1) << @intCast(bit % 8);
        whole[at] ^= mask;
        defer whole[at] ^= mask;
        if (Head.read(whole)) |_| return error.TestUnexpectedResult else |_| {}
    }
    var kept: [fixed_bytes + 3 * hash_bytes]u8 = undefined;
    @memcpy(&kept, whole[0..kept.len]);
    const head = try Head.read(&kept);
    for (0..body.len) |i| {
        const at = lies.body_at + i;
        whole[at] ^= 0x10;
        defer whole[at] ^= 0x10;
        const hit: u32 = @intCast(i / block_bytes);
        // the others are hashed once a block changed, not once a byte
        if (i % block_bytes == 7) {
            for (0..3) |n| {
                const block = whole[lies.body_at + n * block_bytes ..][0..head.blockBytes(@intCast(n))];
                try testing.expectEqual(n != hit, head.passes(@intCast(n), block));
            }
        } else {
            const block = whole[lies.body_at + hit * block_bytes ..][0..head.blockBytes(hit)];
            try testing.expect(!head.passes(hit, block));
        }
    }
}

test "a block read for another number, or of another length, does not pass, and another's head is told" {
    var body: [2 * block_bytes]u8 = undefined;
    fill(&body);
    var held: [head_room]u8 = undefined;
    const entry: Entry = .of(sample, &body, &held);
    const head = try Head.read(entry.head);
    const block = body[0..block_bytes];
    try testing.expect(head.passes(0, block));
    try testing.expect(!head.passes(1, block));
    try testing.expect(!head.passes(0, block[0 .. block_bytes - 1]));
    try testing.expect(!head.passes(0, &body));
    try testing.expect(!head.passes(2, block));

    var others: [3]What = @splat(sample);
    others[0].key = .from(1);
    others[1].kind = .whole;
    others[2].form = 2;
    for (others) |other| {
        var held_2: [head_room]u8 = undefined;
        const its = try Head.read(Entry.of(other, &body, &held_2).head);
        try testing.expect(!its.is(sample.key, sample.kind, sample.form));
    }
}

test "a head cut short, or whose length says anything, is refused with no read past it" {
    var body: [3 * block_bytes]u8 = undefined;
    fill(&body);
    var held: [head_room]u8 = undefined;
    const entry: Entry = .of(sample, &body, &held);
    const len = fixed_bytes + 3 * hash_bytes;
    for (0..len) |n| {
        // a copy of its own, so that a read past it is found
        const given = try testing.allocator.dupe(u8, entry.head[0..n]);
        defer testing.allocator.free(given);
        try testing.expectError(error.CutShort, Head.read(given));
    }
    _ = try Head.read(entry.head[0..len]);

    const given = try testing.allocator.dupe(u8, entry.head[0..len]);
    defer testing.allocator.free(given);
    for ([_]struct { u32, Error }{
        .{ 0, error.Malformed },
        .{ 1, error.Malformed },
        .{ 2 * block_bytes + 1, error.Malformed },
        .{ 3 * block_bytes - 1, error.Malformed },
        .{ 3 * block_bytes + 1, error.CutShort },
        .{ body_bytes_most, error.CutShort },
        .{ body_bytes_most + 1, error.Malformed },
        .{ std.math.maxInt(u32), error.Malformed },
    }) |case| {
        std.mem.writeInt(u32, given[36..40], case[0], .little);
        try testing.expectError(case[1], Head.read(given));
    }
}

/// The check made good again over a head of one block that was changed.
fn remake(given: *[fixed_bytes + hash_bytes]u8) void {
    std.mem.writeInt(u64, given[checked_bytes..fixed_bytes], check(given[0..checked_bytes], given[fixed_bytes..]), .little);
}

test "what is no entry, one of another layout, and one of no rate, each by its name" {
    const body = [_]u8{1};
    var held: [head_room]u8 = undefined;
    const entry: Entry = .of(sample, &body, &held);
    var given: [fixed_bytes + hash_bytes]u8 = undefined;
    @memcpy(&given, entry.head[0..given.len]);
    given[0] = 'Z';
    try testing.expectError(error.NotAnEntry, Head.read(&given));
    try testing.expectError(error.NotAnEntry, Head.read(&zeros));
    given[0] = 'z';
    given[4] = 2;
    try testing.expectError(error.Malformed, Head.read(&given)); // damage, not a newer layout
    remake(&given);
    try testing.expectError(error.AnotherLayout, Head.read(&given));
    given[4] = 1;
    for (1..8) |bit| {
        given[5] = @as(u8, 1) << @intCast(bit);
        try testing.expectError(error.Malformed, Head.read(&given));
        remake(&given);
        try testing.expectError(error.AnotherLayout, Head.read(&given));
    }
    given[5] = 0;
    remake(&given);
    _ = try Head.read(&given);
    @memset(given[12..16], 0);
    for ([_]u8{ 1, 2 }) |kind| {
        given[6] = kind;
        remake(&given);
        try testing.expectError(error.Malformed, Head.read(&given));
    }
}

test "a kind that this build does not know is read" {
    var what = sample;
    what.kind = @fromBackingInt(999);
    what.rate_hz = 0;
    var held: [head_room]u8 = undefined;
    try testing.expectEqual(what, (try Head.read(Entry.of(what, "its own", &held).head)).what);
}

test "where the next entry goes: a new pack, one with room, one grown by a step and by more, one just filled, a full one" {
    const step = constants.grow_bytes;
    const most = constants.pack_bytes;
    const b = block_bytes;
    try testing.expectEqual(Place{ .at = 0, .size = step }, place(0, 0, b).?);
    try testing.expectEqual(Place{ .at = b, .size = step }, place(b, step, b).?);
    // an end inside a block, as no writer leaves it
    try testing.expectEqual(Place{ .at = 2 * b, .size = step }, place(b + 1, step, b).?);
    // it just fits what there is
    try testing.expectEqual(Place{ .at = step - b, .size = step }, place(step - b, step, b).?);
    try testing.expectEqual(Place{ .at = step - b, .size = 2 * step }, place(step - b, step, 2 * b).?);
    // a file shorter than what its rows name, and one longer than a step would make it
    try testing.expectEqual(Place{ .at = 3 * step, .size = 4 * step }, place(3 * step, step, b).?);
    try testing.expectEqual(Place{ .at = 0, .size = 5 * step }, place(0, 5 * step, b).?);
    try testing.expectEqual(Place{ .at = most - b, .size = most }, place(most - b, most - step, b).?);
    try testing.expectEqual(Place{ .at = most - b, .size = most }, place(most - b, most, b).?);
    try testing.expectEqual(@as(?Place, null), place(most - b, most, 2 * b));
    try testing.expectEqual(@as(?Place, null), place(most, most, b));
    // a file whose length is no step stays so while there is room
    try testing.expectEqual(Place{ .at = step, .size = step + 5 * b }, place(step, step + 5 * b, b).?);
    // what no pack has
    try testing.expectEqual(@as(?Place, null), place(std.math.maxInt(u64), most, b));
    try testing.expectEqual(@as(?Place, null), place(0, most + 1, b));
    try testing.expectEqual(@as(?Place, null), place(0, std.math.maxInt(u64), b));
}
