//! The interface's state and the one function that changes it (docs/spec/ui.md, "The
//! model"): what is over the decks, the menu's tab and how far it is scrolled, the file
//! browser, the decks' panels and the pairing box.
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
        model.scroll = @intCast(std.math.clamp(@as(i32, model.scroll) + by, 0, most));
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
            } else browser.load(@intFromBool(asked.action == .load_second), effects),
            .next => switch (model.over) {
                .none => {},
                .browser => browser.move(asked.value, S.targets.browser_rows_fit),
                .menu => model.roll(S, asked.value),
            },
            .activate => if (model.over == .browser) browser.open(effects),
        }
    }

    /// What a press on a target does.
    fn press(model: *Model, comptime S: type, target: Target, effects: *Effects) void {
        const browser = &model.browser;
        switch (target.kind) {
            .browser_row => browser.choose(target.index),
            .browser_row_end => browser.end(target.index, effects),
            .browser_button => switch (@as(S.targets.BrowserPart, @fromBackingInt(@intCast(target.index)))) {
                .close => model.shut(),
                .open => browser.open(effects),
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
    for (.{ Panel, Pairing, Model }) |T| @import("layout.zig").whole(T);
    std.debug.assert(@sizeOf(Model) <= constants.ui.model_most_bytes);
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
            const touched = input.of.touch;
            const target = S.targets.at(touched.place.x, touched.place.y, model.showing(S, input.at));
            // a deck's panel or its opener under the finger: the panel opened, or kept up
            switch (target.kind) {
                .opener, .part, .panel => model.panels[target.deck].adjust(S, input.at),
                else => {},
            }
            if (touched.phase == .press) model.press(S, target, effects);
        },
    }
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

/// A finger's report at the middle of a target's place.
fn touch(at: u64, phase: Input.Phase, target: Target) Input {
    const b = boxOf(target);
    return .happened(.from(at), .touch, .{ .place = .{ .x = @intCast(b.x + @as(i32, b.w / 2)), .y = @intCast(b.y + @as(i32, b.h / 2)) }, .phase = phase });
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
