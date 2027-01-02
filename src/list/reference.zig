//! What names a track to another machine: the track where a library knows it, and always the
//! file it was found in. docs/spec/tracks.md, "A reference to a track".
const std = @import("std");
const ids = @import("../ids.zig");
const op = @import("../files/op.zig");
const record = @import("../record.zig");
const Uid = ids.Uid;

/// A file where it was: its path, its length, and its stamp (`op.versionOf`). The path is
/// bytes, as the volume has them, and a view of whatever holds the reference.
pub const File = struct {
    path: []const u8,
    length: u64,
    stamp: u32,

    /// The bytes of its fields but for the path's own.
    const fixed_bytes = 2 + 8 + 4;

    fn isFile(file: File) bool {
        return file.path.len != 0 and op.wellFormed(file.path);
    }
};

pub const Reference = struct {
    /// Where `source` is.
    on: On,
    source: File,
    /// The track, when a library has a row for it.
    track: ?Track = null,
    /// The file's audio, when it is known.
    audio: ?Audio = null,
    /// A drive's own copy of a file that a desktop serves.
    copy: ?File = null,

    pub const On = union(enum) {
        drive: ids.Drive,
        /// A desktop's library. The source's path is the one under its `audio/`, its root's
        /// name first.
        desktop: Uid,
    };
    /// As it is stored: a case keeps its number.
    const Kind = enum(u8) { drive = 0, desktop = 1 };
    pub const Track = struct { uid: Uid, library: Uid };
    pub const Audio = struct {
        key: ids.AudioKey,
        /// The number of the key's rule, from 1. Keys of two rules are never compared.
        rule: u8,
        rate: u32,
        /// None for an MP3, whose count is no part of its audio.
        frames: ?u64,
    };

    /// Whether it is one: each path names a file below its root, a served one has its root's
    /// name, and a copy stands beside a served file alone.
    pub fn valid(self: Reference) bool {
        if (!self.source.isFile()) return false;
        if (self.copy) |copy| if (self.on != .desktop or !copy.isFile()) return false;
        if (self.audio) |audio| if (audio.rule == 0 or audio.rate == 0) return false;
        return self.on != .desktop or std.mem.indexOfScalar(u8, self.source.path, '/') != null;
    }

    /// The most bytes it takes written, but for its paths' own.
    pub const fixed_bytes = (1 + 1 + 8 + 4 + 8) + File.fixed_bytes + (1 + 8 + 8) +
        (1 + 8 + 1 + 4 + 1 + 8) + (1 + File.fixed_bytes);

    /// Its fields, into a record. The reference is `valid`.
    pub fn write(self: Reference, w: *record.Writer) record.EncodeError!void {
        switch (self.on) {
            .drive => |drive| {
                try w.enumeration(Kind, .drive);
                try optional(w, drive.uid);
                try w.int(u32, drive.serial);
                try w.int(u64, drive.sectors);
            },
            .desktop => |library| {
                try w.enumeration(Kind, .desktop);
                try w.int(u64, library.value());
            },
        }
        try writeFile(w, self.source);
        try w.boolean(self.track != null);
        if (self.track) |track| {
            try w.int(u64, track.uid.value());
            try w.int(u64, track.library.value());
        }
        try w.boolean(self.audio != null);
        if (self.audio) |audio| {
            try w.int(u64, audio.key.value());
            try w.int(u8, audio.rule);
            try w.int(u32, audio.rate);
            try w.boolean(audio.frames != null);
            if (audio.frames) |frames| try w.int(u64, frames);
        }
        try w.boolean(self.copy != null);
        if (self.copy) |copy| try writeFile(w, copy);
    }

    /// The fields read back, its paths views of the record's bytes. `Malformed` for what is
    /// not `valid`.
    pub fn read(r: *record.Reader) record.DecodeError!Reference {
        const on: On = switch (try r.enumeration(Kind) orelse return error.Malformed) {
            .drive => .{ .drive = .{
                .uid = if (try r.boolean()) .from(try r.int(u64)) else null,
                .serial = try r.int(u32),
                .sectors = try r.int(u64),
            } },
            .desktop => .{ .desktop = .from(try r.int(u64)) },
        };
        const self: Reference = .{
            .on = on,
            .source = try readFile(r),
            .track = if (try r.boolean()) .{ .uid = .from(try r.int(u64)), .library = .from(try r.int(u64)) } else null,
            .audio = if (try r.boolean()) .{
                .key = .from(try r.int(u64)),
                .rule = try r.int(u8),
                .rate = try r.int(u32),
                .frames = if (try r.boolean()) try r.int(u64) else null,
            } else null,
            .copy = if (try r.boolean()) try readFile(r) else null,
        };
        return if (self.valid()) self else error.Malformed;
    }
};

fn optional(w: *record.Writer, uid: ?Uid) record.EncodeError!void {
    try w.boolean(uid != null);
    if (uid) |is| try w.int(u64, is.value());
}

fn writeFile(w: *record.Writer, file: File) record.EncodeError!void {
    try w.raw(file.path);
    try w.int(u64, file.length);
    try w.int(u32, file.stamp);
}

fn readFile(r: *record.Reader) record.DecodeError!File {
    return .{ .path = try r.raw(), .length = try r.int(u64), .stamp = try r.int(u32) };
}

const testing = std.testing;

const made_drive: ids.Drive = .{ .uid = .from(5), .serial = 0xCAFE, .sectors = 1 << 33 };
const plain: Reference = .{ .on = .{ .drive = made_drive }, .source = .{ .path = "House/a.wav", .length = 9, .stamp = 7 } };
const full: Reference = .{
    .on = .{ .desktop = .from(1) },
    .source = .{ .path = "Music/\xffb.mp3", .length = std.math.maxInt(u64), .stamp = std.math.maxInt(u32) },
    .track = .{ .uid = .from(2), .library = .from(3) },
    .audio = .{ .key = .from(4), .rule = 1, .rate = 44_100, .frames = 1 << 40 },
    .copy = .{ .path = "b.mp3", .length = 8, .stamp = 6 },
};

test "a reference reads back with each part there and absent, and cut anywhere it is refused" {
    var cases: [6]Reference = @splat(full);
    cases[0] = plain;
    cases[1].track = null;
    cases[2].audio = null;
    cases[3].copy = null;
    cases[4].audio.?.frames = null;
    cases[5].on = .{ .drive = .{ .uid = null, .serial = 1, .sectors = 2 } };
    cases[5].copy = null;
    for (cases) |case| {
        var room: [256]u8 = undefined;
        var w = try record.Writer.init(&room);
        try case.write(&w);
        const bytes = w.finish();
        var got = (try record.Reader.init(bytes)).reader;
        try testing.expectEqualDeep(case, try Reference.read(&got));
        try testing.expect(got.ended());
        for (0..got.fields.len) |cut| {
            var short: record.Reader = .{ .fields = got.fields[0..cut] };
            try testing.expectError(error.Malformed, Reference.read(&short));
        }
        // a byte changed is another reference that is valid, or none; never anything else
        for (record.length_bytes..bytes.len) |at| for ([_]u8{ 0x01, 0x80, 0xFF }) |flip| {
            bytes[at] ^= flip;
            defer bytes[at] ^= flip;
            var changed = (try record.Reader.init(bytes)).reader;
            const is = Reference.read(&changed) catch continue;
            try testing.expect(is.valid());
        };
    }
}

test "the most a reference takes, but for its paths" {
    var most = full;
    most.on = .{ .drive = made_drive };
    var room: [256]u8 = undefined;
    var w = try record.Writer.init(&room);
    // no valid one has a drive and a copy: the bound is the sum of the parts
    try most.write(&w);
    try testing.expectEqual(Reference.fixed_bytes, w.finish().len - record.length_bytes - most.source.path.len - most.copy.?.path.len);
}

test "what is no reference: a path that names no file, a served one with no root, a copy of a drive's own, a key with no rule" {
    try testing.expect(plain.valid() and full.valid());
    for ([_][]const u8{ "", "/a", "a/", "../a", "a//b" }) |path| {
        var wrong = plain;
        wrong.source.path = path;
        try testing.expect(!wrong.valid());
        wrong = full;
        wrong.copy.?.path = path;
        try testing.expect(!wrong.valid());
    }
    var wrong = full;
    wrong.source.path = "b.mp3";
    try testing.expect(!wrong.valid());
    wrong = plain;
    wrong.copy = full.copy;
    try testing.expect(!wrong.valid());
    wrong = full;
    wrong.audio.?.rule = 0;
    try testing.expect(!wrong.valid());
}
