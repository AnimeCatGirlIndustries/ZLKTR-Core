//! The interface's state and the one function that changes it (docs/spec/ui.md, "The
//! model"). So far the cursor and which devices are there; `step` passes over the inputs
//! whose state is not built.
const std = @import("std");
const constants = @import("../constants.zig");
const units = @import("../units.zig");
const Input = @import("input.zig").Input;

/// The view a model's places are in, in pixels.
pub const View = struct { width: u15, height: u15 };

/// The cursor a pointing device moves.
pub const Cursor = extern struct {
    /// When it last moved.
    moved: units.MonoNs = .from(0),
    /// Its place in parts of a pixel (`constants.ui.cursor_parts`), so that a slow motion
    /// at a low speed adds up and is not rounded away.
    x: i32 = 0,
    y: i32 = 0,
    /// Whether the scene draws it. Never where the window system owns the cursor: there
    /// the place alone is kept.
    shown: bool = false,
    _: [7]u8 = @splat(0),

    /// The pixel it is on.
    pub fn place(cursor: *const Cursor) Input.Place {
        return .{ .x = @intCast(@divFloor(cursor.x, parts)), .y = @intCast(@divFloor(cursor.y, parts)) };
    }

    const parts = constants.ui.cursor_parts;

    /// Moved by a device's counts, `speed` parts of a pixel each, and held to the view.
    fn move(cursor: *Cursor, at: units.MonoNs, by: Input.Motion, speed: u8, view: View) void {
        cursor.x = held(cursor.x +| by.dx *| speed, view.width);
        cursor.y = held(cursor.y +| by.dy *| speed, view.height);
        cursor.moved = at;
        cursor.shown = true;
    }

    /// Put at a place the window system gave.
    fn put(cursor: *Cursor, at: units.MonoNs, to: Input.Place, view: View) void {
        cursor.x = held(@as(i32, to.x) * parts, view.width);
        cursor.y = held(@as(i32, to.y) * parts, view.height);
        cursor.moved = at;
        cursor.shown = false;
    }

    fn held(to: i32, pixels: u15) i32 {
        return std.math.clamp(to, 0, @as(i32, pixels) * parts - 1);
    }

    /// When it is to be hidden, while it is shown.
    fn hides(cursor: *const Cursor) ?units.MonoNs {
        return if (cursor.shown) cursor.moved.after(constants.ui.cursor_hide_ms * constants.time.ns_per_ms) else null;
    }
};

/// Whether at least one device of a kind is there.
pub const Devices = extern struct { keyboard: bool = false, pointer: bool = false };

pub const Model = extern struct {
    cursor: Cursor = .{},
    devices: Devices = .{},
    _: [6]u8 = @splat(0),
};

/// What an input left to its caller.
pub const Stepped = struct {
    /// What a reader of the model would see differs: publish it.
    changed: bool,
    /// Send a `tick` at this time; none, and no timer is needed. It replaces the last one.
    tick_at: ?units.MonoNs,
};

/// The model after one input. `speed` is the setting `pointer.speed`.
pub fn step(model: *Model, input: *const Input, view: View, speed: u8) Stepped {
    const cursor = &model.cursor;
    const was = .{ cursor.place(), cursor.shown, model.devices };
    switch (input.what) {
        .motion => cursor.move(input.at, input.of.motion, speed, view),
        .place => cursor.put(input.at, input.of.place, view),
        .touch => cursor.shown = false,
        .device => switch (input.of.device.kind) {
            .keyboard => model.devices.keyboard = input.of.device.present,
            .pointer => {
                model.devices.pointer = input.of.device.present;
                if (!input.of.device.present) cursor.shown = false;
            },
        },
        .tick => if (cursor.hides()) |at| {
            if (input.at.value() >= at.value()) cursor.shown = false;
        },
        .action, .key, .text, .button, .wheel => {},
    }
    return .{
        .changed = !std.meta.eql(was, .{ cursor.place(), cursor.shown, model.devices }),
        .tick_at = cursor.hides(),
    };
}

const testing = std.testing;
const panel: View = .{ .width = 800, .height = 480 };
const hide_ns = constants.ui.cursor_hide_ms * constants.time.ns_per_ms;

fn moved(model: *Model, at: u64, dx: i32, dy: i32, speed: u8) Stepped {
    return step(model, &.happened(.from(at), .motion, .{ .dx = dx, .dy = dy }), panel, speed);
}

test "motion moves the cursor by its speed, shows it, and is held to the view" {
    var model: Model = .{};
    // speed 5 is a pixel a count
    try testing.expect(moved(&model, 1, 40, 30, 5).changed);
    try testing.expectEqual(Input.Place{ .x = 40, .y = 30 }, model.cursor.place());
    try testing.expect(model.cursor.shown);
    _ = moved(&model, 2, 10_000, -10_000, 5);
    try testing.expectEqual(Input.Place{ .x = 799, .y = 0 }, model.cursor.place());
    // the largest counts a device can send neither wrap nor leave the view
    _ = moved(&model, 3, std.math.minInt(i32), std.math.maxInt(i32), 9);
    try testing.expectEqual(Input.Place{ .x = 0, .y = 479 }, model.cursor.place());
}

test "at the least speed five counts are a pixel, however they come, and less than one changes nothing shown" {
    var model: Model = .{};
    _ = moved(&model, 1, 0, 0, 1);
    for (0..4) |n| try testing.expect(!moved(&model, 2 + n, 1, 0, 1).changed);
    try testing.expect(moved(&model, 6, 1, 0, 1).changed);
    try testing.expectEqual(@as(i16, 1), model.cursor.place().x);
}

test "the cursor is hidden a while after its last motion, and the tick asked for is that moment" {
    var model: Model = .{};
    try testing.expectEqual(hide_ns + 10, moved(&model, 10, 1, 1, 5).tick_at.?.value());
    // held at an edge it does not move, and is in use all the same
    const later = moved(&model, 500, -100, -100, 5);
    try testing.expectEqual(hide_ns + 500, later.tick_at.?.value());
    // a tick from before that motion comes early: nothing changes and it is asked for again
    const early = step(&model, &.happened(.from(hide_ns + 10), .tick, 0), panel, 5);
    try testing.expect(!early.changed and model.cursor.shown);
    try testing.expectEqual(hide_ns + 500, early.tick_at.?.value());
    const due = step(&model, &.happened(.from(hide_ns + 500), .tick, 0), panel, 5);
    try testing.expect(due.changed and !model.cursor.shown);
    try testing.expectEqual(null, due.tick_at);
}

test "a touch hides the cursor and leaves its place; the next motion goes on from there" {
    var model: Model = .{};
    _ = moved(&model, 1, 100, 100, 5);
    const touched = step(&model, &.happened(.from(2), .touch, .{ .place = .{ .x = 5, .y = 5 }, .phase = .press }), panel, 5);
    try testing.expect(touched.changed and !model.cursor.shown and touched.tick_at == null);
    _ = moved(&model, 3, 1, 0, 5);
    try testing.expectEqual(Input.Place{ .x = 101, .y = 100 }, model.cursor.place());
}

test "a place from a window system is kept, held to the view, and the scene draws no cursor" {
    var model: Model = .{};
    const put = step(&model, &.happened(.from(1), .place, .{ .x = 900, .y = -4 }), panel, 5);
    try testing.expect(put.changed and !model.cursor.shown and put.tick_at == null);
    try testing.expectEqual(Input.Place{ .x = 799, .y = 0 }, model.cursor.place());
}

test "a device is there or gone; a pointing device pulled takes the cursor with it" {
    var model: Model = .{};
    const here = Input.happened(.from(1), .device, .{ .kind = .pointer, .present = true });
    try testing.expect(step(&model, &here, panel, 5).changed);
    // the same again changes nothing
    try testing.expect(!step(&model, &here, panel, 5).changed);
    _ = step(&model, &.happened(.from(2), .device, .{ .kind = .keyboard, .present = true }), panel, 5);
    _ = moved(&model, 3, 1, 1, 5);
    const gone = step(&model, &.happened(.from(4), .device, .{ .kind = .pointer, .present = false }), panel, 5);
    try testing.expect(gone.changed and gone.tick_at == null and !model.cursor.shown);
    try testing.expectEqual(Devices{ .keyboard = true, .pointer = false }, model.devices);
}
