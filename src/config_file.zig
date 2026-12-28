//! A configuration file, `deck.conf` on a drive: the settings a DJ chose, as text they can
//! read and edit. Pure: bytes in, values out, and values back to bytes. The table of
//! settings is the program's and is given as a compile-time parameter; this is only the
//! file's form. docs/spec/config-file.md.
//!
//! One `group.key = value` a line, the setting by its name in the table and the value as
//! the table writes its kind; `#` starts a comment and blank lines are passed over. A
//! setting that is one a deck is given to one deck as `deck1.group.key`, and to every deck
//! without the prefix. A setting the file does not name keeps its value from the base, so
//! a file may set a few. A file with a line that is wrong is refused whole: half a
//! configuration is nobody's choice.
//!
//! `Lines` is the form without a table, for a program whose values are text (the desktop's
//! own file): a line's key, and its value as it stands, any `#` in it.
const std = @import("std");
const drive = @import("constants.zig").drive;

/// The file's name on a drive, and the longest file taken.
pub const name = drive.settings_file;
pub const max_bytes = drive.settings_max_bytes;

pub const Why = enum {
    /// Longer than `max_bytes`.
    too_long,
    /// A line that is neither a comment nor `name = value`.
    not_a_setting,
    unknown_setting,
    /// `deckN.` before a setting there is one of, or a deck the table does not have.
    no_such_deck,
    /// The value is not one the setting takes.
    wrong_value,
    /// The setting was already given, for that deck, on an earlier line.
    given_twice,
    /// A system setting, in a file that may set a user's only.
    system_setting,
};

pub const Result = union(enum) {
    /// How many lines set a value.
    loaded: usize,
    /// The first line that is wrong, counted from 1 (0 when it is the file as a whole).
    refused: struct { line: usize, why: Why },
};

/// Whose file it is: the system's own configuration may set any setting, a drive's a
/// user's only.
pub const Source = enum { system, drive };

/// The file's lines that are neither blank nor a comment, in order. Checks no size: whoever
/// reads the file has its limit.
pub const Lines = struct {
    rest: std.mem.SplitIterator(u8, .scalar),
    /// The line last given, counted from 1.
    number: usize = 0,

    pub const Line = union(enum) {
        /// The line is trimmed of spaces, tabs and carriage returns, each part of spaces and
        /// tabs. The value runs to the line's end, `#` included: whether one begins a comment
        /// there is the reader's (`uncommented`). A key holds none.
        setting: struct { key: []const u8, value: []const u8 },
        /// No `=`, or none before a `#`.
        not_a_setting,
    };

    pub fn init(bytes: []const u8) Lines {
        return .{ .rest = std.mem.splitScalar(u8, bytes, '\n') };
    }

    pub fn next(self: *Lines) ?Line {
        while (self.rest.next()) |raw| {
            self.number += 1;
            const line = std.mem.trim(u8, raw, " \t\r");
            if (line.len == 0 or line[0] == '#') continue;
            const equals = std.mem.indexOfAny(u8, line, "=#") orelse return .not_a_setting;
            if (line[equals] == '#') return .not_a_setting;
            return .{ .setting = .{ .key = std.mem.trim(u8, line[0..equals], " \t"), .value = std.mem.trim(u8, line[equals + 1 ..], " \t") } };
        }
        return null;
    }

    /// A value up to its comment, for a kind whose text holds no `#`.
    pub fn uncommented(value: []const u8) []const u8 {
        return std.mem.trimEnd(u8, value[0 .. std.mem.indexOfScalar(u8, value, '#') orelse value.len], " \t\r");
    }
};

/// The codec over a program's table of settings. `Table` gives:
///
///   decks         how many decks a setting of `.deck` scope has a value for, at most 8
///   rows          the settings, each with `name`, `scope` (`.one` or `.deck`), `class`
///                 (`.user` or `.system`) and `kind`
///   find(name)    the row of a setting by its name, or null
///   parseValue(kind, text) !u32 and formatValue(kind, value, buffer) []const u8
///   max_value_bytes  the longest text formatValue writes for any value of any row; it is
///                 given a buffer that long and never writes past it
///   Values        a struct with `v: [rows.len][decks]u32` and `set(row, ?deck, value)`,
///                 a null deck setting every deck's
pub fn Codec(comptime Table: type) type {
    comptime std.debug.assert(Table.decks >= 1 and Table.decks <= 8);
    comptime std.debug.assert(Table.max_value_bytes >= 1);
    return struct {
        const Values = Table.Values;

        /// Read `bytes` into `out`, which is `base` with the file's values over them. When
        /// the file is refused `out` is `base`.
        pub fn parse(bytes: []const u8, source: Source, base: *const Values, out: *Values) Result {
            out.* = base.*;
            if (bytes.len > max_bytes) return .{ .refused = .{ .line = 0, .why = .too_long } };
            // which values a line has given: a bit a deck, a row
            var given: [Table.rows.len]u8 = @splat(0);
            var set: usize = 0;
            var lines: Lines = .init(bytes);
            while (lines.next()) |line| {
                const why: Why = why: {
                    if (line == .not_a_setting) break :why .not_a_setting;
                    var key = line.setting.key;
                    const text = Lines.uncommented(line.setting.value);
                    // `deckN.` in front names one deck
                    var deck: ?usize = null;
                    if (std.mem.startsWith(u8, key, "deck")) {
                        if (std.mem.indexOfScalar(u8, key, '.')) |dot| {
                            if (std.fmt.parseInt(usize, key[4..dot], 10)) |n| {
                                if (n == 0 or n > Table.decks) break :why .no_such_deck;
                                deck = n - 1;
                                key = key[dot + 1 ..];
                            } else |_| {}
                        }
                    }
                    const row = Table.find(key) orelse break :why .unknown_setting;
                    if (deck != null and Table.rows[row].scope == .one) break :why .no_such_deck;
                    if (source == .drive and Table.rows[row].class == .system) break :why .system_setting;
                    const value = Table.parseValue(Table.rows[row].kind, text) catch break :why .wrong_value;
                    const all: u8 = @intCast((@as(u16, 1) << @intCast(Table.decks)) - 1);
                    const bits: u8 = if (deck) |d| @as(u8, 1) << @intCast(d) else all;
                    if (given[row] & bits != 0) break :why .given_twice;
                    given[row] |= bits;
                    out.set(row, deck, value);
                    set += 1;
                    continue;
                };
                out.* = base.*;
                return .{ .refused = .{ .line = lines.number, .why = why } };
            }
            return .{ .loaded = set };
        }

        /// Write `values` as a drive's file: every user's setting that is not what `base`
        /// (the system's configuration) already gives, a line each, in the table's order, a
        /// setting that differs between decks a line a deck. The bytes written, or null when
        /// `out` is too small.
        pub fn write(values: *const Values, base: *const Values, out: []u8) ?[]const u8 {
            var n: usize = 0;
            var text: [Table.max_value_bytes]u8 = undefined;
            for (Table.rows, 0..) |row, i| {
                if (row.class == .system) continue;
                const alike = for (values.v[i][1..]) |v| {
                    if (v != values.v[i][0]) break false;
                } else true;
                if (row.scope == .one or alike) {
                    if (values.v[i][0] == base.v[i][0]) continue;
                    const line = std.fmt.bufPrint(out[n..], "{s} = {s}\n", .{ row.name, Table.formatValue(row.kind, values.v[i][0], &text) }) catch return null;
                    n += line.len;
                } else for (values.v[i], base.v[i], 1..) |v, from, deck| {
                    if (v == from) continue;
                    const line = std.fmt.bufPrint(out[n..], "deck{d}.{s} = {s}\n", .{ deck, row.name, Table.formatValue(row.kind, v, &text) }) catch return null;
                    n += line.len;
                }
            }
            return out[0..n];
        }
    };
}

// ---- the vectors in testdata/config_file.txt, over the small table below

const testing = std.testing;

/// The table the vectors are written for: two decks, two colours for the machine, a gain a
/// deck, a system setting. A colour is six hexadecimal digits, an integer decimal.
const TestTable = struct {
    pub const decks = 2;
    /// Six hexadecimal digits, or a u32 in decimal.
    pub const max_value_bytes = 10;
    pub const Kind = enum { colour, integer };
    pub const Row = struct { name: []const u8, scope: enum { one, deck }, class: enum { user, system }, kind: Kind, default: u32 };
    pub const rows = [_]Row{
        .{ .name = "palette.background", .scope = .one, .class = .user, .kind = .colour, .default = 0x101010 },
        .{ .name = "palette.label", .scope = .one, .class = .user, .kind = .colour, .default = 0xFFFFFF },
        .{ .name = "deck.gain", .scope = .deck, .class = .user, .kind = .integer, .default = 0 },
        .{ .name = "test.system", .scope = .one, .class = .system, .kind = .integer, .default = 1 },
    };
    pub fn find(key: []const u8) ?usize {
        for (rows, 0..) |r, i| if (std.mem.eql(u8, r.name, key)) return i;
        return null;
    }
    pub fn parseValue(kind: Kind, text: []const u8) error{Wrong}!u32 {
        return switch (kind) {
            .colour => if (text.len != 6) error.Wrong else std.fmt.parseInt(u24, text, 16) catch error.Wrong,
            .integer => std.fmt.parseInt(u32, text, 10) catch error.Wrong,
        };
    }
    pub fn formatValue(kind: Kind, value: u32, out: []u8) []const u8 {
        return switch (kind) {
            .colour => std.fmt.bufPrint(out, "{X:0>6}", .{value}) catch unreachable,
            .integer => std.fmt.bufPrint(out, "{d}", .{value}) catch unreachable,
        };
    }
    pub const Values = struct {
        v: [rows.len][decks]u32,
        pub fn defaults() Values {
            var out: Values = undefined;
            for (rows, &out.v) |r, *row| row.* = @splat(r.default);
            return out;
        }
        pub fn set(self: *Values, row: usize, deck: ?usize, value: u32) void {
            if (deck) |d| self.v[row][d] = value else self.v[row] = @splat(value);
        }
    };
};

const Test = Codec(TestTable);
const vectors = @embedFile("testdata/config_file.txt");

/// One case of the vectors: its header line's fields and the file's lines.
const Case = struct {
    name: []const u8,
    source: Source,
    result: []const u8,
    file: [512]u8 = undefined,
    file_len: usize = 0,
    expects: [8][]const u8 = undefined,
    expect_count: usize = 0,

    fn text(self: *const Case) []const u8 {
        return self.file[0..self.file_len];
    }
};

fn check(c: *const Case) !void {
    const defaults = TestTable.Values.defaults();
    var v: TestTable.Values = undefined;
    const r = Test.parse(c.text(), c.source, &defaults, &v);
    var said: [64]u8 = undefined;
    const got = switch (r) {
        .loaded => |n| try std.fmt.bufPrint(&said, "loaded {d}", .{n}),
        .refused => |x| try std.fmt.bufPrint(&said, "refused {d} {s}", .{ x.line, @tagName(x.why) }),
    };
    try testing.expectEqualStrings(c.result, got);
    if (r == .refused) return testing.expectEqual(defaults.v, v.v);
    // every value the case names, and every other at its default
    var want = defaults;
    for (c.expects[0..c.expect_count]) |e| {
        var fields = std.mem.splitScalar(u8, e, ' ');
        const row = TestTable.find(fields.next().?).?;
        const deck_field = fields.next().?;
        const deck: ?usize = if (std.mem.eql(u8, deck_field, "all")) null else try std.fmt.parseInt(usize, deck_field, 10) - 1;
        want.set(row, deck, try TestTable.parseValue(TestTable.rows[row].kind, fields.next().?));
    }
    try testing.expectEqual(want.v, v.v);
    // and what it set writes back to a file that reads the same
    if (c.source == .drive) {
        var out: [max_bytes]u8 = undefined;
        var back: TestTable.Values = undefined;
        _ = Test.parse(Test.write(&v, &defaults, &out).?, .drive, &defaults, &back);
        try testing.expectEqual(v.v, back.v);
    }
}

test "every configuration vector reads to its stated result and values, and writes back the same" {
    var count: usize = 0;
    var current: ?Case = null;
    var lines = std.mem.splitScalar(u8, vectors, '\n');
    while (true) {
        const next = lines.next();
        const line = next orelse "case";
        if (std.mem.startsWith(u8, line, "case")) {
            if (current) |*c| {
                check(c) catch |e| {
                    std.debug.print("vector {s}\n", .{c.name});
                    return e;
                };
                count += 1;
            }
            if (next == null) break;
            var fields = std.mem.splitScalar(u8, line, ' ');
            _ = fields.next();
            const case_name = fields.next().?;
            const source = std.meta.stringToEnum(Source, fields.next().?).?;
            current = .{ .name = case_name, .source = source, .result = fields.rest() };
        } else if (std.mem.startsWith(u8, line, "| ") or std.mem.eql(u8, line, "|")) {
            const c = &current.?;
            var body = if (line.len > 2) line[2..] else "";
            // `\r` at a line's end stands for a carriage return
            const cr = std.mem.endsWith(u8, body, "\\r");
            if (cr) body = body[0 .. body.len - 2];
            @memcpy(c.file[c.file_len..][0..body.len], body);
            c.file_len += body.len;
            if (cr) {
                c.file[c.file_len] = '\r';
                c.file_len += 1;
            }
            c.file[c.file_len] = '\n';
            c.file_len += 1;
        } else if (std.mem.startsWith(u8, line, "expect ")) {
            const c = &current.?;
            c.expects[c.expect_count] = line["expect ".len..];
            c.expect_count += 1;
        }
    }
    try testing.expectEqual(@as(usize, 17), count);
}

test "a line's value runs to its end, `#` and `=` in it; its key holds neither" {
    var lines: Lines = .init("# a comment\n\n root.a7 =  /Music/C# sets, #1 = best \t\r\n  # another = comment\nempty =\n= keyless\nno setting\nnot # one = either\nlast=x");
    const wanted = [_]struct { usize, ?[2][]const u8 }{
        .{ 3, .{ "root.a7", "/Music/C# sets, #1 = best" } },
        .{ 5, .{ "empty", "" } },
        .{ 6, .{ "", "keyless" } },
        .{ 7, null },
        .{ 8, null },
        .{ 9, .{ "last", "x" } },
    };
    for (wanted) |want| {
        const line = lines.next().?;
        try testing.expectEqual(want[0], lines.number);
        const pair = want[1] orelse {
            try testing.expect(line == .not_a_setting);
            continue;
        };
        try testing.expectEqualStrings(pair[0], line.setting.key);
        try testing.expectEqualStrings(pair[1], line.setting.value);
    }
    try testing.expectEqual(@as(?Lines.Line, null), lines.next());
    try testing.expectEqualStrings("ff8800", Lines.uncommented("ff8800   # orange"));
}

test "a file longer than the longest taken is refused whole" {
    const defaults = TestTable.Values.defaults();
    var v: TestTable.Values = undefined;
    const long = [_]u8{'#'} ++ @as([max_bytes]u8, @splat('x'));
    try testing.expectEqual(Result{ .refused = .{ .line = 0, .why = .too_long } }, Test.parse(&long, .drive, &defaults, &v));
}

test "a setting that differs between decks is written a line a deck, and a buffer too small says so" {
    const defaults = TestTable.Values.defaults();
    var v = defaults;
    v.set(2, 0, 3);
    v.set(2, 1, 7);
    var out: [max_bytes]u8 = undefined;
    try testing.expectEqualStrings("deck1.deck.gain = 3\ndeck2.deck.gain = 7\n", Test.write(&v, &defaults, &out).?);
    var small: [8]u8 = undefined;
    try testing.expectEqual(@as(?[]const u8, null), Test.write(&v, &defaults, &small));
    // what the system already gives is not written, nor any system setting
    var system = defaults;
    system.set(3, null, 80);
    system.set(0, null, 0x000000);
    var changed = system;
    changed.set(1, null, 0x00FF00);
    try testing.expectEqualStrings("palette.label = 00FF00\n", Test.write(&changed, &system, &out).?);
}
