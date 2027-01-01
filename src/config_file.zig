//! A configuration file, `deck.conf` on a drive: the settings a DJ chose, as text they can
//! read and edit. Pure: bytes in, values out, and values back to bytes. The table of
//! settings is the program's and is given as a compile-time parameter; this is only the
//! file's form. docs/spec/config-file.md.
//!
//! One `group.key = value` a line, the setting by its name in the table and the value as
//! the table writes its kind; `#` starts a comment and blank lines are passed over. A
//! setting that is one a deck is given to one deck as `deck1.group.key`, and to every deck
//! without the prefix. A setting the file does not name keeps its value from the base, so
//! a file may set a few. A wrong line sets nothing and is named; every other line stands. A
//! save keeps what a person wrote: their comments, and a wrong line as one.
//!
//! `Lines` is the form without a table, for a program whose values are text (the desktop's
//! own file): a line's key, and its value as it stands, any `#` in it.
const std = @import("std");
const drive = @import("constants.zig").drive;

/// The file's name on a drive, and the longest file taken.
pub const name = drive.settings_file;
pub const max_bytes = drive.settings_max_bytes;

/// Why a line is wrong.
pub const Why = enum {
    /// Neither a comment nor `name = value`.
    not_a_setting,
    unknown_setting,
    /// `deckN.` before a setting there is one of, or a deck the table does not have.
    no_such_deck,
    /// The value is not one the setting takes.
    wrong_value,
    /// The setting was already given, for that deck, on an earlier line, which stands.
    given_twice,

    /// As a sentence after "line N".
    pub fn words(self: Why) []const u8 {
        return switch (self) {
            .not_a_setting => "is no setting",
            .unknown_setting => "names a setting this program does not have",
            .no_such_deck => "names a deck its setting does not have",
            .wrong_value => "has a value its setting does not take",
            .given_twice => "gives a setting a second time",
        };
    }
};

/// A line that set nothing, counted from 1.
pub const Wrong = struct { line: usize, why: Why };

/// How many lines set a value, and how many are wrong.
pub const Read = struct { set: usize = 0, wrong: usize = 0 };

/// The file's lines, in order; a byte-order mark before the first is passed over. Checks no
/// size: whoever reads the file has its limit.
pub const Lines = struct {
    rest: std.mem.SplitIterator(u8, .scalar),
    /// The line last given, counted from 1.
    number: usize = 0,

    pub const Line = union(enum) {
        /// Each part is trimmed of spaces and tabs. The value runs to the line's end, `#`
        /// included: whether one begins a comment there is the reader's (`uncommented`). A
        /// key holds none.
        setting: struct { key: []const u8, value: []const u8 },
        /// No `=`, or none before a `#`.
        not_a_setting,

        /// A line as `nextText` gives it, which is never empty: null for a comment.
        pub fn of(text: []const u8) ?Line {
            if (text[0] == '#') return null;
            const equals = std.mem.indexOfAny(u8, text, "=#") orelse return .not_a_setting;
            if (text[equals] == '#') return .not_a_setting;
            return .{ .setting = .{ .key = std.mem.trim(u8, text[0..equals], " \t"), .value = std.mem.trim(u8, text[equals + 1 ..], " \t") } };
        }
    };

    pub fn init(bytes: []const u8) Lines {
        const mark = "\u{FEFF}";
        return .{ .rest = std.mem.splitScalar(u8, if (std.mem.startsWith(u8, bytes, mark)) bytes[mark.len..] else bytes, '\n') };
    }

    /// The next line that is not blank, a comment among them, trimmed of spaces, tabs and
    /// carriage returns.
    pub fn nextText(self: *Lines) ?[]const u8 {
        while (self.rest.next()) |raw| {
            self.number += 1;
            const text = std.mem.trim(u8, raw, " \t\r");
            if (text.len > 0) return text;
        }
        return null;
    }

    /// The next line that is neither blank nor a comment.
    pub fn next(self: *Lines) ?Line {
        while (self.nextText()) |text| return Line.of(text) orelse continue;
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
///   rows          the settings, each with `name`, `scope` (`.one` or `.deck`) and `kind`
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

        const all: u8 = @intCast((@as(u16, 1) << @intCast(Table.decks)) - 1);

        /// The most bytes the rows alone take, one of a deck's a line a deck.
        pub const rows_bytes_most = most: {
            var n: usize = 0;
            for (Table.rows) |row| {
                const line = row.name.len + " = ".len + Table.max_value_bytes + "\n".len;
                n += if (row.scope == .one) line else Table.decks * ("deck1.".len + line);
            }
            break :most n;
        };

        /// Which values the lines so far have given: a bit a deck, a row.
        const Given = struct {
            bits: [Table.rows.len]u8 = @splat(0),

            /// What a line sets. A wrong one gives nothing.
            fn take(self: *Given, line: Lines.Line) union(enum) { set: struct { row: usize, deck: ?usize, value: u32 }, wrong: Why } {
                if (line == .not_a_setting) return .{ .wrong = .not_a_setting };
                var key = line.setting.key;
                // `deckN.` in front names one deck
                var deck: ?usize = null;
                if (std.mem.startsWith(u8, key, "deck")) {
                    const dot = std.mem.indexOfScalar(u8, key, '.') orelse key.len;
                    const number = key[4..dot];
                    // `deck.` begins the name of a setting of its own group
                    if (dot < key.len and number.len > 0 and std.mem.indexOfNone(u8, number, "0123456789") == null) {
                        if (number.len != 1 or number[0] == '0' or number[0] - '0' > Table.decks) return .{ .wrong = .no_such_deck };
                        deck = number[0] - '1';
                        key = key[dot + 1 ..];
                    }
                }
                const row = Table.find(key) orelse return .{ .wrong = .unknown_setting };
                if (deck != null and Table.rows[row].scope == .one) return .{ .wrong = .no_such_deck };
                const value = Table.parseValue(Table.rows[row].kind, Lines.uncommented(line.setting.value)) catch return .{ .wrong = .wrong_value };
                const bits: u8 = if (deck) |d| @as(u8, 1) << @intCast(d) else all;
                if (self.bits[row] & bits != 0) return .{ .wrong = .given_twice };
                self.bits[row] |= bits;
                return .{ .set = .{ .row = row, .deck = deck, .value = value } };
            }
        };

        /// Read `bytes` into `out`, which is `base` with the file's values over them. The first
        /// wrong lines are named in `wrong`, as many as it holds. A file longer than `max_bytes`
        /// sets nothing.
        pub fn parse(bytes: []const u8, base: *const Values, out: *Values, wrong: []Wrong) error{TooLong}!Read {
            out.* = base.*;
            if (bytes.len > max_bytes) return error.TooLong;
            var read: Read = .{};
            var given: Given = .{};
            var lines: Lines = .init(bytes);
            while (lines.next()) |line| switch (given.take(line)) {
                .set => |s| {
                    out.set(s.row, s.deck, s.value);
                    read.set += 1;
                },
                .wrong => |why| {
                    if (read.wrong < wrong.len) wrong[read.wrong] = .{ .line = lines.number, .why = why };
                    read.wrong += 1;
                },
            };
            return read;
        }

        /// Write `values` as the file that takes the place of `old`, whose bytes are not
        /// `out`'s: `old`'s lines in their order, then a line for every other setting that is
        /// not what `base` gives, in the table's order, a setting that differs between decks a
        /// line a deck. Of `old`'s, a comment stays, a wrong line becomes one, and a right line
        /// stays while its value stands, is written anew where it was when it does not, and
        /// goes when the value is now `base`'s. Blank lines go. A comment or a wrong line that
        /// would leave no room for the rows is left out.
        ///
        /// The bytes written, never more than `max_bytes`, or null when `out` is too small:
        /// never with `rows_bytes_most`. Of a file `parse` refused, which set nothing, `old` is
        /// no bytes.
        pub fn write(values: *const Values, base: *const Values, old: []const u8, out: []u8) ?[]const u8 {
            var w: std.Io.Writer = .fixed(out[0..@min(out.len, max_bytes)]);
            var given: Given = .{};
            var lines: Lines = .init(old);
            while (lines.nextText()) |text| {
                const line = Lines.Line.of(text) orelse {
                    _ = keep(&w, "", text);
                    continue;
                };
                switch (given.take(line)) {
                    .wrong => _ = keep(&w, "# ", text),
                    .set => |s| {
                        const held = if (s.deck) |d| values.v[s.row][d..][0..1] else values.v[s.row][0..if (Table.rows[s.row].scope == .one) 1 else Table.decks];
                        const stands = for (held) |v| {
                            if (v != s.value) break false;
                        } else true;
                        if (stands and keep(&w, "", text)) continue;
                        rows(&w, values, base, s.row, if (s.deck) |d| @as(u8, 1) << @intCast(d) else all) catch return null;
                    },
                }
            }
            for (given.bits, 0..) |bits, row| rows(&w, values, base, row, all & ~bits) catch return null;
            return w.buffered();
        }

        /// A line as it stands, `before` in front, if it leaves the rows their room.
        fn keep(w: *std.Io.Writer, before: []const u8, text: []const u8) bool {
            if (before.len + text.len + 1 + rows_bytes_most > w.unusedCapacityLen()) return false;
            w.print("{s}{s}\n", .{ before, text }) catch unreachable; // there is room
            return true;
        }

        /// The lines of one setting for the decks of `bits`, where they are not the base's: one
        /// line when it is every deck's and alike.
        fn rows(w: *std.Io.Writer, values: *const Values, base: *const Values, at: usize, bits: u8) std.Io.Writer.Error!void {
            const row = Table.rows[at];
            const held = &values.v[at];
            var text: [Table.max_value_bytes]u8 = undefined;
            const alike = for (held[1..]) |v| {
                if (v != held[0]) break false;
            } else true;
            // one for the machine is the first deck's, whatever the rest hold
            const differs = if (row.scope == .one) held[0] != base.v[at][0] else !std.mem.eql(u32, held, &base.v[at]);
            if (row.scope == .one or (alike and bits == all)) {
                if (!differs or bits == 0) return;
                return w.print("{s} = {s}\n", .{ row.name, Table.formatValue(row.kind, held[0], &text) });
            }
            for (held, base.v[at], 0..) |v, from, deck| {
                if (v == from or bits & (@as(u8, 1) << @intCast(deck)) == 0) continue;
                try w.print("deck{d}.{s} = {s}\n", .{ deck + 1, row.name, Table.formatValue(row.kind, v, &text) });
            }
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
    pub const Row = struct { name: []const u8, scope: enum { one, deck }, kind: Kind, default: u32 };
    pub const rows = [_]Row{
        .{ .name = "palette.background", .scope = .one, .kind = .colour, .default = 0x101010 },
        .{ .name = "palette.label", .scope = .one, .kind = .colour, .default = 0xFFFFFF },
        .{ .name = "deck.gain", .scope = .deck, .kind = .integer, .default = 0 },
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

/// Lines of text, a few.
const Text = struct {
    bytes: [512]u8 = undefined,
    len: usize = 0,

    fn add(self: *Text, text: []const u8) void {
        @memcpy(self.bytes[self.len..][0..text.len], text);
        self.len += text.len;
    }
    fn slice(self: *const Text) []const u8 {
        return self.bytes[0..self.len];
    }
};

/// One case of the vectors.
const Case = struct {
    name: []const u8,
    set: usize,
    file: Text = .{},
    saved: Text = .{},
    /// `NAME DECK VALUE` a line.
    expects: Text = .{},
    then: Text = .{},
    wrong: [4]Wrong = undefined,
    wrong_count: usize = 0,
};

fn apply(changes: []const u8, to: *TestTable.Values) !void {
    var each = std.mem.tokenizeScalar(u8, changes, '\n');
    while (each.next()) |change| {
        var fields = std.mem.splitScalar(u8, change, ' ');
        const row = TestTable.find(fields.next().?).?;
        const deck = fields.next().?;
        to.set(row, if (std.mem.eql(u8, deck, "all")) null else try std.fmt.parseInt(usize, deck, 10) - 1, try TestTable.parseValue(TestTable.rows[row].kind, fields.next().?));
    }
}

fn check(c: *const Case) !void {
    const defaults = TestTable.Values.defaults();
    var v: TestTable.Values = undefined;
    var wrong: [4]Wrong = undefined;
    const got = try Test.parse(c.file.slice(), &defaults, &v, &wrong);
    try testing.expectEqual(Read{ .set = c.set, .wrong = c.wrong_count }, got);
    try testing.expectEqualSlices(Wrong, c.wrong[0..c.wrong_count], wrong[0..got.wrong]);
    // every value the case names, and every other at its default
    var want = defaults;
    try apply(c.expects.slice(), &want);
    try testing.expectEqual(want.v, v.v);
    try apply(c.then.slice(), &v);
    var out: [max_bytes]u8 = undefined;
    const saved = Test.write(&v, &defaults, c.file.slice(), &out).?;
    try testing.expectEqualStrings(c.saved.slice(), saved);
    // what is saved reads back as the values held, no line of it wrong, and is saved the same
    var back: TestTable.Values = undefined;
    try testing.expectEqual(@as(usize, 0), (try Test.parse(saved, &defaults, &back, &.{})).wrong);
    try testing.expectEqual(v.v, back.v);
    var again: [max_bytes]u8 = undefined;
    try testing.expectEqualStrings(saved, Test.write(&v, &defaults, saved, &again).?);
}

test "every configuration vector reads to its values and its wrong lines, and is saved as it says" {
    var count: usize = 0;
    var current: ?Case = null;
    var lines = std.mem.splitScalar(u8, vectors, '\n');
    while (true) {
        const next = lines.next();
        const line = next orelse "case ";
        const space = std.mem.indexOfScalar(u8, line, ' ') orelse line.len;
        const rest = if (space < line.len) line[space + 1 ..] else "";
        const word = line[0..space];
        if (std.mem.eql(u8, word, "case")) {
            if (current) |*c| {
                check(c) catch |e| {
                    std.debug.print("vector {s}\n", .{c.name});
                    return e;
                };
                count += 1;
            }
            if (next == null) break;
            var fields = std.mem.splitScalar(u8, rest, ' ');
            current = .{ .name = fields.next().?, .set = try std.fmt.parseInt(usize, fields.next().?, 10) };
            continue;
        }
        if (word.len == 0 or word[0] == '#') continue;
        const c = &current.?;
        if (std.mem.eql(u8, word, "wrong")) {
            var fields = std.mem.splitScalar(u8, rest, ' ');
            c.wrong[c.wrong_count] = .{ .line = try std.fmt.parseInt(usize, fields.next().?, 10), .why = std.meta.stringToEnum(Why, fields.next().?).? };
            c.wrong_count += 1;
            continue;
        }
        const into = if (std.mem.eql(u8, word, "|")) &c.file else if (std.mem.eql(u8, word, ">")) &c.saved else if (std.mem.eql(u8, word, "expect")) &c.expects else if (std.mem.eql(u8, word, "then")) &c.then else return error.UnknownWord;
        // `\r` at a line's end stands for a carriage return
        const cr = std.mem.endsWith(u8, rest, "\\r");
        into.add(if (cr) rest[0 .. rest.len - 2] else rest);
        into.add(if (cr) "\r\n" else "\n");
    }
    try testing.expectEqual(@as(usize, 27), count);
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

test "a byte-order mark before the first line is no part of it" {
    const defaults = TestTable.Values.defaults();
    var v: TestTable.Values = undefined;
    const file = "\xEF\xBB\xBFpalette.label = 123456\n";
    try testing.expectEqual(Read{ .set = 1 }, try Test.parse(file, &defaults, &v, &.{}));
    var out: [max_bytes]u8 = undefined;
    try testing.expectEqualStrings("palette.label = 123456\n", Test.write(&v, &defaults, file, &out).?);
}

test "a file longer than the longest taken sets nothing, and one as long is read" {
    const defaults = TestTable.Values.defaults();
    var v: TestTable.Values = undefined;
    const long = "deck.gain = 2\n".* ++ @as([max_bytes + 1 - "deck.gain = 2\n".len]u8, @splat('#'));
    try testing.expectError(error.TooLong, Test.parse(&long, &defaults, &v, &.{}));
    try testing.expectEqual(defaults.v, v.v);
    try testing.expectEqual(Read{ .set = 1 }, try Test.parse(long[0..max_bytes], &defaults, &v, &.{}));
}

test "more wrong lines than there is room to name are still counted" {
    const defaults = TestTable.Values.defaults();
    var v: TestTable.Values = undefined;
    var wrong: [1]Wrong = undefined;
    try testing.expectEqual(Read{ .set = 1, .wrong = 2 }, try Test.parse("a\nb\ndeck.gain = 2\n", &defaults, &v, &wrong));
    try testing.expectEqual(Wrong{ .line = 1, .why = .not_a_setting }, wrong[0]);
}

test "what a person wrote never takes the settings' room: a line too many is left out, and a setting whose line was is still written" {
    const defaults = TestTable.Values.defaults();
    var v = defaults;
    v.set(1, null, 0x010203);
    v.set(2, 0, std.math.maxInt(u32));
    v.set(2, 1, 7);
    // of two comments only the first has room, and the label's own line has none
    const old = "# one\n# a comment as long as this has no room beside the settings\npalette.label = 010203\n";
    const rows = "palette.label = 010203\ndeck1.deck.gain = 4294967295\ndeck2.deck.gain = 7\n";
    var out: [Test.rows_bytes_most + "# one\n".len]u8 = undefined;
    try testing.expectEqualStrings("# one\n" ++ rows, Test.write(&v, &defaults, old, &out).?);
    // a byte less and it has none; and a wrong line is two longer as the comment it becomes
    try testing.expectEqualStrings(rows, Test.write(&v, &defaults, "# one\n", out[0 .. out.len - 1]).?);
    try testing.expectEqualStrings("# one\n" ++ rows, Test.write(&v, &defaults, "one\n", &out).?);
    try testing.expectEqualStrings(rows, Test.write(&v, &defaults, "one\n", out[0 .. out.len - 1]).?);
    // the rows alone, in a buffer with no room for them
    try testing.expectEqual(@as(?[]const u8, null), Test.write(&v, &defaults, "", out[0..8]));
}

test "a file is never saved longer than one that is read, though its wrong lines grow" {
    const defaults = TestTable.Values.defaults();
    var v = defaults;
    v.set(2, 1, 7);
    const old: [max_bytes]u8 = @bitCast(@as([max_bytes / 2][2]u8, @splat("x\n".*)));
    var out: [2 * max_bytes]u8 = undefined;
    const saved = Test.write(&v, &defaults, &old, &out).?;
    var back: TestTable.Values = undefined;
    try testing.expectEqual(Read{ .set = 1 }, try Test.parse(saved, &defaults, &back, &.{}));
    try testing.expectEqual(v.v, back.v);
}

test "a setting of the machine's is its first value, whatever lies after it" {
    const defaults = TestTable.Values.defaults();
    var v = defaults;
    v.v[1] = .{ 0x010203, 0x999999 };
    var out: [max_bytes]u8 = undefined;
    const old = "palette.label = 010203 # mine\n";
    try testing.expectEqualStrings(old, Test.write(&v, &defaults, old, &out).?);
    v.v[1][0] = 0xFFFFFF;
    try testing.expectEqualStrings("", Test.write(&v, &defaults, "", &out).?);
}

test "a base that differs between decks: each deck's value is written where it is not its own base's" {
    var base = TestTable.Values.defaults();
    base.v[2] = .{ 0, 5 };
    var v = base;
    v.v[2] = .{ 0, 0 };
    var out: [max_bytes]u8 = undefined;
    const saved = Test.write(&v, &base, "", &out).?;
    var back: TestTable.Values = undefined;
    _ = try Test.parse(saved, &base, &back, &.{});
    try testing.expectEqual(v.v, back.v);
}

test "what the base already gives is not written" {
    var base = TestTable.Values.defaults();
    base.set(0, null, 0x000000);
    var changed = base;
    changed.set(1, null, 0x00FF00);
    var out: [max_bytes]u8 = undefined;
    try testing.expectEqualStrings("palette.label = 00FF00\n", Test.write(&changed, &base, "", &out).?);
}
