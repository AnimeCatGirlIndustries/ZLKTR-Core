//! The interface's state and the one function that changes it (docs/spec/ui.md, "The
//! model"). So far the cursor and what is under it, the panel over the decks, the menu's
//! tab, the file browser, the decks' panels, the pairing box, and which devices are there;
//! `step` passes over the inputs whose state is not built.
const std = @import("std");
const constants = @import("../constants.zig");
const units = @import("../units.zig");
const Browser = @import("browser.zig").Browser;
const Effects = @import("effect.zig").Effects;
const Input = @import("input.zig").Input;
const Listing = @import("browser.zig").Listing;
const keys = @import("keys.zig");
const Showing = @import("target.zig").Showing;
const Target = @import("target.zig").Target;

/// The view a model's places are in, in pixels.
pub const View = struct { width: u15, height: u15 };

/// The cursor a pointing device moves.
pub const Cursor = extern struct {
    /// When it last moved or a button of its device was pressed.
    moved: units.MonoNs = .from(0),
    /// Its place in parts of a pixel (`constants.ui.cursor_parts`), so that a slow motion
    /// at a low speed adds up and is not rounded away.
    x: i32 = 0,
    y: i32 = 0,
    /// Whether the scene draws it. Never where the window system owns the cursor: there
    /// the place alone is kept.
    shown: bool = false,
    /// Whether a pointer is in use, so that what is under it is marked: while the cursor is
    /// shown, and from a window system's place until a touch or its device's going.
    live: bool = false,
    _: [6]u8 = @splat(0),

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
        cursor.live = true;
    }

    /// Put at a place the window system gave.
    fn put(cursor: *Cursor, at: units.MonoNs, to: Input.Place, view: View) void {
        cursor.x = held(@as(i32, to.x) * parts, view.width);
        cursor.y = held(@as(i32, to.y) * parts, view.height);
        cursor.moved = at;
        cursor.shown = false;
        cursor.live = true;
    }

    /// A button pressed: the pointer is in use. A cursor that was hidden is shown where it
    /// is. Whether the press is to act: not one that only brought the cursor back, whose
    /// place nobody saw.
    fn clicked(cursor: *Cursor, at: units.MonoNs) bool {
        const seen_there = cursor.live;
        cursor.moved = at;
        if (!seen_there) cursor.shown = true;
        cursor.live = true;
        return seen_there;
    }

    fn hide(cursor: *Cursor) void {
        cursor.shown = false;
        cursor.live = false;
    }

    fn held(to: i32, pixels: u15) i32 {
        return std.math.clamp(to, 0, @as(i32, pixels) * parts - 1);
    }

    /// When it is to be hidden, while it is shown.
    fn hides(cursor: *const Cursor) ?units.MonoNs {
        return if (cursor.shown) cursor.moved.after(constants.ui.cursor_hide_ms * constants.time.ns_per_ms) else null;
    }
};

/// A deck's brake, start and lift panel in time, as `scene.overlay_times` reads it: when it
/// last began to grow, and when it was last adjusted; 0 is never.
pub const Panel = extern struct {
    shown: units.MonoNs = .from(0),
    adjusted: units.MonoNs = .from(0),

    fn times(panel: Panel, comptime S: type) S.overlay_times.Times {
        return .{ .shown_ns = panel.shown.value(), .adjusted_ns = panel.adjusted.value() };
    }

    /// Opened, or kept up.
    fn adjust(panel: *Panel, comptime S: type, at: units.MonoNs) void {
        const now = panel.times(S).adjust(at.value());
        panel.* = .{ .shown = .from(now.shown_ns), .adjusted = .from(now.adjusted_ns) };
    }

    /// When it next becomes whole or stops being so: its parts can be pressed between.
    fn turns(panel: Panel, comptime S: type, at: units.MonoNs) ?units.MonoNs {
        return .from(panel.times(S).turns(at.value()) orelse return null);
    }
};

/// What the pairing box is up for: a code that stands, or for a while one that ended.
pub const Pairing = extern struct {
    /// When the last code ended; read only when `ended`.
    ended_at: units.MonoNs = .from(0),
    standing: bool = false,
    ended: bool = false,
    _: [6]u8 = @splat(0),

    fn up(pairing: Pairing, comptime S: type, at: units.MonoNs) bool {
        return S.targets.pairingUp(pairing.standing, pairing.end(), at.value());
    }

    /// When it goes, while it is up for a code that ended.
    fn goes(pairing: Pairing, comptime S: type, at: units.MonoNs) ?units.MonoNs {
        return .from(S.targets.pairingGoes(pairing.standing, pairing.end(), at.value()) orelse return null);
    }

    fn end(pairing: Pairing) ?u64 {
        return if (pairing.ended) pairing.ended_at.value() else null;
    }
};

/// Whether at least one device of a kind is there.
pub const Devices = extern struct { keyboard: bool = false, pointer: bool = false };

pub const Model = extern struct {
    cursor: Cursor = .{},
    /// What is under the pointer while one is in use. It is marked and nothing else: the
    /// focus stays where it is.
    hot: Target = .{},
    /// The panel over the decks: one at a time.
    over: Showing.Over = .none,
    browser: Browser = .{},
    devices: Devices = .{},
    /// The menu's tab, by its number: the one shown, and the one it opens on.
    tab: u8 = 0,
    _: u8 = 0,
    /// Each deck's, by the deck's number.
    panels: [decks]Panel = @splat(.{}),
    pairing: Pairing = .{},

    pub const decks = 2;

    /// What is over the decks at a time.
    pub fn showing(model: *const Model, comptime S: type, at: units.MonoNs) Showing {
        comptime std.debug.assert(S.deck_count == decks);
        var is: Showing = .{ .over = model.over, .pairing = model.pairing.up(S, at) };
        for (model.panels, 0..) |panel, deck| {
            if (panel.times(S).whole(at.value())) is.panels |= @as(u8, 1) << @intCast(deck);
        }
        return is;
    }

    /// What is at a place at a time.
    fn on(model: *const Model, comptime S: type, at: units.MonoNs, place: Input.Place) Target {
        return S.targets.at(place.x, place.y, model.showing(S, at));
    }

    /// A deck's panel or its opener touched: the panel opened, or kept up.
    fn keep(model: *Model, comptime S: type, at: units.MonoNs, target: Target) void {
        switch (target.kind) {
            .opener, .part, .panel => model.panels[target.deck].adjust(S, at),
            else => {},
        }
    }

    /// When what is shown next changes by itself.
    fn due(model: *const Model, comptime S: type, at: units.MonoNs) ?units.MonoNs {
        var next: ?units.MonoNs = null;
        for ([_]?units.MonoNs{ model.cursor.hides(), model.pairing.goes(S, at), model.panels[0].turns(S, at), model.panels[1].turns(S, at) }) |each| {
            const turn = each orelse continue;
            if (next == null or turn.value() < next.?.value()) next = turn;
        }
        return next;
    }

    fn put(model: *Model, over: Showing.Over) void {
        if (over == .browser) model.browser.opened();
        model.over = over;
    }

    /// What an action does, whether a control or a key asked it.
    fn act(model: *Model, comptime S: type, asked: Input.Asked, effects: *Effects) void {
        const browser = &model.browser;
        switch (asked.action) {
            .menu => model.put(if (model.over == .menu) .none else .menu),
            .browser => model.put(if (model.over == .browser) .none else .browser),
            .back => model.put(.none),
            // with the browser closed a load opens it, so that a file can be chosen
            .load_first, .load_second => if (model.over != .browser) {
                model.put(.browser);
            } else browser.load(@intFromBool(asked.action == .load_second), S.targets.browser_rows_fit, effects),
            .tab_next, .tab_previous => if (model.over == .menu) {
                const by: i32 = if (asked.action == .tab_next) 1 else -1;
                model.tab = @intCast(std.math.clamp(@as(i32, model.tab) + by, 0, S.layout.menu_tabs - 1));
            },
            else => if (model.over == .browser) switch (asked.action) {
                .next => browser.move(asked.value, S.targets.browser_rows_fit),
                .previous => browser.move(-@as(i32, asked.value), S.targets.browser_rows_fit),
                .page_next => browser.turn(.next, effects),
                .page_previous => browser.turn(.previous, effects),
                .activate => browser.open(S.targets.browser_rows_fit, effects),
                else => {},
            },
        }
    }

    /// What a press on a target does, however it was reached.
    fn press(model: *Model, comptime S: type, target: Target, effects: *Effects) void {
        const browser = &model.browser;
        switch (target.kind) {
            .browser_row => browser.choose(target.index),
            .browser_row_end => browser.end(target.index, effects),
            .browser_button => switch (@as(S.targets.BrowserPart, @fromBackingInt(@intCast(target.index)))) {
                .close => model.put(.none),
                .open => browser.open(S.targets.browser_rows_fit, effects),
                .up => browser.turn(.up, effects),
                .previous => browser.turn(.previous, effects),
                .next => browser.turn(.next, effects),
                .refresh => browser.turn(.refresh, effects),
            },
            .part => effects.add(.asked(.part, .{ .deck = target.deck, .row = target.index })),
            .pairing => if (@as(S.targets.PairingPart, @fromBackingInt(target.index)) == .cancel and model.pairing.standing) effects.add(.asked(.cancel, .{})),
            .menu_tab => model.tab = target.index,
            .none, .opener, .panel, .menu_row => {},
        }
    }
};

comptime {
    for (.{ Cursor, Devices, Panel, Pairing, Model }) |T| @import("layout.zig").whole(T);
    std.debug.assert(@sizeOf(Model) <= constants.ui.model_most_bytes);
}

/// What an input left to its caller.
pub const Stepped = struct {
    /// The model's value differs, but for the cursor's own bookkeeping: publish it. What the
    /// time alone changes (a panel's growing, the pairing box's end) is not in it: the drawing
    /// finds that from the same model.
    changed: bool,
    /// Send a `tick` at this time; none, and no timer is needed. It replaces the last one.
    tick_at: ?units.MonoNs,
};

/// The model after one input. `S` is the scene at the target's layout, whose targets say
/// what is where; `speed` is the setting `pointer.speed`; `effects` is what this input
/// leaves, in place of what it held.
pub fn step(comptime S: type, model: *Model, input: *const Input, speed: u8, effects: *Effects) Stepped {
    const view: View = .{ .width = S.layout.panel_width, .height = S.layout.panel_height };
    const cursor = &model.cursor;
    const was = seen(model);
    effects.count = 0;
    switch (input.what) {
        .action => model.act(S, input.of.action, effects),
        .key => {
            const of = input.of.key;
            if (of.edge != .up) if (keys.asked(of.key, of.with, of.edge == .repeat)) |action| model.act(S, .{ .action = action }, effects);
        },
        .motion => cursor.move(input.at, input.of.motion, speed, view),
        .place => cursor.put(input.at, input.of.place, view),
        .touch => {
            cursor.hide();
            const touched = input.of.touch;
            if (touched.phase != .release) {
                const target = model.on(S, input.at, touched.place);
                model.keep(S, input.at, target);
                if (touched.phase == .press) model.press(S, target, effects);
            }
        },
        .button => if (input.of.button.down and cursor.clicked(input.at) and input.of.button.button == .primary) {
            const target = model.on(S, input.at, cursor.place());
            model.keep(S, input.at, target);
            model.press(S, target, effects);
        },
        .device => switch (input.of.device.kind) {
            .keyboard => model.devices.keyboard = input.of.device.present,
            .pointer => {
                model.devices.pointer = input.of.device.present;
                if (!input.of.device.present) cursor.hide();
            },
        },
        .tick => if (cursor.hides()) |at| {
            if (input.at.value() >= at.value()) cursor.hide();
        },
        .wheel => {
            if (cursor.live) cursor.moved = input.at;
            if (model.over == .browser) model.browser.slide(input.of.wheel *| constants.ui.wheel_rows, S.targets.browser_rows_fit);
        },
        .text => {},
    }
    return after(S, model, was, input.at);
}

/// A deck's brake, start or lift changed by its own control at a time: its panel shows it.
pub fn adjusted(comptime S: type, model: *Model, deck: u8, at: units.MonoNs) Stepped {
    const was = seen(model);
    model.panels[deck].adjust(S, at);
    return after(S, model, was, at);
}

/// The pairing's standing from the network's holder, at a time.
pub fn paired(comptime S: type, model: *Model, pairing: Pairing, at: units.MonoNs) Stepped {
    const was = seen(model);
    model.pairing = pairing;
    return after(S, model, was, at);
}

/// What a change at a time leaves its caller. A panel opened or closed under a pointer at
/// rest changes what is under it too.
fn after(comptime S: type, model: *Model, was: Seen, at: units.MonoNs) Stepped {
    model.hot = if (model.cursor.live) model.on(S, at, model.cursor.place()) else .{};
    return .{ .changed = !std.meta.eql(was, seen(model)), .tick_at = model.due(S, at) };
}

/// A page from the listing's holder, when its generation or its state moved. Whether the
/// model changed.
pub fn listed(model: *Model, listing: Listing) bool {
    const was = seen(model);
    model.browser.heard(listing);
    return !std.meta.eql(was, seen(model));
}

/// The holder could not take the page asked for: one may be asked for again. For no other
/// effect. Whether the model changed.
pub fn refused(model: *Model) bool {
    defer model.browser.pending = false;
    return model.browser.pending;
}

/// All of a model that a reader sees: not when the cursor moved, nor its parts of a pixel,
/// nor whether it is live, which `hot` shows.
const Seen = struct { place: Input.Place, shown: bool, hot: Target, over: Showing.Over, tab: u8, browser: Browser, devices: Devices, panels: [Model.decks]Panel, pairing: Pairing };
fn seen(model: *const Model) Seen {
    return .{ .place = model.cursor.place(), .shown = model.cursor.shown, .hot = model.hot, .over = model.over, .tab = model.tab, .browser = model.browser, .devices = model.devices, .panels = model.panels, .pairing = model.pairing };
}

const testing = std.testing;
const TestScene = @import("../scene.zig").TestScene;

/// A step whose effects are none, checked.
fn given(model: *Model, input: *const Input, speed: u8) Stepped {
    var effects: Effects = .{};
    const stepped = step(TestScene, model, input, speed, &effects);
    std.debug.assert(effects.count == 0);
    return stepped;
}
const hide_ns = constants.ui.cursor_hide_ms * constants.time.ns_per_ms;

fn moved(model: *Model, at: u64, dx: i32, dy: i32, speed: u8) Stepped {
    return given(model, &.happened(.from(at), .motion, .{ .dx = dx, .dy = dy }), speed);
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
    const early = given(&model, &.happened(.from(hide_ns + 10), .tick, 0), 5);
    try testing.expect(!early.changed and model.cursor.shown);
    try testing.expectEqual(hide_ns + 500, early.tick_at.?.value());
    const due = given(&model, &.happened(.from(hide_ns + 500), .tick, 0), 5);
    try testing.expect(due.changed and !model.cursor.shown);
    try testing.expectEqual(null, due.tick_at);
}

test "a touch hides the cursor and leaves its place; the next motion goes on from there" {
    var model: Model = .{};
    _ = moved(&model, 1, 100, 100, 5);
    const touched = given(&model, &.happened(.from(2), .touch, .{ .place = .{ .x = 5, .y = 5 }, .phase = .press }), 5);
    try testing.expect(touched.changed and !model.cursor.shown and touched.tick_at == null);
    _ = moved(&model, 3, 1, 0, 5);
    try testing.expectEqual(Input.Place{ .x = 101, .y = 100 }, model.cursor.place());
}

test "a place from a window system is kept, held to the view, and the scene draws no cursor" {
    var model: Model = .{};
    const put = given(&model, &.happened(.from(1), .place, .{ .x = 900, .y = -4 }), 5);
    try testing.expect(put.changed and !model.cursor.shown and put.tick_at == null);
    try testing.expectEqual(Input.Place{ .x = 799, .y = 0 }, model.cursor.place());
}

test "a device is there or gone; a pointing device pulled takes the cursor with it" {
    var model: Model = .{};
    const here = Input.happened(.from(1), .device, .{ .kind = .pointer, .present = true });
    try testing.expect(given(&model, &here, 5).changed);
    // the same again changes nothing
    try testing.expect(!given(&model, &here, 5).changed);
    _ = given(&model, &.happened(.from(2), .device, .{ .kind = .keyboard, .present = true }), 5);
    _ = moved(&model, 3, 1, 1, 5);
    const gone = given(&model, &.happened(.from(4), .device, .{ .kind = .pointer, .present = false }), 5);
    try testing.expect(gone.changed and gone.tick_at == null and !model.cursor.shown);
    try testing.expectEqual(Devices{ .keyboard = true, .pointer = false }, model.devices);
}

fn pressed(model: *Model, key: keys.Key, edge: Input.Edge) Stepped {
    return given(model, &.happened(.from(1), .key, .{ .key = key, .edge = edge }), 5);
}

test "a key and a control's own action open and close a panel alike; one panel at a time; back closes it" {
    var by_key: Model = .{};
    var by_control: Model = .{};
    for ([_]struct { keys.Key, keys.Action, Showing.Over }{
        .{ .f1, .menu, .menu }, .{ .f2, .browser, .browser }, .{ .f2, .browser, .none },
        .{ .f1, .menu, .menu }, .{ .escape, .back, .none },
    }) |row| {
        try testing.expect(pressed(&by_key, row[0], .down).changed);
        _ = given(&by_control, &.happened(.from(1), .action, .{ .action = row[1] }), 5);
        try testing.expectEqual(row[2], by_key.over);
        try testing.expectEqual(by_key, by_control);
    }
    // nothing on top: back changes nothing
    try testing.expect(!pressed(&by_key, .escape, .down).changed);
}

test "a held key opens a panel once, and its release does nothing" {
    var model: Model = .{};
    _ = pressed(&model, .f1, .down);
    try testing.expect(!pressed(&model, .f1, .repeat).changed);
    try testing.expect(!pressed(&model, .f1, .up).changed);
    try testing.expectEqual(Showing.Over.menu, model.over);
}

test "what is under the pointer is marked, follows a panel opened beneath it, and goes with the pointer" {
    var model: Model = .{};
    const row = TestScene.targets.rowBox(3);
    _ = given(&model, &.happened(.from(1), .place, .{ .x = row.x + 9, .y = row.y + 9 }), 5);
    try testing.expectEqual(Target{}, model.hot);
    // the pointer is still; the menu comes up under it
    _ = pressed(&model, .f1, .down);
    try testing.expectEqual(Target{ .kind = .menu_row, .index = 3 }, model.hot);
    _ = given(&model, &.happened(.from(2), .touch, .{ .place = .{ .x = 1, .y = 1 }, .phase = .press }), 5);
    try testing.expectEqual(Target{}, model.hot);
    // a cursor that is hidden for want of use marks nothing either
    try testing.expect(moved(&model, 3, 0, 0, 5).changed);
    try testing.expectEqual(Target.Kind.menu_row, model.hot.kind);
    _ = given(&model, &.happened(.from(3 + hide_ns), .tick, 0), 5);
    try testing.expectEqual(Target{}, model.hot);
}

const Effect = @import("effect.zig").Effect;
const targets = TestScene.targets;

/// The middle of a target's place.
fn middle(target: Target) Input.Place {
    const b = targets.boxOf(target).?;
    return .{ .x = @intCast(b.x + @as(i32, b.w / 2)), .y = @intCast(b.y + @as(i32, b.h / 2)) };
}

/// The browser over the decks on a page.
fn browsing(listing: Listing) Model {
    var model: Model = .{ .over = .browser };
    _ = listed(&model, listing);
    return model;
}
const folder: Listing = .{ .generation = 4, .count = 30, .opens = 0b11, .ready = true, .inside = true, .up = true, .after = true };
const sources: Listing = .{ .generation = 2, .count = 3, .opens = 0b111, .ejects = 0b10, .ready = true };

/// A place where a target is what is found, with this over the decks.
fn spot(target: Target, showing: Showing) Input.Place {
    const b = targets.boxOf(target).?;
    var y = b.y;
    while (y < b.y + @as(i32, b.h)) : (y += 1) {
        var x = b.x;
        while (x < b.x + @as(i32, b.w)) : (x += 1) {
            if (std.meta.eql(target, targets.at(x, y, showing))) return .{ .x = @intCast(x), .y = @intCast(y) };
        }
    }
    unreachable;
}

/// A touch and a click at a place leave the same; how many effects each had.
fn same(from: Model, at: units.MonoNs, place: Input.Place, target: Target) !usize {
    var by_touch = from;
    var by_click = from;
    _ = given(&by_click, &.happened(at, .place, place), 5);
    try testing.expectEqual(target, by_click.hot);
    var touched: Effects = .{};
    var clicked: Effects = .{};
    const then = at.after(1);
    _ = step(TestScene, &by_touch, &.happened(then, .touch, .{ .place = place, .phase = .press }), 5, &touched);
    _ = step(TestScene, &by_click, &.happened(then, .button, .{ .button = .primary, .down = true }), 5, &clicked);
    try testing.expectEqual(by_touch.browser, by_click.browser);
    try testing.expectEqual(by_touch.over, by_click.over);
    try testing.expectEqual(by_touch.tab, by_click.tab);
    try testing.expectEqual(by_touch.panels, by_click.panels);
    try testing.expectEqualSlices(Effect, touched.slice(), clicked.slice());
    // a deck's own places open its panel or keep it up; nothing else does
    for (from.panels, by_touch.panels, 0..) |was, is, deck| {
        const its = target.deck == deck and switch (target.kind) {
            .opener, .part, .panel => true,
            else => false,
        };
        try testing.expectEqual(if (its) then else was.adjusted, is.adjusted);
    }
    return touched.count;
}

test "a touch and a click on one target leave the same model and effects" {
    const row_end: Target = .{ .kind = .browser_row_end, .index = 1 };
    var on: [std.enums.values(targets.BrowserPart).len + 3]Target = undefined;
    for (std.enums.values(targets.BrowserPart), on[0..std.enums.values(targets.BrowserPart).len]) |part, *each| each.* = .{ .kind = .browser_button, .index = @backingInt(part) };
    on[on.len - 3 ..].* = .{ row_end, .{ .kind = .browser_row, .index = 2 }, .{ .kind = .opener, .deck = 1 } };
    var did: usize = 0;
    for ([_]Listing{ folder, sources }) |listing| for (on) |target| {
        did += try same(browsing(listing), .from(1), middle(target), target);
    };
    // open, up, next and refresh in the folder; open and an eject among the sources
    try testing.expectEqual(@as(usize, 6), did);

    // the menu's tabs, which ask nothing
    for (0..TestScene.layout.menu_tabs) |i| {
        const tab: Target = .{ .kind = .menu_tab, .index = @intCast(i) };
        try testing.expectEqual(@as(usize, 0), try same(.{ .over = .menu }, .from(1), middle(tab), tab));
    }

    // the panels whole and a code standing, over the browser
    var model = browsing(folder);
    const t = 10 * hide_ns;
    for (0..Model.decks) |deck| _ = adjusted(TestScene, &model, @intCast(deck), .from(t));
    _ = paired(TestScene, &model, .{ .standing = true }, .from(t));
    const at: units.MonoNs = .from(t + pop_ns);
    did = 0;
    for ([_]Target{
        .{ .kind = .part, .deck = 0, .index = @backingInt(targets.Part.half) },
        .{ .kind = .part, .deck = 1, .index = @backingInt(targets.Part.lock) },
        .{ .kind = .panel, .deck = 1 },
        .{ .kind = .pairing, .index = @backingInt(targets.PairingPart.box) },
        .{ .kind = .pairing, .index = @backingInt(targets.PairingPart.cancel) },
    }) |target| did += try same(model, at, spot(target, model.showing(TestScene, at)), target);
    // the two parts and CANCEL: the panel's and the box's own places ask nothing
    try testing.expectEqual(@as(usize, 3), did);
}

test "only a press of the first button presses, and only while the pointer is in use" {
    const close: Target = .{ .kind = .browser_button, .index = @backingInt(targets.BrowserPart.close) };
    var model = browsing(folder);
    // no pointer has been moved: the first press only shows where it is
    _ = given(&model, &.happened(.from(1), .button, .{ .button = .primary, .down = true }), 5);
    _ = given(&model, &.happened(.from(1), .place, middle(close)), 5);
    _ = given(&model, &.happened(.from(2), .button, .{ .button = .secondary, .down = true }), 5);
    _ = given(&model, &.happened(.from(2), .button, .{ .button = .primary, .down = false }), 5);
    _ = given(&model, &.happened(.from(2), .touch, .{ .place = middle(close), .phase = .release }), 5);
    try testing.expectEqual(Showing.Over.browser, model.over);
    _ = given(&model, &.happened(.from(3), .touch, .{ .place = middle(close), .phase = .press }), 5);
    try testing.expectEqual(Showing.Over.none, model.over);
}

test "the menu's tab is chosen by a press or stepped by a key, held at the first and the last, and kept while it is closed" {
    const last: u8 = TestScene.layout.menu_tabs - 1;
    var model: Model = .{};
    // closed, a tab's key does nothing
    try testing.expect(!pressed(&model, .tab, .down).changed);
    _ = pressed(&model, .f1, .down);
    try testing.expect(given(&model, &touch(1, .press, .{ .kind = .menu_tab, .index = last - 1 }), 5).changed);
    try testing.expectEqual(last - 1, model.tab);
    try testing.expect(pressed(&model, .tab, .down).changed);
    try testing.expect(!pressed(&model, .tab, .down).changed);
    _ = pressed(&model, .f1, .down);
    _ = pressed(&model, .f1, .down);
    try testing.expectEqual(last, model.tab);
    const back: Input = .happened(.from(1), .key, .{ .key = .tab, .edge = .down, .with = .{ .shift = true } });
    for (0..last) |_| try testing.expect(given(&model, &back, 5).changed);
    try testing.expect(!given(&model, &back, 5).changed);
    try testing.expectEqual(0, model.tab);
}

test "a wheel scrolls the browser's page, held at its ends, and moves neither the choice nor a hidden cursor" {
    var model = browsing(folder);
    try testing.expect(given(&model, &.happened(.from(1), .wheel, 1), 5).changed);
    try testing.expectEqual(constants.ui.wheel_rows, model.browser.scroll);
    try testing.expectEqual(0, model.browser.selected);
    try testing.expect(!model.cursor.shown);
    _ = given(&model, &.happened(.from(2), .wheel, std.math.maxInt(i32)), 5);
    try testing.expectEqual(folder.count - targets.browser_rows_fit, model.browser.scroll);
    // the choice is out of sight: the next move along the page brings the page back to it
    _ = pressed(&model, .down, .down);
    try testing.expectEqual(1, model.browser.selected);
    try testing.expectEqual(1, model.browser.scroll);
    _ = given(&model, &.happened(.from(3), .wheel, std.math.minInt(i32)), 5);
    try testing.expectEqual(0, model.browser.scroll);
    // a page that fits does not scroll, and nothing does with the browser closed
    var short = browsing(sources);
    try testing.expect(!given(&short, &.happened(.from(1), .wheel, 1), 5).changed);
    model.over = .menu;
    try testing.expect(!given(&model, &.happened(.from(4), .wheel, 1), 5).changed);
}

test "a load or an opening of a row scrolled out of sight only brings it back; the next one acts" {
    const open: Target = .{ .kind = .browser_button, .index = @backingInt(targets.BrowserPart.open) };
    var files = folder;
    files.opens = 0b1;
    const f5: Input = .happened(.from(3), .key, .{ .key = .f5, .edge = .down });
    const enter: Input = .happened(.from(3), .key, .{ .key = .enter, .edge = .down });
    // a row, the turn that leaves it above or below those shown, and the first row shown once it is back
    for ([_]struct { u8, i32, u8, Effect.What, Input }{
        .{ 2, 100, 2, .load, f5 },
        .{ 20, -100, 20 - targets.browser_rows_fit + 1, .load, f5 },
        .{ 0, 100, 0, .enter, enter },
        .{ 0, 100, 0, .enter, touch(3, .press, open) },
    }) |case| {
        const row, const turned, const first, const what, const input = case;
        var model = browsing(files);
        for (0..row) |_| _ = pressed(&model, .down, .down);
        _ = given(&model, &.happened(.from(2), .wheel, turned), 5);
        try testing.expect(given(&model, &input, 5).changed);
        try testing.expectEqual(first, model.browser.scroll);
        var effects: Effects = .{};
        _ = step(TestScene, &model, &input, 5, &effects);
        try testing.expectEqualSlices(Effect, &.{.asked(what, .{ .generation = files.generation, .row = row })}, effects.slice());
    }
}

test "a wheel does nothing while a page is asked for or not ready; a page whose count differs is met at its first row" {
    var model = browsing(folder);
    _ = given(&model, &.happened(.from(1), .wheel, 1), 5);
    var effects: Effects = .{};
    _ = step(TestScene, &model, &touch(2, .press, .{ .kind = .browser_button, .index = @backingInt(targets.BrowserPart.next) }), 5, &effects);
    try testing.expectEqual(@as(usize, 1), effects.count);
    try testing.expect(!given(&model, &.happened(.from(3), .wheel, 1), 5).changed);
    try testing.expect(refused(&model));
    try testing.expectEqual(constants.ui.wheel_rows, model.browser.scroll);
    var reading = folder;
    reading.ready = false;
    var unread = browsing(reading);
    try testing.expect(!given(&unread, &.happened(.from(1), .wheel, 1), 5).changed);
    var less = folder;
    less.count = 5;
    try testing.expect(listed(&model, less));
    try testing.expectEqual(0, model.browser.scroll);
}

test "a wheel keeps a cursor that is shown" {
    var model: Model = .{};
    const t = 10 * hide_ns;
    _ = moved(&model, t, 1, 1, 5);
    try testing.expectEqual(t + 5 + hide_ns, given(&model, &.happened(.from(t + 5), .wheel, 1), 5).tick_at.?.value());
}

test "the arrows choose a row, held at the page's ends and kept in sight" {
    var model = browsing(folder);
    try testing.expect(!pressed(&model, .up, .down).changed);
    for (0..targets.browser_rows_fit) |_| _ = pressed(&model, .down, .repeat);
    try testing.expectEqual(targets.browser_rows_fit, model.browser.selected);
    try testing.expectEqual(@as(u8, 1), model.browser.scroll);
    _ = given(&model, &.happened(.from(1), .action, .{ .action = .next, .value = std.math.maxInt(i16) }), 5);
    try testing.expectEqual(@as(u8, 29), model.browser.selected);
    _ = given(&model, &.happened(.from(1), .action, .{ .action = .next, .value = std.math.minInt(i16) }), 5);
    try testing.expectEqual(@as(u8, 0), model.browser.selected);
    try testing.expectEqual(@as(u8, 0), model.browser.scroll);
}

test "a page is asked for once until one comes or the asking is refused; a new page is met at its first row" {
    var model = browsing(folder);
    _ = pressed(&model, .down, .down);
    var effects: Effects = .{};
    const enter: Input = .happened(.from(1), .key, .{ .key = .enter });
    _ = step(TestScene, &model, &enter, 5, &effects);
    try testing.expectEqualSlices(Effect, &.{.asked(.enter, .{ .generation = 4, .row = 1 })}, effects.slice());
    // asked: neither again nor another, and no row is chosen on the page about to go
    try testing.expect(!given(&model, &enter, 5).changed);
    _ = given(&model, &.happened(.from(1), .key, .{ .key = .page_down }), 5);
    try testing.expect(!pressed(&model, .down, .down).changed);
    try testing.expect(refused(&model) and !refused(&model));
    _ = step(TestScene, &model, &enter, 5, &effects);
    try testing.expectEqual(@as(usize, 1), effects.count);
    var next = folder;
    next.generation = 5;
    try testing.expect(listed(&model, next));
    try testing.expect(!model.browser.pending and model.browser.selected == 0);
    // the same page said again changes nothing
    try testing.expect(!listed(&model, next));
}

test "a load takes the file chosen into its deck, opens a closed browser, and takes no folder and no source" {
    var model: Model = .{};
    _ = pressed(&model, .f5, .down);
    try testing.expectEqual(Showing.Over.browser, model.over);
    _ = listed(&model, sources);
    _ = pressed(&model, .f5, .down);
    _ = listed(&model, folder);
    _ = pressed(&model, .f5, .down);
    _ = given(&model, &.happened(.from(1), .action, .{ .action = .next, .value = 2 }), 5);
    var effects: Effects = .{};
    _ = step(TestScene, &model, &.happened(.from(1), .key, .{ .key = .f6 }), 5, &effects);
    try testing.expectEqualSlices(Effect, &.{.asked(.load, .{ .generation = 4, .row = 2, .deck = 1 })}, effects.slice());
}

test "each target of the browser does its own thing, on a page scrolled and with one before it" {
    var page = folder;
    page.before = true;
    page.ejects = 1 << 9;
    page.opens = 1 << 8;
    const scrolled: Browser = .{ .listing = page, .selected = 8, .scroll = 6 };
    const Kind = Target.Kind;
    for ([_]struct { Kind, u8, ?Effect.What, u8 }{
        // the target and which, the effect it leaves, the row then chosen
        .{ .browser_button, @backingInt(targets.BrowserPart.up), .up, 8 },
        .{ .browser_button, @backingInt(targets.BrowserPart.open), .enter, 8 },
        .{ .browser_button, @backingInt(targets.BrowserPart.previous), .previous, 8 },
        .{ .browser_button, @backingInt(targets.BrowserPart.next), .next, 8 },
        .{ .browser_button, @backingInt(targets.BrowserPart.refresh), .refresh, 8 },
        .{ .browser_row, 1, null, 7 },
        .{ .browser_row, 3, null, 9 },
        // an eject is of the row pressed, and the row chosen stays
        .{ .browser_row_end, 3, .eject, 8 },
        .{ .browser_row_end, 4, null, 10 },
    }) |row| {
        var model: Model = .{ .over = .browser, .browser = scrolled };
        var effects: Effects = .{};
        _ = step(TestScene, &model, &.happened(.from(1), .touch, .{ .place = middle(.{ .kind = row[0], .index = row[1] }), .phase = .press }), 5, &effects);
        try testing.expectEqual(row[3], model.browser.selected);
        try testing.expectEqual(@as(u8, 6), model.browser.scroll);
        if (row[2]) |what| {
            const of: u8 = if (what == .eject) 9 else 8;
            try testing.expectEqualSlices(Effect, &.{.asked(what, .{ .generation = 4, .row = of })}, effects.slice());
            try testing.expectEqual(what != .eject, model.browser.pending);
        } else try testing.expectEqual(@as(usize, 0), effects.count);
    }
}

test "the browser put up again starts at the first row and may ask, whatever was left unanswered" {
    var model = browsing(folder);
    var effects: Effects = .{};
    _ = given(&model, &.happened(.from(1), .action, .{ .action = .next, .value = 20 }), 5);
    _ = step(TestScene, &model, &.happened(.from(1), .key, .{ .key = .page_down }), 5, &effects);
    try testing.expect(model.browser.pending);
    _ = pressed(&model, .escape, .down);
    _ = pressed(&model, .f2, .down);
    try testing.expectEqual(Browser{ .listing = folder }, model.browser);
}

test "clicks alone keep the cursor shown; once hidden, the first only shows it and the next one presses" {
    const next: Target = .{ .kind = .browser_button, .index = @backingInt(targets.BrowserPart.next) };
    const click = struct {
        fn at(ns: u64) Input {
            return .happened(.from(ns), .button, .{ .button = .primary, .down = true });
        }
    }.at;
    var model = browsing(folder);
    var effects: Effects = .{};
    const to = middle(next);
    _ = moved(&model, 0, to.x, to.y, 5);
    const first = step(TestScene, &model, &click(hide_ns - 1), 5, &effects);
    try testing.expectEqual(@as(usize, 1), effects.count);
    try testing.expectEqual(2 * hide_ns - 1, first.tick_at.?.value());
    _ = refused(&model);
    _ = given(&model, &.happened(.from(2 * hide_ns), .tick, 0), 5);
    try testing.expect(!model.cursor.shown);
    const woken = given(&model, &click(3 * hide_ns), 5);
    try testing.expect(woken.changed and model.cursor.shown and woken.tick_at.?.value() == 4 * hide_ns);
    _ = step(TestScene, &model, &click(3 * hide_ns + 1), 5, &effects);
    try testing.expectEqualSlices(Effect, &.{.asked(.next, .{ .generation = 4, .row = 0 })}, effects.slice());
}

const pop_ns = TestScene.overlay_times.pop_ns;
const stay_ns = TestScene.overlay_times.hide_ns;

fn touch(at: u64, phase: Input.Phase, target: Target) Input {
    return .happened(.from(at), .touch, .{ .place = middle(target), .phase = phase });
}

test "a deck's block opens its panel, whose parts are pressed only while it is whole; the browser is beneath until then" {
    const lock: Target = .{ .kind = .part, .deck = 1, .index = @backingInt(targets.Part.lock) };
    var model = browsing(folder);
    const t = 10 * hide_ns;
    // a place on the panel with a row of the browser beneath it
    const beneath, const row = place: for (1..targets.browser_rows_fit) |n| {
        const b = targets.boxOf(.{ .kind = .browser_row, .index = @intCast(n) }).?;
        var x = b.x;
        while (x < b.x + @as(i32, b.w)) : (x += 1) {
            const found = targets.at(x, b.y + 1, .{ .over = .browser, .panels = 0b10 });
            if (found.deck == 1 and found.kind != .opener) break :place .{ Input.Place{ .x = @intCast(x), .y = @intCast(b.y + 1) }, @as(u8, @intCast(n)) };
        }
    } else unreachable;
    const opened = given(&model, &touch(t, .press, .{ .kind = .opener, .deck = 1 }), 5);
    try testing.expect(opened.changed);
    try testing.expectEqual(t + pop_ns, opened.tick_at.?.value());
    try testing.expectEqual(Panel{}, model.panels[0]);
    // still growing: what is under the place is the browser's, and is pressed
    const growing: Input = .happened(.from(t + pop_ns - 1), .touch, .{ .place = beneath, .phase = .press });
    try testing.expect(model.browser.selected != row);
    _ = given(&model, &growing, 5);
    try testing.expectEqual(row, model.browser.selected);
    try testing.expectEqual(t, model.panels[1].adjusted.value());
    // whole: the part is pressed, the panel kept up, and nothing beneath is touched
    const before = model.browser;
    var effects: Effects = .{};
    const at = t + pop_ns;
    const whole = step(TestScene, &model, &touch(at, .press, lock), 5, &effects);
    try testing.expectEqualSlices(Effect, &.{.asked(.part, .{ .deck = 1, .row = lock.index })}, effects.slice());
    try testing.expectEqual(before, model.browser);
    try testing.expectEqual(at + stay_ns + 1, whole.tick_at.?.value());
    // a finger moving on it keeps it up and presses nothing; one lifted does neither
    _ = given(&model, &touch(at + 5, .move, lock), 5);
    _ = given(&model, &touch(at + 9, .release, lock), 5);
    try testing.expectEqual(at + 5, model.panels[1].adjusted.value());
    // a finger moving onto the other deck's block opens its panel
    _ = given(&model, &touch(at + 10, .move, .{ .kind = .opener, .deck = 0 }), 5);
    try testing.expectEqual(at + 10, model.panels[0].adjusted.value());
}

test "the time asked for is the earliest of the cursor's, the panels' and the box's" {
    var model: Model = .{};
    const t = 10 * hide_ns;
    _ = moved(&model, t, 1, 1, 5);
    _ = adjusted(TestScene, &model, 1, .from(t + 1));
    var last = paired(TestScene, &model, .{ .ended = true, .ended_at = .from(t + 2) }, .from(t + 2));
    var due = [_]u64{ t + 1 + pop_ns, t + 1 + stay_ns + 1, t + hide_ns, t + 2 + targets.pairing_said_ns };
    std.mem.sort(u64, &due, {}, std.sort.asc(u64));
    for (due) |each| {
        try testing.expectEqual(each, last.tick_at.?.value());
        last = given(&model, &.happened(last.tick_at.?, .tick, 0), 5);
    }
    try testing.expectEqual(null, last.tick_at);
}

test "a pointer at rest marks a panel's part from when it is whole until it goes" {
    const half: Target = .{ .kind = .part, .deck = 0, .index = @backingInt(targets.Part.half) };
    var model: Model = .{};
    _ = given(&model, &.happened(.from(1), .place, middle(half)), 5);
    const t = 1_000;
    const turned = adjusted(TestScene, &model, 0, .from(t));
    try testing.expectEqual(Target{}, model.hot);
    const whole = given(&model, &.happened(turned.tick_at.?, .tick, 0), 5);
    try testing.expect(whole.changed);
    try testing.expectEqual(half, model.hot);
    const gone = given(&model, &.happened(whole.tick_at.?, .tick, 0), 5);
    try testing.expect(gone.changed and gone.tick_at == null);
    try testing.expectEqual(Target{}, model.hot);
}

test "the pairing box takes a press before the browser; CANCEL ends the code that stands; an ended code's box goes by itself" {
    const cancel: Target = .{ .kind = .pairing, .index = @backingInt(targets.PairingPart.cancel) };
    var model = browsing(folder);
    const t = 10 * hide_ns;
    const standing = paired(TestScene, &model, .{ .standing = true }, .from(t));
    try testing.expect(standing.changed and standing.tick_at == null);
    var effects: Effects = .{};
    _ = step(TestScene, &model, &touch(t, .press, cancel), 5, &effects);
    try testing.expectEqualSlices(Effect, &.{.asked(.cancel, .{})}, effects.slice());
    // off CANCEL the box takes the press and asks nothing
    _ = given(&model, &touch(t, .press, .{ .kind = .pairing, .index = @backingInt(targets.PairingPart.box) }), 5);
    // ended: the box says why, and its CANCEL has nothing to end
    const before = model.browser;
    const ended = paired(TestScene, &model, .{ .ended = true, .ended_at = .from(t) }, .from(t));
    try testing.expectEqual(t + targets.pairing_said_ns, ended.tick_at.?.value());
    // an input taken just before the end was: the box is up, and its going is still said
    try testing.expectEqual(ended.tick_at, given(&model, &touch(t - 1, .press, cancel), 5).tick_at);
    _ = given(&model, &touch(t + 1, .press, cancel), 5);
    _ = given(&model, &touch(t + 1, .press, .{ .kind = .pairing, .index = @backingInt(targets.PairingPart.box) }), 5);
    try testing.expectEqual(before, model.browser);
    // gone: the same place is the browser's
    try testing.expect(!model.showing(TestScene, ended.tick_at.?).pairing);
    try testing.expectEqual(null, given(&model, &.happened(ended.tick_at.?, .tick, 0), 5).tick_at);
}
