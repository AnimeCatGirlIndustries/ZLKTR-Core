//! A device's `ctl`: the commands another device writes to it, one a write. Here, so every
//! device that serves the tree reads one grammar. docs/spec/ctl.md; the commands are
//! docs/spec/tree.md's.
//!
//! Pure: a line in, a view of it out. No allocation; one pass over the line.
const std = @import("std");
const Uid = @import("ids.zig").Uid;

pub const Error = error{
    /// Not one command of this grammar: the word is `malformed`.
    Malformed,
};

/// A play that counted, of a file or a track of a library, reported by the device that
/// played it. A view: `path` is a slice of the line it was parsed from.
/// docs/ninep-plan.md, A play written back to the library it came from.
pub const Played = struct {
    library: Uid,
    /// The uid the player made for the play: the same play asked again is counted once.
    play: Uid,
    what: What,

    pub const What = union(enum) {
        /// A file under the library's `audio/`, and its qid version as the player saw it.
        file: struct { version: u32, path: []const u8 },
        /// A track of the library's rows.
        track: Uid,
    };

    /// The names of a file's path, in order. Each was checked by `parsePlayed`: none
    /// empty, `.` or `..`, none beginning with a dot.
    pub fn names(self: Played) std.mem.SplitIterator(u8, .scalar) {
        return std.mem.splitScalar(u8, self.what.file.path, '/');
    }
};

/// `played <library> <play> file <version> <path>`, or `played <library> <play> track <uid>`:
/// one command, with at most one newline, at its end. A uid is sixteen hexadecimal digits;
/// a version is a decimal `u32` with no leading zero; a path is the rest of the line, its
/// names separated by `/`, none empty, `.` or `..`, none beginning with a dot, UTF-8 with no
/// zero byte. Anything else is `Malformed`: a write of two commands, or of part of one, is
/// never put together.
pub fn parsePlayed(text: []const u8) Error!Played {
    const line = if (std.mem.endsWith(u8, text, "\n")) text[0 .. text.len - 1] else text;
    if (std.mem.indexOfScalar(u8, line, '\n') != null) return error.Malformed;
    var rest = line;
    if (!std.mem.eql(u8, try field(&rest), "played")) return error.Malformed;
    const library = try uid(try field(&rest));
    const play = try uid(try field(&rest));
    const kind = try field(&rest);
    if (std.mem.eql(u8, kind, "track")) {
        const track = try uid(try field(&rest));
        if (rest.len != 0) return error.Malformed;
        return .{ .library = library, .play = play, .what = .{ .track = track } };
    }
    if (!std.mem.eql(u8, kind, "file")) return error.Malformed;
    const version = try decimal(try field(&rest));
    try checkPath(rest);
    return .{ .library = library, .play = play, .what = .{ .file = .{ .version = version, .path = rest } } };
}

/// The next field, up to one space; `rest` moves past it. An empty field (two spaces, or a
/// line that ends early) is malformed.
fn field(rest: *[]const u8) Error![]const u8 {
    const end = std.mem.indexOfScalar(u8, rest.*, ' ') orelse rest.len;
    const got = rest.*[0..end];
    if (got.len == 0) return error.Malformed;
    rest.* = if (end == rest.len) rest.*[end..] else rest.*[end + 1 ..];
    return got;
}

fn uid(text: []const u8) Error!Uid {
    if (text.len != 16) return error.Malformed;
    for (text) |c| if (!std.ascii.isHex(c)) return error.Malformed;
    return .from(std.fmt.parseInt(u64, text, 16) catch return error.Malformed);
}

fn decimal(text: []const u8) Error!u32 {
    if (text.len > 1 and text[0] == '0') return error.Malformed;
    for (text) |c| if (c < '0' or c > '9') return error.Malformed;
    return std.fmt.parseInt(u32, text, 10) catch error.Malformed;
}

fn checkPath(path: []const u8) Error!void {
    if (path.len == 0) return error.Malformed;
    if (std.mem.indexOfScalar(u8, path, 0) != null or !std.unicode.utf8ValidateSlice(path)) return error.Malformed;
    var names = std.mem.splitScalar(u8, path, '/');
    while (names.next()) |name| {
        if (name.len == 0 or name[0] == '.') return error.Malformed;
    }
}

const testing = std.testing;

/// A vector's line with `\n` written as two characters.
fn unescape(text: []const u8, out: []u8) []const u8 {
    var n: usize = 0;
    var i: usize = 0;
    while (i < text.len) : (i += 1) {
        if (text[i] == '\\' and i + 1 < text.len and text[i + 1] == 'n') {
            out[n] = '\n';
            i += 1;
        } else out[n] = text[i];
        n += 1;
    }
    return out[0..n];
}

test "played, as the vectors written from the grammar" {
    var lines = std.mem.tokenizeScalar(u8, @embedFile("testdata/ctl_played.txt"), '\n');
    var good: usize = 0;
    var bad: usize = 0;
    var buffer: [256]u8 = undefined;
    while (lines.next()) |line| {
        if (line[0] == '#') continue;
        var f = std.mem.splitScalar(u8, line, '\t');
        const verdict = f.next().?;
        const text = unescape(f.next() orelse "", &buffer);
        if (std.mem.eql(u8, verdict, "bad")) {
            try testing.expectError(error.Malformed, parsePlayed(text));
            bad += 1;
            continue;
        }
        const got = try parsePlayed(text);
        try testing.expectEqual(try std.fmt.parseInt(u64, f.next().?, 16), got.library.value());
        try testing.expectEqual(try std.fmt.parseInt(u64, f.next().?, 16), got.play.value());
        const kind = f.next().?;
        if (std.mem.eql(u8, kind, "track")) {
            try testing.expectEqual(try std.fmt.parseInt(u64, f.next().?, 16), got.what.track.value());
        } else {
            try testing.expectEqual(try std.fmt.parseInt(u32, f.next().?, 10), got.what.file.version);
            try testing.expectEqualStrings(f.next().?, got.what.file.path);
        }
        good += 1;
    }
    try testing.expectEqual(@as(usize, 5), good);
    try testing.expect(bad >= 20);
}

test "a path's names are given in order; a zero byte or bytes that are no UTF-8 are malformed" {
    const got = try parsePlayed("played 579f0bfa60dbc068 0123456789abcdef file 7 Artist/Album/01.wav");
    var names = got.names();
    try testing.expectEqualStrings("Artist", names.next().?);
    try testing.expectEqualStrings("Album", names.next().?);
    try testing.expectEqualStrings("01.wav", names.next().?);
    try testing.expectEqual(@as(?[]const u8, null), names.next());
    try testing.expectError(error.Malformed, parsePlayed("played 579f0bfa60dbc068 0123456789abcdef file 7 a\x00b.wav"));
    try testing.expectError(error.Malformed, parsePlayed("played 579f0bfa60dbc068 0123456789abcdef file 7 a\xffb.wav"));
}
