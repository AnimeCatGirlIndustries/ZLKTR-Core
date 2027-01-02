//! One thing that happened, as a source tells the interface (docs/spec/ui.md, "Inputs"): a
//! tag, its time and integers, of one size and layout on every target, so one crosses a
//! ring or a language boundary as it is.
const std = @import("std");
const constants = @import("../constants.zig");
const keys = @import("keys.zig");
const Refused = @import("../deck/model.zig").Refused;
const units = @import("../units.zig");

/// What a control or a key asks of the interface.
pub const Action = enum(u8) {
    /// Put up the settings menu, or close it.
    menu,
    /// Put up the file browser, or close it.
    browser,
    /// Move the selection along the list it is in, by `value` places, towards the end when
    /// positive: the browser's page or the menu's rows. Nothing with the decks alone.
    next,
    /// Press the selection: what a finger's press on it does, but for the browser's chosen
    /// row, which is entered.
    activate,
    /// The chosen file into the first or the second deck; with the browser closed, put it up.
    load_first,
    load_second,
    /// Move the selection one place that way, as a pointing device's roll does.
    go_up,
    go_down,
    go_left,
    go_right,
    /// Move the selection to the next target in reading order, or the one before, and past a
    /// section's last into the next section.
    object_next,
    object_previous,
    /// Move to the next section of the view that is up, or the one before.
    section_next,
    section_previous,
    /// Put up the next of the three views, or the one before: the browser, the decks and the
    /// menu, round.
    view_next,
    view_previous,
    /// The browser's next page or its last; the menu's rows by as many as are in sight.
    page_next,
    page_previous,
    /// One step back; kept down in the browser for `constants.ui.back_hold_ms`, its first page.
    back,
    /// The decks, whatever is over them.
    home,
    /// The first or the second source's drive let go, by a control kept down: `value` is 1 as
    /// it goes down and 0 as it comes up, and the step times it
    /// (`constants.ui.eject_hold_ms`).
    eject_first,
    eject_second,
    /// The browser put up on the first or the second source, at its first level, or at the
    /// sources where that one is not there.
    source_first,
    source_second,

    /// Whether a held key's repeats ask it again: a move does, and nothing that presses,
    /// puts up or closes.
    pub fn repeats(action: Action) bool {
        return switch (action) {
            .next, .go_up, .go_down, .go_left, .go_right, .object_next, .object_previous, .page_next, .page_previous => true,
            .menu, .browser, .activate, .load_first, .load_second, .section_next, .section_previous, .view_next, .view_previous, .back, .home, .eject_first, .eject_second, .source_first, .source_second => false,
        };
    }

    /// Whether keeping its control down is a meaning of its own, so that its coming up is told
    /// too.
    pub fn holds(action: Action) bool {
        return switch (action) {
            .back, .eject_first, .eject_second => true,
            else => false,
        };
    }
};

pub const Input = extern struct {
    /// When it happened, on the monotonic clock.
    at: units.MonoNs,
    what: What,
    _: [3]u8 = @splat(0),
    of: Of,

    /// A tick says only that it is as late as its time.
    pub const What = enum(u8) { action, touch, motion, button, wheel, device, key, tick, deck_refused };

    /// Which field stands is `what`'s to say.
    pub const Of = extern union {
        action: Asked,
        touch: Touch,
        motion: Motion,
        button: Clicked,
        wheel: Wheel,
        device: Device,
        key: Pressed,
        deck_refused: Refusal,
        /// All of it, so that no byte of an input is padding left unwritten.
        bytes: [12]u8,
    };

    /// `value` is how many, for `next`; 1 going down and 0 coming up, for an action with a
    /// hold; 1 for the rest.
    /// A control's level at its link's first reply is not an asking: its source sends none.
    pub const Asked = extern struct { action: Action, _: u8 = 0, value: i16 = 1 };
    /// Pixels of the view from its top left.
    pub const Place = extern struct { x: i16, y: i16 };
    pub const Touch = extern struct { place: Place, phase: Phase, _: u8 = 0 };
    /// A press is the place a finger settled on, which acts. A move is any other report of a
    /// finger that is down: it keeps up the panel it is on and acts on nothing.
    pub const Phase = enum(u8) { press, move };
    /// A pointing device's motion in its own counts, summed since the last: right and down
    /// positive.
    pub const Motion = extern struct { dx: i32, dy: i32 };
    /// A pointing device's button gone down or up.
    pub const Clicked = extern struct { button: Button, down: bool };
    pub const Button = enum(u8) { primary, secondary, middle };
    /// A wheel's notches, positive towards a list's end.
    pub const Wheel = extern struct { notches: i32 };
    /// Whether a device of a kind is there. Gone is said of any that goes, and lets go what
    /// the kind held; while another of the kind is there, that is said next.
    pub const Device = extern struct { kind: Kind, present: bool };
    /// 0 is the keyboard's, proposed.
    pub const Kind = enum(u8) { pointer = 1 };

    /// A keyboard's key gone down or up, with the modifiers held. `repeat` is a key that is
    /// still down, told again by its keyboard.
    pub const Pressed = extern struct { key: keys.Key, with: keys.With = .{}, down: bool = true, repeat: bool = false };

    /// A press that a deck's state refused, by the deck's number, and why. It is no hand's input
    /// to the interface: only what that deck's band says follows from it.
    pub const Refusal = extern struct { deck: u8, why: Refused };

    /// An input of the kind `what` that happened at `at`.
    pub fn happened(at: units.MonoNs, comptime what: What, value: @FieldType(Of, @tagName(what))) Input {
        var input: Input = .{ .at = at, .what = what, .of = .{ .bytes = @splat(0) } };
        @field(input.of, @tagName(what)) = value;
        return input;
    }

    /// The time alone: what a hold waits for.
    pub fn tick(at: units.MonoNs) Input {
        return .{ .at = at, .what = .tick, .of = .{ .bytes = @splat(0) } };
    }
};

comptime {
    std.debug.assert(@sizeOf(Input) == constants.ui.input_bytes);
    for (.{ Input, Input.Asked, Input.Place, Input.Touch, Input.Motion, Input.Clicked, Input.Wheel, Input.Device, Input.Pressed, Input.Refusal }) |T| @import("layout.zig").whole(T);
    std.debug.assert(@offsetOf(Input, "what") == 8);
    std.debug.assert(@offsetOf(Input, "of") == 12);
    std.debug.assert(@sizeOf(Input.Motion) == 8 and @offsetOf(Input.Motion, "dy") == 4);
    std.debug.assert(@sizeOf(Input.Clicked) == 2 and @offsetOf(Input.Clicked, "down") == 1);
    std.debug.assert(@sizeOf(Input.Wheel) == 4);
    std.debug.assert(@sizeOf(Input.Pressed) == 4 and @offsetOf(Input.Pressed, "with") == 1 and @offsetOf(Input.Pressed, "down") == 2);
    std.debug.assert(@sizeOf(Input.Device) == 2 and @offsetOf(Input.Device, "present") == 1);
}

const testing = std.testing;

test "an input carries its kind, its time and its value" {
    const turned: Input = .happened(.from(7), .action, .{ .action = .next, .value = -3 });
    try testing.expectEqual(@as(u64, 7), turned.at.value());
    try testing.expectEqual(Input.What.action, turned.what);
    try testing.expectEqual(@as(i16, -3), turned.of.action.value);
    const touched: Input = .happened(.from(8), .touch, .{ .place = .{ .x = 7, .y = -3 }, .phase = .move });
    try testing.expectEqual(@as(i16, -3), touched.of.touch.place.y);
}

test "the same input is the same bytes, whatever its kind's size" {
    const one: Input = .happened(.from(9), .action, .{ .action = .menu });
    const other: Input = .happened(.from(9), .action, .{ .action = .menu });
    try testing.expectEqualSlices(u8, std.mem.asBytes(&one), std.mem.asBytes(&other));
}

/// The bytes of an input after its time.
fn tail(input: *const Input) *const [16]u8 {
    return std.mem.asBytes(input)[8..24];
}

test "a control's and a finger's inputs are their tag, three bytes of nothing, their fields where the layout says and nothing after; each action is its number" {
    const int = std.mem.toBytes;
    const turned: Input = .happened(.from(1), .action, .{ .action = .next, .value = -3 });
    try testing.expectEqualSlices(u8, &(.{ 0, 0, 0, 0, 2, 0 } ++ int(@as(i16, -3)) ++ @as([8]u8, @splat(0))), tail(&turned));
    const pressed: Input = .happened(.from(1), .touch, .{ .place = .{ .x = 7, .y = -3 }, .phase = .press });
    try testing.expectEqualSlices(u8, &(.{ 1, 0, 0, 0 } ++ int(@as(i16, 7)) ++ int(@as(i16, -3)) ++ @as([8]u8, @splat(0))), tail(&pressed));
    const slid: Input = .happened(.from(1), .touch, .{ .place = .{ .x = -2, .y = 300 }, .phase = .move });
    try testing.expectEqualSlices(u8, &(.{ 1, 0, 0, 0 } ++ int(@as(i16, -2)) ++ int(@as(i16, 300)) ++ .{ 1, 0 } ++ @as([6]u8, @splat(0))), tail(&slid));
    const numbers = [_]struct { Action, u8 }{ .{ .menu, 0 }, .{ .browser, 1 }, .{ .next, 2 }, .{ .activate, 3 }, .{ .load_first, 4 }, .{ .load_second, 5 }, .{ .go_up, 6 }, .{ .go_down, 7 }, .{ .go_left, 8 }, .{ .go_right, 9 }, .{ .object_next, 10 }, .{ .object_previous, 11 }, .{ .section_next, 12 }, .{ .section_previous, 13 }, .{ .view_next, 14 }, .{ .view_previous, 15 }, .{ .page_next, 16 }, .{ .page_previous, 17 }, .{ .back, 18 }, .{ .home, 19 }, .{ .eject_first, 20 }, .{ .eject_second, 21 }, .{ .source_first, 22 }, .{ .source_second, 23 } };
    try testing.expectEqual(numbers.len, std.enums.values(Action).len);
    inline for (numbers) |each| {
        const asked: Input = .happened(.from(1), .action, .{ .action = each[0] });
        try testing.expectEqualSlices(u8, &(.{ 0, 0, 0, 0, each[1], 0 } ++ int(@as(i16, 1)) ++ @as([8]u8, @splat(0))), tail(&asked));
    }
}

test "a tick is its time, its tag and nothing after" {
    const ticked: Input = .tick(.from(9));
    try testing.expectEqual(@as(u64, 9), ticked.at.value());
    try testing.expectEqualSlices(u8, &(.{7} ++ @as([15]u8, @splat(0))), tail(&ticked));
}

test "a deck's refusal is its tag, three bytes of nothing, the deck and why, and nothing after; each reason is its number" {
    const refused: Input = .happened(.from(1), .deck_refused, .{ .deck = 1, .why = .grid_to_come });
    try testing.expectEqualSlices(u8, &(.{ 8, 0, 0, 0, 1, 2 } ++ @as([10]u8, @splat(0))), tail(&refused));
    const numbers = [_]Refused{ .no_track, .no_grid, .grid_to_come, .must_play, .nothing_there, .stored_already, .full, .too_short, .out_of_track, .moved, .unreadable };
    try testing.expectEqualSlices(Refused, &numbers, std.enums.values(Refused));
}

test "a key's input is its tag, three bytes of nothing, its key, its modifiers a bit each, down and a repeat; each key is its number" {
    const pressed: Input = .happened(.from(1), .key, .{ .key = .tab, .with = .{ .shift = true, .super = true } });
    try testing.expectEqualSlices(u8, &(.{ 6, 0, 0, 0, 42, 0b1001, 1, 0 } ++ @as([8]u8, @splat(0))), tail(&pressed));
    const held: Input = .happened(.from(1), .key, .{ .key = .f12, .with = .{ .control = true, .alt = true }, .down = false, .repeat = true });
    try testing.expectEqualSlices(u8, &(.{ 6, 0, 0, 0, 61, 0b0110, 0, 1 } ++ @as([8]u8, @splat(0))), tail(&held));
    const numbers = [_]struct { keys.Key, u8 }{ .{ .a, 0 }, .{ .z, 25 }, .{ .@"0", 26 }, .{ .@"9", 35 }, .{ .up, 36 }, .{ .right, 39 }, .{ .enter, 40 }, .{ .space, 49 }, .{ .f1, 50 } };
    for (numbers) |each| try testing.expectEqual(each[1], @backingInt(each[0]));
}

test "a pointing device's inputs are their tag, three bytes of nothing, their integers where the layout says and nothing after" {
    const int = std.mem.toBytes;
    const moved: Input = .happened(.from(1), .motion, .{ .dx = 7, .dy = -3 });
    try testing.expectEqualSlices(u8, &(.{ 2, 0, 0, 0 } ++ int(@as(i32, 7)) ++ int(@as(i32, -3)) ++ .{ 0, 0, 0, 0 }), tail(&moved));
    const clicked: Input = .happened(.from(1), .button, .{ .button = .middle, .down = true });
    try testing.expectEqualSlices(u8, &(.{ 3, 0, 0, 0, 2, 1 } ++ @as([10]u8, @splat(0))), tail(&clicked));
    const turned: Input = .happened(.from(1), .wheel, .{ .notches = -2 });
    try testing.expectEqualSlices(u8, &(.{ 4, 0, 0, 0 } ++ int(@as(i32, -2)) ++ @as([8]u8, @splat(0))), tail(&turned));
    const here: Input = .happened(.from(1), .device, .{ .kind = .pointer, .present = true });
    try testing.expectEqualSlices(u8, &(.{ 5, 0, 0, 0, 1, 1 } ++ @as([10]u8, @splat(0))), tail(&here));
    try testing.expectEqualSlices(u8, &int(@as(u64, 1)), std.mem.asBytes(&here)[0..8]);
}
