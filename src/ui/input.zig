//! One thing that happened, as a source tells the interface (docs/spec/ui.md, "Inputs"): a
//! tag, its time and integers, of one size and layout on every target, so one crosses a
//! ring or a language boundary as it is.
const std = @import("std");
const constants = @import("../constants.zig");
const units = @import("../units.zig");

/// What a control asks of the interface.
pub const Action = enum(u8) {
    /// Put up the settings menu, or close it.
    menu,
    /// Put up the file browser, or close it.
    browser,
    /// Move the choice along the browser's page, or scroll the menu's rows: by `value` rows,
    /// towards the end when positive.
    next,
    /// Enter the chosen row of the browser, where it can be entered.
    activate,
    /// The chosen file into the first or the second deck; with the browser closed, put it up.
    /// This and `activate` on a row a wheel left out of sight bring the page back to it, and
    /// do no more.
    load_first,
    load_second,
};

pub const Input = extern struct {
    /// When it happened, on the monotonic clock.
    at: units.MonoNs,
    what: What,
    _: [3]u8 = @splat(0),
    of: Of,

    pub const What = enum(u8) { action, touch, motion, button, wheel, device, tick };

    /// Which field stands is `what`'s to say.
    pub const Of = extern union {
        action: Asked,
        touch: Touch,
        motion: Motion,
        button: Clicked,
        wheel: Wheel,
        device: Device,
        tick: Tick,
        /// All of it, so that no byte of an input is padding left unwritten.
        bytes: [12]u8,
    };

    /// `value` is how many, for a move; 1 for the rest.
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
    /// Whether a device of a kind is there: gone is said when the last of its kind goes.
    pub const Device = extern struct { kind: Kind, present: bool };
    /// 0 is the keyboard's, proposed.
    pub const Kind = enum(u8) { pointer = 1 };
    /// The time alone, sent when the model said one is due (`ui.due`).
    pub const Tick = extern struct {};

    /// An input of the kind `what` that happened at `at`.
    pub fn happened(at: units.MonoNs, comptime what: What, value: @FieldType(Of, @tagName(what))) Input {
        var input: Input = .{ .at = at, .what = what, .of = .{ .bytes = @splat(0) } };
        @field(input.of, @tagName(what)) = value;
        return input;
    }
};

comptime {
    std.debug.assert(@sizeOf(Input) == constants.ui.input_bytes);
    for (.{ Input, Input.Asked, Input.Place, Input.Touch, Input.Motion, Input.Clicked, Input.Wheel, Input.Device, Input.Tick }) |T| @import("layout.zig").whole(T);
    std.debug.assert(@offsetOf(Input, "what") == 8);
    std.debug.assert(@offsetOf(Input, "of") == 12);
    std.debug.assert(@sizeOf(Input.Motion) == 8 and @offsetOf(Input.Motion, "dy") == 4);
    std.debug.assert(@sizeOf(Input.Clicked) == 2 and @offsetOf(Input.Clicked, "down") == 1);
    std.debug.assert(@sizeOf(Input.Wheel) == 4);
    std.debug.assert(@sizeOf(Input.Device) == 2 and @offsetOf(Input.Device, "present") == 1);
    std.debug.assert(@sizeOf(Input.Tick) == 0);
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
    const numbers = [_]struct { Action, u8 }{ .{ .menu, 0 }, .{ .browser, 1 }, .{ .next, 2 }, .{ .activate, 3 }, .{ .load_first, 4 }, .{ .load_second, 5 } };
    try testing.expectEqual(numbers.len, std.enums.values(Action).len);
    inline for (numbers) |each| {
        const asked: Input = .happened(.from(1), .action, .{ .action = each[0] });
        try testing.expectEqualSlices(u8, &(.{ 0, 0, 0, 0, each[1], 0 } ++ int(@as(i16, 1)) ++ @as([8]u8, @splat(0))), tail(&asked));
    }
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
    const tick: Input = .happened(.from(1), .tick, .{});
    try testing.expectEqualSlices(u8, &(.{ 6, 0, 0, 0 } ++ @as([12]u8, @splat(0))), tail(&tick));
    try testing.expectEqualSlices(u8, &int(@as(u64, 1)), std.mem.asBytes(&tick)[0..8]);
}
