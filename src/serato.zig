//! Serato's two objects in a file's tags, decoded into Serato's own values: its beat grid
//! ("Serato BeatGrid") and its cues and loops ("Serato Markers2"). Bytes in, values out,
//! every buffer the caller's; tags.readObject finds the bytes. What the values become (a
//! position in a program's frames, its grid, its points) is each program's.
//! docs/spec/serato.md.
//!
//! The seconds and the tempo of a beat grid are 32-bit floats here because that is what
//! Serato's bytes hold. They are a decoder's output and never one of this library's own
//! records: a program turns each into integers in one function of its own.
const std = @import("std");
const tags = @import("tags.zig");

pub const Error = error{
    /// Not the object, or it does not hold together.
    Malformed,
    /// It holds more than the caller's buffer has room for.
    TooMany,
};

/// A beat grid marker before the last: where it is, and how many beats there are from it
/// to the next marker.
pub const Marker = struct { seconds: f32, beats_to_next: u32 };

/// A beat grid as Serato stores it: its markers before the last, and the last, whose tempo
/// holds to the track's end.
pub const BeatGrid = struct {
    inner: []const Marker,
    last_seconds: f32,
    /// Beats a minute.
    bpm: f32,
};

const grid_lead = 6;
const grid_marker = 8;

/// The beat grid in `bytes` ("Serato BeatGrid": version 01 00, a count, the markers, one
/// byte more), its inner markers into `out`. Null when it holds no marker.
pub fn beatGrid(bytes: []const u8, out: []Marker) Error!?BeatGrid {
    if (bytes.len < grid_lead or bytes[0] != 1 or bytes[1] != 0) return error.Malformed;
    const count = std.mem.readInt(u32, bytes[2..6], .big);
    if (count == 0) return null;
    if (count > (bytes.len - grid_lead) / grid_marker) return error.Malformed;
    if (count - 1 > out.len) return error.TooMany;
    for (out[0 .. count - 1], 0..) |*m, i| {
        const at = bytes[grid_lead + i * grid_marker ..][0..grid_marker];
        m.* = .{ .seconds = @bitCast(std.mem.readInt(u32, at[0..4], .big)), .beats_to_next = std.mem.readInt(u32, at[4..8], .big) };
    }
    const last = bytes[grid_lead + (count - 1) * grid_marker ..][0..grid_marker];
    return .{
        .inner = out[0 .. count - 1],
        .last_seconds = @bitCast(std.mem.readInt(u32, last[0..4], .big)),
        .bpm = @bitCast(std.mem.readInt(u32, last[4..8], .big)),
    };
}

/// A hot cue: which, where in milliseconds of the track, its colour as 0xRRGGBB, its name.
pub const Cue = struct { index: u8, ms: u32, rgb: u24, name: []const u8 };

/// A saved loop: which, and its start and end in milliseconds of the track.
pub const Loop = struct { index: u8, start_ms: u32, end_ms: u32 };

pub const Entry = union(enum) { cue: Cue, loop: Loop };

/// The room `markers` needs to decode an object of `object_len` bytes.
pub fn decodedBytes(object_len: usize) usize {
    return object_len / 4 * 3 + 3;
}

/// The cues and loops in `object` ("Serato Markers2": version 01 01, then base64 text of
/// version 01 01 and the entries, then zeros), in their order, into `out`. The text is
/// decoded into `decoded`, at least `decodedBytes(object.len)` long, and the names are
/// slices of it. Entries of other names (COLOR, BPMLOCK, FLIP) are passed over.
pub fn markers(object: []const u8, decoded: []u8, out: []Entry) Error![]Entry {
    if (object.len < 2 or object[0] != 1 or object[1] != 1) return error.Malformed;
    if (decoded.len < decodedBytes(object.len)) return error.TooMany;
    const text = object[2 .. std.mem.indexOfScalarPos(u8, object, 2, 0) orelse object.len];
    const raw = tags.base64(text, decoded);
    if (raw.len < 2 or raw[0] != 1 or raw[1] != 1) return error.Malformed;
    var n: usize = 0;
    var at: usize = 2;
    while (at < raw.len) {
        const name_end = std.mem.indexOfScalarPos(u8, raw, at, 0) orelse return error.Malformed;
        // the entries end at an empty name
        if (name_end == at) break;
        if (name_end + 5 > raw.len) return error.Malformed;
        const len = std.mem.readInt(u32, raw[name_end + 1 ..][0..4], .big);
        const body_at = name_end + 5;
        if (len > raw.len - body_at) return error.Malformed;
        const body = raw[body_at..][0..len];
        const name = raw[at..name_end];
        const found: ?Entry = if (std.mem.eql(u8, name, "CUE")) try cue(body) else if (std.mem.eql(u8, name, "LOOP")) try loop(body) else null;
        if (found) |e| {
            if (n == out.len) return error.TooMany;
            out[n] = e;
            n += 1;
        }
        at = body_at + len;
    }
    return out[0..n];
}

/// A cue's body: a zero, its index, its position, a zero, its colour, two zeros, its name
/// ended by a zero.
fn cue(body: []const u8) Error!Entry {
    if (body.len < 12) return error.Malformed;
    const rest = body[12..];
    return .{ .cue = .{
        .index = body[1],
        .ms = std.mem.readInt(u32, body[2..6], .big),
        .rgb = std.mem.readInt(u24, body[7..10], .big),
        .name = rest[0 .. std.mem.indexOfScalar(u8, rest, 0) orelse rest.len],
    } };
}

/// A loop's body: a zero, its index, its start and its end; what follows (a colour, a lock,
/// a name) is not read: its layout is not confirmed on files from Serato.
fn loop(body: []const u8) Error!Entry {
    if (body.len < 10) return error.Malformed;
    return .{ .loop = .{
        .index = body[1],
        .start_ms = std.mem.readInt(u32, body[2..6], .big),
        .end_ms = std.mem.readInt(u32, body[6..10], .big),
    } };
}

// ---- the vectors in testdata/serato.txt, made by tools/serato_vectors.py

const testing = std.testing;
const vectors = @embedFile("testdata/serato.txt");

const Vector = struct { kind: []const u8, name: []const u8, hex: []const u8, expected: []const u8 };

fn eachVector(kind: []const u8, f: anytype) !usize {
    var count: usize = 0;
    var lines = std.mem.splitScalar(u8, vectors, '\n');
    while (lines.next()) |line| {
        if (line.len == 0 or line[0] == '#') continue;
        var fields = std.mem.splitScalar(u8, line, ' ');
        const v: Vector = .{ .kind = fields.next().?, .name = fields.next().?, .hex = fields.next().?, .expected = fields.rest() };
        if (!std.mem.eql(u8, v.kind, kind)) continue;
        var bytes: [512]u8 = undefined;
        const object = try std.fmt.hexToBytes(&bytes, v.hex);
        f(v, object) catch |e| {
            std.debug.print("vector {s} {s}\n", .{ v.kind, v.name });
            return e;
        };
        count += 1;
    }
    return count;
}

fn checkGrid(v: Vector, object: []const u8) !void {
    var room: [8]Marker = undefined;
    const got = beatGrid(object, &room) catch |e| {
        try testing.expectEqualStrings("malformed", v.expected);
        return testing.expectEqual(error.Malformed, e);
    };
    const grid = got orelse return testing.expectEqualStrings("-", v.expected);
    var parts = std.mem.splitScalar(u8, v.expected, ',');
    for (grid.inner) |m| {
        const part = parts.next().?;
        const plus = std.mem.indexOfScalar(u8, part, '+').?;
        try testing.expectEqual(try std.fmt.parseFloat(f32, part[0..plus]), m.seconds);
        try testing.expectEqual(try std.fmt.parseInt(u32, part[plus + 1 ..], 10), m.beats_to_next);
    }
    const last = parts.next().?;
    const colon = std.mem.indexOfScalar(u8, last, ':').?;
    try testing.expectEqual(try std.fmt.parseFloat(f32, last[0..colon]), grid.last_seconds);
    try testing.expectEqual(try std.fmt.parseFloat(f32, last[colon + 1 ..]), grid.bpm);
    try testing.expectEqual(@as(?[]const u8, null), parts.next());
}

fn checkMarkers(v: Vector, object: []const u8) !void {
    var decoded: [512]u8 = undefined;
    var room: [16]Entry = undefined;
    const got = markers(object, &decoded, &room) catch |e| {
        try testing.expectEqualStrings("malformed", v.expected);
        return testing.expectEqual(error.Malformed, e);
    };
    if (got.len == 0) return testing.expectEqualStrings("-", v.expected);
    var parts = std.mem.splitScalar(u8, v.expected, ',');
    for (got) |e| {
        const part = parts.next().?;
        var text: [64]u8 = undefined;
        const said = switch (e) {
            .cue => |c| try std.fmt.bufPrint(&text, "cue{d}@{d}#{X:0>6}\"{s}\"", .{ c.index, c.ms, c.rgb, c.name }),
            .loop => |l| try std.fmt.bufPrint(&text, "loop{d}@{d}-{d}", .{ l.index, l.start_ms, l.end_ms }),
        };
        try testing.expectEqualStrings(part, said);
    }
    try testing.expectEqual(@as(?[]const u8, null), parts.next());
}

test "every beat grid vector decodes to its stated markers, or is malformed or empty as stated" {
    try testing.expectEqual(@as(usize, 7), try eachVector("beatgrid", checkGrid));
}

test "every markers vector decodes to its stated cues and loops in order, or is malformed or empty as stated" {
    try testing.expectEqual(@as(usize, 6), try eachVector("markers", checkMarkers));
}

test "a grid or a list larger than the caller's room is refused, not cut" {
    var bytes: [512]u8 = undefined;
    const three = try std.fmt.hexToBytes(&bytes, "01000000000300000000000000044000000000000010411c000042f7000000");
    var one: [1]Marker = undefined;
    try testing.expectError(error.TooMany, beatGrid(three, &one));
    var two: [2]Marker = undefined;
    try testing.expectEqual(@as(usize, 2), (try beatGrid(three, &two)).?.inner.len);

    var object: [512]u8 = undefined;
    var lines = std.mem.splitScalar(u8, vectors, '\n');
    const hex = while (lines.next()) |line| {
        if (std.mem.startsWith(u8, line, "markers cues_and_a_loop ")) break std.mem.sliceTo(line["markers cues_and_a_loop ".len..], ' ');
    } else unreachable;
    const m = try std.fmt.hexToBytes(&object, hex);
    var decoded: [512]u8 = undefined;
    var room: [2]Entry = undefined;
    try testing.expectError(error.TooMany, markers(m, &decoded, &room));
    try testing.expectError(error.TooMany, markers(m, decoded[0..8], &room));
}
