//! What is asked of a file, and what comes back: the one vocabulary for every file the
//! program touches, whatever holds it. An act on a file is a value, an `Op` handed over and
//! a `Done` taken later; nothing here makes a call, and nothing that asks ever waits.
//!
//! A volume is where files are: a drive in one of the unit's sockets, or another device.
//! The same ops are asked of either, and the same results come back, so what reads a file
//! does not know which it is on. docs/spec/files.md.
//!
//! An op's memory is its asker's: a path, the bytes written and the buffer read into stay
//! as they are, and are touched by nobody else, from the op handed over to its result.
const std = @import("std");
const listing = @import("../listing.zig");
const constants = @import("../constants.zig");

/// Where files are. An index into the volumes' table.
pub const Volume = enum(u8) {
    _,

    pub fn of(i: usize) Volume {
        return @fromBackingInt(@as(u8, @intCast(i)));
    }

    pub fn index(v: Volume) usize {
        return @backingInt(v);
    }
};

/// A file held open: an entry of the files' table and the count it was opened under, so
/// that a file since closed, and its entry given to another, is known for one.
pub const File = struct {
    slot: u16,
    generation: u16,
};

/// A file's or a directory's place on a volume: names separated by `/`, from the volume's
/// root. It names nothing outside its volume (`wellFormed`).
pub const Path = [:0]const u8;

/// The volume's root itself: the path with no name in it.
pub const root: Path = "";

/// The longest name a path may hold between two `/` (`constants.files`).
pub const name_bytes = constants.files.name_bytes;
/// The longest path, from a volume's root (`constants.files`).
pub const path_bytes = constants.files.path_bytes;

/// Whether `text` is one name of a path: not empty, not `.` or `..`, no `/` or zero byte in
/// it, and at most `name_bytes`. What takes one name asks this, as a listing's entry or a
/// walk's; `wellFormed` takes many, and the root.
pub fn isName(text: []const u8) bool {
    if (text.len == 0 or text.len > name_bytes) return false;
    if (std.mem.eql(u8, text, ".") or std.mem.eql(u8, text, "..")) return false;
    return std.mem.indexOfAny(u8, text, "/\x00") == null;
}

/// Whether a path is one this program asks of a volume: the root, or at most `path_bytes`
/// of names (`isName`), so no `/` at either end and none doubled. So a path cannot be absolute and
/// cannot climb out of its volume's root, on a drive and on another device alike. The one
/// rule: this library's 9P client and a `ctl` line's path are held to it, each adding only
/// what its wire asks (docs/spec/ninep.md, A path; docs/spec/ctl.md).
pub fn wellFormed(path: []const u8) bool {
    if (path.len == 0) return true;
    if (path.len > path_bytes) return false;
    var names = std.mem.splitScalar(u8, path, '/');
    while (names.next()) |name| if (!isName(name)) return false;
    return true;
}

/// A file's version from its modification time in whole seconds since 1970, rounded down: a
/// time before then is 0 and one past 32 bits (the year 2106) the largest. The one rule, so
/// that a listing, an open and a qid of one file say the same number. A file written twice
/// within a second keeps it, so it is no proof that a file is unchanged (docs/spec/files.md).
pub fn versionOf(seconds: i64) u32 {
    return std.math.lossyCast(u32, seconds);
}

/// What a file is opened for.
pub const Access = enum {
    /// A file there already, to read.
    read,
    /// A file to write: made if it is not there, emptied if it is.
    write_new,
    /// A file there already, to write where it is: neither made nor emptied. How another
    /// device's `ctl` is opened, to write a command to it (docs/spec/ctl.md); a program
    /// may refuse it of its drives.
    write,
    /// A directory, held so that its names can be synced.
    directory,
    /// A block device's node, read as the device's own bytes: how a drive's first sector
    /// is asked for, under the directory the kernel keeps its nodes in.
    device,
};

pub const Op = union(enum) {
    open: struct { volume: Volume, path: Path, access: Access },
    /// Bytes of a file from an offset. Its result is short only at the file's end.
    read: struct { file: File, offset: u64, into: []u8 },
    /// A directory's entries from where the last list of it ended, a directory opened
    /// anew from its first: whole entries, as many as fit `into`, in this library's listing
    /// form (`listing`), the same from a drive and from another device. Its result is
    /// the bytes written, and nothing at the directory's end. `into` holds at least one
    /// entry of the longest name (`list_least`). The entries come in no order.
    list: struct { file: File, into: []u8 },
    /// Bytes to a file at an offset, one at least: all of them, or a fault.
    write: struct { file: File, offset: u64, bytes: []const u8 },
    /// A file's bytes, or a directory's names, are on the volume when this is done.
    sync: File,
    /// The file is let go, whatever the result.
    close: File,
    /// `from` takes the name `to`, over whatever has it.
    rename: struct { volume: Volume, from: Path, to: Path },
    remove: struct { volume: Volume, path: Path },
};

/// The least a list's buffer holds: one entry of the longest name.
pub const list_least = listing.entryBytes(name_bytes);

pub const Opened = struct {
    file: File,
    /// The file's length.
    bytes: u64,
    /// The file's version (`versionOf`; another device's, its qid's). Another one, or
    /// another length, is taken as a file changed since.
    version: u32,
};

pub const Done = union(enum) {
    opened: Opened,
    /// Bytes read: fewer than asked only at the file's end.
    read: u32,
    /// Bytes of entries listed: none at the directory's end.
    listed: u32,
    /// Every byte asked was written.
    wrote,
    /// A sync, a close, a rename or a removal done.
    ok,
    failed: Fault,
};

/// Why an op was not done, whatever held the file.
pub const Fault = enum {
    /// The volume left: a drive pulled, a device no longer reached. Nothing more comes of
    /// any file on it.
    gone,
    /// It was not done by its deadline and was given up.
    late,
    /// No file or directory of that path.
    not_found,
    /// The path names a directory where a file was asked, or a file where a directory.
    not_a_file,
    /// The volume is full.
    no_space,
    /// The volume takes no writes: made so, or turned so by the kernel on an error it saw.
    read_only,
    /// The volume would not: the path is not one it gives, or the act is not one it allows.
    refused,
    /// The volume is there and the act failed on it.
    failing,
};

const testing = std.testing;

test "a path is names under the volume's root, and nothing that leaves it" {
    try testing.expect(wellFormed("tone.wav"));
    try testing.expect(wellFormed("Music/Album/01 a track.flac"));
    try testing.expect(wellFormed("deck.conf.copy"));
    // a name may begin with a dot or hold two; it may not be one or two dots alone
    try testing.expect(wellFormed(".hidden/a..b"));
    // the root is the path with no name
    try testing.expect(wellFormed(root));
    for ([_][]const u8{ "/", "/etc/passwd", "a/", "a//b", ".", "..", "a/../b", "a/./b", "../a" }) |bad| {
        try testing.expect(!wellFormed(bad));
    }
}

test "one name is no path of two and not the root, though either is a path" {
    for ([_][]const u8{ "tone.wav", ".hidden", "a..b", "..." }) |good| try testing.expect(isName(good));
    for ([_][]const u8{ "", ".", "..", "a/b", "/", "a/", "a\x00b" }) |bad| try testing.expect(!isName(bad));
    try testing.expect(wellFormed("") and wellFormed("a/b"));
    try testing.expect(!wellFormed("a\x00b"));
}

test "a name is at most what exFAT holds" {
    const longest: [name_bytes]u8 = @splat('n');
    try testing.expect(wellFormed(&longest) and isName(&longest));
    const longer: [name_bytes + 1]u8 = @splat('n');
    try testing.expect(!wellFormed(&longer) and !isName(&longer));
    try testing.expect(wellFormed("d/" ++ longest));
}

/// A path `bytes` long of names four bytes long: `abcd/abcd/...`, cut to length, its last
/// name never empty.
fn pathOf(comptime bytes: usize) [bytes]u8 {
    var path: [bytes]u8 = undefined;
    for (&path, 0..) |*c, i| c.* = if (i % 5 == 4 and i != bytes - 1) '/' else 'a';
    return path;
}

test "a path is at most the one cap, whatever its names" {
    // format facts, stated in the specs as numbers: a change to either is a format decision
    try testing.expectEqual(765, name_bytes);
    try testing.expectEqual(4096, path_bytes);
    try testing.expect(wellFormed(&pathOf(path_bytes)));
    try testing.expect(!wellFormed(&pathOf(path_bytes + 1)));
}

test "a file's version is its time in seconds, held to what 32 bits count" {
    const cases = [_]struct { i64, u32 }{
        .{ std.math.minInt(i64), 0 },
        .{ -1, 0 },
        .{ 0, 0 },
        .{ 1_798_329_600, 1_798_329_600 },
        .{ 0xffff_ffff, 0xffff_ffff },
        .{ 0x1_0000_0000, 0xffff_ffff },
        .{ std.math.maxInt(i64), 0xffff_ffff },
    };
    for (cases) |case| try testing.expectEqual(case[1], versionOf(case[0]));
}

test "a volume is named by its index" {
    try testing.expectEqual(@as(usize, 2), Volume.of(2).index());
}
