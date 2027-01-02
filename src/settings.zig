//! The settings a DJ chooses, as one table: the rows of a drive's `deck.conf`, its names,
//! kinds, defaults and scope, defined once for every program that reads or writes the
//! file. docs/spec/settings.md.
//!
//! A row is data; a new setting is a line in `rows`. Every value is 32 bits: an integer as
//! itself, a boolean as 0 or 1, a choice as its option's place. The kinds are those some
//! row uses; a kind comes with its first row (colour, set). How many decks a
//! setting of a deck's scope has a value for is the program's, a machine fact, and is the
//! table's parameter.
//!
//! `Settings(decks)` is the table `config_file.Codec` takes.
const std = @import("std");

pub const Scope = enum {
    /// One for the machine.
    one,
    /// One a deck: `deck1.group.key` sets one deck's, `group.key` every deck's.
    deck,
};

pub const Kind = union(enum) {
    /// A whole number from `min` to `max`.
    integer: struct { min: u32, max: u32 },
    /// Written `on` or `off`.
    boolean,
    /// One of these options, written in a file by its name and held in a program as its
    /// place here, which means nothing outside one build.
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
    /// What a screen calls it, and its unit when it has one.
    label: []const u8,
    unit: []const u8 = "",
};

/// A fader's three curves, as the mixer's menu numbers them.
const curves = [_]Option{ .{ .name = "curve1" }, .{ .name = "curve2" }, .{ .name = "curve3" } };
/// An output's attenuation, each option standing for its decibels.
const attenuations = [_]Option{ .{ .name = "0db", .value = 0 }, .{ .name = "-6db", .value = -6 }, .{ .name = "-12db", .value = -12 } };

/// A deck's tempo ranges, each option standing for its parts a hundred of the track's own
/// speed at the slider's stop. The four are a choice.
const tempo_ranges = [_]Option{ .{ .name = "6", .value = 6 }, .{ .name = "10", .value = 10 }, .{ .name = "16", .value = 16 }, .{ .name = "50", .value = 50 } };

/// Every setting. A new one is a line here.
pub const rows = [_]Row{
    // a deck's platter: how long a stop and a start take, and whether the deck's other
    // controls are locked (`zlktr-xz`'s controller; 0 to 5 s, 0 an exact cut)
    .{ .name = "vinyl.brake_ms", .kind = .{ .integer = .{ .min = 0, .max = 5000 } }, .default = 0, .scope = .deck, .label = "Brake", .unit = "ms" },
    .{ .name = "vinyl.start_ms", .kind = .{ .integer = .{ .min = 0, .max = 5000 } }, .default = 0, .scope = .deck, .label = "Start", .unit = "ms" },
    // how fast a deck's speed returns to its tempo when a hand lifts off its jog: a speed
    // of one regained in this many ms (`zlktr-xz`'s controls). 100 ms is a choice
    .{ .name = "vinyl.lift_ms", .kind = .{ .integer = .{ .min = 0, .max = 5000 } }, .default = 100, .scope = .deck, .label = "Lift", .unit = "ms" },
    .{ .name = "vinyl.locked", .kind = .boolean, .default = 0, .scope = .deck, .label = "Lock" },
    // what both jogs' displays show, one value for the two (`zlktr-xz`'s jog display).
    // `simple` is the mode of the other program's status frame kept from the unit
    .{ .name = "jog.display", .kind = .{ .choice = &.{ .{ .name = "info" }, .{ .name = "simple" }, .{ .name = "artwork" } } }, .default = 1, .label = "Jog display" },
    // whether a jog's ring blinks while its deck's track runs out (`deck.lights`)
    .{ .name = "jog.end_warning", .kind = .boolean, .default = 1, .label = "Track end warning" },
    // the mixer's settings: each a field of the frame `zlktr-xz` writes to the unit's mixer
    // (its `links/mixer_frame.zig`; its links.md, "The mixer's settings"), a choice's
    // options the field's values in their order. The bytes are the deck's; these rows are
    // only the settings' meaning. The defaults are the other program's, as its frame was
    // recorded on the unit; the mixer's own values at its start are not measured
    .{ .name = "mixer.channel_fader_curve", .kind = .{ .choice = &curves }, .default = 1, .label = "Channel fader curve" },
    .{ .name = "mixer.crossfader_curve", .kind = .{ .choice = &curves }, .default = 1, .label = "Crossfader curve" },
    .{ .name = "mixer.master_attenuator", .kind = .{ .choice = &attenuations }, .default = 0, .label = "Master attenuator", .unit = "dB" },
    .{ .name = "mixer.booth_attenuator", .kind = .{ .choice = &attenuations }, .default = 0, .label = "Booth attenuator", .unit = "dB" },
    .{ .name = "mixer.eq_curve", .kind = .{ .choice = &.{ .{ .name = "equalizer" }, .{ .name = "isolator" } } }, .default = 0, .label = "EQ curve" },
    // which outputs the master equalizer acts on
    .{ .name = "mixer.master_eq", .kind = .{ .choice = &.{ .{ .name = "master_out" }, .{ .name = "master_out_and_booth" } } }, .default = 0, .label = "Master EQ" },
    .{ .name = "mixer.peak_limiter", .kind = .boolean, .default = 1, .label = "Peak limiter" },
    // QUANTIZE, one key for every deck: a point set on the nearest beat, a jump taken on the
    // beat (docs/spec/deck.md, "Quantize"). On until the key says otherwise: a first value
    .{ .name = "quantize", .kind = .boolean, .default = 1, .label = "Quantize" },
    // a deck's tempo range, which TEMPO RANGE goes through in the options' order
    // (docs/spec/deck.md, "The tempo's range"). A choice: 10 until the key says
    // otherwise
    .{ .name = "tempo.range", .kind = .{ .choice = &tempo_ranges }, .default = 1, .scope = .deck, .label = "Tempo range", .unit = "%" },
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
        .integer => |k| value >= k.min and value <= k.max,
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

/// The table the tests read and write, two decks' worth, and its codec.
const Table = Settings(2);
const C = config_file.Codec(Table);

/// A file of one line, which is wrong and sets nothing.
fn expectWrong(why: config_file.Why, file: []const u8) !void {
    const base = Table.Values.defaults();
    var values: Table.Values = undefined;
    var wrong: [1]config_file.Wrong = undefined;
    try testing.expectEqual(config_file.Read{ .wrong = 1 }, try C.parse(file, &base, &values, &wrong));
    try testing.expectEqual(config_file.Wrong{ .line = 1, .why = why }, wrong[0]);
    try testing.expectEqualDeep(base, values);
}

test "the table's values are read from deck.conf and written back as they were" {
    const base = Table.Values.defaults();
    var values: Table.Values = undefined;
    const file = "vinyl.locked = on\ndeck2.vinyl.brake_ms = 1500\n";
    try testing.expectEqual(config_file.Read{ .set = 2 }, try C.parse(file, &base, &values, &.{}));
    try testing.expectEqual(@as(u32, 1), values.v[Table.find("vinyl.locked").?][1]);
    try testing.expectEqual(@as(u32, 0), values.v[Table.find("vinyl.brake_ms").?][0]);
    try testing.expectEqual(@as(u32, 1500), values.v[Table.find("vinyl.brake_ms").?][1]);
    var out: [256]u8 = undefined;
    const written = C.write(&values, &base, "", &out).?;
    var back: Table.Values = undefined;
    try testing.expectEqual(config_file.Read{ .set = 2 }, try C.parse(written, &base, &back, &.{}));
    try testing.expectEqualDeep(values, back);
}

test "a deck's lift is set one deck at a time, and refused out of its range" {
    const base = Table.Values.defaults();
    const row = Table.find("vinyl.lift_ms").?;
    try testing.expectEqual(@as(u32, 100), base.v[row][0]);
    var values: Table.Values = undefined;
    try testing.expectEqual(config_file.Read{ .set = 1 }, try C.parse("deck2.vinyl.lift_ms = 250\n", &base, &values, &.{}));
    try testing.expectEqual([2]u32{ 100, 250 }, values.v[row]);
    try expectWrong(.wrong_value, "vinyl.lift_ms = 5001\n");
}

test "a value a setting does not take is refused by name" {
    for ([_][]const u8{ "vinyl.brake_ms = 5001\n", "vinyl.start_ms = -1\n", "vinyl.locked = yes\n", "vinyl.brake_ms = 1.5\n" }) |file| {
        try expectWrong(.wrong_value, file);
    }
    try expectWrong(.unknown_setting, "vinyl.speed = 1\n");
}

test "a choice is written by its name, held as its place, and refuses any other word" {
    const base = Table.Values.defaults();
    var values: Table.Values = undefined;
    const row = Table.find("jog.display").?;
    try testing.expectEqual(@as(u32, 1), base.v[row][0]); // simple
    try testing.expectEqual(config_file.Read{ .set = 1 }, try C.parse("jog.display = artwork\n", &base, &values, &.{}));
    try testing.expectEqual(@as(u32, 2), values.v[row][0]);
    try expectWrong(.wrong_value, "jog.display = Simple\n");
    try expectWrong(.no_such_deck, "deck1.jog.display = info\n");
}

test "the mixer's settings: one for the machine, the unit's defaults, written by name" {
    const base = Table.Values.defaults();
    const defaults = [_]struct { []const u8, u32 }{
        .{ "mixer.channel_fader_curve", 1 }, .{ "mixer.crossfader_curve", 1 },
        .{ "mixer.master_attenuator", 0 },   .{ "mixer.booth_attenuator", 0 },
        .{ "mixer.eq_curve", 0 },            .{ "mixer.master_eq", 0 },
        .{ "mixer.peak_limiter", 1 },
    };
    for (defaults) |d| {
        const row = Table.find(d[0]).?;
        try testing.expectEqual(Scope.one, rows[row].scope);
        try testing.expectEqual(d[1], base.v[row][0]);
    }
    for ([_][]const u8{ "mixer.master_attenuator", "mixer.booth_attenuator" }) |name| {
        for ([_]i32{ 0, -6, -12 }, rows[Table.find(name).?].kind.choice) |db, option| try testing.expectEqual(@as(?i32, db), option.value);
    }
    var values: Table.Values = undefined;
    try testing.expectEqual(config_file.Read{ .set = 3 }, try C.parse("mixer.booth_attenuator = -12db\nmixer.peak_limiter = off\nmixer.master_eq = master_out_and_booth\n", &base, &values, &.{}));
    try testing.expectEqual(@as(u32, 2), values.v[Table.find("mixer.booth_attenuator").?][0]);
    try testing.expectEqual(@as(u32, 0), values.v[Table.find("mixer.peak_limiter").?][0]);
    try expectWrong(.no_such_deck, "deck1.mixer.eq_curve = isolator\n");
    try expectWrong(.wrong_value, "mixer.master_attenuator = -6\n");
}

test "the longest value fits, and a boolean is on or off" {
    try testing.expectEqual(@as(usize, 20), Table.max_value_bytes); // "master_out_and_booth"
    var out: [Table.max_value_bytes]u8 = undefined;
    try testing.expectEqualStrings("5000", Table.formatValue(rows[0].kind, 5000, &out));
    try testing.expectEqualStrings("off", Table.formatValue(.boolean, 0, &out));
    try testing.expectEqual(@as(u32, 1), try Table.parseValue(.boolean, "on"));
}

test "tempo.range: a deck's own, 10 until it is written, each option its parts a hundred" {
    const row = Table.find("tempo.range").?;
    try testing.expectEqual(Scope.deck, rows[row].scope);
    const base = Table.Values.defaults();
    try testing.expectEqual([2]u32{ 1, 1 }, base.v[row]);
    for ([_]i32{ 6, 10, 16, 50 }, rows[row].kind.choice) |percent, option| try testing.expectEqual(@as(?i32, percent), option.value);
    var values: Table.Values = undefined;
    try testing.expectEqual(config_file.Read{ .set = 2 }, try C.parse("deck1.tempo.range = 50\ndeck2.tempo.range = 6\n", &base, &values, &.{}));
    try testing.expectEqual([2]u32{ 3, 0 }, values.v[row]);
    try expectWrong(.wrong_value, "tempo.range = 8\n");
}

test "quantize and the track end's warning: one for the machine, on until it is written off" {
    const base = Table.Values.defaults();
    inline for (.{ "quantize", "jog.end_warning" }) |name| {
        const row = Table.find(name).?;
        try testing.expectEqual(@as(u32, 1), base.v[row][0]);
        var values: Table.Values = undefined;
        try testing.expectEqual(config_file.Read{ .set = 1 }, try C.parse(name ++ " = off\n", &base, &values, &.{}));
        try testing.expectEqual(@as(u32, 0), values.v[row][0]);
        try expectWrong(.no_such_deck, "deck2." ++ name ++ " = off\n");
    }
}
