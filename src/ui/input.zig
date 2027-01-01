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
    load_first,
    load_second,
};

pub const Input = extern struct {
    /// When it happened, on the monotonic clock.
    at: units.MonoNs,
    what: What,
    _: [3]u8 = @splat(0),
    of: Of,

    pub const What = enum(u8) { action, touch };

    /// Which field stands is `what`'s to say.
    pub const Of = extern union {
        action: Asked,
        touch: Touch,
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

    /// An input of the kind `what` that happened at `at`.
    pub fn happened(at: units.MonoNs, comptime what: What, value: @FieldType(Of, @tagName(what))) Input {
        var input: Input = .{ .at = at, .what = what, .of = .{ .bytes = @splat(0) } };
        @field(input.of, @tagName(what)) = value;
        return input;
    }
};

comptime {
    std.debug.assert(@sizeOf(Input) == constants.ui.input_bytes);
    for (.{ Input, Input.Asked, Input.Place, Input.Touch }) |T| @import("layout.zig").whole(T);
    std.debug.assert(@offsetOf(Input, "what") == 8);
    std.debug.assert(@offsetOf(Input, "of") == 12);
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
