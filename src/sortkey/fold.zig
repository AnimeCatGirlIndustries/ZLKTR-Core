//! The fold from text to a key, and from typed text to the ranges of keys it finds.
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

/// The articles a library drops from the front of a text, as its `meta` holds them: words
/// separated by spaces, each folded as a text is. A value of fixed size (about 290 bytes),
/// holding its own bytes; copied freely, best passed by pointer.
pub const Articles = struct {
    bytes: [constants.sort_key.max_articles_bytes]u8 = undefined,
    ends: [constants.sort_key.max_articles]u16 = undefined,
    count: u8 = 0,

    /// No article is dropped.
    pub const none: Articles = .{};
    /// The list where the DJ has set none: English "the".
    pub const english: Articles = parse("the") catch unreachable;

    /// The list from the library's `meta` text. Refused as `UnknownFold` (the refusal
    /// `unknown_fold`) over `max_articles` words or `max_articles_bytes` bytes.
    pub fn parse(text: []const u8) error{ InvalidUtf8, UnknownFold }!Articles {
        if (text.len > constants.sort_key.max_articles_bytes) return error.UnknownFold;
        if (!std.unicode.utf8ValidateSlice(text)) return error.InvalidUtf8;
        var out: Articles = .{};
        var len: usize = 0;
        var clean: Clean = .{ .folded = .{ .text = text } };
        var in_word = false;
        while (clean.next()) |cp| {
            if (cp == ' ') {
                out.count += 1;
                in_word = false;
                continue;
            }
            if (!in_word and out.count == out.ends.len) return error.UnknownFold;
            in_word = true;
            var utf8: [4]u8 = undefined;
            const n = std.unicode.utf8Encode(cp, &utf8) catch unreachable;
            if (len + n > out.bytes.len) return error.UnknownFold;
            @memcpy(out.bytes[len..][0..n], utf8[0..n]);
            len += n;
            out.ends[out.count] = @intCast(len);
        }
        if (in_word) out.count += 1;
        return out;
    }

    /// An article's folded bytes, borrowed from `self`.
    pub fn get(self: *const Articles, i: usize) []const u8 {
        const start = if (i == 0) 0 else self.ends[i - 1];
        return self.bytes[start..self.ends[i]];
    }
};

/// The key of a text: at most `max_bytes` bytes, written into `out` and returned as a slice
/// of it, valid while `out` is. Invalid UTF-8 is refused, wherever it lies in the text.
pub fn key(text: []const u8, articles: *const Articles, out: *[max_bytes]u8) error{InvalidUtf8}![]u8 {
    const f = try fold(text, articles, out);
    return out[0..f.len];
}

/// A first key and the first key past it. `past` is null where nothing is past it.
pub const Range = struct { first: []const u8, past: ?[]const u8 };

/// What a typed prefix finds: at most `max_prefix_ranges` ranges of keys, disjoint, in the
/// order of their length byte. A view of the key written into `prefix`'s `out`, valid while
/// that buffer is unchanged; each range is written into buffers the caller hands over.
pub const Ranges = struct {
    key: []const u8,
    /// how many ranges
    count: u8,
    /// where the typed text ends in digits: the place of their length byte, and its value
    /// in the first range
    length_at: ?u8 = null,
    first_length: u8 = 0,

    /// Range `i`, its keys written into `first` and `past`, which it borrows.
    pub fn get(self: Ranges, i: usize, first: *[max_bytes]u8, past: *[max_bytes]u8) Range {
        std.debug.assert(i < self.count);
        const n = self.key.len;
        @memcpy(first[0..n], self.key);
        if (self.length_at) |at| first[at] = self.first_length + @as(u8, @intCast(i));
        @memcpy(past[0..n], first[0..n]);
        return .{ .first = first[0..n], .past = successor(past[0..n]) };
    }
};

/// The ranges of keys a typed text finds: the typed text folded as a title is, then, where
/// it ends in d digits, one range for each length of number from d to nine.
pub fn prefix(typed: []const u8, articles: *const Articles, out: *[max_bytes]u8) error{InvalidUtf8}!Ranges {
    const f = try fold(typed, articles, out);
    const k = out[0..f.len];
    if (f.cut or f.len == max_bytes) return .{ .key = k, .count = 1 };
    const at = f.run_at orelse return .{ .key = k, .count = 1 };
    return .{
        .key = k,
        .count = @intCast(10 - f.run_digits),
        .length_at = at,
        .first_length = '0' + f.run_digits,
    };
}

/// The first byte string after every one that begins with `bytes`, made in place: trailing
/// FF bytes carried past, the last other byte one more. Null where every byte is FF.
fn successor(bytes: []u8) ?[]u8 {
    var n = bytes.len;
    while (n > 0 and bytes[n - 1] == 0xFF) n -= 1;
    if (n == 0) return null;
    bytes[n - 1] += 1;
    return bytes[0..n];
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
fn articleLength(clean: Clean, articles: *const Articles) usize {
    if (articles.count == 0) return 0;
    var probe = clean;
    var live: u32 = (@as(u32, 1) << @intCast(articles.count)) - 1;
    var at: usize = 0;
    var cps: usize = 0;
    while (probe.next()) |cp| {
        if (cp == ' ') {
            for (0..articles.count) |i| {
                if (live & (@as(u32, 1) << @intCast(i)) != 0 and articles.get(i).len == at) return cps + 1;
            }
            return 0;
        }
        var utf8: [4]u8 = undefined;
        const n = std.unicode.utf8Encode(cp, &utf8) catch unreachable;
        for (0..articles.count) |i| {
            const word = articles.get(i);
            if (at + n > word.len or !std.mem.eql(u8, word[at..][0..n], utf8[0..n])) live &= ~(@as(u32, 1) << @intCast(i));
        }
        if (live == 0) return 0;
        at += n;
        cps += 1;
    }
    return 0;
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

const Folding = struct {
    len: usize,
    cut: bool = false,
    /// where the key ends in a run of digits, written whole: its length byte's place
    run_at: ?u8 = null,
    /// that run's length byte less '0'
    run_digits: u8 = 0,
};

fn isDigit(cp: u21) bool {
    return cp >= '0' and cp <= '9';
}

/// Every step, in order, into `out`.
fn fold(text: []const u8, articles: *const Articles, out: *[max_bytes]u8) error{InvalidUtf8}!Folding {
    if (!std.unicode.utf8ValidateSlice(text)) return error.InvalidUtf8;
    // step 1
    if (text.len == 0) {
        out[0] = empty_key;
        return .{ .len = 1 };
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
        return .{ .len = 1 };
    }
    // step 5
    for (0..articleLength(clean, articles)) |_| _ = clean.next();
    // steps 6 and 8
    var w: Writer = .{ .out = out };
    var result: Folding = .{ .len = 0 };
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
        const at = w.len;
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
        if (pending == null) {
            result.run_at = @intCast(at);
            result.run_digits = length;
        }
    }
    result.len = w.len;
    result.cut = w.cut;
    return result;
}

/// Step 7's other case: the text itself, cut at a code point's boundary.
fn ownBytes(text: []const u8, out: *[max_bytes]u8) Folding {
    var n: usize = 0;
    while (n < text.len) {
        const len = std.unicode.utf8ByteSequenceLength(text[n]) catch unreachable;
        if (n + len > max_bytes) break;
        n += len;
    }
    @memcpy(out[0..n], text[0..n]);
    return .{ .len = n, .cut = n < text.len };
}

// --- Tests -------------------------------------------------------------------------------

const vectors = @embedFile("../testdata/sortkey.txt");

fn hex(buf: []u8, field: []const u8) []u8 {
    if (std.mem.eql(u8, field, "-")) return buf[0..0];
    return std.fmt.hexToBytes(buf, field) catch unreachable;
}

test "every vector: a text's key, and a typed text's ranges" {
    var articles = Articles.english;
    var keys: u32 = 0;
    var prefixes: u32 = 0;
    var lines = std.mem.tokenizeScalar(u8, vectors, '\n');
    while (lines.next()) |line| {
        if (line[0] == '#') continue;
        var fields = std.mem.tokenizeScalar(u8, line, ' ');
        const what = fields.next().?;
        var text_buf: [512]u8 = undefined;
        var out: [max_bytes]u8 = undefined;
        if (std.mem.eql(u8, what, "articles")) {
            articles = try Articles.parse(hex(&text_buf, fields.next().?));
        } else if (std.mem.eql(u8, what, "key")) {
            const name = fields.next().?;
            const text = hex(&text_buf, fields.next().?);
            var want_buf: [max_bytes]u8 = undefined;
            const want = hex(&want_buf, fields.next().?);
            const got = try key(text, &articles, &out);
            std.testing.expectEqualSlices(u8, want, got) catch |err| {
                std.debug.print("vector {s}\n", .{name});
                return err;
            };
            keys += 1;
        } else if (std.mem.eql(u8, what, "prefix")) {
            const name = fields.next().?;
            const typed = hex(&text_buf, fields.next().?);
            const ranges = try prefix(typed, &articles, &out);
            var i: usize = 0;
            while (fields.next()) |field| : (i += 1) {
                const colon = std.mem.indexOfScalar(u8, field, ':').?;
                var first_buf: [max_bytes]u8 = undefined;
                var past_buf: [max_bytes]u8 = undefined;
                var a: [max_bytes]u8 = undefined;
                var b: [max_bytes]u8 = undefined;
                const r = ranges.get(i, &first_buf, &past_buf);
                errdefer std.debug.print("vector {s}, range {d}\n", .{ name, i });
                try std.testing.expectEqualSlices(u8, hex(&a, field[0..colon]), r.first);
                if (std.mem.eql(u8, field[colon + 1 ..], "-")) {
                    try std.testing.expectEqual(null, r.past);
                } else {
                    try std.testing.expectEqualSlices(u8, hex(&b, field[colon + 1 ..]), r.past.?);
                }
            }
            try std.testing.expectEqual(i, ranges.count);
            prefixes += 1;
        } else unreachable;
    }
    try std.testing.expect(keys >= 80);
    try std.testing.expect(prefixes >= 10);
}

test "keys in byte order: spaces, digits as numbers, Latin, other scripts, the empty text last" {
    const titles = [_][]const u8{ "2 Unlimited", "10cc", "808 State", "Abba", "Track 2", "Track 10", "Zoë", "Ελλάδα", "Ёлка", "あ", "日本", "" };
    var previous: [max_bytes]u8 = undefined;
    var previous_len: usize = 0;
    for (titles, 0..) |title, i| {
        var out: [max_bytes]u8 = undefined;
        const k = try key(title, &Articles.english, &out);
        if (i > 0) try std.testing.expectEqual(.lt, std.mem.order(u8, previous[0..previous_len], k));
        @memcpy(previous[0..k.len], k);
        previous_len = k.len;
    }
}

test "a typed 80 finds 808 State; a typed prefix is nine ranges at most, disjoint and in order" {
    var title: [max_bytes]u8 = undefined;
    const state = try key("808 State", &Articles.english, &title);
    var out: [max_bytes]u8 = undefined;
    const ranges = try prefix("80", &Articles.english, &out);
    try std.testing.expectEqual(@as(u8, 8), ranges.count);
    var found = false;
    for (0..ranges.count) |i| {
        var first: [max_bytes]u8 = undefined;
        var past: [max_bytes]u8 = undefined;
        const r = ranges.get(i, &first, &past);
        if (std.mem.order(u8, r.first, state) != .gt and std.mem.order(u8, state, r.past.?) == .lt) found = true;
    }
    try std.testing.expect(found);

    for ([_][]const u8{ "8", "Track 1", "0", "the be", "x", "007", "1234567890" }) |typed| {
        const rs = try prefix(typed, &Articles.english, &out);
        try std.testing.expect(rs.count >= 1 and rs.count <= constants.sort_key.max_prefix_ranges);
        var last_past: [max_bytes]u8 = undefined;
        var last_past_len: usize = 0;
        for (0..rs.count) |i| {
            var first: [max_bytes]u8 = undefined;
            var past: [max_bytes]u8 = undefined;
            const r = rs.get(i, &first, &past);
            try std.testing.expectEqual(.lt, std.mem.order(u8, r.first, r.past.?));
            if (i > 0) try std.testing.expect(std.mem.order(u8, last_past[0..last_past_len], r.first) != .gt);
            @memcpy(last_past[0..r.past.?.len], r.past.?);
            last_past_len = r.past.?.len;
        }
    }
    try std.testing.expectEqual(@as(u8, 9), (try prefix("8", &Articles.english, &out)).count);
}

test "invalid UTF-8 is refused by name, wherever it lies" {
    var out: [max_bytes]u8 = undefined;
    const bad = [_][]const u8{ "\xff", "a\x80", "\xc0\x80", "\xed\xa0\x80", "\xe3\x81", "\xf4\x90\x80\x80", &(@as([100]u8, @splat('a')) ++ "\xff".*) };
    for (bad) |text| {
        try std.testing.expectError(error.InvalidUtf8, key(text, &Articles.english, &out));
        try std.testing.expectError(error.InvalidUtf8, prefix(text, &Articles.english, &out));
    }
    try std.testing.expectError(error.InvalidUtf8, Articles.parse("th\xffe"));
}

test "a list of articles over its caps is refused as an unknown fold" {
    try std.testing.expectError(error.UnknownFold, Articles.parse("a b c d e f g h i j k l m n o p q"));
    try std.testing.expectEqual(@as(u8, 16), (try Articles.parse("a b c d e f g h i j k l m n o p")).count);
    try std.testing.expectError(error.UnknownFold, Articles.parse(&@as([257]u8, @splat('x'))));
    const list = try Articles.parse("  The, DIE  l'  ");
    try std.testing.expectEqual(@as(u8, 3), list.count);
    try std.testing.expectEqualStrings("the,", list.get(0));
    try std.testing.expectEqualStrings("die", list.get(1));
    try std.testing.expectEqualStrings("l", list.get(2));
}
