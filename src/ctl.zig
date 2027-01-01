//! A device's `ctl`: the commands another device writes to it, one a write. Here, so every
//! device that serves the tree reads one grammar and a device that reports to one can write
//! it. docs/spec/ctl.md; the commands are docs/spec/tree.md's.
//!
//! Pure: a line in and a view of it out, or a value in and its line out. No allocation; work
//! bounded by the line's length.
const std = @import("std");
const Uid = @import("ids.zig").Uid;
const listing = @import("listing.zig");
const op = @import("files/op.zig");

pub const Error = error{
    /// Not one command of this grammar: the word is `malformed`.
    Malformed,
};

/// A play that counted, of a file or a track of a library, reported by the device that
/// played it. A view: `path` is a slice of the line it was parsed from.
/// docs/spec/plays.md, The report.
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

/// The longest line of a play: a file's, its version and its path at their longest.
pub const played_bytes_most = "played ".len + 2 * (Uid.text_bytes + 1) + "file ".len + 10 + 1 + op.path_bytes + 1;

/// The bytes of a play's line as `writePlayed` writes it, its newline counted.
pub fn playedBytes(played: Played) usize {
    const head = "played ".len + 2 * (Uid.text_bytes + 1);
    return head + switch (played.what) {
        .track => "track ".len + Uid.text_bytes,
        .file => |file| "file ".len + std.fmt.count("{d}", .{file.version}) + 1 + file.path.len,
    } + 1;
}

/// A play as the one line `parsePlayed` reads back to the same play: uids in lower case, one
/// newline at its end. `Malformed` for a path the grammar refuses, so no writer sends what
/// a reader would not take; `NoSpaceLeft` when `out` is shorter than `playedBytes`.
pub fn writePlayed(out: []u8, played: Played) (Error || error{NoSpaceLeft})![]const u8 {
    if (played.what == .file and !reportable(played.what.file.path)) return error.Malformed;
    if (out.len < playedBytes(played)) return error.NoSpaceLeft;
    return switch (played.what) {
        .track => |track| std.fmt.bufPrint(out, "played {s} {s} track {s}\n", .{ &played.library.text(), &played.play.text(), &track.text() }),
        .file => |file| std.fmt.bufPrint(out, "played {s} {s} file {d} {s}\n", .{ &played.library.text(), &played.play.text(), file.version, file.path }),
    } catch unreachable; // `playedBytes` is the line's length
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
    return Uid.parse(text) orelse error.Malformed;
}

fn decimal(text: []const u8) Error!u32 {
    if (text.len > 1 and text[0] == '0') return error.Malformed;
    for (text) |c| if (c < '0' or c > '9') return error.Malformed;
    return std.fmt.parseInt(u32, text, 10) catch error.Malformed;
}

/// Whether a play of the file at `path` has a line.
pub fn reportable(path: []const u8) bool {
    checkPath(path) catch return false;
    return std.mem.indexOfScalar(u8, path, '\n') == null;
}

fn checkPath(path: []const u8) Error!void {
    if (path.len == 0 or !op.wellFormed(path)) return error.Malformed;
    if (!std.unicode.utf8ValidateSlice(path)) return error.Malformed;
    var names = std.mem.splitScalar(u8, path, '/');
    while (names.next()) |name| {
        if (listing.hidden(name)) return error.Malformed;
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
    try testing.expectEqual(@as(usize, 6), good);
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

test "a play is written as the one line the grammar reads back: lower-case uids, one newline; what would not parse is not written" {
    var lines = std.mem.tokenizeScalar(u8, @embedFile("testdata/ctl_played.txt"), '\n');
    var buffer: [256]u8 = undefined;
    var out: [256]u8 = undefined;
    var written: usize = 0;
    while (lines.next()) |line| {
        if (line[0] == '#') continue;
        var f = std.mem.splitScalar(u8, line, '\t');
        if (!std.mem.eql(u8, f.next().?, "ok")) continue;
        const played = try parsePlayed(unescape(f.next().?, &buffer));
        const text = try writePlayed(&out, played);
        try testing.expectEqual(playedBytes(played), text.len);
        // the vector's own fields, in the line's order, are the line
        var expected: [256]u8 = undefined;
        var w: std.Io.Writer = .fixed(&expected);
        try w.writeAll("played");
        while (f.next()) |part| try w.print(" {s}", .{part});
        try w.writeAll("\n");
        try testing.expectEqualStrings(w.buffered(), text);
        try testing.expectEqualDeep(played, try parsePlayed(text));
        written += 1;
    }
    try testing.expectEqual(@as(usize, 6), written);

    const library: Uid = .from(1);
    const play: Uid = .from(2);
    for ([_][]const u8{ "", "a//b.wav", ".hidden/a.wav", "a/../b.wav", "a\nb.wav", "a.wav\n", "a\x00.wav", "\xff.wav" }) |path| {
        try testing.expectError(error.Malformed, writePlayed(&out, .{ .library = library, .play = play, .what = .{ .file = .{ .version = 7, .path = path } } }));
    }
    // a name past what a drive holds, and a path past the one cap: files.op.wellFormed's
    const name: [op.name_bytes + 1]u8 = @splat('x');
    var path: [op.path_bytes + 1]u8 = undefined;
    for (&path, 0..) |*c, i| c.* = if (i % 5 == 4 and i != path.len - 1) '/' else 'a';
    var long: [op.path_bytes + 128]u8 = undefined;
    for ([_][]const u8{ &name, &path }) |too_long| {
        const play_of: Played = .{ .library = library, .play = play, .what = .{ .file = .{ .version = 1, .path = too_long } } };
        try testing.expectError(error.Malformed, writePlayed(&long, play_of));
        const line = try std.fmt.bufPrint(&long, "played 0123456789abcdef 0123456789abcdef file 1 {s}\n", .{too_long});
        try testing.expectError(error.Malformed, parsePlayed(line));
    }
    const at_cap: Played = .{ .library = library, .play = play, .what = .{ .file = .{ .version = 1, .path = path[0..op.path_bytes] } } };
    try testing.expectEqual(at_cap.what.file.path.len, (try parsePlayed(try writePlayed(&long, at_cap))).what.file.path.len);
    const fits: Played = .{ .library = library, .play = play, .what = .{ .file = .{ .version = 4294967295, .path = "a.wav" } } };
    try testing.expectError(error.NoSpaceLeft, writePlayed(out[0 .. playedBytes(fits) - 1], fits));
    try testing.expectEqual(playedBytes(fits), (try writePlayed(out[0..playedBytes(fits)], fits)).len);
    const track: Played = .{ .library = library, .play = play, .what = .{ .track = .from(3) } };
    try testing.expectError(error.NoSpaceLeft, writePlayed(out[0 .. playedBytes(track) - 1], track));
    try testing.expectEqual(playedBytes(track), (try writePlayed(out[0..playedBytes(track)], track)).len);
}
