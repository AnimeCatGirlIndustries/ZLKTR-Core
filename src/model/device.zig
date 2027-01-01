//! A device as it says itself in its tree's `device` file: who it is, what it runs, and the
//! bounds another device must keep to when it asks of it. docs/spec/tree.md, `device`;
//! docs/spec/sync-records.md, What `device` gains.
//!
//! Its record, in this order: uid (`u64`), kind (`u8`), name (text), program (text), the
//! tree's version (`u32`), the schema's version (`u32`), batch_rows (`u32`), changes_rows
//! (`u32`), write_ahead_ms (`u32`), connections_free (`u8`). Vectors:
//! `src/testdata/device.txt`.
//!
//! LIFETIME. A decoded `Device` is a view: `name` and `program` are slices of the record's
//! buffer, valid while it is.
const std = @import("std");
const record = @import("../record.zig");
const ids = @import("../ids.zig");

/// A kind of device. Grows by a case: another player. Sent between devices, so a case keeps
/// its number and a number is never used again.
pub const DeviceKind = enum(u8) {
    desktop = 0,
    xdj_xz = 1,
    /// The remote link: it syncs lists and starts and ends sessions, and holds no file,
    /// only checksums.
    server = 2,
};

pub const Device = struct {
    uid: ids.Uid,
    /// Null for a kind this build does not know (a newer device's): it is still listed.
    kind: ?DeviceKind,
    name: []const u8,
    /// The build it runs.
    program: []const u8,
    /// The version of the tree it serves, and of the library schema it reads.
    tree_version: u32,
    schema_version: u32,
    /// The most rows one `apply` may carry, and one `changes` answer holds.
    batch_rows: u32,
    changes_rows: u32,
    /// The audio ahead a drive's write rule wants, so a desktop can say why a write waits.
    write_ahead_ms: u32,
    /// Connections it would take now.
    connections_free: u8,

    /// The record into `buffer`: its bytes, a slice of it. A kind this build does not know
    /// cannot be written: `Malformed`.
    pub fn encode(self: *const Device, buffer: []u8) record.EncodeError![]u8 {
        var w = try record.Writer.init(buffer);
        try w.int(u64, self.uid.value());
        try w.enumeration(DeviceKind, self.kind orelse return error.Malformed);
        try w.text(self.name);
        try w.text(self.program);
        try w.int(u32, self.tree_version);
        try w.int(u32, self.schema_version);
        try w.int(u32, self.batch_rows);
        try w.int(u32, self.changes_rows);
        try w.int(u32, self.write_ahead_ms);
        try w.int(u8, self.connections_free);
        return w.finish();
    }

    /// The record at the start of `bytes`, and how many bytes it took. Fields after these,
    /// a newer writer's, are passed over.
    pub fn decode(bytes: []const u8) record.DecodeError!struct { device: Device, len: usize } {
        const r = try record.Reader.init(bytes);
        var reader = r.reader;
        return .{ .len = r.len, .device = .{
            .uid = .from(try reader.int(u64)),
            .kind = try reader.enumeration(DeviceKind),
            .name = try reader.text(),
            .program = try reader.text(),
            .tree_version = try reader.int(u32),
            .schema_version = try reader.int(u32),
            .batch_rows = try reader.int(u32),
            .changes_rows = try reader.int(u32),
            .write_ahead_ms = try reader.int(u32),
            .connections_free = try reader.int(u8),
        } };
    }
};

const testing = std.testing;

test "a kind of device keeps its number" {
    for ([_]DeviceKind{ .desktop, .xdj_xz, .server }, 0..) |kind, number| try testing.expectEqual(number, @backingInt(kind));
}

test "a device's record is as the vectors say, both ways" {
    var lines = std.mem.tokenizeScalar(u8, @embedFile("../testdata/device.txt"), '\n');
    var cases: u32 = 0;
    while (lines.next()) |line| {
        if (line[0] == '#') continue;
        var fields = std.mem.tokenizeScalar(u8, line, ' ');
        const name = fields.next().?;
        var bytes_buffer: [256]u8 = undefined;
        const bytes = try std.fmt.hexToBytes(&bytes_buffer, fields.next().?);
        const decoded = Device.decode(bytes) catch |e| {
            try testing.expectEqualStrings("malformed", name[0..@min(name.len, 9)]);
            try testing.expectEqual(error.Malformed, e);
            cases += 1;
            continue;
        };
        try testing.expectEqual(bytes.len, decoded.len);
        if (decoded.device.kind != null) {
            var again: [256]u8 = undefined;
            try testing.expectEqualSlices(u8, bytes, try decoded.device.encode(&again));
        }
        cases += 1;
    }
    try testing.expectEqual(@as(u32, 5), cases);
}

test "a newer writer's fields are passed over, and an unknown kind is still a device" {
    const d: Device = .{ .uid = .from(7), .kind = .xdj_xz, .name = "deck", .program = "zlktr-xz 0.1", .tree_version = 1, .schema_version = 1, .batch_rows = 64, .changes_rows = 256, .write_ahead_ms = 6000, .connections_free = 2 };
    var buffer: [128]u8 = undefined;
    const bytes = try d.encode(&buffer);
    // a newer writer adds a field at the end
    var longer: [128]u8 = undefined;
    @memcpy(longer[0..bytes.len], bytes);
    longer[bytes.len] = 0xAA;
    std.mem.writeInt(u32, longer[0..4], std.mem.readInt(u32, bytes[0..4], .little) + 1, .little);
    const decoded = (try Device.decode(longer[0 .. bytes.len + 1])).device;
    try testing.expectEqualStrings("deck", decoded.name);
    try testing.expectEqual(@as(u8, 2), decoded.connections_free);
    // a kind this build does not know
    var unknown = buffer;
    unknown[4 + 8] = 200;
    try testing.expectEqual(@as(?DeviceKind, null), (try Device.decode(unknown[0..bytes.len])).device.kind);
}
