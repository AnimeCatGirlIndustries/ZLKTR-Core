//! The fold from text to a key.
//! docs/spec/sort-key.md, The fold, in order.
//!
//! Every function here takes no memory: a key is written into the caller's buffer, and the
//! work is a constant amount a code point of the text (each is read at most a few times:
//! once to judge a leading article, once ahead of a run of digits, once to write it).
const std = @import("std");
const constants = @import("../constants.zig");
const table = @import("table.zig");

pub const max_bytes = constants.sort_key.max_bytes;

/// The key of the empty text, and of a text of nothing but spaces: after every other.
pub const empty_key = 0xFF;

/// The articles dropped from the front of a text: none, or English "the".
pub const Articles = enum { none, english };

/// The key of a text: at most `max_bytes` bytes, written into `out` and returned as a slice
/// of it, valid while `out` is. Invalid UTF-8 is refused, wherever it lies in the text.
pub fn key(text: []const u8, articles: Articles, out: *[max_bytes]u8) error{InvalidUtf8}![]u8 {
    return out[0..try fold(text, articles, out)];
}

// --- The steps ---------------------------------------------------------------------------

/// Step 2 over valid UTF-8: each code point folded, a kana joined to its voiced mark and
/// Hangul jamo to their syllable, a pair given as two letters. A view of the text.
const Folded = struct {
    text: []const u8,
    at: usize = 0,
    /// the second letter of a pair, still to be given
    second: ?u21 = null,

    fn raw(self: *Folded) ?table.Unit {
        if (self.at == self.text.len) return null;
        const n = std.unicode.utf8ByteSequenceLength(self.text[self.at]) catch unreachable;
        const cp = std.unicode.utf8Decode(self.text[self.at..][0..n]) catch unreachable;
        self.at += n;
        return table.unit(cp);
    }

    fn next(self: *Folded) ?table.Unit {
        if (self.second) |c| {
            self.second = null;
            return .{ .cp = c, .kind = .letter };
        }
        var u = self.raw() orelse return null;
        while (table.mayJoin(u)) {
            const before = self.at;
            const v = self.raw() orelse break;
            u = table.join(u, v) orelse {
                self.at = before;
                break;
            };
        }
        switch (u.kind) {
            .pair => {
                self.second = u.second();
                return .{ .cp = u.first(), .kind = .letter };
            },
            .voice => return .{ .cp = u.cp, .kind = .letter },
            else => return u,
        }
    }
};

/// Steps 2 to 4: leading punctuation and spaces dropped; apostrophes and periods dropped;
/// a separator a space; a run of spaces one; a trailing space dropped. So a space is given
/// only where more text follows it.
const Clean = struct {
    folded: Folded,
    started: bool = false,
    space: bool = false,
    /// the code point to give after the space just given
    held: ?u21 = null,

    fn next(self: *Clean) ?u21 {
        if (self.held) |c| {
            self.held = null;
            return c;
        }
        while (self.folded.next()) |u| switch (u.kind) {
            .drop => {},
            .space, .separator => self.space = self.started,
            .punct, .letter => {
                if (u.kind == .punct and !self.started) continue;
                self.started = true;
                if (self.space) {
                    self.space = false;
                    self.held = u.cp;
                    return ' ';
                }
                return u.cp;
            },
            .voice, .pair => unreachable,
        };
        return null;
    }
};

/// Step 5: how many code points of the cleaned text a leading article and its space are,
/// or 0. Only the first word can be an article, and only where a space follows it.
fn articleLength(clean: Clean, articles: Articles) usize {
    const the = "the ";
    if (articles == .none) return 0;
    var probe = clean;
    for (the) |c| if (probe.next() != c) return 0;
    return the.len;
}

/// Writes into the key, refusing what does not fit whole: step 8's cut.
const Writer = struct {
    out: *[max_bytes]u8,
    len: usize = 0,
    cut: bool = false,

    fn put(self: *Writer, cp: u21) bool {
        if (self.cut) return false;
        var utf8: [4]u8 = undefined;
        const n = std.unicode.utf8Encode(cp, &utf8) catch unreachable;
        if (self.len + n > max_bytes) {
            self.cut = true;
            return false;
        }
        @memcpy(self.out[self.len..][0..n], utf8[0..n]);
        self.len += n;
        return true;
    }
};

fn isDigit(cp: u21) bool {
    return cp >= '0' and cp <= '9';
}

/// Every step, in order, into `out`: how many bytes the key is.
fn fold(text: []const u8, articles: Articles, out: *[max_bytes]u8) error{InvalidUtf8}!usize {
    if (!std.unicode.utf8ValidateSlice(text)) return error.InvalidUtf8;
    // step 1
    if (text.len == 0) {
        out[0] = empty_key;
        return 1;
    }
    var clean: Clean = .{ .folded = .{ .text = text } };
    // step 7: a text that folds to nothing
    var probe = clean;
    if (probe.next() == null) {
        var folded: Folded = .{ .text = text };
        while (folded.next()) |u| {
            if (u.kind != .space) return ownBytes(text, out);
        }
        out[0] = empty_key;
        return 1;
    }
    // step 5
    for (0..articleLength(clean, articles)) |_| _ = clean.next();
    // steps 6 and 8
    var w: Writer = .{ .out = out };
    var pending = clean.next();
    while (pending) |cp| {
        if (!isDigit(cp)) {
            if (!w.put(cp)) break;
            pending = clean.next();
            continue;
        }
        // the run's significant digits, counted ahead to nine and one more
        var ahead = clean;
        var significant: u8 = if (cp != '0') 1 else 0;
        while (significant < 10) {
            const d = ahead.next() orelse break;
            if (!isDigit(d)) break;
            if (significant > 0 or d != '0') significant += 1;
        }
        const length: u8 = @max(1, @min(significant, 9));
        if (!w.put('0' + @as(u21, length))) break;
        var any = false;
        var d = cp;
        while (true) {
            if (d != '0' or any) {
                any = true;
                if (!w.put(d)) break;
            }
            pending = clean.next();
            d = pending orelse break;
            if (!isDigit(d)) break;
        }
        if (!any) _ = w.put('0');
        if (w.cut) break;
    }
    return w.len;
}

/// Step 7's other case: the text itself, cut at a code point's boundary.
fn ownBytes(text: []const u8, out: *[max_bytes]u8) usize {
    var n: usize = 0;
    while (n < text.len) {
        const len = std.unicode.utf8ByteSequenceLength(text[n]) catch unreachable;
        if (n + len > max_bytes) break;
        n += len;
    }
    @memcpy(out[0..n], text[0..n]);
    return n;
}

// --- Tests -------------------------------------------------------------------------------

const vectors = @embedFile("../testdata/sortkey.txt");

fn hex(buf: []u8, field: []const u8) []u8 {
    if (std.mem.eql(u8, field, "-")) return buf[0..0];
    return std.fmt.hexToBytes(buf, field) catch unreachable;
}

test "every vector: a text's key" {
    var keys: u32 = 0;
    var lines = std.mem.tokenizeScalar(u8, vectors, '\n');
    while (lines.next()) |line| {
        if (line[0] == '#') continue;
        var fields = std.mem.tokenizeScalar(u8, line, ' ');
        const what = fields.next().?;
        var text_buf: [512]u8 = undefined;
        var out: [max_bytes]u8 = undefined;
        const articles = std.meta.stringToEnum(Articles, what).?;
        const name = fields.next().?;
        const text = hex(&text_buf, fields.next().?);
        var want_buf: [max_bytes]u8 = undefined;
        const want = hex(&want_buf, fields.next().?);
        const got = try key(text, articles, &out);
        std.testing.expectEqualSlices(u8, want, got) catch |err| {
            std.debug.print("vector {s}\n", .{name});
            return err;
        };
        keys += 1;
    }
    try std.testing.expect(keys >= 80);
}

test "keys in byte order: spaces, digits as numbers, Latin, other scripts, the empty text last" {
    const titles = [_][]const u8{ "2 Unlimited", "10cc", "808 State", "Abba", "Track 2", "Track 10", "Zoë", "Ελλάδα", "Ёлка", "あ", "日本", "" };
    var previous: [max_bytes]u8 = undefined;
    var previous_len: usize = 0;
    for (titles, 0..) |title, i| {
        var out: [max_bytes]u8 = undefined;
        const k = try key(title, .english, &out);
        if (i > 0) try std.testing.expectEqual(.lt, std.mem.order(u8, previous[0..previous_len], k));
        @memcpy(previous[0..k.len], k);
        previous_len = k.len;
    }
}

test "invalid UTF-8 is refused by name, wherever it lies" {
    var out: [max_bytes]u8 = undefined;
    const bad = [_][]const u8{ "\xff", "a\x80", "\xc0\x80", "\xed\xa0\x80", "\xe3\x81", "\xf4\x90\x80\x80", &(@as([100]u8, @splat('a')) ++ "\xff".*) };
    for (bad) |text| {
        try std.testing.expectError(error.InvalidUtf8, key(text, .english, &out));
    }
}
