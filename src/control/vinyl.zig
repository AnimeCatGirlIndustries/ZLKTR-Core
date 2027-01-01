//! A deck's vinyl times (the brake, the start and the lift), their lock, the presets, and
//! the knob that sets them. docs/spec/control.md.
//!
//! One value a deck, the caller's. The knob is absolute and catches up (`catchup`): it sets
//! the brake, with a key held the start, with another the lift, each on its own curve, and
//! after a preset, an unlock or a drive's file it sets nothing until it reaches the value.
//!
//! What is kept is the settings table's `vinyl.*` rows (src/settings.zig): their names,
//! defaults and ranges are read from that table here, never repeated. A preset is never
//! kept: it is data both programs show. Every machine number (the knob's `Line`) is the
//! caller's. Pure: no I/O, no allocation, no float.
const std = @import("std");
const settings = @import("../settings.zig");
const catchup = @import("catchup.zig");

/// What the knob sets: the brake; with SHIFT held or cooling, the start; with JOG MODE
/// held or cooling, the lift.
pub const Knob = enum { brake, start, lift };

/// The settings table's row named `name`, found at compile time.
fn row(comptime name: []const u8) settings.Row {
    for (settings.rows) |r| if (std.mem.eql(u8, r.name, name)) return r;
    @compileError("no setting named " ++ name);
}

/// The names of the rows a deck's vinyl is kept in.
pub const names = struct {
    pub const brake_ms = "vinyl.brake_ms";
    pub const start_ms = "vinyl.start_ms";
    pub const lift_ms = "vinyl.lift_ms";
    pub const locked = "vinyl.locked";
};

const brake_row = row(names.brake_ms);
const start_row = row(names.start_ms);
const lift_row = row(names.lift_ms);
const locked_row = row(names.locked);

comptime {
    std.debug.assert(locked_row.kind == .boolean);
    for ([_]settings.Row{ brake_row, start_row, lift_row, locked_row }) |r| std.debug.assert(r.scope == .deck);
}

/// The longest time a row keeps.
fn maxOf(comptime r: settings.Row) u32 {
    return r.kind.integer.max;
}

/// The longest time the knob, a preset or a drive can set as `knob`: its row's top.
pub fn most(knob: Knob) u32 {
    return switch (knob) {
        .brake => comptime maxOf(brake_row),
        .start => comptime maxOf(start_row),
        .lift => comptime maxOf(lift_row),
    };
}

/// A deck's times, each a speed of one: lost by the brake, gained by the start, regained
/// by the lift after a hand lets go of a playing deck's jog. Each defaults to its row's.
pub const Times = struct {
    brake_ms: u16 = brake_row.default,
    start_ms: u16 = start_row.default,
    lift_ms: u16 = lift_row.default,
};

/// What a preset sets: the brake and the start together, never the lift.
pub const PresetTimes = struct { brake_ms: u16, start_ms: u16 };

/// The time presets.
pub const Preset = enum {
    immediate,
    turntable,
    power,

    pub fn times(preset: Preset) PresetTimes {
        return presets.get(preset);
    }

    /// Whether `vinyl` holds this preset's brake and start.
    pub fn holds(preset: Preset, vinyl: Vinyl) bool {
        const t = preset.times();
        return vinyl.times.brake_ms == t.brake_ms and vinyl.times.start_ms == t.start_ms;
    }
};

/// Each preset's times: a const table both programs show.
pub const presets = std.enums.EnumArray(Preset, PresetTimes).init(.{
    .immediate = .{ .brake_ms = 0, .start_ms = 0 },
    .turntable = .{ .brake_ms = 700, .start_ms = 700 },
    .power = .{ .brake_ms = 4_000, .start_ms = 2_000 },
});

comptime {
    for (std.enums.values(Knob)) |knob| std.debug.assert(most(knob) <= std.math.maxInt(u16));
    for (std.enums.values(Preset)) |p| {
        std.debug.assert(settings.valid(brake_row.kind, presets.get(p).brake_ms));
        std.debug.assert(settings.valid(start_row.kind, presets.get(p).start_ms));
    }
}

/// What a deck keeps of its vinyl: the table's four rows, as values. `of` and `into` read
/// and write them in a table's `Values` for one deck.
pub const Kept = struct {
    /// The rows' own defaults, so `Kept{}` is what a deck keeps before anything is set.
    times: Times = .{},
    locked: bool = locked_row.default != 0,

    fn held(knob: Knob, ms: u32) u16 {
        return @intCast(@min(ms, most(knob)));
    }

    /// Deck `deck`'s kept vinyl in `values`, of a table `settings.Settings(decks)`: each time
    /// held to its row's range.
    pub fn of(comptime Table: type, values: *const Table.Values, deck: usize) Kept {
        return .{
            .times = .{
                .brake_ms = held(.brake, values.v[comptime Table.find(names.brake_ms).?][deck]),
                .start_ms = held(.start, values.v[comptime Table.find(names.start_ms).?][deck]),
                .lift_ms = held(.lift, values.v[comptime Table.find(names.lift_ms).?][deck]),
            },
            .locked = values.v[comptime Table.find(names.locked).?][deck] != 0,
        };
    }

    /// `kept` written as deck `deck`'s in `values`.
    pub fn into(kept: Kept, comptime Table: type, values: *Table.Values, deck: usize) void {
        values.set(comptime Table.find(names.brake_ms).?, deck, kept.times.brake_ms);
        values.set(comptime Table.find(names.start_ms).?, deck, kept.times.start_ms);
        values.set(comptime Table.find(names.lift_ms).?, deck, kept.times.lift_ms);
        values.set(comptime Table.find(names.locked).?, deck, @intFromBool(kept.locked));
    }
};

/// A deck's vinyl: its times, its lock, its knob's catch-up and what the knob sets.
pub const Vinyl = struct {
    times: Times = .{},
    /// Frozen: the knob sets nothing and no preset is taken; only the lock toggles.
    locked: bool = locked_row.default != 0,
    /// The knob's catch-up, its place read on the curve of what it sets.
    knob: catchup.Catch = .{},
    /// What the knob set when its catch was last worked out.
    sets: Knob = .brake,

    /// The time the knob sets as `knob`.
    pub fn of(self: Vinyl, knob: Knob) u32 {
        return switch (knob) {
            .brake => self.times.brake_ms,
            .start => self.times.start_ms,
            .lift => self.times.lift_ms,
        };
    }

    fn set(self: *Vinyl, knob: Knob, ms: u16) void {
        switch (knob) {
            .brake => self.times.brake_ms = ms,
            .start => self.times.start_ms = ms,
            .lift => self.times.lift_ms = ms,
        }
    }

    /// The curve of what the knob sets: a lift is set in tens to hundreds of milliseconds,
    /// so on the square; the brake and the start on the line.
    pub fn curve(knob: Knob) catchup.Curve {
        return switch (knob) {
            .brake, .start => .line,
            .lift => .square,
        };
    }

    /// The knob's line for `knob`, its top held to that time's row: the knob never sets a
    /// time its row does not keep.
    fn bounded(line: catchup.Line, knob: Knob) catchup.Line {
        return .{ .top = line.top, .band = line.band, .most = @min(line.most, most(knob)) };
    }

    /// What the knob sets is now `sets`: if that is not what it set, its place is read on
    /// the new time's curve, and it is caught only if it stands on that time.
    pub fn follow(self: *Vinyl, line: catchup.Line, sets: Knob) void {
        if (sets == self.sets) return;
        self.sets = sets;
        self.knob.follow(bounded(line, sets), curve(sets), self.of(sets));
    }

    /// The knob read at `reading`, as a change seen or, when `level`, as where it stands,
    /// setting `sets`. Locked, nothing moves, but a change is still seen.
    pub fn turned(self: *Vinyl, line: catchup.Line, reading: u16, level: bool, sets: Knob) catchup.Turned {
        self.follow(line, sets);
        const bound = bounded(line, sets);
        const caught = self.knob.caught;
        var ms = self.of(sets);
        const t = self.knob.turned(bound, curve(sets), &ms, reading, level);
        if (self.locked) {
            // the knob's place is still read, but nothing is caught or set
            self.knob.caught = caught;
            return .{ .seen = t.seen };
        }
        // held to its row's range (`bounded`)
        self.set(sets, @intCast(ms));
        return t;
    }

    /// A preset chosen: brake and start set together, and the knob catching up to them.
    /// Refused while locked.
    pub fn choose(self: *Vinyl, preset: Preset) void {
        if (self.locked) return;
        const t = preset.times();
        self.times.brake_ms = t.brake_ms;
        self.times.start_ms = t.start_ms;
        self.knob.uncatch(self.of(self.sets));
    }

    /// The lock toggled; unlocked, the knob catches up.
    pub fn toggleLock(self: *Vinyl) void {
        self.locked = !self.locked;
        if (!self.locked) self.knob.uncatch(self.of(self.sets));
    }

    /// What a drive kept, applied: the knob catches up to it.
    pub fn apply(self: *Vinyl, from: Kept) void {
        self.times = from.times;
        self.locked = from.locked;
        self.knob.uncatch(self.of(self.sets));
    }

    /// What a drive is to keep.
    pub fn kept(self: Vinyl) Kept {
        return .{ .times = self.times, .locked = self.locked };
    }
};

const testing = std.testing;

/// The XDJ-XZ's VINYL SPEED ADJUST, as zlktr-xz's tests have it: 1,023 readings, a band of
/// 8, 5,000 ms at the top.
const knob_line: catchup.Line = .{ .top = 1023, .band = 8, .most = 5_000 };
const band = knob_line.band;

/// The least reading of the knob that sets `ms` or more as the brake: 1,023 readings make
/// 5,000 milliseconds, so not every time has a reading.
fn readingOf(ms: u32) u16 {
    var r: u16 = 0;
    while (catchup.value(knob_line, .line, r) < ms) r += 1;
    return r;
}

/// The time the knob sets as the brake at the reading for `ms`.
fn heldAt(ms: u32) u16 {
    return @intCast(catchup.value(knob_line, .line, readingOf(ms)));
}

test "with JOG MODE the knob's place is read on the lift's line: a knob caught on the brake is not caught on the lift unless it stands on it" {
    var s: Vinyl = .{ .times = .{ .brake_ms = heldAt(1_000), .lift_ms = 100 } };
    _ = s.turned(knob_line, readingOf(1_000), true, .brake);
    try testing.expect(s.knob.caught);
    s.follow(knob_line, .lift);
    try testing.expectEqual(catchup.value(knob_line, .square, readingOf(1_000)), s.knob.place.?);
    try testing.expect(!s.knob.caught);
    // turned down past the lift's value on its own line: caught, and it sets the lift there
    var r = readingOf(1_000);
    while (catchup.value(knob_line, .square, r) > 100) r -= band + 1;
    try testing.expect(s.turned(knob_line, r, false, .lift).moved);
    try testing.expect(s.knob.caught);
    try testing.expectEqual(catchup.value(knob_line, .square, r), s.times.lift_ms);
    try testing.expectEqual(heldAt(1_000), s.times.brake_ms);
}

test "what the knob sets changing under it uncatches it: brake to start, start to lift, and back" {
    var s: Vinyl = .{ .times = .{ .brake_ms = heldAt(1_000), .start_ms = heldAt(3_000), .lift_ms = heldAt(100) } };
    _ = s.turned(knob_line, readingOf(1_000), true, .brake);
    try testing.expect(s.knob.caught);
    // SHIFT held: the start, which the knob is not on
    s.follow(knob_line, .start);
    try testing.expect(!s.knob.caught);
    try testing.expect(!s.turned(knob_line, readingOf(2_000), false, .start).moved);
    try testing.expectEqual(heldAt(3_000), s.times.start_ms);
    try testing.expectEqual(heldAt(1_000), s.times.brake_ms);
    try testing.expect(s.turned(knob_line, readingOf(3_500), false, .start).moved);
    try testing.expectEqual(heldAt(3_500), s.times.start_ms);
    // the jog's top held: the lift, caught when reached
    s.follow(knob_line, .lift);
    try testing.expect(!s.knob.caught);
    try testing.expect(s.turned(knob_line, readingOf(0), false, .lift).moved);
    try testing.expectEqual(heldAt(0), s.times.lift_ms);
    try testing.expectEqual(heldAt(3_500), s.times.start_ms);
    // back to the brake: caught only on it
    s.follow(knob_line, .brake);
    try testing.expect(!s.knob.caught);
    // the same target again changes nothing
    s.knob.caught = true;
    s.follow(knob_line, .brake);
    try testing.expect(s.knob.caught);
}

test "a preset sets brake and start, and the knob catches up to it; once caught a turn still sets that time" {
    var s: Vinyl = .{ .times = .{ .brake_ms = heldAt(1_000) } };
    _ = s.turned(knob_line, readingOf(1_000), true, .brake);
    s.choose(.power);
    try testing.expect(Preset.power.holds(s));
    try testing.expect(!s.knob.caught);
    try testing.expect(!s.turned(knob_line, readingOf(2_000), false, .brake).moved);
    try testing.expect(s.turned(knob_line, readingOf(4_500), false, .brake).moved);
    try testing.expectEqual(heldAt(4_500), s.times.brake_ms);
    try testing.expect(!Preset.power.holds(s));
}

test "locked, the knob sets nothing but still shows the overlay; unlocked, it catches up" {
    var s: Vinyl = .{ .times = .{ .brake_ms = heldAt(1_000) } };
    _ = s.turned(knob_line, readingOf(1_000), true, .brake);
    s.toggleLock();
    try testing.expectEqual(catchup.Turned{ .seen = true }, s.turned(knob_line, readingOf(3_000), false, .brake));
    try testing.expectEqual(heldAt(1_000), s.times.brake_ms);
    s.choose(.turntable);
    try testing.expectEqual(heldAt(1_000), s.times.brake_ms);
    s.toggleLock();
    try testing.expect(!s.knob.caught);
    try testing.expect(s.turned(knob_line, readingOf(500), false, .brake).moved);
    try testing.expectEqual(heldAt(500), s.times.brake_ms);
}

test "a drive's settings applied: each time and the lock, and the knob catching up; and kept as they are" {
    var s: Vinyl = .{};
    _ = s.turned(knob_line, readingOf(1_000), true, .brake);
    s.apply(.{ .times = .{ .brake_ms = 700, .start_ms = 2_000, .lift_ms = 300 }, .locked = false });
    try testing.expectEqual(Kept{ .times = .{ .brake_ms = 700, .start_ms = 2_000, .lift_ms = 300 }, .locked = false }, s.kept());
    try testing.expect(!s.knob.caught);
    try testing.expect(s.turned(knob_line, readingOf(500), false, .brake).moved);
    try testing.expectEqual(heldAt(500), s.times.brake_ms);
}

test "the presets are the table's: immediate, turntable, power, each in its rows' range" {
    try testing.expectEqual(PresetTimes{ .brake_ms = 0, .start_ms = 0 }, Preset.immediate.times());
    try testing.expectEqual(PresetTimes{ .brake_ms = 700, .start_ms = 700 }, Preset.turntable.times());
    try testing.expectEqual(PresetTimes{ .brake_ms = 4_000, .start_ms = 2_000 }, Preset.power.times());
    // the lift is never a preset's
    var s: Vinyl = .{ .times = .{ .lift_ms = 300 } };
    s.choose(.power);
    try testing.expectEqual(@as(u32, 300), s.times.lift_ms);
}

test "a deck's vinyl is kept in the settings table's vinyl rows, one deck at a time, its defaults the table's" {
    const Table = settings.Settings(2);
    var values = Table.Values.defaults();
    const fresh: Vinyl = .{};
    try testing.expectEqual(fresh.kept(), Kept.of(Table, &values, 0));
    try testing.expectEqual(@as(u32, 100), fresh.times.lift_ms);
    const kept: Kept = .{ .times = .{ .brake_ms = 700, .start_ms = 2_000, .lift_ms = 300 }, .locked = true };
    kept.into(Table, &values, 1);
    try testing.expectEqual(kept, Kept.of(Table, &values, 1));
    try testing.expectEqual(fresh.kept(), Kept.of(Table, &values, 0));
    try testing.expectEqual(@as(u32, 1), values.v[Table.find("vinyl.locked").?][1]);
    var s: Vinyl = .{};
    s.apply(Kept.of(Table, &values, 1));
    try testing.expectEqual(kept, s.kept());
}

test "a time past its row's range is held to the row's top, whether from a drive or a knob that reaches further" {
    var s: Vinyl = .{};
    const Table = settings.Settings(1);
    var values: Table.Values = .defaults();
    for ([_][]const u8{ names.brake_ms, names.start_ms, names.lift_ms }, [_]u32{ 9_000, std.math.maxInt(u32), 5_001 }) |name, ms| values.set(Table.find(name).?, 0, ms);
    s.apply(.of(Table, &values, 0));
    try testing.expectEqual(Kept{ .times = .{ .brake_ms = 5_000, .start_ms = 5_000, .lift_ms = 5_000 }, .locked = false }, s.kept());
    // a knob whose top would set 6,000 ms sets the row's 5,000
    const far: catchup.Line = .{ .top = 1023, .band = 8, .most = 6_000 };
    s = .{ .times = .{ .brake_ms = 0 } };
    _ = s.turned(far, 0, true, .brake);
    try testing.expect(s.turned(far, far.top, false, .brake).moved);
    try testing.expectEqual(most(.brake), s.times.brake_ms);
}

test "a Kept of nothing set is the rows' defaults, and what a new Vinyl keeps" {
    try std.testing.expectEqual((Vinyl{}).kept(), Kept{});
}
