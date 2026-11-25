//! The settings a DJ chooses, as one table every program uses: the rows of a drive's
//! `deck.conf`, its names, kinds, defaults, scope and class, so the deck and the desktop
//! read and write one file the same way. docs/spec/settings.md.
//!
//! A row is data; a new setting is a line in `rows`. Every value is 32 bits: an integer as
//! itself, a boolean as 0 or 1, a choice as its option's index. The kinds are those some row uses; a kind comes with its
//! first row (colour, choice, set). How many decks a setting of a deck's scope has a value
//! for is the program's, a machine fact, and is the table's parameter.
//!
//! `Settings(decks)` is the table `config_file.Codec` takes.
const std = @import("std");

pub const Scope = enum {
    /// One for the machine.
    one,
    /// One a deck: `deck1.group.key` sets one deck's, `group.key` every deck's.
    deck,
};

/// Whose a setting is. A user's travels on a drive and is applied on their word; the
/// system's is the machine's own and never set by a drive's file.
pub const Class = enum { user, system };

pub const Kind = union(enum) {
    /// A whole number from `min` to `max`, a multiple of `step` above `min`.
    integer: struct { min: u32, max: u32, step: u32 = 1 },
    /// Written `on` or `off`.
    boolean,
    /// One of these options, written by its name and stored as its index. An option is
    /// added at the end and never removed, renamed or moved: its index is what a drive
    /// holds.
    choice: []const Option,
};

/// An option of a choice: its name in the file, and a number it stands for where it stands
/// for one (a fraction's denominator, an attenuation in dB), else null.
pub const Option = struct { name: []const u8, value: ?i32 = null };

pub const Row = struct {
    /// `group.key`, as `deck.conf` spells it.
    name: []const u8,
    kind: Kind,
    default: u32,
    scope: Scope = .one,
    class: Class = .user,
    /// What a screen calls it, and its unit when it has one.
    label: []const u8,
    unit: []const u8 = "",
};

/// Every setting. A new one is a line here, its name never reused for another meaning.
pub const rows = [_]Row{
    // a deck's platter: how long a stop and a start take, and whether the deck's other
    // controls are locked (`zlktr-xz`'s controller; Colin: 0 to 5 s, 0 an exact cut)
    .{ .name = "vinyl.brake_ms", .kind = .{ .integer = .{ .min = 0, .max = 5000 } }, .default = 0, .scope = .deck, .label = "Brake", .unit = "ms" },
    .{ .name = "vinyl.start_ms", .kind = .{ .integer = .{ .min = 0, .max = 5000 } }, .default = 0, .scope = .deck, .label = "Start", .unit = "ms" },
    // how fast a deck's speed returns to its tempo when a hand lifts off its jog: a speed
    // of one in this many ms (`zlktr-xz`'s controls, D117, D118; set by ear)
    .{ .name = "vinyl.lift_ms", .kind = .{ .integer = .{ .min = 0, .max = 5000 } }, .default = 100, .scope = .deck, .label = "Lift", .unit = "ms" },
    .{ .name = "vinyl.locked", .kind = .boolean, .default = 0, .scope = .deck, .label = "Lock" },
    // what both jogs' displays show, set together from the menu (`zlktr-xz`'s jog display;
    // Colin: default simple, as the stock start sends it)
    .{ .name = "jog.display", .kind = .{ .choice = &.{ .{ .name = "info" }, .{ .name = "simple" }, .{ .name = "artwork" } } }, .default = 1, .label = "Jog display" },
};

comptime {
    for (rows, 0..) |r, i| {
        for (rows[0..i]) |earlier| if (std.mem.eql(u8, r.name, earlier.name)) @compileError("two settings named " ++ r.name);
        if (!valid(r.kind, r.default)) @compileError("the default of " ++ r.name ++ " is not a value it takes");
    }
}

/// Whether `value` is one a setting of `kind` takes.
pub fn valid(kind: Kind, value: u32) bool {
    return switch (kind) {
        .integer => |k| value >= k.min and value <= k.max and (value - k.min) % k.step == 0,
        .boolean => value <= 1,
        .choice => |options| value < options.len,
    };
}

fn longestName(options: []const Option) usize {
    var n: usize = 0;
    for (options) |o| n = @max(n, o.name.len);
    return n;
}

fn copy(out: []u8, word: []const u8) []const u8 {
    @memcpy(out[0..word.len], word);
    return out[0..word.len];
}

/// The table for a program whose settings of a deck's scope have `decks` values.
pub fn Settings(comptime deck_count: u8) type {
    comptime std.debug.assert(deck_count >= 1 and deck_count <= 8);
    const table_rows = rows;
    return struct {
        pub const decks = deck_count;
        pub const rows = table_rows;

        /// The longest text `formatValue` writes for a value of any row.
        pub const max_value_bytes = longest: {
            var n: usize = 1;
            for (table_rows) |r| n = @max(n, switch (r.kind) {
                .integer => |k| std.fmt.count("{d}", .{k.max}),
                .boolean => "off".len,
                .choice => |options| longestName(options),
            });
            break :longest n;
        };

        /// The row of a setting by its name. Work bounded by the table's length.
        pub fn find(key: []const u8) ?usize {
            for (table_rows, 0..) |r, i| if (std.mem.eql(u8, r.name, key)) return i;
            return null;
        }

        /// A value as the file writes it. `Wrong` for text that is no value the kind takes.
        pub fn parseValue(kind: Kind, text: []const u8) error{Wrong}!u32 {
            const value: u32 = switch (kind) {
                .integer => std.fmt.parseInt(u32, text, 10) catch return error.Wrong,
                .boolean => if (std.mem.eql(u8, text, "on")) 1 else if (std.mem.eql(u8, text, "off")) 0 else return error.Wrong,
                .choice => |options| for (options, 0..) |o, i| {
                    if (std.mem.eql(u8, o.name, text)) break @intCast(i);
                } else return error.Wrong,
            };
            return if (valid(kind, value)) value else error.Wrong;
        }

        /// A value as the file writes it, into `out`, which is at least `max_value_bytes`.
        pub fn formatValue(kind: Kind, value: u32, out: []u8) []const u8 {
            std.debug.assert(out.len >= max_value_bytes);
            return switch (kind) {
                .integer => std.fmt.bufPrint(out, "{d}", .{value}) catch unreachable, // out holds max's digits
                .boolean => copy(out, if (value != 0) "on" else "off"),
                .choice => |options| copy(out, options[value].name),
            };
        }

        /// Every setting's value, a deck's worth each: one for the machine uses the first.
        pub const Values = struct {
            v: [table_rows.len][deck_count]u32,

            pub fn defaults() Values {
                var out: Values = undefined;
                for (table_rows, &out.v) |r, *row| row.* = @splat(r.default);
                return out;
            }

            /// Set a row's value for one deck, or for every deck when `deck` is null.
            pub fn set(self: *Values, row: usize, deck: ?usize, value: u32) void {
                if (deck) |d| self.v[row][d] = value else self.v[row] = @splat(value);
            }
        };
    };
}

const testing = std.testing;
const config_file = @import("config_file.zig");
const Codec = config_file.Codec;

test "the table's values are read from deck.conf and written back as they were" {
    const Table = Settings(2);
    const C = Codec(Table);
    const base = Table.Values.defaults();
    var values: Table.Values = undefined;
    const file = "vinyl.locked = on\ndeck2.vinyl.brake_ms = 1500\n";
    try testing.expectEqual(config_file.Result{ .loaded = 2 }, C.parse(file, .drive, &base, &values));
    try testing.expectEqual(@as(u32, 1), values.v[Table.find("vinyl.locked").?][1]);
    try testing.expectEqual(@as(u32, 0), values.v[Table.find("vinyl.brake_ms").?][0]);
    try testing.expectEqual(@as(u32, 1500), values.v[Table.find("vinyl.brake_ms").?][1]);
    var out: [256]u8 = undefined;
    const written = C.write(&values, &base, &out).?;
    var back: Table.Values = undefined;
    try testing.expectEqual(config_file.Result{ .loaded = 2 }, C.parse(written, .drive, &base, &back));
    try testing.expectEqualDeep(values, back);
}

test "a deck's lift is set one deck at a time, and refused out of its range" {
    const Table = Settings(2);
    const C = Codec(Table);
    const base = Table.Values.defaults();
    const row = Table.find("vinyl.lift_ms").?;
    try testing.expectEqual(@as(u32, 100), base.v[row][0]);
    var values: Table.Values = undefined;
    try testing.expectEqual(config_file.Result{ .loaded = 1 }, C.parse("deck2.vinyl.lift_ms = 250\n", .drive, &base, &values));
    try testing.expectEqual([2]u32{ 100, 250 }, values.v[row]);
    try testing.expectEqual(config_file.Result{ .refused = .{ .line = 1, .why = .wrong_value } }, C.parse("vinyl.lift_ms = 5001\n", .drive, &base, &values));
}

test "a value a setting does not take is refused by name" {
    const Table = Settings(2);
    const C = Codec(Table);
    const base = Table.Values.defaults();
    var values: Table.Values = undefined;
    for ([_][]const u8{ "vinyl.brake_ms = 5001\n", "vinyl.start_ms = -1\n", "vinyl.locked = yes\n", "vinyl.brake_ms = 1.5\n" }) |file| {
        try testing.expectEqual(config_file.Result{ .refused = .{ .line = 1, .why = .wrong_value } }, C.parse(file, .drive, &base, &values));
    }
    try testing.expectEqual(config_file.Result{ .refused = .{ .line = 1, .why = .unknown_setting } }, C.parse("vinyl.speed = 1\n", .drive, &base, &values));
}

test "a choice is written by its name, stored as its index, and refuses any other word" {
    const Table = Settings(2);
    const C = Codec(Table);
    const base = Table.Values.defaults();
    var values: Table.Values = undefined;
    const row = Table.find("jog.display").?;
    try testing.expectEqual(@as(u32, 1), base.v[row][0]); // simple
    try testing.expectEqual(config_file.Result{ .loaded = 1 }, C.parse("jog.display = artwork\n", .drive, &base, &values));
    try testing.expectEqual(@as(u32, 2), values.v[row][0]);
    try testing.expectEqual(config_file.Result{ .refused = .{ .line = 1, .why = .wrong_value } }, C.parse("jog.display = Simple\n", .drive, &base, &values));
    try testing.expectEqual(config_file.Result{ .refused = .{ .line = 1, .why = .no_such_deck } }, C.parse("deck1.jog.display = info\n", .drive, &base, &values));
}

test "every choice's options keep their index" {
    // a drive holds the index: an option is added at the end, never moved or removed
    const jog = rows[Settings(1).find("jog.display").?].kind.choice;
    for ([_][]const u8{ "info", "simple", "artwork" }, 0..) |name, i| try testing.expectEqualStrings(name, jog[i].name);
}

test "the longest value fits, and a boolean is on or off" {
    const Table = Settings(2);
    try testing.expectEqual(@as(usize, 7), Table.max_value_bytes); // "artwork"
    var out: [Table.max_value_bytes]u8 = undefined;
    try testing.expectEqualStrings("5000", Table.formatValue(rows[0].kind, 5000, &out));
    try testing.expectEqualStrings("off", Table.formatValue(.boolean, 0, &out));
    try testing.expectEqual(@as(u32, 1), try Table.parseValue(.boolean, "on"));
}
