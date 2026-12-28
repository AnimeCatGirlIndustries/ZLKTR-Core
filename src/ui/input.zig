//! One thing that happened, as a source tells the interface (docs/spec/ui.md, "Inputs"): a
//! tag, its time and integers, of one size and layout on every target, so one crosses a
//! ring or a language boundary as it is.
const std = @import("std");
const constants = @import("../constants.zig");
const keys = @import("keys.zig");
const units = @import("../units.zig");

pub const Input = extern struct {
    /// When it happened, on the monotonic clock.
    at: units.MonoNs,
    what: What,
    _: [3]u8 = @splat(0),
    of: Of,

    pub const What = enum(u8) { action, key, text, motion, button, wheel, place, touch, device, tick };

    /// Which field stands is `what`'s to say.
    pub const Of = extern union {
        action: Asked,
        key: Pressed,
        /// One Unicode scalar.
        text: u32,
        motion: Motion,
        button: Clicked,
        /// Notches, positive towards a list's end: a wheel turned towards the hand.
        wheel: i32,
        place: Place,
        touch: Touch,
        device: Device,
        /// A tick carries its time alone.
        tick: u32,
        /// All of it, so that no byte of an input is padding left unwritten.
        bytes: [12]u8,
    };

    /// `value` is how many, for the moves; 1 for the rest.
    /// A control's level at its link's first reply is not an asking: its source sends none.
    pub const Asked = extern struct { action: keys.Action, _: u8 = 0, value: i16 = 1 };
    pub const Pressed = extern struct { key: keys.Key, with: keys.Modifiers = .{}, edge: Edge = .down };
    pub const Edge = enum(u8) { down, up, repeat };
    /// In the device's own counts, right and down positive.
    pub const Motion = extern struct { dx: i32, dy: i32 };
    pub const Clicked = extern struct { button: Button, down: bool };
    pub const Button = enum(u8) { primary, secondary, middle };
    /// Pixels of the view from its top left.
    pub const Place = extern struct { x: i16, y: i16 };
    pub const Touch = extern struct { place: Place, phase: Phase, _: u8 = 0 };
    pub const Phase = enum(u8) { press, move, release };
    pub const Device = extern struct { kind: Kind, present: bool };
    pub const Kind = enum(u8) { keyboard, pointer };

    /// An input of the kind `what` that happened at `at`.
    pub fn happened(at: units.MonoNs, comptime what: What, value: @FieldType(Of, @tagName(what))) Input {
        var input: Input = .{ .at = at, .what = what, .of = .{ .bytes = @splat(0) } };
        @field(input.of, @tagName(what)) = value;
        return input;
    }
};

comptime {
    std.debug.assert(@sizeOf(Input) == constants.ui.input_bytes);
    for (.{ Input, Input.Asked, Input.Pressed, Input.Motion, Input.Clicked, Input.Place, Input.Touch, Input.Device }) |T| @import("layout.zig").whole(T);
    // the layout a C declaration states
    std.debug.assert(@offsetOf(Input, "what") == 8);
    std.debug.assert(@offsetOf(Input, "of") == 12);
}

const testing = std.testing;

test "an input carries its kind, its time and its value" {
    const pressed: Input = .happened(.from(7), .key, .{ .key = .f1, .with = .{ .shift = true } });
    try testing.expectEqual(@as(u64, 7), pressed.at.value());
    try testing.expectEqual(Input.What.key, pressed.what);
    try testing.expectEqual(keys.Key.f1, pressed.of.key.key);
    try testing.expectEqual(Input.Edge.down, pressed.of.key.edge);
    const moved: Input = .happened(.from(8), .motion, .{ .dx = 7, .dy = -3 });
    try testing.expectEqual(@as(i32, -3), moved.of.motion.dy);
}

test "the same input is the same bytes, whatever its kind's size" {
    const one: Input = .happened(.from(9), .device, .{ .kind = .pointer, .present = true });
    const other: Input = .happened(.from(9), .device, .{ .kind = .pointer, .present = true });
    try testing.expectEqualSlices(u8, std.mem.asBytes(&one), std.mem.asBytes(&other));
}
