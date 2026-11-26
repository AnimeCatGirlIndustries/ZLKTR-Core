//! A directory's entries as values, the same whatever holds the directory: a drive, or
//! another device over 9P. What lists a directory reads entries and never the form they
//! came in. docs/spec/ninep.md, A directory's entries.
//!
//! A listing's bytes are 9P's own: stat entries, one after another, as a directory's read
//! carries them (`ninep.codec.encodeStat`). So what another device's directory gives is a
//! listing as it stands, and a drive's entries are written into the same form. No I/O, no
//! allocation; each call is one pass over one entry.
const std = @import("std");
const p = @import("ninep/protocol.zig");
const codec = @import("ninep/codec.zig");

/// One entry of a directory. A view: `name` lies in the listing it was read from.
pub const Entry = struct {
    name: []const u8,
    directory: bool,
    /// A file's length; 0 for a directory.
    bytes: u64,
    /// A number that is another when the file's contents are.
    version: u32,
};

pub const Error = error{
    /// Bytes that are no entry.
    Malformed,
};

/// The bytes an entry takes with a name this long: what a buffer must hold for one more.
pub fn entryBytes(name_bytes: usize) usize {
    return p.stat_fixed_bytes + name_bytes;
}

/// The entry at `at.*`, which is moved past it; null at the listing's end.
pub fn next(listing: []const u8, at: *usize) Error!?Entry {
    if (at.* >= listing.len) return null;
    const decoded = codec.decodeStat(listing[at.*..]) catch return error.Malformed;
    at.* += decoded.len;
    return .{
        .name = decoded.stat.name,
        .directory = decoded.stat.qid.type & p.qid_type.dir != 0,
        .bytes = decoded.stat.length,
        .version = decoded.stat.qid.version,
    };
}

/// An entry written at the start of `into`: the bytes it took, or null when it does not
/// fit. `Malformed` for a name 9P's text cannot carry (a zero byte, bytes that are not
/// UTF-8). When no entry is written, what `into` holds from its start is not an entry: the
/// caller counts only the bytes returned.
pub fn put(into: []u8, entry: Entry) Error!?usize {
    const stat: p.Stat = .{
        .type = 0,
        .dev = 0,
        .qid = .{ .type = if (entry.directory) p.qid_type.dir else p.qid_type.file, .version = entry.version, .path = 0 },
        .mode = if (entry.directory) p.dm.dir | 0o555 else 0o444,
        .atime = 0,
        .mtime = 0,
        .length = if (entry.directory) 0 else entry.bytes,
        .name = entry.name,
        .uid = "",
        .gid = "",
        .muid = "",
    };
    const wrote = codec.encodeStat(into, stat) catch |e| return switch (e) {
        error.NoSpace => null,
        else => error.Malformed,
    };
    return wrote.len;
}

const testing = std.testing;

test "entries written are the entries read, in order; one that does not fit is not written; bytes that are no entry are said" {
    var listing: [256]u8 = undefined;
    const entries = [_]Entry{
        .{ .name = "crate", .directory = true, .bytes = 0, .version = 4 },
        .{ .name = "a tone.wav", .directory = false, .bytes = 10_584_044, .version = 7 },
    };
    var len: usize = 0;
    for (entries) |e| len += (try put(listing[len..], e)).?;
    try testing.expectEqual(entryBytes("crate".len) + entryBytes("a tone.wav".len), len);
    var at: usize = 0;
    for (entries) |e| {
        const got = (try next(listing[0..len], &at)).?;
        try testing.expectEqualStrings(e.name, got.name);
        try testing.expectEqual(e.directory, got.directory);
        try testing.expectEqual(e.bytes, got.bytes);
        try testing.expectEqual(e.version, got.version);
    }
    try testing.expectEqual(@as(?Entry, null), try next(listing[0..len], &at));

    var short: [40]u8 = undefined;
    try testing.expectEqual(@as(?usize, null), try put(&short, entries[1]));
    var other: [128]u8 = undefined;
    try testing.expectError(error.Malformed, put(&other, .{ .name = "a\x00b", .directory = false, .bytes = 1, .version = 0 }));
    // a listing cut short within its second entry
    at = 0;
    _ = (try next(listing[0 .. len - 3], &at)).?;
    try testing.expectError(error.Malformed, next(listing[0 .. len - 3], &at));
}
