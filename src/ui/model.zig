//! The interface's state and the one function that changes it (docs/spec/ui.md, "The
//! model"): what is over the decks, the menu's tab and how far it is scrolled, the file
//! browser, the decks' panels, the pairing box, and a pointing device's cursor.
const std = @import("std");
const constants = @import("../constants.zig");
const units = @import("../units.zig");
const Browser = @import("browser.zig").Browser;
const Effects = @import("effect.zig").Effects;
const Input = @import("input.zig").Input;
const Listing = @import("browser.zig").Listing;
const Showing = @import("target.zig").Showing;
const Target = @import("target.zig").Target;

/// A deck's brake, start and lift panel in time, as `scene.overlay_times` reads it: when it
/// last began to grow, and when it was last adjusted; 0 is never.
pub const Panel = extern struct {
    shown: units.MonoNs = .from(0),
    adjusted: units.MonoNs = .from(0),

    pub fn times(panel: Panel, comptime S: type) S.overlay_times.Times {
        return .{ .shown_ns = panel.shown.value(), .adjusted_ns = panel.adjusted.value() };
    }

    /// Opened, or kept up.
    fn adjust(panel: *Panel, comptime S: type, at: units.MonoNs) void {
        const now = panel.times(S).adjust(at.value());
        panel.* = .{ .shown = .from(now.shown_ns), .adjusted = .from(now.adjusted_ns) };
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
        return S.targets.pairingUp(pairing.standing, if (pairing.ended) pairing.ended_at.value() else null, at.value());
    }
};

/// The cursor a pointing device moves.
const Cursor = extern struct {
    /// When it was last used: it moved, a button of its device went down, or a wheel turned
    /// while it was shown. Read only while `shown`.
    used: units.MonoNs = .from(0),
    /// Its place from the panel's top left, in parts of a pixel (`constants.ui.cursor_parts`),
    /// so that motion slower than a pixel a count adds up.
    x: i32 = 0,
    y: i32 = 0,
    shown: bool = false,
    _: [7]u8 = @splat(0),

    const parts = constants.ui.cursor_parts;

    /// The pixel it is on.
    fn place(self: Cursor) Input.Place {
        return .{ .x = @intCast(@divFloor(self.x, parts)), .y = @intCast(@divFloor(self.y, parts)) };
    }

    /// Moved by a device's counts, `speed` parts of a pixel each, held to a panel of `width`
    /// by `height` pixels, and shown.
    fn move(self: *Cursor, at: units.MonoNs, by: Input.Motion, speed: i32, width: u15, height: u15) void {
        self.x = held(self.x +| by.dx *| speed, width);
        self.y = held(self.y +| by.dy *| speed, height);
        self.use(at);
    }

    /// In use at a time: shown, and for a while after.
    fn use(self: *Cursor, at: units.MonoNs) void {
        self.used = at;
        self.shown = true;
    }

    fn held(to: i32, pixels: u15) i32 {
        return std.math.clamp(to, 0, @as(i32, pixels) * parts - 1);
    }

    /// When it is to be hidden, while it is shown.
    fn hides(self: Cursor) ?units.MonoNs {
        return if (self.shown) self.used.after(constants.ui.cursor_hide_ms * constants.time.ns_per_ms) else null;
    }
};

pub const Model = extern struct {
    /// The panel over the decks: one at a time.
    over: Showing.Over = .none,
    /// The menu's tab, by its number: the one shown, and the one it opens on. Its holder
    /// may set it before the first input, to a tab the scene has.
    tab: u8 = 0,
    /// The rows of the tab shown that are scrolled off the menu's top.
    scroll: u8 = 0,
    /// The browser was put up from the menu, which shows again when the browser is closed.
    beneath: bool = false,
    /// How many rows each tab has, by the tab's number. The menu's content is its target's,
    /// which says this once, before the first input.
    tab_rows: [constants.ui.menu_tabs_most]u8 = @splat(0),
    browser: Browser = .{},
    _: [4]u8 = @splat(0),
    /// Each deck's, by the deck's number.
    panels: [decks]Panel = @splat(.{}),
    pairing: Pairing = .{},
    /// A pointing device's, on a panel of the scene's size.
    cursor: Cursor = .{},

    pub const decks = 2;

    /// What is over the decks at a time.
    fn showing(model: *const Model, comptime S: type, at: units.MonoNs) Showing {
        var is: Showing = .{ .over = model.over, .pairing = model.pairing.up(S, at) };
        for (model.panels, 0..) |panel, deck| {
            if (panel.times(S).whole(at.value())) is.panels |= @as(u8, 1) << @intCast(deck);
        }
        return is;
    }

    fn put(model: *Model, over: Showing.Over) void {
        if (over == .browser) model.browser.opened();
        if (over == .menu) model.scroll = 0;
        model.over = over;
        model.beneath = false;
    }

    /// The browser closed by its own CLOSE: to the menu it was put up from, as that was.
    fn shut(model: *Model) void {
        if (model.beneath) {
            model.over = .menu;
            model.beneath = false;
        } else model.put(.none);
    }

    /// The menu's rows scrolled by `by`, held to the tab's rows less those shown.
    fn roll(model: *Model, comptime S: type, by: i32) void {
        const most: i32 = S.targets.scrollMost(model.tab_rows[model.tab]);
        model.scroll = @intCast(std.math.clamp(@as(i32, model.scroll) +| by, 0, most));
    }

    /// What a control's action does.
    fn act(model: *Model, comptime S: type, asked: Input.Asked, effects: *Effects) void {
        const browser = &model.browser;
        switch (asked.action) {
            .menu => model.put(if (model.over == .menu) .none else .menu),
            .browser => model.put(if (model.over == .browser) .none else .browser),
            // with the browser closed a load puts it up, so that a file can be chosen
            .load_first, .load_second => if (model.over != .browser) {
                model.put(.browser);
            } else browser.load(@intFromBool(asked.action == .load_second), S.targets.browser_rows_fit, effects),
            .next => switch (model.over) {
                .none => {},
                .browser => browser.move(asked.value, S.targets.browser_rows_fit),
                .menu => model.roll(S, asked.value),
            },
            .activate => if (model.over == .browser) browser.open(S.targets.browser_rows_fit, effects),
        }
    }

    /// What a finger or a pointing device's click at a place does, at a time: a deck's panel
    /// or its opener there is opened or kept up, and a press presses what is there.
    fn land(model: *Model, comptime S: type, at: units.MonoNs, on: Input.Touch, effects: *Effects) void {
        const target = S.targets.at(on.place.x, on.place.y, model.showing(S, at));
        switch (target.kind) {
            .opener, .part, .panel => model.panels[target.deck].adjust(S, at),
            else => {},
        }
        if (on.phase == .press) model.press(S, target, effects);
    }

    /// What a press on a target does.
    fn press(model: *Model, comptime S: type, target: Target, effects: *Effects) void {
        const browser = &model.browser;
        switch (target.kind) {
            .browser_row => browser.choose(target.index),
            .browser_row_end => browser.end(target.index, effects),
            .browser_button => switch (@as(S.targets.BrowserPart, @fromBackingInt(@intCast(target.index)))) {
                .close => model.shut(),
                .open => browser.open(S.targets.browser_rows_fit, effects),
                .up => browser.turn(.up, effects),
                .previous => browser.turn(.previous, effects),
                .next => browser.turn(.next, effects),
                .refresh => browser.turn(.refresh, effects),
            },
            .part => effects.add(.asked(.part, .{ .deck = target.deck, .row = target.index })),
            .pairing => if (@as(S.targets.PairingPart, @fromBackingInt(target.index)) == .cancel and model.pairing.standing) effects.add(.asked(.cancel, .{})),
            .menu_tab => {
                model.tab = target.index;
                model.scroll = 0;
            },
            // what a row does is its holder's: the model says which was pressed
            .menu_row => {
                const row = model.scroll +| target.index;
                if (row < model.tab_rows[model.tab]) effects.add(.asked(.row, .{ .row = row, .tab = model.tab }));
            },
            .none, .opener, .panel => {},
        }
    }
};

comptime {
    for (.{ Cursor, Panel, Pairing, Model }) |T| @import("layout.zig").whole(T);
    std.debug.assert(@sizeOf(Model) <= constants.ui.model_most_bytes);
    // its size and each field's place, in bytes: a layout that moves one fails here
    std.debug.assert(@sizeOf(Model) == 112);
    std.debug.assert(@offsetOf(Model, "over") == 0);
    std.debug.assert(@offsetOf(Model, "tab") == 1);
    std.debug.assert(@offsetOf(Model, "scroll") == 2);
    std.debug.assert(@offsetOf(Model, "beneath") == 3);
    std.debug.assert(@offsetOf(Model, "tab_rows") == 4);
    std.debug.assert(@offsetOf(Model, "browser") == 12);
    std.debug.assert(@offsetOf(Model, "_") == 36 and @sizeOf(@FieldType(Model, "_")) == 4);
    std.debug.assert(@offsetOf(Model, "panels") == 40);
    std.debug.assert(@offsetOf(Model, "pairing") == 72);
    std.debug.assert(@offsetOf(Model, "cursor") == 88);
}

/// The model after one input. `S` is the scene at the target's layout, whose targets say
/// what is where; `effects` is what this input leaves, in place of what it held.
pub fn step(comptime S: type, model: *Model, input: *const Input, effects: *Effects) void {
    comptime std.debug.assert(S.deck_count == Model.decks);
    comptime std.debug.assert(S.layout.menu_tabs <= constants.ui.menu_tabs_most);
    std.debug.assert(model.tab < S.layout.menu_tabs);
    effects.count = 0;
    switch (input.what) {
        .action => model.act(S, input.of.action, effects),
        .touch => {
            // a finger on the panel: the pointer is not what is in use
            model.cursor.shown = false;
            model.land(S, input.at, input.of.touch, effects);
        },
        .motion => {
            const by = input.of.motion;
            // a motion of nothing is no use of the cursor
            if (by.dx != 0 or by.dy != 0) model.cursor.move(input.at, by, constants.ui.pointer_speed, S.layout.panel_width, S.layout.panel_height);
        },
        .button => if (input.of.button.down) {
            const seen = model.cursor.shown;
            model.cursor.use(input.at);
            // a click with the cursor hidden only shows it: nobody saw what it was on
            if (seen and input.of.button.button == .primary) model.land(S, input.at, .{ .place = model.cursor.place(), .phase = .press }, effects);
        },
        .wheel => if (input.of.wheel.notches != 0) {
            // it keeps a cursor that is shown, and does not bring back a hidden one
            if (model.cursor.shown) model.cursor.used = input.at;
            const rows = input.of.wheel.notches *| constants.ui.wheel_rows;
            switch (model.over) {
                .none => {},
                .browser => model.browser.slide(rows, S.targets.browser_rows_fit),
                .menu => model.roll(S, rows),
            }
        },
        .device => switch (input.of.device.kind) {
            // the last one gone hides the cursor; one that comes changes nothing
            .pointer => if (!input.of.device.present) {
                model.cursor.shown = false;
            },
        },
        .tick => if (model.cursor.hides()) |at| {
            if (input.at.value() >= at.value()) model.cursor.shown = false;
        },
    }
}

/// When the model next needs the time, which its caller sends as a `tick` at that time or
/// after: when the cursor is to be hidden. Null when nothing is due, and no timer is needed.
pub fn due(model: *const Model) ?units.MonoNs {
    return model.cursor.hides();
}

/// The pixel the cursor's tip is on while it is shown, as the scene draws it
/// (`scene.screen.build`); null while it is hidden.
pub fn cursor(model: *const Model) ?Input.Place {
    return if (model.cursor.shown) model.cursor.place() else null;
}

/// A deck's brake, start or lift changed by its own control at a time: its panel shows it.
/// `deck` is the deck's number, less than `Model.decks`.
pub fn adjusted(comptime S: type, model: *Model, deck: u8, at: units.MonoNs) void {
    model.panels[deck].adjust(S, at);
}

/// The browser put up by a row of the menu: closed by its CLOSE, it shows the menu as it
/// was. Put up with no menu shown, it is the browser alone.
pub fn browsed(model: *Model) void {
    const from_menu = model.over == .menu;
    model.put(.browser);
    model.beneath = from_menu;
}

/// The pairing's standing from the network's holder.
pub fn paired(model: *Model, pairing: Pairing) void {
    model.pairing = pairing;
}

/// A page from the listing's holder, when its generation or its state moved.
pub fn listed(model: *Model, listing: Listing) void {
    model.browser.heard(listing);
}

/// The holder could not take the page asked for: one may be asked for again. For no other
/// effect.
pub fn refused(model: *Model) void {
    model.browser.pending = false;
}

const testing = std.testing;
const TestScene = @import("../scene.zig").TestScene;
const Effect = @import("effect.zig").Effect;
const targets = TestScene.targets;
const pop_ns = TestScene.overlay_times.pop_ns;
const stay_ns = TestScene.overlay_times.hide_ns;

/// Where a target is drawn.
fn boxOf(of: Target) targets.Box {
    return switch (of.kind) {
        .none => unreachable,
        .opener => targets.opener(@fromBackingInt(@intCast(of.deck))),
        .part => targets.box(@fromBackingInt(@intCast(of.deck)), @fromBackingInt(@intCast(of.index))),
        .panel => targets.panel(@fromBackingInt(@intCast(of.deck))),
        .pairing => targets.pairingBox(@fromBackingInt(of.index)),
        .browser_button => targets.browserButton(@fromBackingInt(@intCast(of.index))),
        .browser_row => targets.browserRow(of.index),
        .browser_row_end => targets.browserRowEnd(of.index),
        .menu_tab => targets.tabBox(of.index),
        .menu_row => targets.rowBox(of.index),
    };
}

/// The middle of a target's place.
fn middle(target: Target) Input.Place {
    const b = boxOf(target);
    return .{ .x = @intCast(b.x + @as(i32, b.w / 2)), .y = @intCast(b.y + @as(i32, b.h / 2)) };
}

/// A finger's report at the middle of a target's place.
fn touch(at: u64, phase: Input.Phase, target: Target) Input {
    return .happened(.from(at), .touch, .{ .place = middle(target), .phase = phase });
}

/// A step that leaves nothing to be done, checked.
fn given(model: *Model, input: *const Input) void {
    var effects: Effects = .{};
    step(TestScene, model, input, &effects);
    std.debug.assert(effects.count == 0);
}

fn acted(model: *Model, action: @import("input.zig").Action, value: i16) void {
    given(model, &.happened(.from(1), .action, .{ .action = action, .value = value }));
}

/// What one input leaves.
fn left(model: *Model, input: *const Input) Effects {
    var effects: Effects = .{};
    step(TestScene, model, input, &effects);
    return effects;
}

/// The browser over the decks on a page.
fn browsing(listing: Listing) Model {
    var model: Model = .{ .over = .browser };
    listed(&model, listing);
    return model;
}
const folder: Listing = .{ .generation = 4, .count = 30, .opens = 0b11, .ready = true, .inside = true, .up = true, .after = true };
const sources: Listing = .{ .generation = 2, .count = 3, .opens = 0b111, .ejects = 0b10, .ready = true };

/// The menu over the decks, its tabs with these many rows each, from the first.
fn menu(rows: []const u8) Model {
    var model: Model = .{ .over = .menu };
    @memcpy(model.tab_rows[0..rows.len], rows);
    return model;
}

test "the menu's and the browser's controls put each up and close it, one over the decks at a time" {
    var model: Model = .{};
    acted(&model, .menu, 1);
    try testing.expectEqual(Showing.Over.menu, model.over);
    acted(&model, .browser, 1);
    try testing.expectEqual(Showing.Over.browser, model.over);
    acted(&model, .browser, 1);
    try testing.expectEqual(Showing.Over.none, model.over);
    acted(&model, .menu, 1);
    acted(&model, .menu, 1);
    try testing.expectEqual(Showing.Over.none, model.over);
    // with nothing over the decks a turn and a push are nothing
    acted(&model, .next, 3);
    acted(&model, .activate, 1);
    try testing.expectEqual(Model{}, model);
}

test "the menu's tab is chosen by a press and kept while the menu is closed" {
    const last: u8 = TestScene.layout.menu_tabs - 1;
    var model = menu(&.{});
    given(&model, &touch(1, .press, .{ .kind = .menu_tab, .index = last }));
    try testing.expectEqual(last, model.tab);
    acted(&model, .menu, 1);
    acted(&model, .menu, 1);
    try testing.expectEqual(Showing.Over.menu, model.over);
    try testing.expectEqual(last, model.tab);
}

test "a control's turn scrolls the menu's rows, held to the tab's rows less those shown; a tab pressed, and the menu put up again, are at the top" {
    const fit: u8 = @intCast(targets.rows_fit);
    const second: Target = .{ .kind = .menu_tab, .index = 1 };
    var model = menu(&.{ 1, fit + 5 });
    // the first tab's rows fit: nothing scrolls
    acted(&model, .next, 3);
    try testing.expectEqual(@as(u8, 0), model.scroll);
    given(&model, &touch(1, .press, second));
    acted(&model, .next, 3);
    try testing.expectEqual(@as(u8, 3), model.scroll);
    acted(&model, .next, 40);
    try testing.expectEqual(@as(u8, 5), model.scroll);
    // a control turned back is a move of less than nothing
    acted(&model, .next, -2);
    try testing.expectEqual(@as(u8, 3), model.scroll);
    acted(&model, .next, -40);
    try testing.expectEqual(@as(u8, 0), model.scroll);
    // its own tab pressed
    acted(&model, .next, 2);
    given(&model, &touch(1, .press, second));
    try testing.expectEqual(@as(u8, 0), model.scroll);
    // closed and put up again
    acted(&model, .next, 2);
    acted(&model, .menu, 1);
    acted(&model, .menu, 1);
    try testing.expectEqual(Showing.Over.menu, model.over);
    try testing.expectEqual(@as(u8, 0), model.scroll);
}

test "a press on a row of the menu's tab is left to its caller, by the tab and the row as scrolled; below the tab's rows it is nothing" {
    const fit: u8 = @intCast(targets.rows_fit);
    var model = menu(&.{ 2, fit + 5 });
    const second: Target = .{ .kind = .menu_row, .index = 1 };
    try testing.expectEqualSlices(Effect, &.{.asked(.row, .{ .row = 1, .tab = 0 })}, left(&model, &touch(1, .press, second)).slice());
    // the tab has no third row
    given(&model, &touch(2, .press, .{ .kind = .menu_row, .index = 2 }));
    // on the second tab, scrolled by three
    given(&model, &touch(2, .press, .{ .kind = .menu_tab, .index = 1 }));
    acted(&model, .next, 3);
    try testing.expectEqualSlices(Effect, &.{.asked(.row, .{ .row = 4, .tab = 1 })}, left(&model, &touch(3, .press, second)).slice());
}

test "the browser put up from the menu is closed to the menu as it was by CLOSE; its own control closes both, and the menu's shows the menu alone" {
    const close: Target = .{ .kind = .browser_button, .index = @backingInt(targets.BrowserPart.close) };
    var model = menu(&.{ 1, 1, 1 });
    given(&model, &touch(1, .press, .{ .kind = .menu_tab, .index = 1 }));
    browsed(&model);
    try testing.expect(model.over == .browser and model.beneath);
    given(&model, &touch(2, .press, close));
    try testing.expect(model.over == .menu and !model.beneath);
    try testing.expectEqual(@as(u8, 1), model.tab);
    // the browser's own control closes both
    browsed(&model);
    acted(&model, .browser, 1);
    try testing.expect(model.over == .none and !model.beneath);
    // the menu's control shows the menu, with nothing over it to close
    acted(&model, .menu, 1);
    browsed(&model);
    acted(&model, .menu, 1);
    try testing.expect(model.over == .menu and !model.beneath);
    // put up with no menu beneath, CLOSE shows the decks
    model = .{};
    browsed(&model);
    try testing.expect(model.over == .browser and !model.beneath);
    given(&model, &touch(7, .press, close));
    try testing.expectEqual(Showing.Over.none, model.over);
}

test "a control's turn chooses a row, held at the page's ends and kept in sight" {
    var model = browsing(folder);
    acted(&model, .next, -1);
    try testing.expectEqual(@as(u8, 0), model.browser.selected);
    for (0..targets.browser_rows_fit) |_| acted(&model, .next, 1);
    try testing.expectEqual(targets.browser_rows_fit, model.browser.selected);
    try testing.expectEqual(@as(u8, 1), model.browser.scroll);
    acted(&model, .next, std.math.maxInt(i16));
    try testing.expectEqual(@as(u8, 29), model.browser.selected);
    acted(&model, .next, std.math.minInt(i16));
    try testing.expectEqual(@as(u8, 0), model.browser.selected);
    try testing.expectEqual(@as(u8, 0), model.browser.scroll);
}

test "a page is asked for once until one comes or the asking is refused; a new page is met at its first row" {
    const push: Input = .happened(.from(1), .action, .{ .action = .activate });
    var model = browsing(folder);
    acted(&model, .next, 1);
    try testing.expectEqualSlices(Effect, &.{.asked(.enter, .{ .generation = 4, .row = 1 })}, left(&model, &push).slice());
    // asked: neither again nor another, and no row is chosen on the page about to go
    given(&model, &push);
    given(&model, &touch(1, .press, .{ .kind = .browser_button, .index = @backingInt(targets.BrowserPart.next) }));
    acted(&model, .next, 1);
    try testing.expectEqual(@as(u8, 1), model.browser.selected);
    refused(&model);
    try testing.expectEqual(@as(usize, 1), left(&model, &push).count);
    var next = folder;
    next.generation = 5;
    listed(&model, next);
    try testing.expectEqual(Browser{ .listing = next }, model.browser);
    // the same page said again changes nothing
    acted(&model, .next, 2);
    listed(&model, next);
    try testing.expectEqual(@as(u8, 2), model.browser.selected);
}

test "a page that is not ready, or whose count differs, is met at its first row with its rows at the top" {
    var model = browsing(folder);
    acted(&model, .next, 20);
    try testing.expect(model.browser.selected == 20 and model.browser.scroll != 0);
    var reading = folder;
    reading.ready = false;
    listed(&model, reading);
    try testing.expect(model.browser.selected == 0 and model.browser.scroll == 0);
    // no row is chosen on it
    acted(&model, .next, 3);
    try testing.expectEqual(@as(u8, 0), model.browser.selected);
    listed(&model, folder);
    acted(&model, .next, 20);
    var shorter = folder;
    shorter.count = 25;
    listed(&model, shorter);
    try testing.expect(model.browser.selected == 0 and model.browser.scroll == 0);
}

test "a load takes the file chosen into its deck, puts up a closed browser, and takes no folder and no source" {
    var model: Model = .{};
    acted(&model, .load_first, 1);
    try testing.expectEqual(Showing.Over.browser, model.over);
    listed(&model, sources);
    acted(&model, .load_first, 1);
    listed(&model, folder);
    acted(&model, .load_first, 1);
    acted(&model, .next, 2);
    try testing.expectEqualSlices(Effect, &.{.asked(.load, .{ .generation = 4, .row = 2, .deck = 1 })}, left(&model, &.happened(.from(1), .action, .{ .action = .load_second })).slice());
    try testing.expectEqualSlices(Effect, &.{.asked(.load, .{ .generation = 4, .row = 2, .deck = 0 })}, left(&model, &.happened(.from(1), .action, .{ .action = .load_first })).slice());
}

test "a page's button with no page that way, OPEN on a file's row and a push with the menu over ask nothing" {
    // among the sources, with nothing above, before or after: no button asks
    var model = browsing(.{ .generation = 6, .count = 3, .opens = 0b001, .ready = true });
    for ([_]targets.BrowserPart{ .up, .previous, .next, .refresh }) |part| {
        given(&model, &touch(1, .press, .{ .kind = .browser_button, .index = @backingInt(part) }));
    }
    try testing.expect(!model.browser.pending);
    // the second row is a file: OPEN and the push enter nothing
    acted(&model, .next, 1);
    given(&model, &touch(2, .press, .{ .kind = .browser_button, .index = @backingInt(targets.BrowserPart.open) }));
    acted(&model, .activate, 1);
    try testing.expectEqual(@as(u8, 1), model.browser.selected);
    try testing.expect(!model.browser.pending);
    // with the menu over, the push is nothing
    var over = menu(&.{3});
    acted(&over, .activate, 1);
    try testing.expectEqual(Showing.Over.menu, over.over);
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
        const effects = left(&model, &touch(1, .press, .{ .kind = row[0], .index = row[1] }));
        try testing.expectEqual(row[3], model.browser.selected);
        try testing.expectEqual(@as(u8, 6), model.browser.scroll);
        if (row[2]) |what| {
            const of: u8 = if (what == .eject) 9 else 8;
            try testing.expectEqualSlices(Effect, &.{.asked(what, .{ .generation = 4, .row = of })}, effects.slice());
            try testing.expectEqual(what != .eject, model.browser.pending);
        } else try testing.expectEqual(@as(usize, 0), effects.count);
    }
}

test "a stick's row end ejects it only on a page that is ready and has nothing asked of it" {
    const end: Input = touch(1, .press, .{ .kind = .browser_row_end, .index = 1 });
    var model = browsing(sources);
    try testing.expectEqualSlices(Effect, &.{.asked(.eject, .{ .generation = 2, .row = 1 })}, left(&model, &end).slice());
    model.browser.pending = true;
    given(&model, &end);
    var reading = sources;
    reading.ready = false;
    model = browsing(reading);
    given(&model, &end);
    try testing.expectEqual(@as(u8, 0), model.browser.selected);
}

test "the browser put up again starts at the first row and may ask, whatever was left unanswered" {
    var model = browsing(folder);
    acted(&model, .next, 20);
    try testing.expectEqual(@as(usize, 1), left(&model, &touch(1, .press, .{ .kind = .browser_button, .index = @backingInt(targets.BrowserPart.next) })).count);
    try testing.expect(model.browser.pending);
    acted(&model, .browser, 1);
    acted(&model, .browser, 1);
    try testing.expectEqual(Browser{ .listing = folder }, model.browser);
}

test "a deck's block opens its panel, whose parts are pressed only while it is whole; the browser is beneath until then" {
    const lock: Target = .{ .kind = .part, .deck = 1, .index = @backingInt(targets.Part.lock) };
    var model = browsing(folder);
    const t = 10 * stay_ns;
    // a place on the panel with a row of the browser beneath it
    const beneath, const row = place: for (1..targets.browser_rows_fit) |n| {
        const b = targets.browserRow(@intCast(n));
        var x = b.x;
        while (x < b.x + @as(i32, b.w)) : (x += 1) {
            const found = targets.at(x, b.y + 1, .{ .over = .browser, .panels = 0b10 });
            if (found.deck == 1 and found.kind != .opener) break :place .{ Input.Place{ .x = @intCast(x), .y = @intCast(b.y + 1) }, @as(u8, @intCast(n)) };
        }
    } else unreachable;
    given(&model, &touch(t, .press, .{ .kind = .opener, .deck = 1 }));
    try testing.expectEqual(Panel{ .shown = .from(t), .adjusted = .from(t) }, model.panels[1]);
    try testing.expectEqual(Panel{}, model.panels[0]);
    // still growing: what is under the place is the browser's, and is pressed
    try testing.expect(model.browser.selected != row);
    given(&model, &.happened(.from(t + pop_ns - 1), .touch, .{ .place = beneath, .phase = .press }));
    try testing.expectEqual(row, model.browser.selected);
    try testing.expectEqual(t, model.panels[1].adjusted.value());
    // whole: the part is pressed, the panel kept up, and nothing beneath is touched
    const before = model.browser;
    const at = t + pop_ns;
    try testing.expectEqualSlices(Effect, &.{.asked(.part, .{ .deck = 1, .row = lock.index })}, left(&model, &touch(at, .press, lock)).slice());
    try testing.expectEqual(before, model.browser);
    try testing.expectEqual(at, model.panels[1].adjusted.value());
    // a finger moving on it keeps it up and presses nothing
    given(&model, &touch(at + 5, .move, lock));
    try testing.expectEqual(at + 5, model.panels[1].adjusted.value());
    // a finger moving onto the other deck's block opens its panel
    given(&model, &touch(at + 10, .move, .{ .kind = .opener, .deck = 0 }));
    try testing.expectEqual(at + 10, model.panels[0].adjusted.value());
    // gone again, the same place is the browser's
    try testing.expect(!model.showing(TestScene, .from(at + 5 + stay_ns + pop_ns)).panelOf(1));
}

test "a deck's own control shows its panel, and a second keeps it up" {
    var model: Model = .{};
    const t = 10 * stay_ns;
    adjusted(TestScene, &model, 0, .from(t));
    try testing.expectEqual(Panel{ .shown = .from(t), .adjusted = .from(t) }, model.panels[0]);
    adjusted(TestScene, &model, 0, .from(t + pop_ns));
    try testing.expectEqual(Panel{ .shown = .from(t), .adjusted = .from(t + pop_ns) }, model.panels[0]);
    try testing.expect(model.showing(TestScene, .from(t + pop_ns)).panelOf(0));
    try testing.expectEqual(Panel{}, model.panels[1]);
}

test "the pairing box takes a press before the browser; CANCEL ends the code that stands; an ended code's box goes by itself" {
    const cancel: Target = .{ .kind = .pairing, .index = @backingInt(targets.PairingPart.cancel) };
    const box: Target = .{ .kind = .pairing, .index = @backingInt(targets.PairingPart.box) };
    var model = browsing(folder);
    const before = model.browser;
    const t = 10 * stay_ns;
    paired(&model, .{ .standing = true });
    try testing.expectEqualSlices(Effect, &.{.asked(.cancel, .{})}, left(&model, &touch(t, .press, cancel)).slice());
    // off CANCEL the box takes the press and asks nothing
    given(&model, &touch(t, .press, box));
    // ended: the box says why, and its CANCEL has nothing to end
    paired(&model, .{ .ended = true, .ended_at = .from(t) });
    given(&model, &touch(t + 1, .press, cancel));
    given(&model, &touch(t + 1, .press, box));
    // an input taken just before the end was: the box is up
    given(&model, &touch(t - 1, .press, box));
    try testing.expectEqual(before, model.browser);
    // gone: the same place is the browser's
    try testing.expect(model.showing(TestScene, .from(t + targets.pairing_said_ns - 1)).pairing);
    try testing.expect(!model.showing(TestScene, .from(t + targets.pairing_said_ns)).pairing);
}

const hide_ns = constants.ui.cursor_hide_ms * constants.time.ns_per_ms;
/// The panel, in pixels.
const wide = TestScene.layout.panel_width;
const tall = TestScene.layout.panel_height;
/// A pointing device's counts a pixel, at the speed the step moves the cursor by.
const counts = constants.ui.cursor_parts / constants.ui.pointer_speed;
comptime {
    std.debug.assert(constants.ui.cursor_parts % constants.ui.pointer_speed == 0);
}

fn moved(model: *Model, at: u64, dx: i32, dy: i32) void {
    given(model, &.happened(.from(at), .motion, .{ .dx = dx, .dy = dy }));
}

/// The cursor moved to a place, from wherever it is.
fn pointed(model: *Model, at: u64, place: Input.Place) void {
    moved(model, at, std.math.minInt(i32), std.math.minInt(i32));
    moved(model, at, @as(i32, place.x) * counts, @as(i32, place.y) * counts);
}

/// A button of the pointing device gone down.
fn click(at: u64, button: Input.Button) Input {
    return .happened(.from(at), .button, .{ .button = button, .down = true });
}

fn tick(at: u64) Input {
    return .happened(.from(at), .tick, .{});
}

/// A pointing device there, or the last one gone.
fn plugged(at: u64, present: bool) Input {
    return .happened(.from(at), .device, .{ .kind = .pointer, .present = present });
}

fn wheeled(model: *Model, at: u64, notches: i32) void {
    given(model, &.happened(.from(at), .wheel, .{ .notches = notches }));
}

test "motion moves the cursor by its speed and shows it, and does nothing else: no target is pressed and no panel opens" {
    var model = browsing(folder);
    const before = model;
    try testing.expectEqual(null, cursor(&model));
    // onto a deck's block, whose panel a finger there opens
    const block = middle(.{ .kind = .opener, .deck = 1 });
    moved(&model, 1, @as(i32, block.x) * counts, @as(i32, block.y) * counts);
    try testing.expectEqual(block, cursor(&model).?);
    // and on to a row of the browser, which a finger there chooses
    const row = middle(.{ .kind = .browser_row, .index = 3 });
    moved(&model, 2, @as(i32, row.x - block.x) * counts, @as(i32, row.y - block.y) * counts);
    try testing.expectEqual(row, cursor(&model).?);
    // all but the cursor is as it was
    model.cursor = before.cursor;
    try testing.expectEqual(before, model);
}

test "the cursor is held to the panel at each of its edges; the largest counts neither wrap nor leave it" {
    var model: Model = .{};
    moved(&model, 1, 400 * counts, 240 * counts);
    const most = std.math.maxInt(i32);
    const least = std.math.minInt(i32);
    for ([_]struct { i32, i32, Input.Place }{
        // past the right edge, the top, the left and the bottom
        .{ wide * counts, 0, .{ .x = wide - 1, .y = 240 } },
        .{ 0, -tall * counts, .{ .x = wide - 1, .y = 0 } },
        .{ -wide * counts, 0, .{ .x = 0, .y = 0 } },
        .{ 0, tall * counts, .{ .x = 0, .y = tall - 1 } },
        .{ most, least, .{ .x = wide - 1, .y = 0 } },
        .{ least, most, .{ .x = 0, .y = tall - 1 } },
    }) |case| {
        moved(&model, 2, case[0], case[1]);
        try testing.expectEqual(case[2], cursor(&model).?);
    }
    // nothing past an edge is kept: a pixel back is a pixel back
    moved(&model, 3, counts, -counts);
    try testing.expectEqual(Input.Place{ .x = 1, .y = tall - 2 }, cursor(&model).?);
}

test "motion adds up across inputs; slower than a pixel a count, what is less than a pixel is kept" {
    var model: Model = .{};
    for (0..7) |n| moved(&model, n, 1, 2);
    try testing.expectEqual(@as(i32, 7 * constants.ui.pointer_speed), model.cursor.x);
    try testing.expectEqual(Input.Place{ .x = 7 / counts, .y = 14 / counts }, cursor(&model).?);
    // at a part of a pixel a count, the parts of a pixel are a pixel however the counts come
    var slow: Cursor = .{};
    for (1..Cursor.parts) |n| {
        slow.move(.from(n), .{ .dx = 1, .dy = 0 }, 1, wide, tall);
        try testing.expectEqual(Input.Place{ .x = 0, .y = 0 }, slow.place());
    }
    slow.move(.from(9), .{ .dx = 1, .dy = 0 }, 1, wide, tall);
    try testing.expectEqual(Input.Place{ .x = 1, .y = 0 }, slow.place());
}

test "the cursor hides a while after its last motion or press, at the first tick at or after the time that is due" {
    var model: Model = .{};
    // nothing is due, and a tick is nothing
    try testing.expectEqual(null, due(&model));
    given(&model, &tick(5));
    try testing.expectEqual(Model{}, model);
    moved(&model, 10, 1, 1);
    try testing.expectEqual(hide_ns + 10, due(&model).?.value());
    // held at an edge it does not move, and is in use all the same
    moved(&model, 500, -100, -100);
    try testing.expectEqual(hide_ns + 500, due(&model).?.value());
    // a tick asked for before that motion comes early: the cursor stays, and the same time is due
    given(&model, &tick(hide_ns + 10));
    try testing.expect(cursor(&model) != null);
    try testing.expectEqual(hide_ns + 500, due(&model).?.value());
    // a press of any button is use
    given(&model, &click(600, .secondary));
    try testing.expectEqual(hide_ns + 600, due(&model).?.value());
    given(&model, &tick(hide_ns + 599));
    try testing.expect(cursor(&model) != null);
    given(&model, &tick(hide_ns + 600));
    try testing.expectEqual(null, cursor(&model));
    try testing.expectEqual(null, due(&model));
    // a tick that comes late hides it as well
    moved(&model, 3 * hide_ns, 1, 1);
    given(&model, &tick(9 * hide_ns));
    try testing.expectEqual(null, cursor(&model));
}

test "a touch hides the cursor and leaves its place: the next motion goes on from there" {
    var model: Model = .{};
    moved(&model, 1, 100 * counts, 100 * counts);
    given(&model, &.happened(.from(2), .touch, .{ .place = .{ .x = 5, .y = 5 }, .phase = .press }));
    try testing.expect(cursor(&model) == null and due(&model) == null);
    moved(&model, 3, counts, 0);
    try testing.expectEqual(Input.Place{ .x = 101, .y = 100 }, cursor(&model).?);
    // a finger that moves hides it too
    given(&model, &.happened(.from(4), .touch, .{ .place = .{ .x = 5, .y = 5 }, .phase = .move }));
    try testing.expectEqual(null, cursor(&model));
}

test "a pointing device that comes changes nothing; one gone hides the cursor, which the next motion shows where it was" {
    var model: Model = .{};
    given(&model, &plugged(1, true));
    try testing.expectEqual(Model{}, model);
    // nor with the cursor shown, said a second time
    moved(&model, 3, counts, counts);
    const shown = model;
    given(&model, &plugged(4, true));
    try testing.expectEqual(shown, model);
    // said twice that one is there, once that none is: the cursor is hidden
    given(&model, &plugged(5, false));
    try testing.expect(cursor(&model) == null and due(&model) == null);
    // one that comes again finds the cursor hidden, where it was
    const hidden = model;
    given(&model, &plugged(6, true));
    try testing.expectEqual(hidden, model);
    moved(&model, 7, counts, 0);
    try testing.expectEqual(Input.Place{ .x = 2, .y = 1 }, cursor(&model).?);
}

test "a motion of nothing is no use: the model is as it was, a hidden cursor stays hidden and the time due is not renewed" {
    const bytes = std.mem.asBytes;
    var model = browsing(folder);
    const hidden = model;
    moved(&model, 1, 0, 0);
    try testing.expectEqualSlices(u8, bytes(&hidden), bytes(&model));
    try testing.expect(cursor(&model) == null and due(&model) == null);
    moved(&model, 2, counts, counts);
    const shown = model;
    moved(&model, 500, 0, 0);
    try testing.expectEqualSlices(u8, bytes(&shown), bytes(&model));
    try testing.expectEqual(hide_ns + 2, due(&model).?.value());
}

/// A place where a target is what is found, with this over the decks.
fn spot(target: Target, showing: Showing) Input.Place {
    const b = boxOf(target);
    var y: i32 = b.y;
    while (y < b.y + @as(i32, b.h)) : (y += 1) {
        var x: i32 = b.x;
        while (x < b.x + @as(i32, b.w)) : (x += 1) {
            if (std.meta.eql(target, targets.at(x, y, showing))) return .{ .x = @intCast(x), .y = @intCast(y) };
        }
    }
    unreachable;
}

/// A touch and a click at a target's place leave the same, but for the cursor; how many
/// effects each left.
fn same(from: Model, at: u64, target: Target) !usize {
    const place = spot(target, from.showing(TestScene, .from(at)));
    var by_touch = from;
    var by_click = from;
    pointed(&by_click, at, place);
    const touched = left(&by_touch, &.happened(.from(at), .touch, .{ .place = place, .phase = .press }));
    const clicked = left(&by_click, &click(at, .primary));
    try testing.expectEqualSlices(Effect, touched.slice(), clicked.slice());
    // the click leaves the cursor shown where it was, the touch none
    try testing.expectEqual(place, cursor(&by_click).?);
    try testing.expectEqual(null, cursor(&by_touch));
    by_click.cursor = by_touch.cursor;
    try testing.expectEqual(by_touch, by_click);
    // a deck's own places open its panel or keep it up; nothing else does
    for (from.panels, by_touch.panels, 0..) |was, is, deck| {
        const its = target.deck == deck and switch (target.kind) {
            .opener, .part, .panel => true,
            else => false,
        };
        try testing.expectEqual(if (its) at else was.adjusted.value(), is.adjusted.value());
    }
    return touched.count;
}

test "a touch and a click on one target leave the same model and effects" {
    const buttons = std.enums.values(targets.BrowserPart);
    var on: [buttons.len + 3]Target = undefined;
    for (buttons, on[0..buttons.len]) |part, *each| each.* = .{ .kind = .browser_button, .index = @backingInt(part) };
    on[buttons.len..].* = .{ .{ .kind = .browser_row_end, .index = 1 }, .{ .kind = .browser_row, .index = 2 }, .{ .kind = .opener, .deck = 1 } };
    var did: usize = 0;
    for ([_]Listing{ folder, sources }) |listing| for (on) |target| {
        did += try same(browsing(listing), 1, target);
    };
    // open, up, next and refresh in the folder; open and an eject among the sources
    try testing.expectEqual(@as(usize, 6), did);

    // the menu's tabs, which ask nothing, and a row, which is left to its caller
    const rows = menu(&.{3});
    for (0..TestScene.layout.menu_tabs) |i| {
        try testing.expectEqual(@as(usize, 0), try same(rows, 1, .{ .kind = .menu_tab, .index = @intCast(i) }));
    }
    try testing.expectEqual(@as(usize, 1), try same(rows, 1, .{ .kind = .menu_row, .index = 1 }));

    // the panels whole and a code standing, over the browser
    var model = browsing(folder);
    const t = 10 * stay_ns;
    for (0..Model.decks) |deck| adjusted(TestScene, &model, @intCast(deck), .from(t));
    paired(&model, .{ .standing = true });
    did = 0;
    for ([_]Target{
        .{ .kind = .part, .deck = 0, .index = @backingInt(targets.Part.half) },
        .{ .kind = .part, .deck = 1, .index = @backingInt(targets.Part.lock) },
        .{ .kind = .panel, .deck = 1 },
        .{ .kind = .pairing, .index = @backingInt(targets.PairingPart.box) },
        .{ .kind = .pairing, .index = @backingInt(targets.PairingPart.cancel) },
    }) |target| did += try same(model, t + pop_ns, target);
    // the two parts and CANCEL: the panel's and the box's own places ask nothing
    try testing.expectEqual(@as(usize, 3), did);
}

test "only the primary button's press presses, and only with the cursor shown: a click with it hidden shows it where it is and presses nothing" {
    const close: Target = .{ .kind = .browser_button, .index = @backingInt(targets.BrowserPart.close) };
    var model = browsing(folder);
    pointed(&model, 1, middle(close));
    given(&model, &tick(1 + hide_ns));
    try testing.expectEqual(null, cursor(&model));
    // hidden: the first click shows it where it is, and CLOSE is not pressed
    given(&model, &click(2 + hide_ns, .primary));
    try testing.expectEqual(middle(close), cursor(&model).?);
    try testing.expectEqual(Showing.Over.browser, model.over);
    // the other buttons press nothing, and a button going up is nothing at all
    given(&model, &click(3 + hide_ns, .secondary));
    given(&model, &click(4 + hide_ns, .middle));
    const before = model;
    given(&model, &.happened(.from(5 + hide_ns), .button, .{ .button = .primary, .down = false }));
    try testing.expectEqual(before, model);
    try testing.expectEqual(Showing.Over.browser, model.over);
    given(&model, &click(6 + hide_ns, .primary));
    try testing.expectEqual(Showing.Over.none, model.over);
    // hidden again, another button's press shows it too
    given(&model, &tick(6 + 2 * hide_ns));
    given(&model, &click(7 + 2 * hide_ns, .middle));
    try testing.expectEqual(middle(close), cursor(&model).?);
}

test "clicks alone keep the cursor shown: each renews the time it is hidden at, and so does the one that shows it once hidden" {
    const next: Target = .{ .kind = .browser_button, .index = @backingInt(targets.BrowserPart.next) };
    var model = browsing(folder);
    pointed(&model, 0, middle(next));
    try testing.expectEqual(@as(usize, 1), left(&model, &click(hide_ns - 1, .primary)).count);
    try testing.expectEqual(2 * hide_ns - 1, due(&model).?.value());
    // the time the motion alone would have hidden it at passes
    given(&model, &tick(hide_ns));
    try testing.expect(cursor(&model) != null);
    given(&model, &tick(2 * hide_ns - 1));
    try testing.expectEqual(null, cursor(&model));
    given(&model, &click(3 * hide_ns, .primary));
    try testing.expectEqual(4 * hide_ns, due(&model).?.value());
}

test "a wheel scrolls the browser's page by its rows a notch, held at its ends; the row chosen stays, and the next move brings the page back to it" {
    const fit = targets.browser_rows_fit;
    var model = browsing(folder);
    wheeled(&model, 1, 1);
    try testing.expectEqual(@as(u8, constants.ui.wheel_rows), model.browser.scroll);
    try testing.expectEqual(@as(u8, 0), model.browser.selected);
    wheeled(&model, 2, std.math.maxInt(i32));
    try testing.expectEqual(folder.count - fit, model.browser.scroll);
    // the choice is out of sight: the next move along the page brings the page back to it
    acted(&model, .next, 1);
    try testing.expectEqual(@as(u8, 1), model.browser.selected);
    try testing.expectEqual(@as(u8, 1), model.browser.scroll);
    wheeled(&model, 3, std.math.minInt(i32));
    try testing.expectEqual(@as(u8, 0), model.browser.scroll);
    wheeled(&model, 4, 2);
    wheeled(&model, 5, -1);
    try testing.expectEqual(@as(u8, constants.ui.wheel_rows), model.browser.scroll);
    try testing.expectEqual(@as(u8, 1), model.browser.selected);
    // a page that fits does not scroll
    var short = browsing(sources);
    wheeled(&short, 1, 1);
    try testing.expectEqual(browsing(sources), short);
}

test "a load, a push or OPEN on a row a wheel left out of sight only brings the page back to it; the next one acts" {
    const fit = targets.browser_rows_fit;
    const open: Target = .{ .kind = .browser_button, .index = @backingInt(targets.BrowserPart.open) };
    var files = folder;
    files.opens = 0b1;
    // a row, the wheel's turn that leaves it above or below those shown, the first row shown
    // once it is back, and what is then asked
    for ([_]struct { u8, i32, u8, Effect.What, u8, Input }{
        .{ 2, 100, 2, .load, 0, .happened(.from(3), .action, .{ .action = .load_first }) },
        .{ 20, -100, 20 - fit + 1, .load, 1, .happened(.from(3), .action, .{ .action = .load_second }) },
        .{ 0, 100, 0, .enter, 0, .happened(.from(3), .action, .{ .action = .activate }) },
        .{ 0, 100, 0, .enter, 0, touch(3, .press, open) },
    }) |case| {
        const row, const turned, const first, const what, const deck, const input = case;
        var model = browsing(files);
        acted(&model, .next, row);
        wheeled(&model, 2, turned);
        try testing.expect(row < model.browser.scroll or row >= model.browser.scroll + fit);
        given(&model, &input);
        try testing.expectEqual(first, model.browser.scroll);
        try testing.expectEqual(row, model.browser.selected);
        try testing.expect(!model.browser.pending);
        try testing.expectEqualSlices(Effect, &.{.asked(what, .{ .generation = files.generation, .row = row, .deck = deck })}, left(&model, &input).slice());
    }
}

test "a wheel scrolls nothing while a page is asked for or not ready" {
    var model = browsing(folder);
    wheeled(&model, 1, 1);
    try testing.expectEqual(@as(usize, 1), left(&model, &touch(2, .press, .{ .kind = .browser_button, .index = @backingInt(targets.BrowserPart.next) })).count);
    wheeled(&model, 3, 1);
    try testing.expectEqual(@as(u8, constants.ui.wheel_rows), model.browser.scroll);
    refused(&model);
    wheeled(&model, 4, 1);
    try testing.expectEqual(@as(u8, 2 * constants.ui.wheel_rows), model.browser.scroll);
    var reading = folder;
    reading.ready = false;
    var unread = browsing(reading);
    wheeled(&unread, 1, 1);
    try testing.expectEqual(browsing(reading), unread);
}

test "a wheel scrolls the menu's rows by its rows a notch, held at both ends to the tab's rows less those shown" {
    const fit: u8 = @intCast(targets.rows_fit);
    const by = constants.ui.wheel_rows;
    var model = menu(&.{ 1, fit + 2 * by + 1 });
    // the first tab's rows fit: nothing scrolls
    wheeled(&model, 1, 1);
    try testing.expectEqual(@as(u8, 0), model.scroll);
    given(&model, &touch(1, .press, .{ .kind = .menu_tab, .index = 1 }));
    const before = model;
    wheeled(&model, 2, 1);
    try testing.expectEqual(@as(u8, by), model.scroll);
    wheeled(&model, 3, 1);
    try testing.expectEqual(@as(u8, 2 * by), model.scroll);
    // a notch more than its rows: held at the last
    wheeled(&model, 4, 1);
    try testing.expectEqual(@as(u8, 2 * by + 1), model.scroll);
    wheeled(&model, 5, std.math.maxInt(i32));
    try testing.expectEqual(@as(u8, 2 * by + 1), model.scroll);
    wheeled(&model, 6, -1);
    try testing.expectEqual(@as(u8, by + 1), model.scroll);
    wheeled(&model, 7, std.math.minInt(i32));
    try testing.expectEqual(@as(u8, 0), model.scroll);
    wheeled(&model, 8, -1);
    // the tab and the rest are as they were
    try testing.expectEqual(before, model);
}

test "with neither the menu nor the browser over the decks a wheel scrolls nothing" {
    var model: Model = .{ .tab_rows = @splat(40) };
    listed(&model, folder);
    const before = model;
    wheeled(&model, 1, 2);
    wheeled(&model, 2, -2);
    try testing.expectEqual(before, model);
}

test "a wheel keeps a cursor that is shown, and does not bring back one that is hidden" {
    var model: Model = .{};
    const t = 10 * hide_ns;
    wheeled(&model, t, 1);
    try testing.expectEqual(Model{}, model);
    moved(&model, t, counts, counts);
    wheeled(&model, t + 5, 1);
    try testing.expectEqual(t + 5 + hide_ns, due(&model).?.value());
    try testing.expectEqual(Input.Place{ .x = 1, .y = 1 }, cursor(&model).?);
    given(&model, &tick(t + 5 + hide_ns));
    wheeled(&model, t + 6 + hide_ns, 1);
    try testing.expect(cursor(&model) == null and due(&model) == null);
}

test "a wheel turned by nothing is no use of the cursor" {
    var model: Model = .{};
    moved(&model, 7, counts, counts);
    const before = model;
    wheeled(&model, 9, 0);
    try testing.expectEqual(before, model);
}
