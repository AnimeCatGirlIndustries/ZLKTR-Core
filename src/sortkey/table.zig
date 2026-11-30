//! Step 2 of the fold: what one code point becomes, read from tables built at compile time
//! from Unicode's own data (`unicode.txt`, made by tools/sortkey_unicode.py) by the rules
//! below. docs/spec/sort-key.md, The tables.
//!
//! Everything here is static memory, valid for the program's life. A lookup is two indexed
//! reads; a join one more.
const std = @import("std");
const constants = @import("../constants.zig");

/// What a folded code point is to the steps after this one.
pub const Kind = enum(u3) {
    /// a letter, digit, symbol or anything else that is kept as it is
    letter,
    /// gone: a combining mark, an apostrophe, a period
    drop,
    /// a space of any width, a tab or a line's end
    space,
    /// a hyphen, a dash of any length, a slash: a space inside a text, but not a space to
    /// the rule that a text of nothing but spaces is the empty text
    separator,
    /// punctuation, dropped at the front of a text and kept inside it
    punct,
    /// a voiced or semi-voiced mark, joined to the kana before it where it can be
    voice,
    /// two ASCII letters, `cp` holding the first in its low seven bits and the second above
    pair,
};

/// A code point as step 2 leaves it. A value.
pub const Unit = packed struct(u32) {
    cp: u21,
    kind: Kind,
    _: u8 = 0,

    pub fn first(self: Unit) u21 {
        return self.cp & 0x7F;
    }
    pub fn second(self: Unit) u21 {
        return self.cp >> 7;
    }
};

/// One code point, folded: constant work.
pub fn unit(cp: u21) Unit {
    if (cp > 0xFFFF) return .{ .cp = cp, .kind = .letter };
    const slot = tables.page_slot[cp >> 8];
    if (slot == no_page) return .{ .cp = cp, .kind = .letter };
    return tables.pages[slot][cp & 0xFF];
}

/// Whether a unit may become another with the one after it: a kana with a voiced mark, or
/// conjoining Hangul jamo.
pub fn mayJoin(u: Unit) bool {
    return u.kind == .letter and ((u.cp >= kana_first and u.cp <= kana_last) or
        (u.cp >= hangul_l and u.cp < hangul_l + hangul_l_count) or
        (u.cp >= hangul_s and u.cp < hangul_s + hangul_s_count and (u.cp - hangul_s) % hangul_t_count == 0));
}

/// A unit and the one after it as one, or null. A kana and a following voiced mark become
/// the voiced kana, folded; Hangul's leading and vowel jamo become a syllable, and that
/// syllable with a trailing jamo another, by Unicode's arithmetic.
pub fn join(u: Unit, v: Unit) ?Unit {
    if (u.kind != .letter) return null;
    if (v.kind == .voice and u.cp >= kana_first and u.cp <= kana_last) {
        const mark: usize = if (v.cp == voiced) 0 else 1;
        const joined = tables.kana_joined[u.cp - kana_first][mark];
        return if (joined == 0) null else .{ .cp = joined, .kind = .letter };
    }
    if (u.cp >= hangul_l and u.cp < hangul_l + hangul_l_count and
        v.cp >= hangul_v and v.cp < hangul_v + hangul_v_count)
    {
        const lv = (u.cp - hangul_l) * hangul_v_count + (v.cp - hangul_v);
        return .{ .cp = hangul_s + lv * hangul_t_count, .kind = .letter };
    }
    if (u.cp >= hangul_s and u.cp < hangul_s + hangul_s_count and (u.cp - hangul_s) % hangul_t_count == 0 and
        v.cp > hangul_t and v.cp < hangul_t + hangul_t_count)
    {
        return .{ .cp = u.cp + (v.cp - hangul_t), .kind = .letter };
    }
    return null;
}

/// The bytes of every table here: under `constants.sort_key.max_table_bytes`, asserted.
pub const bytes = @sizeOf(Tables);

comptime {
    if (bytes > constants.sort_key.max_table_bytes) @compileError("the sort key's tables are over their bound");
}

// --- The rules, as data ------------------------------------------------------------------

/// The pages (a code point's top byte) with a table: ASCII and Latin-1; Latin Extended-A
/// and B and the modifier letters; combining marks and Greek; Cyrillic; Latin Extended
/// Additional; general punctuation; kana; the full-width and half-width forms.
const tabulated = [_]u8{ 0x00, 0x01, 0x02, 0x03, 0x04, 0x1E, 0x20, 0x30, 0xFF };
const no_page = 0xFF;

/// Code points that fold to a fixed text, beyond what decomposition and lower case give.
/// A capital reaches its small letter's entry through its lower case.
const special = [_]struct { cp: u21, to: []const u21 }{
    .{ .cp = 0x00DF, .to = &.{ 's', 's' } }, // ß
    .{ .cp = 0x00E6, .to = &.{ 'a', 'e' } }, // æ
    .{ .cp = 0x0153, .to = &.{ 'o', 'e' } }, // œ
    .{ .cp = 0x00F8, .to = &.{'o'} }, // ø
    .{ .cp = 0x0142, .to = &.{'l'} }, // ł
    .{ .cp = 0x0111, .to = &.{'d'} }, // đ
    .{ .cp = 0x0131, .to = &.{'i'} }, // ı, without a locale
    .{ .cp = 0x03C2, .to = &.{0x03C3} }, // final ς = σ
    .{ .cp = 0x0451, .to = &.{0x0435} }, // ё = е
};

/// Dropped wherever they are: an apostrophe of any shape and a period.
const dropped = [_]u21{ 0x0027, 0x0060, 0x00B4, 0x02BC, 0x2018, 0x2019, 0x201B, 0x2032, 0x2035, 0x002E, 0x2024, 0x2026 };
/// A space inside a text: a hyphen, a dash of any length, a slash.
const separators = [_]u21{ 0x002D, 0x2010, 0x2011, 0x2012, 0x2013, 0x2014, 0x2015, 0x002F, 0x2044 };

const combining_first = 0x0300;
const combining_last = 0x036F;
const voiced = 0x3099;
const semi_voiced = 0x309A;
const kana_first = 0x3041;
const kana_last = 0x309F;
const hangul_l = 0x1100;
const hangul_l_count = 19;
const hangul_v = 0x1161;
const hangul_v_count = 21;
const hangul_t = 0x11A7;
const hangul_t_count = 28;
const hangul_s = 0xAC00;
const hangul_s_count = hangul_l_count * hangul_v_count * hangul_t_count;

/// Latin and Greek: decomposed, lower case, combining marks dropped.
fn decomposes(cp: u21) bool {
    return (cp >= 'A' and cp <= 'Z') or (cp >= 0x00C0 and cp <= 0x024F) or
        (cp >= 0x1E00 and cp <= 0x1EFF) or (cp >= 0x0370 and cp <= 0x03FF);
}
/// Cyrillic: lower case only, so й stays й.
fn cyrillic(cp: u21) bool {
    return cp >= 0x0400 and cp <= 0x04FF;
}
/// Full-width ASCII, and half-width katakana and CJK punctuation: their wide or narrow form.
fn widthForm(cp: u21) bool {
    return (cp >= 0xFF01 and cp <= 0xFF5E) or (cp >= 0xFF61 and cp <= 0xFF9F);
}
/// Katakana with a hiragana: an offset.
fn katakana(cp: u21) bool {
    return (cp >= 0x30A1 and cp <= 0x30F6) or (cp >= 0x30FD and cp <= 0x30FE);
}
const katakana_offset = 0x60;

// --- The tables, built at compile time ---------------------------------------------------

const Info = struct {
    category: [2]u8 = "Cn".*,
    decomposition: [2]u21 = .{ 0, 0 },
    decomposition_len: u2 = 0,
    /// a <wide> or <narrow> form, not a canonical decomposition
    width: bool = false,
    lower: u21 = 0,
};

const Seq = struct {
    cps: [4]u21 = undefined,
    len: usize = 0,

    fn one(cp: u21) Seq {
        var s: Seq = .{};
        s.cps[0] = cp;
        s.len = 1;
        return s;
    }
    fn append(self: *Seq, other: Seq) void {
        for (other.cps[0..other.len]) |cp| {
            self.cps[self.len] = cp;
            self.len += 1;
        }
    }
};

const tables = build();

fn slotOf(page: u8) ?usize {
    return std.mem.indexOfScalar(u8, &tabulated, page);
}

fn readInfo() [tabulated.len][256]Info {
    @setEvalBranchQuota(20_000_000);
    var info: [tabulated.len][256]Info = @splat(@splat(.{}));
    var lines = std.mem.tokenizeScalar(u8, @embedFile("unicode.txt"), '\n');
    while (lines.next()) |line| {
        if (line[0] == '#') continue;
        var fields = std.mem.tokenizeScalar(u8, line, ' ');
        const cp = std.fmt.parseInt(u21, fields.next().?, 16) catch unreachable;
        const slot = slotOf(@intCast(cp >> 8)).?;
        const i = &info[slot][cp & 0xFF];
        i.category = fields.next().?[0..2].*;
        var decomposition = fields.next().?;
        if (!std.mem.eql(u8, decomposition, "-")) {
            if (decomposition[0] == '<') {
                i.width = true;
                decomposition = decomposition[std.mem.indexOfScalar(u8, decomposition, '>').? + 1 ..];
            }
            var parts = std.mem.tokenizeScalar(u8, decomposition, '+');
            while (parts.next()) |part| {
                i.decomposition[i.decomposition_len] = std.fmt.parseInt(u21, part, 16) catch unreachable;
                i.decomposition_len += 1;
            }
        }
        const lower = fields.next().?;
        i.lower = if (std.mem.eql(u8, lower, "-")) cp else std.fmt.parseInt(u21, lower, 16) catch unreachable;
    }
    // a code point not in the file has no decomposition and is its own lower case
    for (tabulated, 0..) |page, slot| {
        for (&info[slot], 0..) |*i, low| {
            if (i.lower == 0) i.lower = (@as(u21, page) << 8) | @as(u21, @intCast(low));
        }
    }
    return info;
}

fn infoOf(info: *const [tabulated.len][256]Info, cp: u21) ?Info {
    if (cp > 0xFFFF) return null;
    const slot = slotOf(@intCast(cp >> 8)) orelse return null;
    return info[slot][cp & 0xFF];
}

/// Step 2's rules for one code point: what it becomes, before its kind is judged.
fn fold(info: *const [tabulated.len][256]Info, cp: u21) Seq {
    if (cp >= combining_first and cp <= combining_last) return .{};
    for (special) |s| if (s.cp == cp) {
        var seq: Seq = .{};
        for (s.to) |c| seq.append(Seq.one(c));
        return seq;
    };
    const i = infoOf(info, cp) orelse return Seq.one(cp);
    if (decomposes(cp)) {
        if (i.decomposition_len > 0 and !i.width) {
            var seq: Seq = .{};
            for (i.decomposition[0..i.decomposition_len]) |part| seq.append(fold(info, part));
            return seq;
        }
        return if (i.lower != cp) fold(info, i.lower) else Seq.one(cp);
    }
    if (cyrillic(cp)) return if (i.lower != cp) fold(info, i.lower) else Seq.one(cp);
    if (widthForm(cp)) return fold(info, i.decomposition[0]);
    if (katakana(cp)) return Seq.one(cp - katakana_offset);
    return Seq.one(cp);
}

/// What the folded text is to the steps after this one.
fn kindOf(info: *const [tabulated.len][256]Info, seq: Seq) Unit {
    if (seq.len == 0) return .{ .cp = 0, .kind = .drop };
    if (seq.len == 2) {
        std.debug.assert(seq.cps[0] < 0x80 and seq.cps[1] < 0x80);
        return .{ .cp = seq.cps[0] | (seq.cps[1] << 7), .kind = .pair };
    }
    std.debug.assert(seq.len == 1);
    const cp = seq.cps[0];
    if (std.mem.indexOfScalar(u21, &dropped, cp) != null) return .{ .cp = cp, .kind = .drop };
    if (std.mem.indexOfScalar(u21, &separators, cp) != null) return .{ .cp = cp, .kind = .separator };
    if (cp == voiced or cp == semi_voiced) return .{ .cp = cp, .kind = .voice };
    const category = if (infoOf(info, cp)) |i| i.category else "Cn".*;
    if ((cp >= 0x09 and cp <= 0x0D) or category[0] == 'Z') return .{ .cp = cp, .kind = .space };
    if (category[0] == 'P') return .{ .cp = cp, .kind = .punct };
    return .{ .cp = cp, .kind = .letter };
}

const Tables = struct {
    page_slot: [256]u8,
    pages: [tabulated.len][256]Unit,
    /// A kana from U+3041 and a voiced (0) or semi-voiced (1) mark, as one code point, folded;
    /// 0 where they do not join.
    kana_joined: [kana_last - kana_first + 1][2]u16,
};

fn build() Tables {
    @setEvalBranchQuota(20_000_000);
    const info = readInfo();
    var out: Tables = undefined;
    out.page_slot = @splat(no_page);
    for (tabulated, 0..) |page, slot| {
        out.page_slot[page] = @intCast(slot);
        for (&out.pages[slot], 0..) |*u, low| {
            u.* = kindOf(&info, fold(&info, (@as(u21, page) << 8) | @as(u21, @intCast(low))));
        }
    }
    // the voiced kana are those whose canonical decomposition is a kana and a mark
    out.kana_joined = @splat(.{ 0, 0 });
    for (tabulated, 0..) |page, slot| {
        for (info[slot], 0..) |i, low| {
            if (i.decomposition_len != 2 or i.width) continue;
            const mark = i.decomposition[1];
            if (mark != voiced and mark != semi_voiced) continue;
            const base = fold(&info, i.decomposition[0]);
            const joined = fold(&info, (@as(u21, page) << 8) | @as(u21, @intCast(low)));
            std.debug.assert(base.len == 1 and joined.len == 1);
            std.debug.assert(base.cps[0] >= kana_first and base.cps[0] <= kana_last);
            const entry = &out.kana_joined[base.cps[0] - kana_first][if (mark == voiced) 0 else 1];
            std.debug.assert(entry.* == 0 or entry.* == joined.cps[0]);
            entry.* = @intCast(joined.cps[0]);
        }
    }
    return out;
}

test "a folded code point folds to itself" {
    for (tabulated) |page| {
        for (0..256) |low| {
            const u = unit(@intCast((@as(u21, page) << 8) | low));
            switch (u.kind) {
                .letter, .punct, .space, .separator, .voice => try std.testing.expectEqual(u, unit(u.cp)),
                .pair => {
                    try std.testing.expectEqual(Kind.letter, unit(u.first()).kind);
                    try std.testing.expectEqual(u.first(), unit(u.first()).cp);
                    try std.testing.expectEqual(u.second(), unit(u.second()).cp);
                },
                .drop => {},
            }
        }
    }
}

test "the tables are within their bound" {
    try std.testing.expect(bytes <= constants.sort_key.max_table_bytes);
}
