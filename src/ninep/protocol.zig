//! 9P2000's own numbers and the shapes of its messages. docs/spec/ninep.md.
//!
//! The numbers are the protocol's (Plan 9's intro(5) and its pages for each message): an
//! outside format's, so they are declared here once and not in constants.zig. Every type
//! here is a value or a view: a view's text fields are slices of the bytes it was decoded
//! from (or of the caller's own strings, to encode), valid while those bytes are.
const std = @import("std");

/// A message's type: the byte after its size. 106 (`Terror`) is not a legal message and is
/// not a case, so it decodes as malformed.
pub const Type = enum(u8) {
    tversion = 100,
    rversion = 101,
    tauth = 102,
    rauth = 103,
    tattach = 104,
    rattach = 105,
    rerror = 107,
    tflush = 108,
    rflush = 109,
    twalk = 110,
    rwalk = 111,
    topen = 112,
    ropen = 113,
    tcreate = 114,
    rcreate = 115,
    tread = 116,
    rread = 117,
    twrite = 118,
    rwrite = 119,
    tclunk = 120,
    rclunk = 121,
    tremove = 122,
    rremove = 123,
    tstat = 124,
    rstat = 125,
    twstat = 126,
    rwstat = 127,

    /// The type a number names; null for one that names none.
    pub fn fromNumber(number: u8) ?Type {
        return std.enums.fromInt(Type, number);
    }
};

/// The tag of a `Tversion`, which no other message may use.
pub const no_tag: u16 = 0xFFFF;
/// The `afid` of a `Tattach` that presents no authentication.
pub const no_fid: u32 = 0xFFFF_FFFF;
/// The most names one `Twalk` carries, and the most qids one `Rwalk` answers.
pub const max_walk_names = 16;

/// size[4] type[1] tag[2]: what every message begins with.
pub const header_bytes = 7;
/// An `Rread` up to its data: the header and count[4].
pub const rread_header_bytes = header_bytes + 4;
/// A `Twrite` up to its data: the header, fid[4], offset[8] and count[4].
pub const twrite_header_bytes = header_bytes + 4 + 8 + 4;
/// type[1] version[4] path[8].
pub const qid_bytes = 13;
/// A stat entry with every string empty: size[2] type[2] dev[4] qid[13] mode[4] atime[4]
/// mtime[4] length[8] and four string lengths[2].
pub const stat_fixed_bytes = 2 + 2 + 4 + qid_bytes + 4 + 4 + 4 + 8 + 4 * 2;

/// A qid's type bits.
pub const qid_type = struct {
    pub const file: u8 = 0x00;
    pub const tmp: u8 = 0x04;
    pub const auth: u8 = 0x08;
    pub const excl: u8 = 0x20;
    pub const append: u8 = 0x40;
    pub const dir: u8 = 0x80;
};

/// A `Topen`'s or `Tcreate`'s mode: one access in the low two bits, flags above.
pub const open_mode = struct {
    pub const read: u8 = 0;
    pub const write: u8 = 1;
    pub const rdwr: u8 = 2;
    pub const exec: u8 = 3;
    pub const trunc: u8 = 0x10;
    pub const rclose: u8 = 0x40;
};

/// A stat's mode bits above the permissions.
pub const dm = struct {
    pub const dir: u32 = 0x8000_0000;
    pub const append: u32 = 0x4000_0000;
    pub const excl: u32 = 0x2000_0000;
    pub const auth: u32 = 0x0800_0000;
    pub const tmp: u32 = 0x0400_0000;
};

/// The server's identity for a file. A value.
pub const Qid = struct {
    type: u8,
    version: u32,
    path: u64,
};

/// A file's attributes, as `Rstat` answers and `Twstat` asks. A view.
pub const Stat = struct {
    type: u16,
    dev: u32,
    qid: Qid,
    mode: u32,
    atime: u32,
    mtime: u32,
    length: u64,
    name: []const u8,
    uid: []const u8,
    gid: []const u8,
    muid: []const u8,

    /// A `Twstat`'s entry that changes nothing: every number all ones, every string
    /// empty. The caller sets what it means to change (a name to rename, nothing at all to
    /// ask for a sync).
    pub const unchanged: Stat = .{
        .type = 0xFFFF,
        .dev = 0xFFFF_FFFF,
        .qid = .{ .type = 0xFF, .version = 0xFFFF_FFFF, .path = 0xFFFF_FFFF_FFFF_FFFF },
        .mode = 0xFFFF_FFFF,
        .atime = 0xFFFF_FFFF,
        .mtime = 0xFFFF_FFFF,
        .length = 0xFFFF_FFFF_FFFF_FFFF,
        .name = "",
        .uid = "",
        .gid = "",
        .muid = "",
    };

    /// The entry's encoded length, its own size field included.
    pub fn encodedBytes(self: Stat) usize {
        return stat_fixed_bytes + self.name.len + self.uid.len + self.gid.len + self.muid.len;
    }
};

/// `Tversion` and `Rversion`.
pub const Version = struct { msize: u32, version: []const u8 };
pub const Tauth = struct { afid: u32, uname: []const u8, aname: []const u8 };
pub const Rauth = struct { aqid: Qid };
pub const Tattach = struct { fid: u32, afid: u32, uname: []const u8, aname: []const u8 };
pub const Rattach = struct { qid: Qid };
/// The error's text: on a zlktr device, a `Refusal`'s word.
pub const Rerror = struct { ename: []const u8 };
pub const Tflush = struct { oldtag: u16 };

/// A walk from `fid` to `newfid` along `count` names. The names are held in a fixed array
/// so that a decoded walk needs no storage of the caller's; `init` makes one from a slice.
pub const Twalk = struct {
    fid: u32,
    newfid: u32,
    count: u8,
    names: [max_walk_names][]const u8,

    /// A walk along `names`; `TooManyNames` beyond `max_walk_names`. The names are
    /// borrowed, not copied.
    pub fn init(fid: u32, newfid: u32, names: []const []const u8) error{TooManyNames}!Twalk {
        if (names.len > max_walk_names) return error.TooManyNames;
        var walk: Twalk = .{ .fid = fid, .newfid = newfid, .count = @intCast(names.len), .names = @splat("") };
        for (names, 0..) |name, i| walk.names[i] = name;
        return walk;
    }

    pub fn slice(self: *const Twalk) []const []const u8 {
        return self.names[0..self.count];
    }
};

/// The qids of the names walked: fewer than asked when the walk stopped early.
pub const Rwalk = struct {
    count: u8,
    qids: [max_walk_names]Qid,

    pub fn init(qids: []const Qid) error{TooManyNames}!Rwalk {
        if (qids.len > max_walk_names) return error.TooManyNames;
        var walk: Rwalk = .{ .count = @intCast(qids.len), .qids = @splat(.{ .type = 0, .version = 0, .path = 0 }) };
        @memcpy(walk.qids[0..qids.len], qids);
        return walk;
    }

    pub fn slice(self: *const Rwalk) []const Qid {
        return self.qids[0..self.count];
    }
};

pub const Topen = struct { fid: u32, mode: u8 };
/// `Ropen` and `Rcreate`.
pub const Opened = struct { qid: Qid, iounit: u32 };
pub const Tcreate = struct { fid: u32, name: []const u8, perm: u32, mode: u8 };
pub const Tread = struct { fid: u32, offset: u64, count: u32 };
pub const Rread = struct { data: []const u8 };
pub const Twrite = struct { fid: u32, offset: u64, data: []const u8 };
pub const Rwrite = struct { count: u32 };
/// `Tclunk`, `Tremove` and `Tstat`: a fid and nothing else.
pub const Fid = struct { fid: u32 };
pub const Rstat = struct { stat: Stat };
pub const Twstat = struct { fid: u32, stat: Stat };

/// One message of 9P2000, without its tag. A view.
pub const Message = union(Type) {
    tversion: Version,
    rversion: Version,
    tauth: Tauth,
    rauth: Rauth,
    tattach: Tattach,
    rattach: Rattach,
    rerror: Rerror,
    tflush: Tflush,
    rflush: void,
    twalk: Twalk,
    rwalk: Rwalk,
    topen: Topen,
    ropen: Opened,
    tcreate: Tcreate,
    rcreate: Opened,
    tread: Tread,
    rread: Rread,
    twrite: Twrite,
    rwrite: Rwrite,
    tclunk: Fid,
    rclunk: void,
    tremove: Fid,
    rremove: void,
    tstat: Fid,
    rstat: Rstat,
    twstat: Twstat,
    rwstat: void,
};

test "the message types are 9P2000's numbers, and Terror is none" {
    try std.testing.expectEqual(@as(u8, 100), @backingInt(Type.tversion));
    try std.testing.expectEqual(@as(u8, 107), @backingInt(Type.rerror));
    try std.testing.expectEqual(@as(u8, 127), @backingInt(Type.rwstat));
    try std.testing.expectEqual(@as(?Type, null), Type.fromNumber(106));
    try std.testing.expectEqual(@as(?Type, null), Type.fromNumber(99));
    try std.testing.expectEqual(@as(?Type, null), Type.fromNumber(128));
    try std.testing.expectEqual(@as(?Type, .tread), Type.fromNumber(116));
}

test "a stat entry with no strings is 49 bytes, as intro(5) lays it out" {
    try std.testing.expectEqual(@as(usize, 49), stat_fixed_bytes);
    try std.testing.expectEqual(@as(usize, 49 + 3), (Stat{
        .type = 0,
        .dev = 0,
        .qid = .{ .type = 0, .version = 0, .path = 0 },
        .mode = 0,
        .atime = 0,
        .mtime = 0,
        .length = 0,
        .name = "abc",
        .uid = "",
        .gid = "",
        .muid = "",
    }).encodedBytes());
}

test "a walk holds at most sixteen names" {
    const names: [17][]const u8 = @splat("a");
    try std.testing.expectError(error.TooManyNames, Twalk.init(1, 2, &names));
    const walk = try Twalk.init(1, 2, names[0..16]);
    try std.testing.expectEqual(@as(usize, 16), walk.slice().len);
}
