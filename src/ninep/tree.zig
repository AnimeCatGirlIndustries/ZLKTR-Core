//! The places every device's tree is made of, as values, and the one rule for each thing a
//! server says of them. docs/spec/tree.md, The fixed places, defined once.
//!
//! A program serves them through its own `Host` (server.zig): it keeps its nodes, the files
//! below `audio/` and when it answers. No I/O, no allocation, no state between calls.
const std = @import("std");
const p = @import("protocol.zig");
const codec = @import("codec.zig");
const listing = @import("../listing.zig");
const op = @import("../files/op.zig");
const Uid = @import("../ids.zig").Uid;

/// The places' names; a library's is its uid's text.
pub const names = struct {
    pub const root = "/";
    pub const device = "device";
    pub const lib = "lib";
    pub const audio = "audio";
    pub const ctl = "ctl";
};

/// Grows at its end alone, so a place keeps its qid's number.
pub const Place = enum(u8) {
    root,
    device,
    lib,
    /// `lib/<library>`
    library,
    /// `lib/<library>/audio`
    audio,
    /// Commands written to the device, one a write (`ctl.zig`).
    ctl,

    fn isDirectory(place: Place) bool {
        return place != .device and place != .ctl;
    }
};

/// What a name walked from a place comes to.
pub const Step = union(enum) {
    place: Place,
    /// A name under `audio/` that may be looked up: whether it is there is the program's.
    below,
    no_such_file,
    not_a_directory,
};

/// A place's qid, the same in every program. A file's under `audio/` is the program's, its
/// path's top bit set, so none is a place's.
pub fn qid(place: Place) p.Qid {
    return .{
        .type = if (place.isDirectory()) p.qid_type.dir else p.qid_type.file,
        .version = 0,
        .path = @as(u64, @backingInt(place)) + 1,
    };
}

/// Whether an open's mode asks to read and nothing more. Executing is reading, to a server.
pub fn opensToRead(mode: u8) bool {
    return mode == p.open_mode.read or mode == p.open_mode.exec;
}

/// Whether an open's mode asks to write and nothing more: `ctl`'s only one.
pub fn opensToWrite(mode: u8) bool {
    return mode == p.open_mode.write;
}

/// What a program serves of the places. The deck: `device` alone. A desktop: all.
pub const Tree = struct {
    /// Whether `lib/` is there.
    lib: bool = false,
    /// The one library served now; none while nothing is shared.
    library: ?[Uid.text_bytes]u8 = null,
    /// Whether `ctl` is there.
    ctl: bool = false,

    /// One name walked from `at`, by a client attached to `root`. `at` is `audio` for all
    /// that lies below it, where `..` and a name from a file are the program's to answer.
    pub fn step(tree: *const Tree, at: Place, name: []const u8, root: Place) Step {
        if (!at.isDirectory()) return .not_a_directory;
        if (std.mem.eql(u8, name, "..")) return .{ .place = if (at == root) at else switch (at) {
            .root, .device, .lib, .ctl => .root,
            .library => .lib,
            .audio => .library,
        } };
        if (!op.isName(name) or listing.hidden(name)) return .no_such_file;
        if (at == .audio) return .below;
        for (tree.children(at)) |child| {
            if (std.mem.eql(u8, name, tree.nameOf(child).?)) return .{ .place = child };
        }
        return .no_such_file;
    }

    /// A place's stat, its name copied into `text`: null when it does not fit, or for a
    /// place that is not there. `device_bytes` is the `device` record's length now.
    pub fn stat(tree: *const Tree, place: Place, device_bytes: u32, text: []u8) ?p.Stat {
        const name = tree.nameOf(place) orelse return null;
        if (text.len < name.len) return null;
        @memcpy(text[0..name.len], name);
        return .{
            .type = 0,
            .dev = 0,
            .qid = qid(place),
            .mode = if (place.isDirectory()) p.dm.dir | 0o555 else if (place == .ctl) 0o222 else 0o444,
            .atime = 0,
            .mtime = 0,
            .length = if (place == .device) device_bytes else 0,
            .name = text[0..name.len],
            .uid = "",
            .gid = "",
            .muid = "",
        };
    }

    /// The bytes the longest listing takes: the root's three entries, or a library's one.
    const listing_bytes = @max(
        listing.entryBytes(names.device.len) + listing.entryBytes(names.lib.len) + listing.entryBytes(names.ctl.len),
        listing.entryBytes(Uid.text_bytes),
    );

    /// A directory's read, but `audio`'s: whole entries put at the start of `into`, and how
    /// many bytes; 0 is the end alone. By `codec.wholeStats`'s rule.
    pub fn read(tree: *const Tree, place: Place, device_bytes: u32, offset: u64, into: []u8) error{Malformed}!usize {
        std.debug.assert(place.isDirectory() and place != .audio);
        var bytes: [listing_bytes]u8 = undefined;
        var len: usize = 0;
        for (tree.children(place)) |child| {
            var text: [Uid.text_bytes]u8 = undefined;
            const entry = tree.stat(child, device_bytes, &text).?; // a child is served, and no name is longer than a uid's
            len += (codec.encodeStat(bytes[len..], entry) catch unreachable).len; // `listing_bytes` holds every directory's
        }
        const entries = try codec.wholeStats(bytes[0..len], offset, into.len);
        @memcpy(into[0..entries.len], entries);
        return entries.len;
    }

    fn children(tree: *const Tree, place: Place) []const Place {
        return switch (place) {
            .root => if (tree.lib)
                if (tree.ctl) &.{ .device, .lib, .ctl } else &.{ .device, .lib }
            else if (tree.ctl) &.{ .device, .ctl } else &.{.device},
            .lib => if (tree.library != null) &.{.library} else &.{},
            .library => if (tree.library != null) &.{.audio} else &.{},
            .device, .audio, .ctl => &.{},
        };
    }

    fn nameOf(tree: *const Tree, place: Place) ?[]const u8 {
        return switch (place) {
            .root => names.root,
            .device => names.device,
            .lib => if (tree.lib) names.lib else null,
            .library => if (tree.library) |*text| text else null,
            .audio => if (tree.library != null) names.audio else null,
            .ctl => if (tree.ctl) names.ctl else null,
        };
    }
};

/// A file in a library's audio, by the path it is opened by.
pub const Audio = struct {
    library: Uid,
    /// Under `audio/`; a view of the text it was read from.
    path: []const u8,
};

/// `lib/<library>/audio/<path>` taken apart. Null for any other path, for one that is not
/// `files.op.wellFormed`, for a library not written as a uid is (sixteen digits in lower
/// case), and with nothing below `audio`. So a file's path has one spelling.
pub fn parseAudio(path: []const u8) ?Audio {
    if (!op.wellFormed(path)) return null;
    var parts = std.mem.splitScalar(u8, path, '/');
    if (!std.mem.eql(u8, parts.first(), names.lib)) return null;
    const written = parts.next() orelse return null;
    if (!std.mem.eql(u8, parts.next() orelse return null, names.audio)) return null;
    const under = parts.rest();
    const library = Uid.parse(written) orelse return null;
    if (under.len == 0 or !std.mem.eql(u8, written, &library.text())) return null;
    return .{ .library = library, .path = under };
}

const testing = std.testing;

const library_uid: Uid = .from(0x0123_4567_89ab_cdef);
/// A desktop's, sharing; one with nothing shared; and the deck's.
const sharing: Tree = .{ .lib = true, .library = library_uid.text(), .ctl = true };
const idle: Tree = .{ .lib = true };
const deck: Tree = .{};

test "a place's qid is its number and 1, with version 0, and device and ctl are the files" {
    for ([_]Place{ .root, .device, .lib, .library, .audio, .ctl }, 1..) |place, path| {
        const kind: u8 = if (place == .device or place == .ctl) p.qid_type.file else p.qid_type.dir;
        try testing.expectEqual(p.Qid{ .type = kind, .version = 0, .path = path }, qid(place));
    }
}

test "ctl is opened to write, and asked nothing else" {
    try testing.expect(opensToWrite(p.open_mode.write));
    for ([_]u8{ p.open_mode.read, p.open_mode.rdwr, p.open_mode.exec, p.open_mode.write | p.open_mode.trunc, p.open_mode.write | p.open_mode.rclose }) |mode|
        try testing.expect(!opensToWrite(mode));
}

test "an open reads or executes, and asks for nothing else" {
    try testing.expect(opensToRead(p.open_mode.read));
    try testing.expect(opensToRead(p.open_mode.exec));
    for ([_]u8{ p.open_mode.write, p.open_mode.rdwr, p.open_mode.trunc, p.open_mode.rclose, p.open_mode.exec | p.open_mode.rclose, 4, 0x80 }) |mode|
        try testing.expect(!opensToRead(mode));
}

test "a name walked comes to a place served, to one below audio, or is refused" {
    const long: [op.name_bytes + 1]u8 = @splat('a');
    for ([_]struct { tree: Tree = sharing, at: Place, name: []const u8, root: Place = .root, to: Step }{
        .{ .at = .root, .name = "device", .to = .{ .place = .device } },
        .{ .at = .root, .name = "lib", .to = .{ .place = .lib } },
        .{ .at = .root, .name = "ctl", .to = .{ .place = .ctl } },
        .{ .tree = deck, .at = .root, .name = "ctl", .to = .no_such_file },
        .{ .at = .ctl, .name = "..", .to = .not_a_directory },
        .{ .at = .lib, .name = "0123456789abcdef", .to = .{ .place = .library } },
        .{ .at = .library, .name = "audio", .to = .{ .place = .audio } },
        .{ .at = .audio, .name = "a.wav", .to = .below },
        // a name no place there has, one of another place's, and a library's in capitals
        .{ .at = .root, .name = "audio", .to = .no_such_file },
        .{ .at = .root, .name = "/", .to = .no_such_file },
        .{ .at = .lib, .name = "0123456789ABCDEF", .to = .no_such_file },
        .{ .at = .library, .name = "device", .to = .no_such_file },
        // what is not served
        .{ .tree = idle, .at = .lib, .name = "0123456789abcdef", .to = .no_such_file },
        .{ .tree = idle, .at = .library, .name = "audio", .to = .no_such_file },
        .{ .tree = deck, .at = .root, .name = "lib", .to = .no_such_file },
        .{ .tree = deck, .at = .root, .name = "device", .to = .{ .place = .device } },
        // what is no name, or a hidden one, below audio too
        .{ .at = .audio, .name = "", .to = .no_such_file },
        .{ .at = .audio, .name = ".", .to = .no_such_file },
        .{ .at = .audio, .name = "a/b", .to = .no_such_file },
        .{ .at = .audio, .name = "a\x00", .to = .no_such_file },
        .{ .at = .audio, .name = ".zlktr", .to = .no_such_file },
        .{ .at = .audio, .name = &long, .to = .no_such_file },
        .{ .at = .audio, .name = long[1..], .to = .below },
        // up, and no further than where the client attached
        .{ .at = .audio, .name = "..", .to = .{ .place = .library } },
        .{ .at = .library, .name = "..", .to = .{ .place = .lib } },
        .{ .at = .lib, .name = "..", .to = .{ .place = .root } },
        .{ .at = .root, .name = "..", .to = .{ .place = .root } },
        .{ .at = .audio, .name = "..", .root = .library, .to = .{ .place = .library } },
        .{ .at = .library, .name = "..", .root = .library, .to = .{ .place = .library } },
        // 9P walks from a directory alone, `..` too
        .{ .at = .device, .name = "..", .to = .not_a_directory },
        .{ .at = .device, .name = "device", .to = .not_a_directory },
        .{ .at = .device, .name = "", .to = .not_a_directory },
    }) |case| {
        errdefer std.debug.print("from {t}: '{s}'\n", .{ case.at, case.name });
        try testing.expectEqualDeep(case.to, case.tree.step(case.at, case.name, case.root));
    }
}

test "a stat is the place's name in the caller's text, its qid and mode, and device's length" {
    var text: [Uid.text_bytes]u8 = undefined;
    for ([_]struct { place: Place, name: []const u8 }{
        .{ .place = .root, .name = "/" },
        .{ .place = .device, .name = "device" },
        .{ .place = .lib, .name = "lib" },
        .{ .place = .library, .name = "0123456789abcdef" },
        .{ .place = .audio, .name = "audio" },
        .{ .place = .ctl, .name = "ctl" },
    }) |case| {
        const got = sharing.stat(case.place, 99, &text).?;
        try testing.expectEqual(@as([*]const u8, &text), got.name.ptr);
        try testing.expectEqualDeep(p.Stat{
            .type = 0,
            .dev = 0,
            .qid = qid(case.place),
            .mode = switch (case.place) {
                .device => 0o444,
                .ctl => 0o222,
                else => p.dm.dir | 0o555,
            },
            .atime = 0,
            .mtime = 0,
            .length = if (case.place == .device) 99 else 0,
            .name = case.name,
            .uid = "",
            .gid = "",
            .muid = "",
        }, got);
        try testing.expectEqual(@as(?p.Stat, null), sharing.stat(case.place, 99, text[0 .. case.name.len - 1]));
    }
    try testing.expectEqual(@as(?p.Stat, null), idle.stat(.library, 99, &text));
    for ([_]Place{ .lib, .library, .audio, .ctl }) |place| try testing.expectEqual(@as(?p.Stat, null), deck.stat(place, 99, &text));
}

test "a directory reads as the stats of what is served in it, an entry a read when no more fits" {
    for ([_]struct { tree: Tree, place: Place, holds: []const Place }{
        .{ .tree = sharing, .place = .root, .holds = &.{ .device, .lib, .ctl } },
        .{ .tree = idle, .place = .root, .holds = &.{ .device, .lib } },
        .{ .tree = .{ .ctl = true }, .place = .root, .holds = &.{ .device, .ctl } },
        .{ .tree = sharing, .place = .lib, .holds = &.{.library} },
        .{ .tree = sharing, .place = .library, .holds = &.{.audio} },
        .{ .tree = idle, .place = .lib, .holds = &.{} },
        .{ .tree = idle, .place = .library, .holds = &.{} },
        .{ .tree = deck, .place = .root, .holds = &.{.device} },
    }) |case| {
        // room for any one entry and not for two
        var into: [listing.entryBytes(Uid.text_bytes)]u8 = undefined;
        var offset: u64 = 0;
        for (case.holds) |child| {
            const len = try case.tree.read(case.place, 99, offset, &into);
            const entry = try codec.decodeStat(into[0..len]);
            var text: [Uid.text_bytes]u8 = undefined;
            try testing.expectEqualDeep(case.tree.stat(child, 99, &text).?, entry.stat);
            try testing.expectEqual(len, entry.len);
            offset += len;
        }
        try testing.expectEqual(@as(usize, 0), try case.tree.read(case.place, 99, offset, &into));
        try testing.expectError(error.Malformed, case.tree.read(case.place, 99, offset + 1, &into));
        if (case.holds.len == 0) continue;
        try testing.expectError(error.Malformed, case.tree.read(case.place, 99, 1, &into));
        try testing.expectError(error.Malformed, case.tree.read(case.place, 99, 0, into[0..10]));
    }
    var whole: [256]u8 = undefined;
    const all = try sharing.read(.root, 99, 0, &whole);
    try testing.expectEqual(listing.entryBytes(names.device.len) + listing.entryBytes(names.lib.len) + listing.entryBytes(names.ctl.len), all);
}

test "a library's file is its library and its path under audio, by one spelling" {
    const path = "lib/0123456789abcdef/audio/a/b.wav";
    const audio = parseAudio(path).?;
    try testing.expectEqual(library_uid, audio.library);
    try testing.expectEqualStrings("a/b.wav", audio.path);
    try testing.expectEqual(path[path.len - "a/b.wav".len ..].ptr, audio.path.ptr);
    for ([_][]const u8{
        "",
        "lib",
        "lib/0123456789abcdef",
        "lib/0123456789abcdef/audio",
        "lib/0123456789abcdef/audio/",
        "lib/0123456789abcdef/other/a.wav",
        "/lib/0123456789abcdef/audio/a.wav",
        "LIB/0123456789abcdef/audio/a.wav",
        "lib/0123456789ABCDEF/audio/a.wav",
        "lib/0123456789abcdeg/audio/a.wav",
        "lib/0123456789abcde/audio/a.wav",
        "lib/0123456789abcdef/audio//a.wav",
        "lib/0123456789abcdef/audio/../a.wav",
        "lib/0123456789abcdef/audio/a/",
        "a.wav",
    }) |other| try testing.expectEqual(@as(?Audio, null), parseAudio(other));
}
